import 'dart:io';
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart' show LockCachingAudioSource;
import 'package:path_provider/path_provider.dart';
import 'package:http/http.dart' as http;
import 'package:crypto/crypto.dart';
import 'dart:convert';

class AudioCacheService {
  static final AudioCacheService _instance = AudioCacheService._internal();
  factory AudioCacheService() => _instance;
  AudioCacheService._internal();

  Directory? _cacheDir;
  final Map<String, String> _cacheMap = {}; // URL -> Local path
  final Map<String, double> _downloadProgress = {}; // URL -> Progress (0.0 to 1.0)

  /// Downloads currently running, keyed by URL and shared by every caller so a
  /// URL is never fetched twice at the same time.
  final Map<String, Future<String?>> _inFlight = {};

  /// One [LockCachingAudioSource] per URL while its first play is still being
  /// cached. Two sources for the same cache file would both open `<file>.part`
  /// for writing and corrupt each other, so the source is reused.
  final Map<String, LockCachingAudioSource> _streamingSources = {};

  /// Temp suffix for our own downloads. just_audio's LockCachingAudioSource
  /// owns `.part` (and `.mime`), so ours must differ.
  static const String _tempSuffix = '.dl';
  static const Duration _networkTimeout = Duration(seconds: 30);

  Future<void>? _initFuture;

  // Initialize cache directory. Single-flight: concurrent callers share one run,
  // so the stale-temp cleanup finishes before any download writes a `.dl`.
  Future<void> initialize() {
    final existing = _initFuture;
    if (existing != null) return existing;
    final future = _initialize();
    _initFuture = future;
    return future.whenComplete(() {
      // Let a later call retry if the directory could not be set up.
      if (_cacheDir == null && identical(_initFuture, future)) {
        _initFuture = null;
      }
    });
  }

  Future<void> _initialize() async {
    try {
      final appDir = await getApplicationDocumentsDirectory();
      final dir = Directory('${appDir.path}/audio_cache');

      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      _cacheDir = dir;

      await _deleteStaleTempFiles();

      // Load existing cache map
      await _loadCacheMap();
      
      debugPrint('Audio cache initialized at: ${_cacheDir!.path}');
    } catch (e) {
      debugPrint('Error initializing audio cache: $e');
    }
  }

  /// Removes `*.dl` leftovers from a download that was killed mid-way. Never
  /// touches `.part` / `.mime`, which belong to just_audio.
  Future<void> _deleteStaleTempFiles() async {
    try {
      final dir = _cacheDir;
      if (dir == null) return;
      await for (final entity in dir.list()) {
        if (entity is File && entity.path.endsWith(_tempSuffix)) {
          try {
            await entity.delete();
            debugPrint('Deleted stale partial download: ${entity.path}');
          } catch (_) {}
        }
      }
    } catch (e) {
      debugPrint('Error deleting stale temp files: $e');
    }
  }

  /// Test seam: point the service at [dir] instead of the app documents dir.
  @visibleForTesting
  Future<void> debugUseCacheDir(Directory dir) async {
    _cacheDir = dir;
    _initFuture = Future<void>.value();
    _cacheMap.clear();
    _inFlight.clear();
    _streamingSources.clear();
    _downloadProgress.clear();
    await _deleteStaleTempFiles();
  }

  // Load cache map from disk
  Future<void> _loadCacheMap() async {
    try {
      if (_cacheDir == null) return;
      
      final files = await _cacheDir!.list().toList();
      for (var file in files) {
        if (file is File && file.path.endsWith('.mp3')) {
          final fileName = file.path.split('/').last;
          // Store in memory map (we'll need to match URLs later)
          debugPrint('Found cached audio: $fileName');
        }
      }
    } catch (e) {
      debugPrint('Error loading cache map: $e');
    }
  }

  // Generate cache key from URL
  String _getCacheKey(String url) {
    final bytes = utf8.encode(url);
    final digest = md5.convert(bytes);
    return digest.toString();
  }

