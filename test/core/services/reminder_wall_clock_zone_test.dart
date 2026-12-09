// A server instant has to be read in the SAME zone the OS alarms are
// computed in (`tz.local`, pointed at the device's zone by
// ReminderNotificationService.initialize), never through
// `DateTime.toLocal()`: the two disagree whenever zone resolution falls back
// to UTC while the host OS zone is something else, and the user would then
// see one time and be woken at another.
//
// Separate file on purpose — setting tz.local is process-wide, and
// reminder_wall_clock_time_test.dart deliberately runs with it unset to cover
// the pre-initialization fallback. flutter test gives each file its own
// isolate.
import 'package:flutter_test/flutter_test.dart';
import 'package:spiritual_app/core/services/reminder_storage_service.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

void main() {
  setUpAll(tzdata.initializeTimeZones);

  /// 2026-06-15 00:30 UTC: 06:00 in Kolkata, 10:30 in Sydney, 01:30 in
  /// London. None of these is the UTC reading, so no zone can satisfy them
  /// all and a UTC host cannot pass them by accident.
  const iso = '2026-06-15T00:30:00.000Z';

  group('an instant is read in the zone the alarms are scheduled in', () {
    test('Asia/Kolkata reads 06:00 — the half-hour offset included', () {
      tz.setLocalLocation(tz.getLocation('Asia/Kolkata'));

      expect(ReminderStorageService.toWallClock(iso), '06:00');
    });

    test('Australia/Sydney reads the same instant as 10:30', () {
      tz.setLocalLocation(tz.getLocation('Australia/Sydney'));

      expect(ReminderStorageService.toWallClock(iso), '10:30');
    });

    test('Europe/London reads it as 01:30 (BST in June)', () {
      tz.setLocalLocation(tz.getLocation('Europe/London'));

      expect(ReminderStorageService.toWallClock(iso), '01:30');
    });

    test('the UTC fallback zone displays what it will fire at', () {
      // The last-resort branch of ReminderTimezoneService.resolveLocation.
      // Reading through DateTime.toLocal() here would show the host zone's
      // wall clock while the alarm fired at the UTC one.
      tz.setLocalLocation(tz.UTC);

      expect(ReminderStorageService.toWallClock(iso), '00:30');
    });
  });
}
