// Covers FEAT-005 step 7: AssetSyncService's manifest-hash computation and
// its corrupt/missing-manifest fallback behavior — without mocking the
// underlying singletons (SksCacheManager/AudioCacheService/AudioProvider).
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spiritual_app/core/services/asset_sync_service.dart';

void main() {
  group('AssetSyncService.computeImageUrlHash', () {
    test('is a pure function: same list hashes identically on repeat calls', () {
      final service = AssetSyncService();
      const urls = ['https://a.example/1', 'https://b.example/2'];

      final first = service.computeImageUrlHash(urls);
      final second = service.computeImageUrlHash(urls);

      expect(first, second);
    });

    test('a list with one URL added hashes differently', () {
      final service = AssetSyncService();
      const original = ['https://a.example/1', 'https://b.example/2'];
      const withAdded = [
        'https://a.example/1',
        'https://b.example/2',
        'https://c.example/3',
      ];

      expect(
        service.computeImageUrlHash(original),
        isNot(service.computeImageUrlHash(withAdded)),
      );
    });

    test('a list with one URL removed hashes differently', () {
      final service = AssetSyncService();
      const original = ['https://a.example/1', 'https://b.example/2'];
      const withRemoved = ['https://a.example/1'];

      expect(
        service.computeImageUrlHash(original),
        isNot(service.computeImageUrlHash(withRemoved)),
      );
    });

    test('a reordered list hashes differently', () {
      final service = AssetSyncService();
      const original = ['https://a.example/1', 'https://b.example/2'];
      const reordered = ['https://b.example/2', 'https://a.example/1'];

      expect(
        service.computeImageUrlHash(original),
        isNot(service.computeImageUrlHash(reordered)),
      );
    });
  });

  group('AssetSyncService manifest decoding fallback', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('a missing manifest reads back as null (treated as no manifest)', () async {
      final service = AssetSyncService();
      await service.reset();

      final manifest = await service.readManifest();

      expect(manifest, isNull);
    });

    test('a corrupt manifest string falls back to null rather than throwing',
        () async {
      final service = AssetSyncService();
      await service.reset();

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('asset_sync_manifest_v1', 'not valid json {{{');

      final manifest = await service.readManifest();

      expect(manifest, isNull);
    });
  });
}
