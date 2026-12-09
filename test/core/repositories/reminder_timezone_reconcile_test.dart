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
import 'dart:async';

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

  /// Every call in the order it happened, so a test can see interleaving.
  final List<String> events = <String>[];

  /// What the OS would actually still hold: the ids currently scheduled, as
  /// `id@HH:mm/Zone`. cancelAll empties it, which is what makes a lost alarm
  /// visible rather than merely out of order.
  final Map<int, String> live = <int, String>{};

  /// When set, [scheduleReminder] waits on it once it has already scheduled
  /// [parkAfterCalls] reminders — the seam for driving a resume into the
  /// middle of a startup reschedule rather than merely before it.
  Completer<void>? parkNextSchedule;
  int parkAfterCalls = 0;
  int _scheduleCalls = 0;

  void clear() {
    scheduled.clear();
    cancelled.clear();
    events.clear();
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
    final park = parkNextSchedule;
    if (park != null && _scheduleCalls++ >= parkAfterCalls) {
      parkNextSchedule = null;
      await park.future;
    }
    // The zone is read at schedule time, exactly as the real service does.
    final entry = '$id@$reminderTime/${tz.local.name}';
    scheduled.add(entry);
    events.add('schedule:$entry');
    live[id] = entry;
  }

  @override
  Future<void> cancelReminder(int id) async {
    cancelled.add(id);
    events.add('cancel:$id');
    live.remove(id);
  }

  @override
  Future<void> cancelAllReminders() async {
    cancelAllCalls++;
    events.add('cancelAll');
    live.clear();
  }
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

  // A failed device-zone read falls back to "the first zone in the tz
  // database whose UTC offset matches right now". That substitute keeps
  // today's wall clock but carries someone else's DST rules — a Europe/London
  // device matched to Africa/Abidjan stays on GMT through the summer, so a
  // 06:00 reminder fires at 07:00 BST from late March on. Acting on it is
  // therefore worse than doing nothing: resume fires constantly, so the
  // correct response to "could not read the zone" is to keep the alarms and
  // the record exactly as they are and try again next time.
  group('a non-authoritative zone read changes nothing', () {
    // Which zone the offset scan substitutes depends on the host's own UTC
    // offset (Asia/Calcutta under TZ=Asia/Kolkata, a GMT zone under TZ=UTC)
    // and cannot be injected — DateTime.timeZoneOffset comes from the host.
    // Nothing below depends on the name: the assertions are that no alarm is
    // touched, the record is unchanged, and the one schedule that does happen
    // carries the zone already in tz.local. So these hold under every TZ.

    test('a throwing provider does not cancel or reschedule anything',
        () async {
      final id = await seedReminderScheduledIn('Asia/Kolkata');
      timezone.deviceZoneName = () async => throw StateError('channel down');

      final reconciled = await repository.reconcileTimezone();

      // The destructive effects first — they are what actually harms a user.
      expect(notifications.cancelAllCalls, 0,
          reason: 'cancelling every alarm on a transient channel failure is '
              'the bug: it rewrites a correct schedule under a guess');
      expect(notifications.scheduled, isEmpty);
      expect(await timezone.lastScheduledZone(), 'Asia/Kolkata',
          reason: 'recording the substitute would make the next real read '
              'look like travel and cancel everything again');
      expect(storage.byId(id)!['reminderTime'], '07:00');
      expect(reconciled, isFalse,
          reason: 'nothing was reconciled — the zone was never read');
    });

    test('a provider slower than the lookup timeout is treated the same',
        () async {
      final id = await seedReminderScheduledIn('Asia/Kolkata');
      timezone.lookupTimeout = const Duration(milliseconds: 10);
      addTearDown(() => timezone.lookupTimeout = const Duration(seconds: 3));
      timezone.deviceZoneName = () =>
          Future.delayed(const Duration(seconds: 5), () => 'Europe/London');

      final reconciled = await repository.reconcileTimezone();

      expect(notifications.cancelAllCalls, 0);
      expect(notifications.scheduled, isEmpty);
      expect(await timezone.lastScheduledZone(), 'Asia/Kolkata');
      expect(storage.byId(id)!['reminderTime'], '07:00');
      expect(reconciled, isFalse);
    });

    test('the startup reschedule leaves alarms that already match the record',
        () async {
      await seedReminderScheduledIn('Asia/Kolkata');
      timezone.deviceZoneName = () async => throw StateError('channel down');

      await repository.rescheduleAllFromStorage();

      expect(notifications.scheduled, isEmpty,
          reason: 'the stored alarms were created under the recorded zone and '
              'are still right; re-creating them under a guess is a '
              'downgrade');
      expect(notifications.cancelled, isEmpty);
      expect(await timezone.lastScheduledZone(), 'Asia/Kolkata');
    });

    test('a fresh install still gets alarms, but records no zone', () async {
      final id = await seedReminderScheduledIn('Asia/Kolkata');
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('reminder_scheduled_zone');
      timezone.deviceZoneName = () async => throw StateError('channel down');
      notifications.clear();

      await repository.rescheduleAllFromStorage();

      expect(notifications.scheduled, ['$id@07:00/Asia/Kolkata'],
          reason: 'with nothing recorded there is no correct schedule to '
              'protect, so a same-offset guess beats no reminder at all');
      expect(await timezone.lastScheduledZone(), isNull,
          reason: 'leaving the record empty is what makes the next '
              'authoritative pass re-create them under the real zone');
    });
  });

  // Defect 3. main.dart's _reconcilingZone guards reconcileTimezone() only
  // against itself, so nothing serializes the deferred startup reschedule
  // against a resume. Measured on both platforms, didChangeAppLifecycleState
  // delivers nothing at all during cold start — the observer is registered in
  // initState, after the engine has already reported the initial resumed
  // state, and Flutter does not replay it (see defect3-lifecycle-android.log
  // and defect3-lifecycle-ios.log). A resume can still land inside the
  // startup pass if the user backgrounds and returns within it, which was
  // ~2.8 s on the emulator, so this pins what that interleaving produces.
  group('a resume that lands inside the startup reschedule', () {
    test('converges: every reminder ends scheduled under the new zone',
        () async {
      final first = await seedReminderScheduledIn('Asia/Kolkata');
      final second = (await repository.create(
        title: 'Evening practice',
        message: null,
        reminderTime: '19:30',
        daysOfWeek: const [4],
      ))
          .reminder!['id'] as int;
      notifications.clear();
      notifications.live.clear();

      // The device moved, and the startup pass is about to notice.
      timezone.deviceZoneName = () async => 'Australia/Sydney';
      final park = Completer<void>();
      // Let the startup pass schedule the first reminder, then freeze it —
      // so the resume's cancelAllReminders() lands strictly between the two.
      notifications.parkNextSchedule = park;
      notifications.parkAfterCalls = 1;

      final startup = repository.rescheduleAllFromStorage();
      await pumpEventQueue();

      // Resume, mid-pass: this is the call that can run cancelAllReminders()
      // while the startup loop is still working through the same rows.
      final resumed = repository.reconcileTimezone();
      await pumpEventQueue();

      park.complete();
      await Future.wait([startup, resumed]);

      // The interleaving really happened: the resume's cancelAll sits after
      // the startup pass's first schedule and before its second. Without
      // this the test would prove nothing about concurrency.
      final cancelAt = notifications.events.indexOf('cancelAll');
      expect(cancelAt, 1,
          reason: 'expected [schedule, cancelAll, ...] — got '
              '${notifications.events}');
      expect(
          notifications.events
              .sublist(cancelAt + 1)
              .where((e) => e.startsWith('schedule:'))
              .length,
          greaterThanOrEqualTo(3),
          reason: 'the resume rescheduled both reminders and the startup loop '
              'then carried on with its second — got '
              '${notifications.events}');

      // What matters is the state the OS is left in.
      expect(notifications.live.keys.toSet(), {first, second},
          reason: 'neither reminder may be left cancelled: reconcile always '
              'completes a full reschedule after its cancelAll, and the '
              'startup loop only ever adds, so every interleaving converges');
      expect(notifications.live[first], '$first@07:00/Australia/Sydney');
      expect(notifications.live[second], '$second@19:30/Australia/Sydney');
      expect(storage.byId(first)!['reminderTime'], '07:00',
          reason: 'the floating wall clock is untouched by either pass');
      expect(storage.byId(second)!['reminderTime'], '19:30');
      expect(await timezone.lastScheduledZone(), 'Australia/Sydney',
          reason: 'both passes record the same zone, so the record cannot '
              'end up disagreeing with the alarms');
    });
  });
}
