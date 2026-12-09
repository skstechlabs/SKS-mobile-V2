// There must be no moment at which `tz.local` is observably UTC on a device
// whose zone is something else.
//
// `tz.initializeTimeZones()` assigns `_local = UTC` (timezone 0.9.4
// `src/env.dart`), and reading the device zone needs a platform channel worth
// up to `ReminderTimezoneService.lookupTimeout`. The shipped order was
// "initialize the database, then await the read", which left a window of up
// to three seconds in which every instant→wall-clock conversion resolved as
// UTC. That is not cosmetic: `ReminderStorageService._normalize` runs
// `toWallClock` over every stored row on load, and the v1→v2 migration writes
// the result straight back to SharedPreferences, so a reminder set for 06:00
// is permanently stored as 00:30 — and `_mergedTime` then defends that value
// against the server as if the user had chosen it. `home_page`'s
// `_loadPresetReminders()` initializes storage on its own, independently of
// the deferred startup pass, which is what makes the window reachable.
//
// Separate file on purpose: `tz.local` is process-wide state these tests
// mutate, and `flutter test` gives each file its own isolate — the same
// reasoning as `reminder_wall_clock_zone_test.dart`'s header.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spiritual_app/core/services/reminder_notification_service.dart';
import 'package:spiritual_app/core/services/reminder_storage_service.dart';
import 'package:spiritual_app/core/services/reminder_timezone_service.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

void main() {
  setUpAll(tzdata.initializeTimeZones);

  /// 2026-06-15 00:30 UTC. Reads 06:00 in Kolkata and 00:30 in UTC, so the
  /// expected value is neither the UTC reading nor anything the host zone can
  /// supply: these assertions mean the same thing under TZ=UTC,
  /// TZ=America/New_York, TZ=Australia/Sydney and TZ=Asia/Kolkata.
  const iso = '2026-06-15T00:30:00.000Z';

  final timezone = ReminderTimezoneService();
  final storage = ReminderStorageService();
  late ReminderNotificationService notifications;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await storage.clearAll();
    notifications = ReminderNotificationService.forTesting();
    // The device this test is standing in for: an Indian phone, already the
    // local zone when the deferred startup task begins.
    tz.setLocalLocation(tz.getLocation('Asia/Kolkata'));
  });

  tearDownAll(() {
    timezone.deviceZoneName = () async => null;
  });

  test('a conversion during zone initialization never reads UTC', () async {
    // The device-zone read is the only await in applySchedulingZone, so this
    // provider runs exactly inside the window the old order left open.
    String? readingInWindow;
    String? zoneInWindow;
    timezone.deviceZoneName = () async {
      readingInWindow = ReminderStorageService.toWallClock(iso);
      zoneInWindow = tz.local.name;
      return 'Asia/Kolkata';
    };

    final resolved = await notifications.applySchedulingZone();

    expect(zoneInWindow, isNot('UTC'),
        reason: 'the tz database must not be (re)initialized before the '
            'device zone is known — initializing it sets tz.local to UTC');
    expect(readingInWindow, '06:00',
        reason: 'the instant is 06:00 IST; reading it as 00:30 is the UTC '
            'window');
    expect(resolved.authoritative, isTrue);
    expect(tz.local.name, 'Asia/Kolkata');
  });

  test('the v1→v2 migration cannot persist a UTC reading', () async {
    // A device upgrading from the build that stored server instants: one row
    // holding an ISO instant, and no schema version, so _load() migrates and
    // writes the normalized rows back.
    SharedPreferences.setMockInitialValues({
      'flutter.stored_reminders': jsonEncode([
        {
          'id': 1,
          'title': 'Morning Meditation',
          'message': null,
          'reminderTime': iso,
          'daysOfWeek': [0, 1, 2, 3, 4, 5, 6],
          'isActive': true,
          'serverId': 7,
          'pendingSync': false,
          'presetKey': 'morning_meditation',
        }
      ]),
    });

    // Hold the device-zone read open so storage is loaded strictly inside the
    // window, which is what home_page._loadPresetReminders() does at a moment
    // nothing coordinates with the deferred startup pass.
    final parked = Completer<String?>();
    timezone.deviceZoneName = () => parked.future;

    final applying = notifications.applySchedulingZone();
    await storage.reloadFromStorage();
    parked.complete('Asia/Kolkata');
    await applying;

    final prefs = await SharedPreferences.getInstance();
    final persisted = (jsonDecode(prefs.getString('stored_reminders')!)
        as List)
        .cast<Map<String, dynamic>>();

    expect(persisted.single['reminderTime'], '06:00',
        reason: 'the migration persists what it read, once and permanently — '
            '00:30 here is the user silently losing their 06:00 reminder');
    expect(storage.byId(1)!['reminderTime'], '06:00');
  });
}
