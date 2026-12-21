// AudioProvider applies a background refresh: categories are recomputed,
// listeners fire, and a failed refresh leaves the cached list alone.
import 'package:flutter_test/flutter_test.dart';
import 'package:spiritual_app/core/models/audio_model.dart';
import 'package:spiritual_app/core/providers/audio_provider.dart';
import 'package:spiritual_app/core/repositories/audio_repository.dart';

AudioModel _a(int id, String category, [String? title]) => AudioModel(
      id: id,
      title: title ?? 'T$id',
      audioUrl: 'https://cdn.example/$id.mp3',
      durationSeconds: 10,
      category: category,
      language: 'telugu',
      orderIndex: id,
      createdAt: DateTime.utc(2024),
    );

class _FakeRepo extends AudioRepository {
  _FakeRepo(this.cached, this.fresh) : super(dio: null);
  final List<AudioModel> cached;
  final List<AudioModel>? fresh;

  @override
  Future<List<AudioModel>> fetchAllAudios({
    bool forceRefresh = false,
    void Function(List<AudioModel> fresh)? onRefreshed,
  }) async {
    final f = fresh;
    if (f != null) Future<void>.delayed(const Duration(milliseconds: 20), () => onRefreshed?.call(f));
    return cached;
  }
}

void main() {
  test('background refresh recomputes categories and notifies, no error', () async {
    final p = AudioProvider(
      repository: _FakeRepo(
        [_a(1, 'bhajan')],
        [_a(1, 'bhajan'), _a(2, 'meditation'), _a(3, 'ringtone'), _a(4, 'bhajan')],
      ),
    );
    await p.fetchAllAudios();
    expect(p.bhajans.length, 1);
    expect(p.isLoading, isFalse);

    var notified = 0;
    p.addListener(() => notified++);
    await Future<void>.delayed(const Duration(milliseconds: 80));

    expect(notified, 1);
    expect(p.bhajans.length, 2);
    expect(p.meditations.length, 1);
    expect(p.ringtones.length, 1);
    expect(p.allAudios.length, 4);
    expect(p.error, isNull);
  });

  test('no refresh callback (failed refresh): cached categories intact', () async {
    final p = AudioProvider(
      repository: _FakeRepo([_a(1, 'bhajan'), _a(2, 'meditation')], null),
    );
    await p.fetchAllAudios();
    var notified = 0;
    p.addListener(() => notified++);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(notified, 0);
    expect(p.bhajans.length, 1);
    expect(p.meditations.length, 1);
    expect(p.error, isNull);
  });

  test('identical refreshed list does not notify', () async {
    final p = AudioProvider(
      repository: _FakeRepo([_a(1, 'bhajan')], [_a(1, 'bhajan')]),
    );
    await p.fetchAllAudios();
    var notified = 0;
    p.addListener(() => notified++);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(notified, 0);
  });
}
