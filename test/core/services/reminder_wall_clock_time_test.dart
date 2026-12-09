// Reminder times are a FLOATING LOCAL WALL CLOCK, not an absolute instant:
// "remind me at 06:00" means 06:00 in whatever timezone the device is in, so
// it has to survive travel and DST. These tests pin that contract.
//
// The headline guarantee (`write-then-read is the identity`) is asserted
// without any DateTime instant in the path, which is exactly why it holds at
// every UTC offset — including on a UTC CI machine, where an instant-based
// implementation would pass trivially. The suite is also run under a pinned
// non-UTC zone (`TZ=Asia/Kolkata flutter test`) — see
// .agents/tasks/daily-reminders-token-fix/verification.md.
//
// No mocks (none available in this project) — SharedPreferences.setMockInitialValues
// backs the store, as in reminder_storage_service_test.dart.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spiritual_app/core/services/reminder_notification_service.dart';
import 'package:spiritual_app/core/services/reminder_storage_service.dart';

void main() {
  final storage = ReminderStorageService();
  final notifications = ReminderNotificationService();

  /// The host's UTC offset. Non-zero under a pinned zone such as Asia/Kolkata;
  /// zero on a UTC CI machine.
  final hostOffset = DateTime(2026, 6, 15, 6).timeZoneOffset;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await storage.clearAll();
    await storage.initialize();
  });

  group('wall-clock round trip', () {
    test('a reminder written as 06:00 reads back as 06:00', () async {
      final added = await storage.add(
        title: 'Morning Meditation',
        message: null,
        reminderTime: '06:00',
        daysOfWeek: const [0, 1, 2, 3, 4, 5, 6],
      );
      expect(added['reminderTime'], '06:00');

      // Fresh app start: re-read from the persisted bytes.
      await storage.reloadFromStorage();

      expect(storage.byId(added['id'] as int)!['reminderTime'], '06:00');
    });

    test('the value handed to the scheduler is the local wall clock', () async {
      final added = await storage.add(
        title: 'Morning Meditation',
        message: null,
        reminderTime: '06:00',
        daysOfWeek: const [1],
      );
      await storage.reloadFromStorage();

      final stored = storage.byId(added['id'] as int)!['reminderTime'] as String;
      final parsed = notifications.parseTimeString(stored);

      expect(parsed.hour, 6);
      expect(parsed.minute, 0);
    });

    test('every wall-clock minute survives persistence unchanged', () async {
      for (final time in const ['00:00', '05:30', '12:30', '19:00', '23:59']) {
        SharedPreferences.setMockInitialValues({});
        await storage.clearAll();
        await storage.initialize();

        final added = await storage.add(
          title: 'T $time',
          message: null,
          reminderTime: time,
          daysOfWeek: const [0],
        );
        await storage.reloadFromStorage();

        expect(storage.byId(added['id'] as int)!['reminderTime'], time,
            reason: '$time must not drift through storage');
      }
    });
  });

  group('server ISO instant boundary', () {
    test('the instant for 06:00 local is read back as 06:00', () {
      // What the server does: take the submitted wall clock and return the
      // equivalent true UTC instant.
      final iso = DateTime(2026, 6, 15, 6, 0).toUtc().toIso8601String();

      expect(ReminderStorageService.toWallClock(iso), '06:00');
    });

    test('conversion does real work whenever the host is not UTC', () {
      final iso = DateTime(2026, 6, 15, 6, 0).toUtc().toIso8601String();

      if (hostOffset == Duration.zero) {
        // On a UTC host there is nothing to convert; the identity above is
        // still the contract.
        expect(ReminderStorageService.toWallClock(iso), '06:00');
        return;
      }

      // Under a pinned non-UTC zone the stored instant does NOT read 06:00 in
      // UTC terms — which is the bug the old `.toUtc()` readers shipped.
      final utcFields = DateTime.parse(iso).toUtc();
      expect('${utcFields.hour}:${utcFields.minute}', isNot('6:0'));
      expect(ReminderStorageService.toWallClock(iso), '06:00');
    });

    test('a plain wall clock is passed through, padded', () {
      expect(ReminderStorageService.toWallClock('6:00'), '06:00');
      expect(ReminderStorageService.toWallClock('06:00:00'), '06:00');
      expect(ReminderStorageService.toWallClock('  19:30  '), '19:30');
    });

    test('an unusable value falls back to 06:00 instead of throwing', () {
      expect(ReminderStorageService.toWallClock(''), '06:00');
      expect(ReminderStorageService.toWallClock('not-a-time'), '06:00');
      expect(ReminderStorageService.toWallClock('25:00'), '06:00');
    });
  });

  group('a server instant never overwrites a stored wall clock', () {
    // This is the bug observed on the emulator: with the device moved from
    // Asia/Kolkata to Australia/Sydney, opening the Reminders screen synced
    // and rewrote every 06:00 row to 10:30 — the server's instant read in the
    // new zone. These cases are host-independent: the instant is built one
    // hour away from the stored value, so it reads differently at any offset.
    Future<Map<String, dynamic>> seed(String time) async {
      final row = await storage.add(
        title: 'Morning Meditation',
        message: null,
        reminderTime: time,
        daysOfWeek: const [1],
      );
      await storage.update(row['id'] as int, serverId: 1081);
      return storage.byId(row['id'] as int)!;
    }

    test('the local 06:00 survives a 07:00 instant from the server', () async {
      final row = await seed('06:00');
      final iso = DateTime(2026, 6, 15, 7, 0).toUtc().toIso8601String();

      await storage.replaceServerRows([
        {
          'id': 1081,
          'title': 'Morning Meditation',
          'reminderTime': iso,
          'daysOfWeek': const [1],
          'isActive': true,
        }
      ]);

      expect(storage.byId(row['id'] as int)!['reminderTime'], '06:00',
          reason: 'an absolute instant cannot name the right wall clock once '
              'the device has changed timezone');
    });

    test('the kept value is persisted, not just held in memory', () async {
      final row = await seed('06:00');
      final iso = DateTime(2026, 6, 15, 7, 0).toUtc().toIso8601String();

      await storage.replaceServerRows([
        {'id': 1081, 'reminderTime': iso, 'daysOfWeek': const [1]}
      ]);
      await storage.reloadFromStorage();

      expect(storage.byId(row['id'] as int)!['reminderTime'], '06:00');
    });

    test('a real wall clock from the server is taken as the newer edit',
        () async {
      final row = await seed('06:00');

      await storage.replaceServerRows([
        {'id': 1081, 'reminderTime': '19:45', 'daysOfWeek': const [1]}
      ]);

      expect(storage.byId(row['id'] as int)!['reminderTime'], '19:45');
    });

    test('other fields still merge from the server', () async {
      final row = await seed('06:00');
      final iso = DateTime(2026, 6, 15, 7, 0).toUtc().toIso8601String();

      await storage.replaceServerRows([
        {
          'id': 1081,
          'title': 'Renamed on the server',
          'reminderTime': iso,
          'daysOfWeek': const [2, 4],
          'isActive': false,
        }
      ]);

      final stored = storage.byId(row['id'] as int)!;
      expect(stored['reminderTime'], '06:00');
      expect(stored['title'], 'Renamed on the server');
      expect(stored['daysOfWeek'], const [2, 4]);
      expect(stored['isActive'], isFalse);
    });

    test('a row the device has never seen still has to use the instant',
        () async {
      // No local wall clock exists to defend, so the instant read in the
      // current zone is the only value available.
      final iso = DateTime(2026, 6, 15, 7, 0).toUtc().toIso8601String();

      await storage.replaceServerRows([
        {
          'id': 2002,
          'title': 'Created on another device',
          'reminderTime': iso,
          'daysOfWeek': const [1],
          'isActive': true,
        }
      ]);

      final added = storage.reminders
          .firstWhere((r) => r['serverId'] == 2002)['reminderTime'];
      expect(added, '07:00');
    });

    test('isInstant separates the two shapes', () {
      expect(ReminderStorageService.isInstant('1970-01-01T00:30:00.000Z'),
          isTrue);
      expect(ReminderStorageService.isInstant('06:00'), isFalse);
      expect(ReminderStorageService.isInstant('06:00:00'), isFalse);
    });
  });

  group('legacy schema migration', () {
    test('a v1 ISO row is rewritten to wall clock and flagged', () async {
      final iso = DateTime(2026, 6, 15, 6, 0).toUtc().toIso8601String();
      SharedPreferences.setMockInitialValues({
        'flutter.stored_reminders': jsonEncode([
          {
            'id': 1,
            'title': 'Morning Meditation',
            'message': null,
            'reminderTime': iso,
            'daysOfWeek': [0, 1, 2, 3, 4, 5, 6],
            'isActive': true,
            'serverId': 77,
            'pendingSync': false,
            'presetKey': 'morning_meditation',
          }
        ]),
        'flutter.reminder_id_counter': 2,
      });

      await storage.reloadFromStorage();

      expect(storage.byId(1)!['reminderTime'], '06:00');
      expect(storage.migratedLegacyTimes, isTrue,
          reason: 'the caller must re-apply the OS alarms once');

      // The correction is persisted, not re-derived on every load.
      final prefs = await SharedPreferences.getInstance();
      final persisted = jsonDecode(prefs.getString('stored_reminders')!) as List;
      expect((persisted.single as Map)['reminderTime'], '06:00');
    });

    test('an already-migrated store is not flagged again', () async {
      SharedPreferences.setMockInitialValues({
        'flutter.stored_reminders': jsonEncode([
          {
            'id': 1,
            'title': 'Morning Meditation',
            'reminderTime': '06:00',
            'daysOfWeek': [0],
            'isActive': true,
            'presetKey': null,
          }
        ]),
        'flutter.stored_reminders_schema_version': 2,
      });

      await storage.reloadFromStorage();

      expect(storage.byId(1)!['reminderTime'], '06:00');
      expect(storage.migratedLegacyTimes, isFalse);
    });
  });
}
