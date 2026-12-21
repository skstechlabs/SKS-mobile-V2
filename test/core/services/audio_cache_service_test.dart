// Covers the streamed, atomic, single-flight download path of
// AudioCacheService against a real loopback HttpServer.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spiritual_app/core/services/audio_cache_service.dart';

void main() {
  // flutter_test's binding would install HttpOverrides that answer 400 to
  // every request, so it is deliberately not initialised here.
  late HttpServer server;
  late Directory dir;
  late Future<void> Function(HttpRequest) handler;
  var requestCount = 0;
  final service = AudioCacheService();

  String urlFor(String name) => 'http://127.0.0.1:${server.port}/$name.mp3';
  String finalPath(String url) =>
      '${dir.path}/${md5.convert(utf8.encode(url))}.mp3';

  setUpAll(() {
    HttpOverrides.global = null;
  });

  setUp(() async {
    requestCount = 0;
    dir = await Directory.systemTemp.createTemp('audio_cache_test');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      requestCount++;
      await handler(req);
    });
    await service.debugUseCacheDir(dir);
  });

  tearDown(() async {
    await server.close(force: true);
    await dir.delete(recursive: true);
  });

  test('success: final file has the bytes, no .dl remains', () async {
    final body = List<int>.generate(50000, (i) => i % 251);
    handler = (req) async {
      req.response.headers.contentLength = body.length;
      req.response.add(body);
      await req.response.close();
    };
    final url = urlFor('ok');
    final path = await service.downloadAndCache(url);
    expect(path, finalPath(url));
    expect(await File(path!).readAsBytes(), body);
    expect(dir.listSync().where((f) => f.path.endsWith('.dl')), isEmpty);
    expect(await service.getCachedFilePath(url), path);
  });

  test('declared Content-Length larger than bytes sent: rejected, no files',
      () async {
    handler = (req) async {
      req.response.headers.contentLength = 100000;
      final socket = await req.response.detachSocket();
      socket.add(List<int>.filled(1000, 1));
      await socket.flush();
      socket.destroy();
    };
    final url = urlFor('short');
    expect(await service.downloadAndCache(url), isNull);
    expect(dir.listSync(), isEmpty);
    expect(service.inFlightDownload(url), isNull);
  });

  test('non-200: returns null, leaves nothing', () async {
    handler = (req) async {
      req.response.statusCode = 404;
      await req.response.close();
    };
    final url = urlFor('missing');
    expect(await service.downloadAndCache(url), isNull);
    expect(dir.listSync(), isEmpty);
  });

  test('zero-length final file counts as missing and is deleted', () async {
    final url = urlFor('empty');
    final f = File(finalPath(url))..writeAsBytesSync([]);
    expect(await service.getCachedFilePath(url), isNull);
    expect(f.existsSync(), isFalse);
  });

  test('stale .dl is deleted on init, .part is kept', () async {
    File('${dir.path}/a.mp3.dl').writeAsBytesSync([1, 2, 3]);
    File('${dir.path}/b.mp3.part').writeAsBytesSync([1, 2, 3]);
    await service.debugUseCacheDir(dir);
    expect(File('${dir.path}/a.mp3.dl').existsSync(), isFalse);
    expect(File('${dir.path}/b.mp3.part').existsSync(), isTrue);
  });

  test('concurrent callers share one download', () async {
    final body = List<int>.filled(20000, 7);
    handler = (req) async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
      req.response.headers.contentLength = body.length;
      req.response.add(body);
      await req.response.close();
    };
    final url = urlFor('shared');
    final results = await Future.wait([
      service.downloadAndCache(url),
      service.downloadAndCache(url),
    ]);
    expect(results[0], isNotNull);
    expect(results[0], results[1]);
    expect(requestCount, 1);
    expect(service.inFlightDownload(url), isNull);
  });

  test('download is refused while a streaming source owns the URL', () async {
    handler = (req) async {
      req.response.add([1]);
      await req.response.close();
    };
    final url = urlFor('streaming');
    await service.streamingSourceFor(url);
    expect(service.isStreaming(url), isTrue);
    expect(await service.downloadAndCache(url), isNull);
    expect(requestCount, 0);
  });
}
