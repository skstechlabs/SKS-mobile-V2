// Covers the pure, testable parts of ReminderNotificationService only.
// Everything else in that service goes over the flutter_local_notifications
// platform channel, which cannot be exercised in a unit test, and there is no
// mocking package in this project — see the header of
// test/features/reminders/reminders_screen_test.dart.
import 'package:flutter_test/flutter_test.dart';
import 'package:spiritual_app/core/services/reminder_notification_service.dart';
import 'package:spiritual_app/core/services/reminder_storage_service.dart';

void main() {
  final service = ReminderNotificationService();

  group('parseTimeString', () {
    // Only wall-clock strings reach this service — ReminderStorageService
    // converts any server ISO instant before storing.
    for (final raw in const [
      '06:00',
      '06:00:00',
    ]) {
      test('parses "$raw" as 06:00', () {
        final parsed = service.parseTimeString(raw);
        expect(parsed.hour, 6);
        expect(parsed.minute, 0);
      });
    }

    test('trims surrounding whitespace', () {
      expect(service.parseTimeString('  19:30  '), (hour: 19, minute: 30));
    });

    for (final raw in const [
      '',
      '   ',
      '0600',
      '06',
      'abc:def',
      '24:00',
      '06:60',
      '-1:00',
      // An ISO instant is no longer accepted here: it is the wrong data type
      // for a floating wall-clock reminder and is converted upstream.
      '1970-01-01T06:00:00.000Z',
    ]) {
      test('throws FormatException on "$raw"', () {
        expect(() => service.parseTimeString(raw),
            throwsA(isA<FormatException>()));
      });
    }
  });

  group('notificationIdFor', () {
    test('is unique per day of week', () {
      final ids = <int>{
        for (var day = 0; day < 7; day++)
          ReminderNotificationService.notificationIdFor(42, day),
      };
      expect(ids.length, 7);
      expect(ReminderNotificationService.notificationIdFor(42, 3), 423);
    });

    test('stays inside int32 for the largest id storage can hand out', () {
      const maxInt32 = 2147483647;
      for (var day = 0; day < 7; day++) {
        expect(
          ReminderNotificationService.notificationIdFor(
              ReminderStorageService.maxReminderId, day),
          lessThanOrEqualTo(maxInt32),
        );
      }
      expect(
        ReminderNotificationService.notificationIdFor(
            ReminderStorageService.maxReminderId, 6),
        2147483646,
      );
    });
  });
}
