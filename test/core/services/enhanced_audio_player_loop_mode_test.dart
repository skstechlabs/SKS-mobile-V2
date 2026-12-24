import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart' as ja;
import 'package:sks/core/services/enhanced_audio_player_service.dart';

/// Regression pin for "Play All repeats the same song". The service plays one
/// source at a time, so native repeat-all would loop the current track and the
/// player would never report `completed`, which is what triggers `nextSong()`.
/// A real player cannot be driven here (no just_audio platform channel in
/// `flutter test`), so the mapping itself is asserted.
void main() {
  test('repeat-all is never forwarded to the native player', () {
    expect(nativeLoopModeFor(LoopMode.all), ja.LoopMode.off);
  });

  test('off maps to native off', () {
    expect(nativeLoopModeFor(LoopMode.off), ja.LoopMode.off);
  });

  test('repeat-one stays native', () {
    expect(nativeLoopModeFor(LoopMode.one), ja.LoopMode.one);
  });

  group('nextIndexOnCompletion', () {
    int? next(int index, int length, LoopMode mode) =>
        nextIndexOnCompletion(
            currentIndex: index, length: length, mode: mode);

    test('off advances in the middle of the queue', () {
      expect(next(0, 3, LoopMode.off), 1);
    });

    test('off stops after the last song', () {
      expect(next(2, 3, LoopMode.off), isNull);
    });

    test('off stops after a one-song queue', () {
      expect(next(0, 1, LoopMode.off), isNull);
    });

    test('all advances in the middle of the queue', () {
      expect(next(0, 3, LoopMode.all), 1);
    });

    test('all wraps to the first song after the last', () {
      expect(next(2, 3, LoopMode.all), 0);
    });

    test('all on a one-song queue returns the same index', () {
      expect(next(0, 1, LoopMode.all), 0);
    });

    test('one repeats the current song at any index, including the last', () {
      expect(next(0, 3, LoopMode.one), 0);
      expect(next(1, 3, LoopMode.one), 1);
      expect(next(2, 3, LoopMode.one), 2);
    });

    test('empty queue, negative index and index >= length stop playback', () {
      for (final mode in LoopMode.values) {
        expect(next(0, 0, mode), isNull, reason: 'empty queue, $mode');
        expect(next(-1, 3, mode), isNull, reason: 'negative index, $mode');
        expect(next(3, 3, mode), isNull, reason: 'index == length, $mode');
        expect(next(5, 3, mode), isNull, reason: 'index > length, $mode');
      }
    });

    test('all walks a 3-song queue 1, 2, 0, 1 and never repeats a song', () {
      var index = 0;
      final visited = <int>[];
      for (var i = 0; i < 4; i++) {
        index = next(index, 3, LoopMode.all)!;
        visited.add(index);
      }
      expect(visited, [1, 2, 0, 1]);
    });
  });
}
