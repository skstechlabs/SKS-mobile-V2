import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/cdn_images.dart';
import 'sks_cache_manager.dart';

/// Orchestrates a first-launch-and-every-launch background sync of
/// [CdnImages.syncableImageUrls] (images) through [SksCacheManager], the
/// existing image cache. Audio is NOT synced here: songs are downloaded on
/// demand when played (and the next track is preloaded) by
/// [AudioCacheService] / `EnhancedAudioPlayerService`.
///
/// This class does not download anything itself; it only enumerates URLs and
/// hands each one to the existing cache, tracking a locally-computed manifest
/// so already-cached assets are never re-requested over the network.
class AssetSyncService {
  static final AssetSyncService _instance = AssetSyncService._internal();
  factory AssetSyncService() => _instance;
  AssetSyncService._internal();

  // Deliberately NOT prefixed `cache_`/`api_`/suffixed `_timestamp`, so
  // VersionMigrationService's upgrade-time pattern-based cache purge does
  // not sweep this manifest away on an app update — its lifetime is
  // independent of API-response cache lifetime.
  static const String _manifestKey = 'asset_sync_manifest_v1';
  static const int _manifestVersion = 1;

  // Test-only seams, mirroring ImagePreloaderService.debugPreloadRoundsStarted.
  // Production call sites never read these.
  @visibleForTesting
  int debugSyncRoundsStarted = 0;

  @visibleForTesting
  int debugAssetsSkippedAsCached = 0;

  /// Runs one sync pass over the CDN images. Never throws out of this
  /// public method — every internal step is wrapped in its own try/catch so
  /// one failing asset cannot abort the rest of the pass. Rewrites the
  /// manifest after the pass completes, success-or-partial.
  Future<void> syncInBackground() async {
    debugSyncRoundsStarted++;

    final imageUrlHash = computeImageUrlHash(CdnImages.syncableImageUrls);

    await _syncImages();

    await _writeManifest(imageUrlHash);
  }

  /// Pure function: sha256 of the given URL list joined by `|`. Exposed so
  /// the hash's behavior (same list -> same hash; a list with one URL
  /// added/removed/reordered -> a different hash) is unit-testable without
  /// needing SharedPreferences/network at all.
  @visibleForTesting
  String computeImageUrlHash(List<String> urls) {
    return sha256.convert(utf8.encode(urls.join('|'))).toString();
  }

  /// Iterates every URL in [CdnImages.syncableImageUrls], routing each
  /// through [SksCacheManager]'s public, context-free API — not through
  /// ImagePreloaderService's private, BuildContext-requiring `_preloadImage`
  /// (which this file cannot call: Dart privacy is per-file, and
  /// `syncInBackground()` is called fire-and-forget from SplashScreen with
  /// no BuildContext threaded through).
  Future<void> _syncImages() async {
    for (final url in CdnImages.syncableImageUrls) {
      try {
        final cached = await SksCacheManager().getFileFromCache(url);
        if (cached != null) {
          // Already on disk — no network call, no download.
          debugAssetsSkippedAsCached++;
          continue;
        }
        // getSingleFile downloads + writes to the SAME disk bucket every
        // AppImage.network/CachedNetworkImageProvider already reads from —
        // no second cache directory introduced.
        await SksCacheManager().getSingleFile(url);
      } catch (e) {
        debugPrint('⚠️ AssetSyncService: image sync failed for $url: $e');
        // Non-fatal — this one URL is simply not cached yet; retried next
        // pass. Does not abort the loop.
      }
    }
  }

  Future<void> _writeManifest(String imageUrlHash) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final manifest = {
        'manifestVersion': _manifestVersion,
        'lastSyncedAt': DateTime.now().toIso8601String(),
        'imageUrlHash': imageUrlHash,
        'syncedImageCount': CdnImages.syncableImageUrls.length,
        'syncedAudioUrls': const <String>[],
      };
      await prefs.setString(_manifestKey, jsonEncode(manifest));
    } catch (e) {
      debugPrint('⚠️ AssetSyncService: failed to write manifest: $e');
    }
  }

  /// Reads back the last-written manifest, if any. A missing or corrupt
  /// manifest string is treated as "no manifest yet" rather than thrown.
  Future<Map<String, dynamic>?> readManifest() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_manifestKey);
      if (raw == null) return null;
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (e) {
      debugPrint('⚠️ AssetSyncService: failed to read manifest: $e');
      return null;
    }
  }

  /// Test-only reset, matching ImagePreloaderService's established
  /// test-seam pattern: zeroes both counters and clears the manifest.
  @visibleForTesting
  Future<void> reset() async {
    debugSyncRoundsStarted = 0;
    debugAssetsSkippedAsCached = 0;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_manifestKey);
    } catch (_) {}
  }
}
