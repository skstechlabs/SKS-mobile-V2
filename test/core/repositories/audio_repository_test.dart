// Covers FEAT-005 step 8: round-trips a fixed small list of AudioModel
// objects through PersistentCacheService().set(CacheKeys.audios,
// {'items': [...]}) / .get(...) using the exact {'items': [...]} shape
// AudioRepository.fetchAllAudios() now writes/reads, and asserts the
// objects decoded back via AudioModel.fromJson equal the originals
// field-for-field.
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spiritual_app/core/models/audio_model.dart';
import 'package:spiritual_app/core/services/data_cache_service.dart';
import 'package:spiritual_app/core/services/persistent_cache_service.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test(
    'AudioModel list round-trips through PersistentCacheService using the '
    "{'items': [...]} shape AudioRepository.fetchAllAudios() writes/reads",
    () async {
      final originals = [
        AudioModel(
          id: 1,
          title: 'Morning Bhajan',
          artist: 'Guruji',
          description: 'A peaceful morning bhajan',
          audioUrl: 'https://cdn.example/audio/1.mp3',
          thumbnailUrl: 'https://cdn.example/thumb/1.png',
          durationSeconds: 180,
          category: 'bhajan',
          lyrics: 'Om Namah Shivaya',
          language: 'telugu',
          orderIndex: 0,
          isActive: true,
          createdAt: DateTime.utc(2024, 1, 1),
          updatedAt: DateTime.utc(2024, 1, 2),
        ),
        AudioModel(
          id: 2,
          title: 'Meditation Chant',
          artist: null,
          description: null,
          audioUrl: 'https://cdn.example/audio/2.mp3',
          thumbnailUrl: null,
          durationSeconds: 600,
          category: 'meditation',
          lyrics: null,
          language: 'english',
          orderIndex: 1,
          isActive: false,
          createdAt: DateTime.utc(2024, 2, 1),
          updatedAt: null,
        ),
      ];

      await PersistentCacheService().set(
        CacheKeys.audios,
        {'items': originals.map((a) => a.toJson()).toList()},
        ttl: const Duration(days: 365),
      );

      final disk = await PersistentCacheService().get(CacheKeys.audios);
      expect(disk, isNotNull);
      expect(disk!['items'], isA<List>());

      final decoded = (disk['items'] as List)
          .map((j) => AudioModel.fromJson(j as Map<String, dynamic>))
          .toList();

      expect(decoded.length, originals.length);
      for (var i = 0; i < originals.length; i++) {
        final original = originals[i];
        final roundTripped = decoded[i];
        expect(roundTripped.id, original.id);
        expect(roundTripped.title, original.title);
        expect(roundTripped.artist, original.artist);
        expect(roundTripped.description, original.description);
        expect(roundTripped.audioUrl, original.audioUrl);
        expect(roundTripped.thumbnailUrl, original.thumbnailUrl);
        expect(roundTripped.durationSeconds, original.durationSeconds);
        expect(roundTripped.category, original.category);
        expect(roundTripped.lyrics, original.lyrics);
        expect(roundTripped.language, original.language);
        expect(roundTripped.orderIndex, original.orderIndex);
        expect(roundTripped.isActive, original.isActive);
        expect(roundTripped.createdAt, original.createdAt);
        expect(roundTripped.updatedAt, original.updatedAt);
      }
    },
  );
}
