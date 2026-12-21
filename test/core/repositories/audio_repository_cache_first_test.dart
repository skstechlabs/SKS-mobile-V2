// Cache-first behaviour of AudioRepository.fetchAllAudios: the saved list is
// returned at once, the network refresh runs in the background.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spiritual_app/core/models/audio_model.dart';
import 'package:spiritual_app/core/repositories/audio_repository.dart';
import 'package:spiritual_app/core/services/data_cache_service.dart';
import 'package:spiritual_app/core/services/persistent_cache_service.dart';

class _StubAdapter implements HttpClientAdapter {
  int calls = 0;
  Future<ResponseBody> Function() respond;
  _StubAdapter(this.respond);

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) {
    calls++;
    return respond();
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Object body) => ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

Map<String, dynamic> _song(int id, String title, {String category = 'bhajan'}) => {
      'id': id,
      'title': title,
      'audio_url': 'https://cdn.example/$id.mp3',
      'duration_seconds': 60,
      'category': category,
      'language': 'telugu',
      'order_index': id,
      'created_at': '2024-01-01T00:00:00.000Z',
    };

Future<void> _persist(List<Map<String, dynamic>> songs) =>
    PersistentCacheService().set(CacheKeys.audios, {'items': songs});

/// Drops only the in-memory copy. DataCacheService.clear()/invalidate() also
/// wipe the saved list on disk, which these tests need to keep.
void _clearMemory() => DataCacheService()
    .set(CacheKeys.audios, <AudioModel>[], ttl: const Duration(milliseconds: -1));

AudioRepository _repo(_StubAdapter a) {
  final dio = Dio(BaseOptions(baseUrl: 'https://example.test'));
  dio.httpClientAdapter = a;
  return AudioRepository(dio: dio);
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    _clearMemory();
    await PersistentCacheService().remove(CacheKeys.audios);
  });

  test('saved list returned immediately; refresh arrives via onRefreshed and is persisted',
      () async {
    await _persist([_song(1, 'Old')]);
    final gate = Completer<void>();
    final adapter = _StubAdapter(() async {
      await gate.future;
      return _json({'success': true, 'audios': [_song(1, 'New'), _song(2, 'Two')]});
    });
    final refreshed = Completer<List<AudioModel>>();

    final list = await _repo(adapter)
        .fetchAllAudios(onRefreshed: refreshed.complete)
        .timeout(const Duration(seconds: 1));

    expect(list.map((a) => a.title), ['Old']);
    expect(refreshed.isCompleted, isFalse);

    gate.complete();
    final fresh = await refreshed.future.timeout(const Duration(seconds: 2));
    expect(fresh.map((a) => a.title), ['New', 'Two']);
    final disk = await PersistentCacheService().get(CacheKeys.audios);
    expect((disk!['items'] as List).length, 2);
  });

  test('failed or empty refresh keeps saved list and never calls onRefreshed',
      () async {
    await _persist([_song(1, 'Old')]);
    for (final respond in <Future<ResponseBody> Function()>[
      () async => throw DioException(requestOptions: RequestOptions()),
      () async => _json({'success': true, 'audios': []}),
    ]) {
      _clearMemory();
      var called = false;
      final adapter = _StubAdapter(respond);
      final list = await _repo(adapter).fetchAllAudios(onRefreshed: (_) => called = true);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(list.map((a) => a.title), ['Old']);
      expect(called, isFalse);
      expect(adapter.calls, 1);
      final disk = await PersistentCacheService().get(CacheKeys.audios);
      expect((disk!['items'] as List).single['title'], 'Old');
    }
  });

  test('no saved copy: waits for network and returns it; failure returns []',
      () async {
    final ok = _StubAdapter(
        () async => _json({'success': true, 'audios': [_song(5, 'Net')]}));
    expect((await _repo(ok).fetchAllAudios()).single.title, 'Net');

    _clearMemory();
    await PersistentCacheService().remove(CacheKeys.audios);
    final bad = _StubAdapter(() async => throw DioException(requestOptions: RequestOptions()));
    expect(await _repo(bad).fetchAllAudios(), isEmpty);
  });

  test('fresh in-memory copy: no network call', () async {
    await _persist([_song(1, 'Old')]);
    DataCacheService().set(CacheKeys.audios, [
      AudioModel.fromJson(_song(9, 'Mem')),
    ]);
    final adapter = _StubAdapter(() async => _json({'success': false}));
    final list = await _repo(adapter).fetchAllAudios();
    expect(list.single.title, 'Mem');
    expect(adapter.calls, 0);
  });

  test('two repositories share one network refresh', () async {
    await _persist([_song(1, 'Old')]);
    final gate = Completer<void>();
    final adapter = _StubAdapter(() async {
      await gate.future;
      return _json({'success': true, 'audios': [_song(1, 'New')]});
    });
    final a = Completer<List<AudioModel>>();
    final b = Completer<List<AudioModel>>();
    await _repo(adapter).fetchAllAudios(onRefreshed: a.complete);
    await _repo(adapter).fetchAllAudios(onRefreshed: b.complete);
    gate.complete();
    await Future.wait([a.future, b.future]).timeout(const Duration(seconds: 2));
    expect(adapter.calls, 1);
  });
}
