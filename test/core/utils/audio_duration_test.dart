import 'package:flutter_test/flutter_test.dart';
import 'package:spiritual_app/core/utils/audio_duration.dart';

void main() {
  group('resolveDisplayDuration', () {
    test('uses model when player estimate is far too long', () {
      expect(
        resolveDisplayDuration(
            playerDuration: const Duration(seconds: 1599), modelSeconds: 215),
        const Duration(seconds: 215),
      );
    });

    test('keeps player when it is close to the model', () {
      expect(
        resolveDisplayDuration(
            playerDuration: const Duration(seconds: 216), modelSeconds: 215),
        const Duration(seconds: 216),
      );
    });

    test('uses model when player duration is null or zero', () {
      expect(
        resolveDisplayDuration(playerDuration: null, modelSeconds: 215),
        const Duration(seconds: 215),
      );
      expect(
        resolveDisplayDuration(
            playerDuration: Duration.zero, modelSeconds: 215),
        const Duration(seconds: 215),
      );
    });

    test('uses player when model is missing or zero', () {
      const p = Duration(seconds: 1599);
      expect(resolveDisplayDuration(playerDuration: p, modelSeconds: null), p);
      expect(resolveDisplayDuration(playerDuration: p, modelSeconds: 0), p);
      expect(resolveDisplayDuration(playerDuration: null, modelSeconds: null),
          Duration.zero);
    });

    test('keeps player when it is smaller than the model', () {
      const p = Duration(seconds: 100);
      expect(resolveDisplayDuration(playerDuration: p, modelSeconds: 215), p);
    });

    test('keeps player at exactly 20% above the model', () {
      const p = Duration(seconds: 120);
      expect(resolveDisplayDuration(playerDuration: p, modelSeconds: 100), p);
    });
  });
}
