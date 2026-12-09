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
  /// not hang it.
  static const Duration _lookupTimeout = Duration(seconds: 3);

  /// Reads the device zone. Replaceable in tests.
  @visibleForTesting
  DeviceZoneNameProvider deviceZoneName = _platformZoneName;

  /// Clock used to compare UTC offsets in the fallback scan.
  @visibleForTesting
  DateTime Function() clock = DateTime.now;

  static Future<String?> _platformZoneName() async {
    final info = await FlutterTimezone.getLocalTimezone();
    return info.identifier;
  }

  /// The device's zone as a `timezone` [tz.Location]. Never throws.
  ///
  /// Falls back, in order: the device identifier → the first zone whose UTC
  /// offset right now matches the device's → [tz.UTC], which every platform
  /// recognizes.
  Future<tz.Location> resolveLocation() async {
    String? name;
    try {
      name = await deviceZoneName().timeout(_lookupTimeout);
    } catch (e) {
      debugPrint('⚠️ Could not read the device timezone: $e');
    }

    if (name != null && name.trim().isNotEmpty) {
      try {
        final location = tz.getLocation(name.trim());
        debugPrint('🌍 Device timezone resolved: ${location.name}');
        return location;
      } catch (e) {
        debugPrint('⚠️ Unknown timezone "$name" in the tz database: $e');
      }
    }

    final byOffset = _locationMatchingDeviceOffset();
    if (byOffset != null) {
      debugPrint('🌍 Timezone matched by UTC offset: ${byOffset.name}');
      return byOffset;
    }

    debugPrint('⚠️ No timezone match — falling back to UTC');
    return tz.UTC;
  }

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
  Future<void> recordCurrentZone() async {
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
  Future<ZoneReconciliation> resolveZoneChange() async {
    final location = await resolveLocation();
    return ZoneReconciliation(
      location: location,
      recorded: await lastScheduledZone(),
    );
  }
}

/// What a timezone reconciliation has to decide on: where the device is now,
/// and which zone the pending OS alarms were created under.
class ZoneReconciliation {
  const ZoneReconciliation({required this.location, this.recorded});

  /// The device's zone as resolved right now.
  final tz.Location location;

  /// The zone the alarms were last scheduled under, or null when no build has
  /// ever recorded one.
  final String? recorded;

  /// Whether the alarms have to be cancelled and re-created. True on the
  /// first run after upgrading from the build that hardcoded `Asia/Kolkata`
  /// and recorded nothing, which is what migrates those users onto their own
  /// local time.
  bool get changed => recorded != location.name;

  /// [recorded] for a log line, naming the upgrade case explicitly.
  String get recordedLabel => recorded ?? '(never recorded)';
}
