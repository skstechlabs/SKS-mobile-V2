import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spiritual_app/core/services/audio_bootstrap.dart';
import 'package:spiritual_app/core/services/enhanced_audio_player_service.dart';
import 'package:spiritual_app/core/services/notification_storage_service.dart';

/// The bootstrap services that moved behind the first frame all have to be
/// single-flight, because the widgets that used to hit an already-initialized
/// fast path (while `main()` awaited them before `runApp()`) now race the
/// deferred start instead. A non-single-flight `initialize()` is what made
/// `EnhancedAudioPlayerService` attach three copies of its
/// `processingStateStream` listener and auto-advance three tracks at once.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('NotificationStorageService deferred-load gate', () {
    // Order matters inside this file: the singleton's gate is created by the
    // first call that touches it, so the pre-initialize assertions come first.
    final NotificationStorageService storage = NotificationStorageService();

    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'stored_notifications': jsonEncode(<Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'n1',
            'title': 'Satsang tonight',
            'body': 'Join at 7pm',
            'receivedAt': DateTime.now().toIso8601String(),
            'isRead': false,
            'ttlDays': 30,
          },
        ]),
      });
    });

    test('getByIdSync sees nothing before the deferred load lands', () {
      expect(storage.getByIdSync('n1'), isNull);
    });

    test('getById waits for the deferred load instead of returning null', () {
      // No explicit initialize() call: the awaited read has to start it, or a
      // detail screen opened from a cold-start push tap renders
      // "Notification not found" permanently.
      return storage.getById('n1').then((NotificationModel? found) {
        expect(found, isNotNull);
        expect(found!.title, 'Satsang tonight');
      });
    });

    test('initialize() is single-flight — concurrent callers share one future',
        () {
      expect(identical(storage.initialize(), storage.initialize()), isTrue);
    });

    test('getById returns null for an unknown id, not an exception', () async {
      expect(await storage.getById('does-not-exist'), isNull);
    });
  });

  group('EnhancedAudioPlayerService', () {
    test('initialize() is single-flight — concurrent callers share one future',
        () {
      // The regression this pins: five widgets call initialize() from
      // initState without awaiting it. Before it shared one future each racer
      // got past the part-way `_isInitialized` flag and attached its own copy
      // of the four player stream subscriptions, so the auto-advance listener
      // fired three times per track completion (+3 tracks, measured on
      // emulator-5554). Only the future identity is asserted — creating a
      // real player needs the just_audio platform channel, which a widget
      // test does not have.
      final EnhancedAudioPlayerService service = EnhancedAudioPlayerService();
      expect(identical(service.initialize(), service.initialize()), isTrue);
    });
  });

  group('AudioBootstrap', () {
    test('ensureStarted() is single-flight — concurrent callers share one '
        'future', () {
      // The playback entry points and five widgets' initState all call this
      // without awaiting it; they must share one start, not each run their own.
      final Future<void> first = AudioBootstrap.ensureStarted();
      final Future<void> second = AudioBootstrap.ensureStarted();
      expect(identical(first, second), isTrue);
    });
  });
}
