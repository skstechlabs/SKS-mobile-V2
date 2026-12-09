// Covers FEAT-002 step 3: ReminderStorageService, the on-device source of
// truth for daily reminders. No mocks (none are available in this project) —
// SharedPreferences.setMockInitialValues({}) backs the store, the way
// test/core/services/asset_sync_service_test.dart does it.
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spiritual_app/core/services/reminder_storage_service.dart';

void main() {
  final storage = ReminderStorageService();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await storage.clearAll();
    await storage.initialize();
  });

  Future<Map<String, dynamic>> addSample({
    String title = 'Evening chanting',
    bool isActive = true,
    String? presetKey,
  }) {
    return storage.add(
      title: title,
      message: null,
      reminderTime: '19:30',
      daysOfWeek: const [1, 3, 5],
      isActive: isActive,
      presetKey: presetKey,
    );
  }

  group('local id assignment', () {
    test('ids start at 1 and strictly increase', () async {
      final first = await addSample(title: 'One');
      final second = await addSample(title: 'Two');
      final third = await addSample(title: 'Three');

      expect(first['id'], 1);
      expect(second['id'], 2);
      expect(third['id'], 3);
    });

    test('id * 10 + 6 still fits a Java int after many adds', () async {
      for (var i = 0; i < 200; i++) {
        final row = await addSample(title: 'Reminder $i');
        final notificationId = (row['id'] as int) * 10 + 6;
        expect(notificationId, lessThanOrEqualTo(2147483647),
            reason: 'ReminderNotificationService schedules Android '
                'notifications as id * 10 + dayOfWeek');
      }
      expect(ReminderStorageService.maxReminderId * 10 + 6,
          lessThanOrEqualTo(2147483647));
    });

    test('remove then add does not reuse the removed id', () async {
      final first = await addSample(title: 'One');
      await storage.remove(first['id'] as int);

      final next = await addSample(title: 'Two');

      expect(next['id'], isNot(first['id']));
      expect(next['id'], 2);
    });
  });

  group('persistence', () {
    test('rows survive a save and a fresh initialize()', () async {
      await storage.add(
        title: 'Morning walk',
        message: 'Step outside',
        reminderTime: '05:45',
        daysOfWeek: const [0, 6],
        isActive: true,
      );

      await storage.reloadFromStorage();

      expect(storage.reminders, hasLength(1));
      final row = storage.reminders.single;
      expect(row['title'], 'Morning walk');
      expect(row['message'], 'Step outside');
      expect(row['reminderTime'], '05:45');
      expect(row['daysOfWeek'], const [0, 6]);
      expect(row['isActive'], isTrue);
      expect(row['serverId'], isNull);
      expect(row['presetKey'], isNull);
    });

    test('the id counter survives a restart', () async {
      await addSample(title: 'One');
      await storage.reloadFromStorage();

      final next = await addSample(title: 'Two');

      expect(next['id'], 2);
    });
  });

  group('seedPresetsIfAbsent', () {
    test('called twice yields exactly two preset rows', () async {
      await storage.seedPresetsIfAbsent();
      await storage.seedPresetsIfAbsent();

      final presets =
          storage.reminders.where((r) => r['presetKey'] != null).toList();
      expect(presets, hasLength(2));
      expect(
        presets.map((r) => r['presetKey']),
        containsAll(<String>[
          ReminderStorageService.presetMorningMeditation,
          ReminderStorageService.presetEveningMeditation,
        ]),
      );
    });

    test('presets are seeded inactive at 06:00 and 19:00 on all seven days',
        () async {
      await storage.seedPresetsIfAbsent();

      final morning = storage
          .byPresetKey(ReminderStorageService.presetMorningMeditation)!;
      final evening = storage
          .byPresetKey(ReminderStorageService.presetEveningMeditation)!;

      expect(morning['reminderTime'], '06:00');
      expect(evening['reminderTime'], '19:00');
      expect(morning['isActive'], isFalse);
      expect(evening['isActive'], isFalse);
      expect(morning['daysOfWeek'], const [0, 1, 2, 3, 4, 5, 6]);
      expect(evening['daysOfWeek'], const [0, 1, 2, 3, 4, 5, 6]);
    });

    test('a user-disabled preset is not re-seeded after a restart', () async {
      await storage.seedPresetsIfAbsent();
      final morning = storage
          .byPresetKey(ReminderStorageService.presetMorningMeditation)!;
      await storage.update(morning['id'] as int, reminderTime: '07:15');

      await storage.reloadFromStorage();
      await storage.seedPresetsIfAbsent();

      final presets =
          storage.reminders.where((r) => r['presetKey'] != null).toList();
      expect(presets, hasLength(2));
      expect(
        storage
            .byPresetKey(ReminderStorageService.presetMorningMeditation)![
                'reminderTime'],
        '07:15',
      );
    });
  });

  group('pending server deletes', () {
    test('deleting a synced row leaves a tombstone that survives a restart',
        () async {
      final row = await addSample(title: 'Was synced');
      await storage.update(row['id'] as int,
          serverId: 77, pendingSync: false);

      await storage.remove(row['id'] as int);
      await storage.reloadFromStorage();

      expect(storage.pendingServerDeletes, [77]);
    });

    test('deleting a row the server never saw leaves no tombstone', () async {
      final row = await addSample(title: 'Local only');

      await storage.remove(row['id'] as int);

      expect(storage.pendingServerDeletes, isEmpty);
    });

    test('clearPendingServerDelete forgets an accepted delete', () async {
      final row = await addSample(title: 'Was synced');
      await storage.update(row['id'] as int,
          serverId: 77, pendingSync: false);
      await storage.remove(row['id'] as int);

      await storage.clearPendingServerDelete(77);
      await storage.reloadFromStorage();

      expect(storage.pendingServerDeletes, isEmpty);
    });
  });

  group('setActive', () {
    test('flips only the targeted row', () async {
      final first = await addSample(title: 'One', isActive: true);
      final second = await addSample(title: 'Two', isActive: true);

      await storage.setActive(first['id'] as int, false);

      expect(storage.byId(first['id'] as int)!['isActive'], isFalse);
      expect(storage.byId(second['id'] as int)!['isActive'], isTrue);
    });
  });

  group('replaceServerRows', () {
    test('keeps rows that have no serverId yet', () async {
      await addSample(title: 'Local only');

      await storage.replaceServerRows(const []);

      expect(storage.reminders, hasLength(1));
      expect(storage.reminders.single['title'], 'Local only');
    });

    test('drops a synced row the server no longer has and reports its id',
        () async {
      final row = await addSample(title: 'Was synced');
      await storage.update(row['id'] as int,
          serverId: 77, pendingSync: false);

      final dropped = await storage.replaceServerRows(const []);

      expect(storage.reminders, isEmpty);
      expect(dropped, [row['id']],
          reason: 'the caller has to cancel the dropped row\'s OS alarm');
    });

    test('does not resurrect a row deleted here whose DELETE is pending',
        () async {
      final row = await addSample(title: 'Deleted on this device');
      await storage.update(row['id'] as int,
          serverId: 77, pendingSync: false);
      await storage.remove(row['id'] as int);

      await storage.replaceServerRows([
        {
          'id': 77,
          'title': 'Deleted on this device',
          'message': null,
          'reminderTime': '19:30',
          'daysOfWeek': [1, 3, 5],
          'isActive': true,
        },
      ]);

      expect(storage.reminders, isEmpty);
      expect(storage.pendingServerDeletes, [77]);
    });

    test('updates a matched row and adds unknown server rows', () async {
      final row = await addSample(title: 'Old title');
      await storage.update(row['id'] as int,
          serverId: 77, pendingSync: false);

      await storage.replaceServerRows([
        {
          'id': 77,
          'title': 'New title',
          'message': null,
          'reminderTime': '08:00',
          'daysOfWeek': [2],
          'isActive': false,
        },
        {
          'id': 78,
          'title': 'From another device',
          'message': 'Hello',
          'reminderTime': '21:00',
          'daysOfWeek': [0, 1, 2, 3, 4, 5, 6],
          'isActive': true,
        },
      ]);

      expect(storage.reminders, hasLength(2));
      final updated = storage.byId(row['id'] as int)!;
      expect(updated['title'], 'New title');
      expect(updated['reminderTime'], '08:00');
      expect(updated['pendingSync'], isFalse);

      final added =
          storage.reminders.firstWhere((r) => r['serverId'] == 78);
      expect(added['title'], 'From another device');
      expect(added['id'], isNot(row['id']));
    });
  });
}
