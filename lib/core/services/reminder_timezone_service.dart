import 'package:flutter/foundation.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

/// Reads the device's IANA zone name. Injectable so the resolution logic can
/// be tested without a platform channel.
typedef DeviceZoneNameProvider = Future<String?> Function();

/// Resolves the device's IANA timezone and remembers which zone the OS alarms
/// were last scheduled under.
///
/// Reminder times are a floating local wall clock ("06:00" means 06:00
/// wherever the device is), so `tz.local` must be the user's real zone — the
/// app shipped `Asia/Kolkata` hardcoded, which fired every non-IST user's
/// reminder at the wrong hour. `flutter_local_notifications` persists the
/// zone a repeat was scheduled under and recomputes the repeat from it, so a
/// zone change needs an explicit cancel + reschedule: see
/// [lastScheduledZone] and `ReminderRepository.reconcileTimezone`.
class ReminderTimezoneService {
  static final ReminderTimezoneService _instance =
      ReminderTimezoneService._internal();
  factory ReminderTimezoneService() => _instance;
  ReminderTimezoneService._internal();

  /// The IANA zone name the stored reminders' OS alarms were created under.
  static const String _scheduledZoneKey = 'reminder_scheduled_zone';

  /// How long the platform channel gets before we fall back. The resolver
  /// runs inside the deferred post-`runApp` task, so a wedged channel must
  /// not hang it. Mutable only so a test can prove the timeout path without
  /// actually waiting three seconds.
  @visibleForTesting
  Duration lookupTimeout = const Duration(seconds: 3);

  /// Reads the device zone. Replaceable in tests.
  @visibleForTesting
  DeviceZoneNameProvider deviceZoneName = _platformZoneName;

  /// Clock used to compare UTC offsets in the fallback scan.
  @visibleForTesting
  DateTime Function() clock = DateTime.now;

  /// Whether the most recent resolution actually read the device's zone.
  /// Guards [recordCurrentZone] — see [ResolvedZone.authoritative].
  bool _lastResolutionAuthoritative = true;

  static Future<String?> _platformZoneName() async {
    final info = await FlutterTimezone.getLocalTimezone();
    return info.identifier;
  }

  /// The device's IANA zone name, or null when the platform channel fails,
  /// times out or answers with nothing. Never throws.
  ///
  /// Split out of [resolveZone] so a caller can await the *name* before the
  /// tz database is touched: `tz.initializeTimeZones()` resets `tz.local` to
  /// UTC, so it must not be followed by an `await` — see
  /// `ReminderNotificationService.applySchedulingZone`.
  Future<String?> readDeviceZoneName() async {
    try {
      return await deviceZoneName().timeout(lookupTimeout);
    } catch (e) {
      debugPrint('⚠️ Could not read the device timezone: $e');
      return null;
    }
  }

  /// [name] as a `timezone` [tz.Location], synchronously and without ever
  /// throwing — including against an uninitialized tz database.
  ///
  /// Falls back, in order: the device identifier → the first zone whose UTC
  /// offset right now matches the device's → [tz.UTC], which every platform
  /// recognizes. Only the first of those is
  /// [ResolvedZone.authoritative]: the other two are guesses that happen to
  /// agree with today's offset, so they must never be recorded as the zone
  /// the alarms live in.
  ResolvedZone locationFromName(String? name) {
    if (name != null && name.trim().isNotEmpty) {
      try {
        final location = tz.getLocation(name.trim());
        debugPrint('🌍 Device timezone resolved: ${location.name}');
        return _remember(ResolvedZone(location: location, authoritative: true));
      } catch (e) {
        debugPrint('⚠️ Unknown timezone "$name" in the tz database: $e');
      }
    }

    final byOffset = _locationMatchingDeviceOffset();
    if (byOffset != null) {
      debugPrint('⚠️ Device timezone unavailable — provisionally matched by '
          'UTC offset: ${byOffset.name} (not recorded)');
      return _remember(ResolvedZone(location: byOffset, authoritative: false));
    }

    debugPrint('⚠️ No timezone match — provisionally falling back to UTC '
        '(not recorded)');
    return _remember(ResolvedZone(location: tz.UTC, authoritative: false));
  }

  ResolvedZone _remember(ResolvedZone zone) {
    _lastResolutionAuthoritative = zone.authoritative;
    return zone;
  }

  /// The device's zone, with whether it was actually read from the device.
  /// Never throws.
  Future<ResolvedZone> resolveZone() async =>
      locationFromName(await readDeviceZoneName());

  /// The device's zone as a `timezone` [tz.Location]. Never throws.
  ///
  /// Drops the [ResolvedZone.authoritative] flag; prefer [resolveZone] for
  /// anything that persists a decision.
  Future<tz.Location> resolveLocation() async =>
      (await resolveZone()).location;

