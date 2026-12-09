// A reminder time is a floating local wall clock: "06:00" means 06:00 in
// whatever timezone the device is in right now. The app is launching
// globally, so the schedule has to be right in every zone and has to survive
// travel and DST.
//
// Every test passes an explicit `tz.Location`, so none of them depend on the
// host zone and none of them can pass trivially on a UTC machine — an
// instant-based implementation (the shipped `Asia/Kolkata` hardcode, or
// `Duration(days: 7)` stepping) fails these regardless of TZ.
//
// No mocking package exists in this project, so the device-zone provider and
// the clock are injected through the @visibleForTesting seams on
// ReminderTimezoneService, and SharedPreferences.setMockInitialValues backs
// the store — the pattern in reminder_wall_clock_time_test.dart.
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spiritual_app/core/services/reminder_notification_service.dart';
import 'package:spiritual_app/core/services/reminder_timezone_service.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

void main() {
  setUpAll(tzdata.initializeTimeZones);

  final service = ReminderTimezoneService();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    service.deviceZoneName = () async => null;
    service.clock = DateTime.now;
  });

  group('the same reminder fires at its local wall clock in every zone', () {
    // 06:00 Monday, asked for at 05:00 local on Monday 2026-06-15 in each
    // zone. Offsets differ (+05:30 half-hour, +10:00, -04:00), so an
    // implementation that reasons about instants gets at most one right.
    const zones = ['Asia/Kolkata', 'Australia/Sydney', 'America/New_York'];

    test('each lands on 06:00 local, same day', () {
      for (final name in zones) {
        final location = tz.getLocation(name);
        final fire = ReminderNotificationService.nextFireTime(
          location: location,
          now: tz.TZDateTime(location, 2026, 6, 15, 5),
          hour: 6,
          minute: 0,
          dayOfWeek: 1, // Monday
        );

        expect(fire.location.name, name);
        expect(fire.hour, 6, reason: '$name must fire at 06:00 local');
        expect(fire.minute, 0);
        expect(fire.day, 15, reason: '$name: today is already Monday 05:00');
      }
    });

    test('the three are three different instants', () {
      final instants = zones.map((name) {
        final location = tz.getLocation(name);
        return ReminderNotificationService.nextFireTime(
          location: location,
          now: tz.TZDateTime(location, 2026, 6, 15, 5),
          hour: 6,
          minute: 0,
          dayOfWeek: 1,
        ).toUtc();
      }).toList();

      expect(instants.toSet().length, zones.length,
          reason: '06:00 local in three different offsets cannot be one '
              'instant — a single hardcoded zone would collapse them');
    });

    test('a half-hour zone keeps its minutes', () {
      final kolkata = tz.getLocation('Asia/Kolkata');
      final fire = ReminderNotificationService.nextFireTime(
        location: kolkata,
        now: tz.TZDateTime(kolkata, 2026, 6, 15, 5),
        hour: 6,
        minute: 30,
        dayOfWeek: 1,
      );

      expect(fire.timeZoneOffset, const Duration(hours: 5, minutes: 30));
      expect('${fire.hour}:${fire.minute}', '6:30');
    });
  });

  group('DST: the wall clock holds across a real transition', () {
    test('America/New_York 07:00 Tuesdays spans 2026-03-08', () {
      final ny = tz.getLocation('America/New_York');
      final fire = ReminderNotificationService.nextFireTime(
        location: ny,
        now: tz.TZDateTime(ny, 2026, 3, 3, 8), // Tue 08:00 EST, 07:00 gone
        hour: 7,
        minute: 0,
        dayOfWeek: 2, // Tuesday
      );

      expect(fire, tz.TZDateTime(ny, 2026, 3, 10, 7));
      expect(fire.hour, 7, reason: 'still 07:00 local after spring forward');
      expect(fire.timeZoneOffset, const Duration(hours: -4),
          reason: 'EDT on 2026-03-10');

      // The elapsed gap is 167 hours, not 168: adding Duration(days: 7) would
      // have produced 08:00 EDT.
      expect(fire.difference(tz.TZDateTime(ny, 2026, 3, 3, 7)),
          const Duration(hours: 167));
    });

    test('Europe/London 07:00 Sundays spans 2026-03-29', () {
      final london = tz.getLocation('Europe/London');
      final fire = ReminderNotificationService.nextFireTime(
        location: london,
        now: tz.TZDateTime(london, 2026, 3, 22, 8), // Sun 08:00 GMT
        hour: 7,
        minute: 0,
        dayOfWeek: 0, // Sunday
      );

      expect(fire, tz.TZDateTime(london, 2026, 3, 29, 7));
      expect(fire.hour, 7);
      expect(fire.timeZoneOffset, const Duration(hours: 1), reason: 'BST');
      expect(fire.difference(tz.TZDateTime(london, 2026, 3, 22, 7)),
          const Duration(hours: 167));
    });

    test('autumn: Europe/London 07:00 Sundays spans 2026-10-25', () {
      final london = tz.getLocation('Europe/London');
      final fire = ReminderNotificationService.nextFireTime(
        location: london,
        now: tz.TZDateTime(london, 2026, 10, 18, 8), // Sun 08:00 BST
        hour: 7,
        minute: 0,
        dayOfWeek: 0,
      );

      expect(fire, tz.TZDateTime(london, 2026, 10, 25, 7));
      expect(fire.hour, 7);
      expect(fire.timeZoneOffset, Duration.zero, reason: 'back to GMT');
      expect(fire.difference(tz.TZDateTime(london, 2026, 10, 18, 7)),
          const Duration(hours: 169));
    });

    // The two wall clocks that are not a function of the local time: one that
    // does not exist and one that happens twice. These pin what the user
    // actually gets so a future change to nextFireTime cannot move it
    // silently.
    test('a wall clock inside the spring-forward gap shifts by the gap', () {
      final ny = tz.getLocation('America/New_York');
      // 2026-03-08 02:30 EST never happens: 02:00 EST jumps to 03:00 EDT.
      final fire = ReminderNotificationService.nextFireTime(
        location: ny,
        now: tz.TZDateTime(ny, 2026, 3, 1, 3), // Sun, 02:30 already gone
        hour: 2,
        minute: 30,
        dayOfWeek: 0, // Sunday
      );

      // tz normalizes the nonexistent local time onto the instant it would
      // have been, which reads 03:30 EDT — the reminder fires once, an hour
      // later by the clock on the wall, on that one day a year only.
      expect(fire, tz.TZDateTime(ny, 2026, 3, 8, 3, 30));
      expect(fire.toUtc(), tz.TZDateTime.utc(2026, 3, 8, 7, 30));
      expect(fire.hour, 3);
      expect(fire.minute, 30);
      expect(fire.timeZoneOffset, const Duration(hours: -4));
    });

    test('an ambiguous fall-back wall clock fires on its first occurrence',
        () {
      final ny = tz.getLocation('America/New_York');
      // 2026-11-01 01:30 happens twice: once EDT, then again EST.
      final fire = ReminderNotificationService.nextFireTime(
        location: ny,
        now: tz.TZDateTime(ny, 2026, 10, 25, 3),
        hour: 1,
        minute: 30,
        dayOfWeek: 0, // Sunday
      );

      expect(fire.toUtc(), tz.TZDateTime.utc(2026, 11, 1, 5, 30),
          reason: 'the 05:30Z occurrence, not the 06:30Z one an hour later');
      expect(fire.hour, 1);
      expect(fire.timeZoneOffset, const Duration(hours: -4),
          reason: 'the earlier, still-EDT 01:30 — the user is reminded once, '
              'not twice');
    });
  });

  group('the weekday is evaluated locally, not in UTC', () {
    test('00:30 Tuesday IST is a Monday in UTC and still fires Tuesday', () {
      final kolkata = tz.getLocation('Asia/Kolkata');
      final fire = ReminderNotificationService.nextFireTime(
        location: kolkata,
        now: tz.TZDateTime(kolkata, 2026, 6, 16, 0), // Tue 00:00 IST
        hour: 0,
        minute: 30,
        dayOfWeek: 2, // Tuesday
      );

      expect(fire, tz.TZDateTime(kolkata, 2026, 6, 16, 0, 30));
      expect(fire.weekday, DateTime.tuesday);
      expect(fire.toUtc().weekday, DateTime.monday,
          reason: 'the instant is Monday 19:00 UTC — picking the weekday off '
              'a UTC value would have scheduled it a day late');
    });

    test('23:30 Sunday in Sydney is a Sunday locally, Saturday in UTC', () {
      final sydney = tz.getLocation('Australia/Sydney');
      final fire = ReminderNotificationService.nextFireTime(
        location: sydney,
        now: tz.TZDateTime(sydney, 2026, 6, 14, 22), // Sun 22:00 AEST
        hour: 23,
        minute: 30,
        dayOfWeek: 0, // Sunday
      );

      expect(fire, tz.TZDateTime(sydney, 2026, 6, 14, 23, 30));
      expect(fire.toUtc().weekday, DateTime.sunday);
      expect(fire.toUtc().day, 14);
      expect(fire.weekday, DateTime.sunday);
    });

    test('a time already past today rolls to the same weekday next week', () {
      final sydney = tz.getLocation('Australia/Sydney');
      final fire = ReminderNotificationService.nextFireTime(
        location: sydney,
        now: tz.TZDateTime(sydney, 2026, 6, 15, 6, 1), // Mon, 06:00 gone
        hour: 6,
        minute: 0,
        dayOfWeek: 1,
      );

      expect(fire, tz.TZDateTime(sydney, 2026, 6, 22, 6));
    });

    test('a month boundary does not need special casing', () {
      final kolkata = tz.getLocation('Asia/Kolkata');
      final fire = ReminderNotificationService.nextFireTime(
        location: kolkata,
        now: tz.TZDateTime(kolkata, 2026, 6, 29, 7), // Mon 07:00
        hour: 6,
        minute: 0,
        dayOfWeek: 1, // Monday → next is 2026-07-06
      );

      expect(fire, tz.TZDateTime(kolkata, 2026, 7, 6, 6));
      expect(fire.hour, 6);
    });
  });

  // resolveZoneChange() is the comparison ReminderRepository.reconcileTimezone
  // acts on; the repository side of it is driven in
  // test/core/repositories/reminder_timezone_reconcile_test.dart.
  group('zone change detection', () {
    test('a different device zone is reported and recorded', () async {
      SharedPreferences.setMockInitialValues(
          {'flutter.reminder_scheduled_zone': 'Asia/Kolkata'});
      service.deviceZoneName = () async => 'Australia/Sydney';

      final change = await service.resolveZoneChange();
      expect(change.changed, isTrue);
      expect(change.recorded, 'Asia/Kolkata');
      expect(change.location.name, 'Australia/Sydney');

      await service.recordScheduledZone('Australia/Sydney');
      expect(await service.lastScheduledZone(), 'Australia/Sydney');
      expect((await service.resolveZoneChange()).changed, isFalse);
    });

    test('the same device zone is not a change', () async {
      SharedPreferences.setMockInitialValues(
          {'flutter.reminder_scheduled_zone': 'Asia/Kolkata'});
      service.deviceZoneName = () async => 'Asia/Kolkata';

      expect((await service.resolveZoneChange()).changed, isFalse);
      expect(await service.lastScheduledZone(), 'Asia/Kolkata',
          reason: 'nothing is rewritten when the zone is unchanged');
    });

    test('an unrecorded zone is a change — this is the upgrade path', () async {
      service.deviceZoneName = () async => 'Europe/London';

      expect(await service.lastScheduledZone(), isNull);
      final change = await service.resolveZoneChange();
      expect(change.recordedLabel, '(never recorded)');
      expect(change.changed, isTrue,
          reason: 'a build that hardcoded Asia/Kolkata recorded nothing, so '
              'the first run after upgrading must reschedule');
    });
  });

  group('resolveLocation never throws', () {
    test('a known identifier resolves to itself', () async {
      service.deviceZoneName = () async => 'Australia/Sydney';

      expect((await service.resolveLocation()).name, 'Australia/Sydney');
    });

    test('whitespace around the identifier is tolerated', () async {
      service.deviceZoneName = () async => '  Europe/London  ';

      expect((await service.resolveLocation()).name, 'Europe/London');
    });

    test('a legacy alias Android still reports resolves', () async {
      // Android devices report pre-rename names; the bundled database keeps
      // these as links, so no alias table is needed.
      for (final alias in const ['Asia/Calcutta', 'Europe/Kiev', 'GMT']) {
        service.deviceZoneName = () async => alias;
        expect((await service.resolveLocation()).name, alias);
      }
    });

    test('an unknown name falls back to the matching UTC offset', () async {
      // A local DateTime, so the offset being matched is the host's real one
      // (+05:30 under TZ=Asia/Kolkata, 0 on a UTC machine).
      final reference = DateTime(2026, 6, 15, 12);
      service.deviceZoneName = () async => 'Mars/Olympus';
      service.clock = () => reference;

      final location = await service.resolveLocation();

      expect(location.name, contains('/'),
          reason: 'iOS may not know a non-canonical alias');
      expect(
        location.timeZone(reference.millisecondsSinceEpoch).offset,
        reference.timeZoneOffset.inMilliseconds,
        reason: 'the fallback must at least agree with the device offset',
      );
    });

    test('a null, empty or throwing provider still yields a location',
        () async {
      final providers = <DeviceZoneNameProvider>[
        () async => null,
        () async => '',
        () async => throw Exception('channel unavailable'),
        () => Future.delayed(const Duration(seconds: 30), () => 'Asia/Tokyo'),
      ];

      for (final provider in providers) {
        service.deviceZoneName = provider;
        final location = await service.resolveLocation();
        expect(location.name, isNotEmpty);
      }
    });
  });
}
