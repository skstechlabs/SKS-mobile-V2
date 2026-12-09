// The production zone-change path: ReminderRepository.reconcileTimezone(),
// called from main.dart on app resume. It is the only thing that fixes the
// OS alarms for a user who crosses a timezone without restarting the app —
// flutter_local_notifications keeps repeating an alarm in the zone it was
// created under, so the alarms must be cancelled and re-created.
//
// There is no mocking package in this project, so the notification service is
// subclassed through its @visibleForTesting non-singleton constructor (unit
// tests have no platform channels, so the real methods are silent and
// unobservable), the device zone comes from ReminderTimezoneService's
// provider seam, and SharedPreferences.setMockInitialValues backs the store.
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spiritual_app/core/repositories/reminder_repository.dart';
import 'package:spiritual_app/core/services/reminder_notification_service.dart';
import 'package:spiritual_app/core/services/reminder_storage_service.dart';
import 'package:spiritual_app/core/services/reminder_timezone_service.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// Records what the repository asks the OS to do.
class RecordingNotifications extends ReminderNotificationService {
  RecordingNotifications() : super.forTesting();

  int initializeCalls = 0;
  int cancelAllCalls = 0;
  final List<String> scheduled = <String>[];
  final List<int> cancelled = <int>[];

  void clear() {
    scheduled.clear();
    cancelled.clear();
    cancelAllCalls = 0;
  }

  @override
  Future<void> initialize() async => initializeCalls++;

  @override
  Future<void> scheduleReminder({
    required int id,
    required String title,
    required String? message,
    required String reminderTime,
    required List<int> daysOfWeek,
  }) async {
    // The zone is read at schedule time, exactly as the real service does.
    scheduled.add('$id@$reminderTime/${tz.local.name}');
  }

  @override
  Future<void> cancelReminder(int id) async => cancelled.add(id);

  @override
  Future<void> cancelAllReminders() async => cancelAllCalls++;
}

void main() {
  setUpAll(tzdata.initializeTimeZones);

  final storage = ReminderStorageService();
  final timezone = ReminderTimezoneService();
  late RecordingNotifications notifications;
  late ReminderRepository repository;

  /// Storage holding one 07:00 Tuesday reminder, scheduled under
  /// [scheduledZone] — the state of a device before it moves.
  Future<int> seedReminderScheduledIn(String scheduledZone) async {
    SharedPreferences.setMockInitialValues({});
    await storage.clearAll();
    await storage.initialize();
    tz.setLocalLocation(tz.getLocation(scheduledZone));
    timezone.deviceZoneName = () async => scheduledZone;

    final mutation = await repository.create(
      title: 'Morning practice',
      message: null,
      reminderTime: '07:00',
      daysOfWeek: const [2],
    );
    await mutation.sync;
    await timezone.recordScheduledZone(scheduledZone);
    notifications.clear();
    return mutation.reminder!['id'] as int;
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    notifications = RecordingNotifications();
    repository = ReminderRepository(
      notificationService: notifications,
      timezoneService: timezone,
    );
    // Reminders are local-first; nothing here may touch the network.
    repository.fetchRemindersOverride =
        () async => <String, dynamic>{'success': false, 'error_code': 'NETWORK_ERROR'};
    repository.pushReminderOverride =
        (push) async => <String, dynamic>{'success': false, 'error_code': 'NETWORK_ERROR'};
  });

  tearDownAll(() {
    timezone.deviceZoneName = () async => null;
  });

  group('reconcileTimezone on a device that moved', () {
    test('cancels every alarm and re-creates it under the new zone', () async {
      final id = await seedReminderScheduledIn('Asia/Kolkata');
      timezone.deviceZoneName = () async => 'Australia/Sydney';

      expect(await repository.reconcileTimezone(), isTrue);

      expect(notifications.cancelAllCalls, 1,
          reason: 'the alarms still repeat in the old zone, so they have to '
              'go before the new ones are created');
      expect(notifications.scheduled, ['$id@07:00/Australia/Sydney'],
          reason: 'the same 07:00 wall clock, now in Sydney');
      expect(tz.local.name, 'Australia/Sydney');
    });

    test('records the new zone, so a second pass is a no-op', () async {
      await seedReminderScheduledIn('Asia/Kolkata');
      timezone.deviceZoneName = () async => 'Australia/Sydney';

      await repository.reconcileTimezone();
      expect(await timezone.lastScheduledZone(), 'Australia/Sydney');

      notifications.clear();
      expect(await repository.reconcileTimezone(), isFalse);
      expect(notifications.cancelAllCalls, 0);
      expect(notifications.scheduled, isEmpty,
          reason: 'resume fires often — reconciling twice must cost nothing');
    });

    test('the stored wall clock is never rewritten', () async {
      final id = await seedReminderScheduledIn('Asia/Kolkata');
      timezone.deviceZoneName = () async => 'Europe/London';

      await repository.reconcileTimezone();

      expect(storage.byId(id)!['reminderTime'], '07:00',
          reason: 'a floating wall clock: London 07:00, not 01:30');
    });

    test('an inactive reminder is cancelled, not rescheduled', () async {
      final id = await seedReminderScheduledIn('Asia/Kolkata');
      await repository.toggle(id); // off
      notifications.clear();
      timezone.deviceZoneName = () async => 'Australia/Sydney';

      expect(await repository.reconcileTimezone(), isTrue);
      expect(notifications.scheduled, isEmpty);
      expect(notifications.cancelled, contains(id));
    });
  });

  group('reconcileTimezone when nothing moved', () {
    test('does nothing when the device is still in the recorded zone',
        () async {
      await seedReminderScheduledIn('Asia/Kolkata');

      expect(await repository.reconcileTimezone(), isFalse);
      expect(notifications.cancelAllCalls, 0);
      expect(notifications.scheduled, isEmpty);
    });

    test('a never-recorded zone reschedules — the upgrade path off the '
        'Asia/Kolkata hardcode', () async {
      final id = await seedReminderScheduledIn('Asia/Kolkata');
      // What an upgrading device looks like: alarms exist, no zone recorded.
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('reminder_scheduled_zone');
      timezone.deviceZoneName = () async => 'Europe/London';
      notifications.clear();

      expect(await repository.reconcileTimezone(), isTrue);
      expect(notifications.cancelAllCalls, 1);
      expect(notifications.scheduled, ['$id@07:00/Europe/London']);
    });

    test('a platform failure is swallowed — resume must never crash',
        () async {
      await seedReminderScheduledIn('Asia/Kolkata');
      timezone.deviceZoneName = () async => throw StateError('channel down');

      // Zone resolution falls back rather than throwing, so this only has to
      // come back with a definite answer and leave the data alone.
      expect(await repository.reconcileTimezone(), isA<bool>());
      expect(storage.reminders.length, greaterThan(0));
    });
  });
}