  /// The first zone in the tz database whose offset at [clock] equals the
  /// device's current UTC offset. Prefers a canonical `Region/City` name,
  /// because iOS's `NSTimeZone timeZoneWithName:` may not know an alias.
  tz.Location? _locationMatchingDeviceOffset() {
    final now = clock();
    final offsetMs = now.timeZoneOffset.inMilliseconds;
    final instant = now.millisecondsSinceEpoch;

    tz.Location? fallback;
    for (final location in tz.timeZoneDatabase.locations.values) {
      if (location.timeZone(instant).offset != offsetMs) continue;
      if (location.name.contains('/')) return location;
      fallback ??= location;
    }
    return fallback;
  }

  /// The zone the stored reminders were last scheduled under, or null when
  /// they have never been scheduled by a build that records it.
  Future<String?> lastScheduledZone() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(_scheduledZoneKey);
    } catch (e) {
      debugPrint('⚠️ Could not read the last scheduled timezone: $e');
      return null;
    }
  }

  /// Remember that the OS alarms now reflect whatever zone `tz.local` points
  /// at. A no-op when no local zone is set — on web the tz database is never
  /// initialized, and nothing was scheduled there either.
  ///
  /// Also a no-op after a non-authoritative resolution: `tz.local` is then an
  /// offset guess, and recording it would make the next authoritative read
  /// look like travel and cancel every alarm. Leaving the record alone means
  /// the retry on the next resume compares against the real zone.
  Future<void> recordCurrentZone() async {
    if (!_lastResolutionAuthoritative) {
      debugPrint('⚠️ Scheduled zone not recorded — the device zone was '
          'guessed, not read; retrying on the next resume');
      return;
    }

    String name;
    try {
      name = tz.local.name;
    } catch (e) {
      debugPrint('⚠️ No local timezone set — scheduled zone not recorded: $e');
      return;
    }
    await recordScheduledZone(name);
  }

  /// Remember that the OS alarms now reflect [name].
  Future<void> recordScheduledZone(String name) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_scheduledZoneKey, name);
    } catch (e) {
      debugPrint('⚠️ Could not record the scheduled timezone: $e');
    }
  }

  /// The device's zone right now together with the zone the OS alarms were
  /// last created under — the single comparison
  /// `ReminderRepository.reconcileTimezone` acts on.
  Future<ZoneReconciliation> resolveZoneChange() async => ZoneReconciliation(
        zone: await resolveZone(),
        recorded: await lastScheduledZone(),
      );
}

/// A resolved zone together with how much it can be trusted.
class ResolvedZone {
  const ResolvedZone({required this.location, required this.authoritative});

  /// The zone to compute fire times in. Always usable.
  final tz.Location location;

  /// True only when [location] came from the device's own IANA identifier.
  ///
  /// False for the two fallbacks (a same-offset zone from the database scan,
  /// or [tz.UTC]). Those keep today's wall clock right but carry someone
  /// else's DST rules — `Africa/Abidjan` stays on GMT all year where a
  /// `Europe/London` device moves to BST — so a false value must never be
  /// persisted as the scheduled zone and must never by itself trigger a
  /// cancel-and-reschedule.
  final bool authoritative;
}

/// What a timezone reconciliation has to decide on: where the device is now,
/// and which zone the pending OS alarms were created under.
class ZoneReconciliation {
  const ZoneReconciliation({required this.zone, this.recorded});

  /// The device's zone as resolved right now, with its trust flag.
  final ResolvedZone zone;

  /// The zone the alarms were last scheduled under, or null when no build has
  /// ever recorded one.
  final String? recorded;

  /// The device's zone as resolved right now.
  tz.Location get location => zone.location;

  /// Whether [location] is the device's own identifier rather than a
  /// fallback — see [ResolvedZone.authoritative].
  bool get authoritative => zone.authoritative;

  /// Whether the alarms have to be cancelled and re-created. True on the
  /// first run after upgrading from the build that hardcoded `Asia/Kolkata`
  /// and recorded nothing, which is what migrates those users onto their own
  /// local time.
  ///
  /// A non-authoritative resolution is never a change: a momentary platform
  /// channel failure would otherwise substitute a same-offset zone, rewrite
  /// every alarm under it and record it, leaving the user an hour off after
  /// the next DST transition. Keeping the recorded zone costs nothing — the
  /// next resume resolves again.
  bool get changed => authoritative && recorded != location.name;

  /// [recorded] for a log line, naming the upgrade case explicitly.
  String get recordedLabel => recorded ?? '(never recorded)';
}