  String _finalPathFor(String url) =>
      '${_cacheDir!.path}/${_getCacheKey(url)}.mp3';

  // Get cached file path if exists. A zero-length file is a failed write, so
  // it counts as missing and is removed.
  Future<String?> getCachedFilePath(String url) async {
    if (_cacheDir == null) await initialize();
    if (_cacheDir == null) return null;

    final cachedPath = _finalPathFor(url);
    final file = File(cachedPath);

    try {
      if (await file.exists()) {
        if (await file.length() == 0) {
          await file.delete();
          _cacheMap.remove(url);
          return null;
        }
        _cacheMap[url] = cachedPath;
        // The file is complete, so any streaming source has finished its job.
        _streamingSources.remove(url);
        return cachedPath;
      }
    } catch (e) {
      debugPrint('Error checking cached audio: $e');
    }

    return null;
  }

  // Check if file is cached
  Future<bool> isCached(String url) async {
    final path = await getCachedFilePath(url);
    return path != null;
  }

  /// The download for [url] that is currently running, if any.
  Future<String?>? inFlightDownload(String url) => _inFlight[url];

  /// True while a [LockCachingAudioSource] owns the cache file for [url].
  bool isStreaming(String url) => _streamingSources.containsKey(url);

  /// Returns the (shared) [LockCachingAudioSource] that plays [url] while
  /// writing it to the same `<md5>.mp3` path the rest of this service reads.
  /// just_audio writes `<path>.part` and renames it on completion.
  Future<LockCachingAudioSource> streamingSourceFor(String url) async {
    if (_cacheDir == null) await initialize();
    if (_cacheDir == null) {
      throw StateError('Audio cache directory unavailable');
    }
    return _streamingSources.putIfAbsent(
      url,
      () => LockCachingAudioSource(
        Uri.parse(url),
        cacheFile: File(_finalPathFor(url)),
      ),
    );
  }

  // Download and cache audio file. Callers asking for the same URL share one
  // download.
  Future<String?> downloadAndCache(
    String url, {
    Function(double)? onProgress,
  }) async {
    try {
      if (_cacheDir == null) await initialize();
      if (_cacheDir == null) return null;

      // Check if already cached
      final cachedPath = await getCachedFilePath(url);
      if (cachedPath != null) {
        debugPrint('Audio already cached: $url');
        onProgress?.call(1.0);
        return cachedPath;
      }

      // A streaming source is already downloading this URL into the cache.
      if (_streamingSources.containsKey(url)) return null;

      final running = _inFlight[url];
      if (running != null) return await running;

      final future = _downloadToCache(url, onProgress);
      _inFlight[url] = future;
      try {
        return await future;
      } finally {
        if (identical(_inFlight[url], future)) _inFlight.remove(url);
      }
    } catch (e) {
      debugPrint('Error downloading audio: $e');
      return null;
    }
  }

