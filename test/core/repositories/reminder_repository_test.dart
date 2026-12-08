// Covers FEAT-002 step 6: the behaviour the "Invalid token format" bug broke.
//
// GET/POST /api/reminders answer every token this app can produce with
// 401 {'message': 'Invalid token format', 'error_code': 'INVALID_TOKEN'} and
// that cannot be fixed from this repository. So reminders must keep working
// on-device anyway: a created reminder stays stored, is marked pendingSync,
// and the failure is reported as SyncStatus.unauthenticated mapping to the
// translation key 'session_expired_login_again' — never as the backend's own
// wording.
//
// There is no mockito/mocktail in this project, so the failing responses are
// injected through ReminderRepository's @visibleForTesting fetch/push seams.
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spiritual_app/core/repositories/reminder_repository.dart';
import 'package:spiritual_app/core/services/reminder_storage_service.dart';
import 'package:spiritual_app/core/utils/api_error_message.dart';

/// Exactly what production returns for every reminders call today.
const invalidTokenResponse = <String, dynamic>{
  'success': false,
  'message': 'Invalid token format',
  'error_code': 'INVALID_TOKEN',
};

void main() {
  final storage = ReminderStorageService();

  late ReminderRepository repository;
  late List<ReminderPushKind> pushes;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await storage.clearAll();
    await storage.initialize();

    pushes = [];
    repository = ReminderRepository();
    repository.fetchRemindersOverride = () async => invalidTokenResponse;
    repository.pushReminderOverride = (push) async {
      pushes.add(push.kind);
      return invalidTokenResponse;
    };
  });

  group('a reminders API that rejects every token', () {
    test('create still stores the reminder on this device', () async {
      final mutation = await repository.create(
        title: 'Evening chanting',
        message: null,
        reminderTime: '19:30',
        daysOfWeek: const [1, 3, 5],
      );

      expect(mutation.reminder, isNotNull);
      final id = mutation.reminder!['id'] as int;
      expect(storage.byId(id), isNotNull,
          reason: 'the reminder must survive the 401');
      expect(storage.byId(id)!['title'], 'Evening chanting');
    });

    test('the stored reminder is marked pendingSync', () async {
      final mutation = await repository.create(
        title: 'Evening chanting',
        message: null,
        reminderTime: '19:30',
        daysOfWeek: const [1, 3, 5],
      );
      await mutation.sync;

      final row = storage.byId(mutation.reminder!['id'] as int)!;
      expect(row['pendingSync'], isTrue);
      expect(row['serverId'], isNull);
    });

    test('the reported status is unauthenticated, keyed to '
        'session_expired_login_again and never the backend wording', () async {
      final mutation = await repository.create(
        title: 'Evening chanting',
        message: null,
        reminderTime: '19:30',
        daysOfWeek: const [1, 3, 5],
      );
      final sync = await mutation.sync;

      expect(sync.status, SyncStatus.unauthenticated);
      expect(sync.isOk, isFalse);
      expect(apiErrorMessageKey(sync.response), 'session_expired_login_again');
      expect(apiErrorMessageKey(sync.response), isNot('Invalid token format'));
    });

    test('toggle, edit and delete all succeed locally', () async {
      final created = await repository.create(
        title: 'Evening chanting',
        message: null,
        reminderTime: '19:30',
        daysOfWeek: const [1, 3, 5],
      );
      final id = created.reminder!['id'] as int;

      final toggled = await repository.toggle(id);
      expect(toggled.reminder!['isActive'], isFalse);
      expect((await toggled.sync).status, SyncStatus.unauthenticated);
      expect(storage.byId(id)!['isActive'], isFalse);

      final edited = await repository.edit(id, title: 'Night chanting');
      expect((await edited.sync).status, SyncStatus.unauthenticated);
      expect(storage.byId(id)!['title'], 'Night chanting');

      final deleted = await repository.delete(id);
      expect(deleted.reminder, isNotNull);
      expect((await deleted.sync).status, SyncStatus.unauthenticated);
      expect(storage.byId(id), isNull);
    });

    test('syncFromServer leaves local reminders untouched', () async {
      final created = await repository.create(
        title: 'Evening chanting',
        message: null,
        reminderTime: '19:30',
        daysOfWeek: const [1, 3, 5],
      );
      await created.sync;

      final sync = await repository.syncFromServer();

      expect(sync.status, SyncStatus.unauthenticated);
      expect(storage.byId(created.reminder!['id'] as int), isNotNull);
    });

    test('loadLocal seeds the two presets and needs no network', () async {
      final rows = await repository.loadLocal();

      expect(rows.where((r) => r['presetKey'] != null), hasLength(2));
      expect(repository.presets, hasLength(2));
      expect(repository.customReminders, isEmpty);
    });
  });

  group('status mapping', () {
    test('a network failure reports offline', () async {
      repository.fetchRemindersOverride =
          () async => {'success': false, 'error_code': 'NETWORK_ERROR'};

      expect((await repository.syncFromServer()).status, SyncStatus.offline);
    });

    test('a server failure reports serverError', () async {
      repository.fetchRemindersOverride =
          () async => {'success': false, 'error_code': 'SERVER_ERROR'};

      expect(
          (await repository.syncFromServer()).status, SyncStatus.serverError);
    });

    test('a thrown fetch is treated as offline, not a crash', () async {
      repository.fetchRemindersOverride =
          () async => throw Exception('socket closed');

      expect((await repository.syncFromServer()).status, SyncStatus.offline);
    });
  });

  group('a reminders API that works', () {
    test('create records the server id and clears pendingSync', () async {
      repository.pushReminderOverride = (push) async {
        pushes.add(push.kind);
        return {
          'success': true,
          'reminder': {'id': 4242},
        };
      };

      final mutation = await repository.create(
        title: 'Evening chanting',
        message: null,
        reminderTime: '19:30',
        daysOfWeek: const [1, 3, 5],
      );
      final sync = await mutation.sync;

      expect(sync.status, SyncStatus.ok);
      expect(pushes, [ReminderPushKind.create]);
      final row = storage.byId(mutation.reminder!['id'] as int)!;
      expect(row['serverId'], 4242);
      expect(row['pendingSync'], isFalse);
    });

    test('syncFromServer merges server rows and pushes pending ones up',
        () async {
      final local = await repository.create(
        title: 'Only here',
        message: null,
        reminderTime: '07:00',
        daysOfWeek: const [2],
      );
      await local.sync; // fails, stays pendingSync

      repository.fetchRemindersOverride = () async => {
            'success': true,
            'reminders': [
              {
                'id': 9001,
                'title': 'From the server',
                'message': null,
                'reminderTime': '18:00',
                'daysOfWeek': [5],
                'isActive': true,
              },
            ],
          };
      repository.pushReminderOverride = (push) async {
        pushes.add(push.kind);
        return {
          'success': true,
          'reminder': {'id': 9002},
        };
      };

      final sync = await repository.syncFromServer();

      expect(sync.status, SyncStatus.ok);
      expect(pushes, contains(ReminderPushKind.create));
      final titles = repository.reminders.map((r) => r['title']).toList();
      expect(titles, containsAll(<String>['Only here', 'From the server']));
      final pushedUp = repository.reminders
          .firstWhere((r) => r['title'] == 'Only here');
      expect(pushedUp['serverId'], 9002);
      expect(pushedUp['pendingSync'], isFalse);
    });
  });
}