  // Streams the response into `<final>.dl`, checks it, then renames it to the
  // final name. Returns null on any failure and never leaves a `.dl` behind.
  Future<String?> _downloadToCache(
    String url,
    Function(double)? onProgress,
  ) async {
    final finalPath = _finalPathFor(url);
    final tmp = File('$finalPath$_tempSuffix');
    final client = http.Client();
    IOSink? sink;
    var renamed = false;

    try {
      debugPrint('Downloading audio: $url');

      final response = await client
          .send(http.Request('GET', Uri.parse(url)))
          .timeout(_networkTimeout);

      if (response.statusCode != 200) {
        debugPrint('Failed to download audio: ${response.statusCode}');
        return null;
      }

      final expected = response.contentLength;
      var received = 0;
      sink = tmp.openWrite();

      await for (final chunk in response.stream.timeout(_networkTimeout)) {
        sink.add(chunk);
        received += chunk.length;
        if (expected != null && expected > 0) {
          final progress = received / expected;
          _downloadProgress[url] = progress;
          onProgress?.call(progress);
        }
      }

      await sink.flush();
      await sink.close();
      sink = null;

      // Dart decompresses gzip bodies, so the byte count only has to match
      // Content-Length when the body was sent as-is.
      final encoding = response.headers['content-encoding'];
      final verifyLength =
          encoding == null || encoding.isEmpty || encoding == 'identity';

      if (received == 0) {
        debugPrint('Downloaded audio is empty: $url');
        return null;
      }
      if (verifyLength && expected != null && received != expected) {
        debugPrint('Audio size mismatch ($received of $expected bytes): $url');
        return null;
      }

      await tmp.rename(finalPath);
      renamed = true;
      _cacheMap[url] = finalPath;
      onProgress?.call(1.0);

      debugPrint('Audio cached successfully: $finalPath');
      return finalPath;
    } catch (e) {
      debugPrint('Error downloading audio: $e');
      return null;
    } finally {
      _downloadProgress.remove(url);
      client.close();
      try {
        await sink?.close();
      } catch (_) {}
      if (!renamed) {
        try {
          if (await tmp.exists()) await tmp.delete();
        } catch (_) {}
      }
    }
  }

  // Download with progress tracking (for large files). Uses the same atomic,
  // single-flight path as [downloadAndCache].
  Future<String?> downloadWithProgress(
    String url, {
    Function(double)? onProgress,
  }) =>
      downloadAndCache(url, onProgress: onProgress);

  // Get download progress for a URL
  double? getDownloadProgress(String url) {
    return _downloadProgress[url];
  }

  // Clear specific cached file
  Future<bool> clearCache(String url) async {
    try {
      if (_cacheDir == null) await initialize();
      if (_cacheDir == null) return false;

      final finalPath = _finalPathFor(url);
      var cleared = false;

      final file = File(finalPath);
      if (await file.exists()) {
        await file.delete();
        cleared = true;
      }

      // just_audio's sidecar files, only when nothing is still writing them.
      if (!_streamingSources.containsKey(url)) {
        for (final suffix in const ['.mime', '.part']) {
          final extra = File('$finalPath$suffix');
          if (await extra.exists()) await extra.delete();
        }
      }
      _cacheMap.remove(url);
      if (cleared) debugPrint('Cleared cache for: $url');
      return cleared;
    } catch (e) {
      debugPrint('Error clearing cache: $e');
      return false;
    }
  }

  // Clear all cached audio files
  Future<void> clearAllCache() async {
    try {
      if (_cacheDir == null) await initialize();
      
      if (await _cacheDir!.exists()) {
        await _cacheDir!.delete(recursive: true);
        await _cacheDir!.create(recursive: true);
        _cacheMap.clear();
        _streamingSources.clear();
        debugPrint('All audio cache cleared');
      }
    } catch (e) {
      debugPrint('Error clearing all cache: $e');
    }
  }

  // Get total cache size
  Future<int> getCacheSize() async {
    try {
      if (_cacheDir == null) await initialize();
      
      int totalSize = 0;
      final files = await _cacheDir!.list().toList();
      
      for (var file in files) {
        if (file is File) {
          final stat = await file.stat();
          totalSize += stat.size;
        }
      }
      
      return totalSize;
    } catch (e) {
      debugPrint('Error getting cache size: $e');
      return 0;
    }
  }

  // Format cache size for display
  String formatCacheSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(2)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  // Preload audio files in background (for better UX)
  Future<void> preloadAudios(List<String> urls) async {
    for (var url in urls) {
      final isCached = await this.isCached(url);
      if (!isCached) {
        // Download in background without blocking
        downloadAndCache(url).then((path) {
          if (path != null) {
            debugPrint('Preloaded audio: $url');
          }
        }).catchError((e) {
          debugPrint('Error preloading audio: $e');
        });
      }
    }
  }
}
