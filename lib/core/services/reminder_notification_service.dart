import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

import 'reminder_timezone_service.dart';

/// Reminder Notification Service
/// 
/// Handles local notifications for daily reminders (meditation, practice, etc.)
/// Web: Stubs all notification methods (browser notifications not supported yet)
/// Mobile: Full notification scheduling with timezone support
class ReminderNotificationService {
  static final ReminderNotificationService _instance = ReminderNotificationService._internal();
  factory ReminderNotificationService() => _instance;
  ReminderNotificationService._internal();

  /// A non-singleton instance tests can subclass to record the schedule and
  /// cancel calls a [ReminderRepository] makes — there are no platform
  /// channels in a unit test, so the real methods are silent. Production
  /// always goes through the singleton factory above.
  @visibleForTesting
  ReminderNotificationService.forTesting();

  /// Set once the user has been sent to the system "Alarms & reminders"
  /// Settings page, so we never do it again.
  static const String _exactAlarmPromptedKey = 'reminder_exact_alarm_prompted';

  final FlutterLocalNotificationsPlugin _notifications = FlutterLocalNotificationsPlugin();
  bool _initialized = false;
  ResolvedZone? _appliedZone;

  /// The zone [applySchedulingZone] last pointed `tz.local` at, or null when
  /// it has not run (web, or before the deferred startup task). Callers that
  /// persist a decision about the zone — `ReminderRepository` — must use this
  /// rather than resolving again: a second read can fail independently, and
  /// its verdict would then not describe the `tz.local` the alarms are
  /// actually being computed in.
  ResolvedZone? get appliedZone => _appliedZone;

  Future<void> initialize() async {
    // Skip initialization on web
    if (kIsWeb) {
      debugPrint('ℹ️ ReminderNotificationService: Notifications not supported on web');
      _initialized = true;
      return;
    }

    if (_initialized) return;

    try {
      // Point tz.local at the device's own zone before anything else: a
      // reminder time is a floating local wall clock, so "06:00" must mean
      // 06:00 wherever the user is.
      await applySchedulingZone();

      // Android initialization
      const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
      
      // iOS initialization — requests nothing. Initialization runs at app
      // start (to re-apply stored alarms) and must not raise the system
      // notification prompt there: the app has its own
      // /notification-permission onboarding, OneSignal needs the same
      // authorization, and a "Don't Allow" tapped out of context would kill
      // push too. [requestPermissions] asks, from the Reminders screen.
      const iosSettings = DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      );

      const initSettings = InitializationSettings(
        android: androidSettings,
        iOS: iosSettings,
      );

      await _notifications.initialize(
        initSettings,
        onDidReceiveNotificationResponse: _onNotificationTapped,
      );

      _initialized = true;
      debugPrint('✅ ReminderNotificationService initialized successfully');
    } catch (e) {
      debugPrint('❌ ReminderNotificationService initialization failed: $e');
      rethrow;
    }
  }

  /// Point `tz.local` at the device's own zone, and report what was resolved.
  ///
  /// The ordering here is the whole point. `tz.initializeTimeZones()` assigns
  /// `_local = UTC` (timezone 0.9.4 `src/env.dart`), and reading the device
  /// zone needs a platform channel that may take up to [
  /// ReminderTimezoneService.lookupTimeout]. Doing them in the obvious order
  /// — initialize, then `await` the read — leaves `tz.local` observably UTC
  /// for the duration of the await, and anything converting a stored ISO
  /// instant in that window (`ReminderStorageService.toWallClock`, which
  /// `_normalize` runs over every row on load, and whose v1→v2 migration
  /// persists the result) records the UTC wall clock permanently.
  ///
  /// So: await the zone *name* first, then initialize the database and set
  /// the local zone with no `await` in between, which makes those three steps
  /// one synchronous block that no other code can interleave with. The
  /// database is only initialized when it has to be, because
  /// `initializeTimeZones()` would otherwise reset `tz.local` to UTC on every
  /// later call. Never throws — a zone is always resolved, worst case UTC.
  @visibleForTesting
  Future<ResolvedZone> applySchedulingZone() async {
    final timezone = ReminderTimezoneService();
    // The one and only await: everything below runs synchronously.
    final name = await timezone.readDeviceZoneName();

    if (!tz.timeZoneDatabase.isInitialized) {
      try {
        tz.initializeTimeZones();
      } catch (e) {
        // An empty database leaves locationFromName with nothing to look up,
        // so it resolves UTC and marks it non-authoritative — reminders still
        // fire, and nothing is recorded or rewritten on that basis.
        debugPrint('❌ Timezone database failed to load: $e');
      }
    }
    final resolved = timezone.locationFromName(name);
    tz.setLocalLocation(resolved.location);
    _appliedZone = resolved;
    return resolved;
  }

  void _onNotificationTapped(NotificationResponse response) {
    debugPrint('📱 Notification tapped: ${response.payload}');
    // Handle notification tap if needed
  }

  Future<bool> requestPermissions() async {
    // Web: No permissions needed
    if (kIsWeb) {
      debugPrint('ℹ️ ReminderNotificationService: Permissions not needed on web');
      return true;
    }

    if (!_initialized) await initialize();

    try {
      // Android 13+ requires runtime permission for POST_NOTIFICATIONS
      final androidPlugin = _notifications.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      
      if (androidPlugin != null) {
        final granted = await androidPlugin.requestNotificationsPermission();
        debugPrint('📱 Android notification permission: ${granted ?? false}');

        // Android 12+ (API 31+): exact alarms need a user-granted permission.
        // requestExactAlarmsPermission() ejects the user into the system
        // "Alarms & reminders" Settings page, so ask at most once ever and
        // only when the permission is actually missing. Scheduling already
        // falls back to an inexact alarm when it is not granted.
        try {
          final canScheduleExact =
              await androidPlugin.canScheduleExactNotifications() ?? false;
          if (canScheduleExact) {
            debugPrint('📱 Exact alarms already allowed');
          } else {
            final prefs = await SharedPreferences.getInstance();
            if (prefs.getBool(_exactAlarmPromptedKey) == true) {
              debugPrint('📱 Exact alarm permission already prompted once — skipping');
            } else {
              await androidPlugin.requestExactAlarmsPermission();
              await prefs.setBool(_exactAlarmPromptedKey, true);
              debugPrint('📱 Exact alarm permission requested (one-shot)');
            }
          }
        } catch (e) {
          debugPrint('⚠️ Exact alarm permission request failed (non-critical): $e');
        }

        return granted ?? false;
      }

      // iOS permissions
      final iosPlugin = _notifications.resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin>();
      
      if (iosPlugin != null) {
        final granted = await iosPlugin.requestPermissions(
          alert: true,
          badge: true,
          sound: true,
        );
        debugPrint('📱 iOS notification permission: ${granted ?? false}');
        return granted ?? false;
      }

      return true;
    } catch (e) {
      debugPrint('❌ Error requesting notification permissions: $e');
      return false;
    }
  }

  /// Parse a stored wall-clock time into a `({int hour, int minute})`.
  ///
  /// Handles:
  ///   "06:00"    → (hour: 6, minute: 0)
  ///   "06:00:00" → (hour: 6, minute: 0)
  ///
  /// Reminder times are floating local wall clock, never an absolute instant:
  /// "remind me at 06:00" means 06:00 wherever the device is. Any server ISO
  /// instant is converted to wall clock by `ReminderStorageService.toWallClock`
  /// before it reaches this service.
  @visibleForTesting
  ({int hour, int minute}) parseTimeString(String raw) => _parseTimeString(raw);

  /// The per-day OS notification id for reminder [reminderId]. Must stay
  /// inside a Java int — see ReminderStorageService.maxReminderId.
  @visibleForTesting
  static int notificationIdFor(int reminderId, int dayOfWeek) =>
      reminderId * 10 + dayOfWeek;

  /// The next [location] instant at which the wall clock reads
  /// [hour]:[minute] on weekday [dayOfWeek] (0 = Sunday), strictly after
  /// [now].
  ///
  /// Everything is computed from calendar fields and the day *number* is
  /// stepped, never a `Duration`: adding `Duration(days: 7)` adds 168 elapsed
  /// hours, which moves the wall clock by an hour across a DST transition and
  /// would make a 07:00 reminder fire at 06:00 or 08:00. `tz.TZDateTime`
  /// normalizes an out-of-range day, so `d + 7` is safe at a month end, and
  /// field arithmetic also keeps half-hour zones (Asia/Kolkata +05:30) exact.
  @visibleForTesting
  static tz.TZDateTime nextFireTime({
    required tz.Location location,
    required tz.TZDateTime now,
    required int hour,
    required int minute,
    required int dayOfWeek,
  }) {
    // Days to the requested weekday, counted from [now]'s *local* weekday —
    // the same instant is a different weekday in UTC near midnight, so this
    // must never be read off a UTC value.
    final day = now.day + (dayOfWeek - now.weekday % 7 + 7) % 7;

    final candidate =
        tz.TZDateTime(location, now.year, now.month, day, hour, minute);

    // Already gone today: the same weekday next week.
    if (!candidate.isAfter(now)) {
      return tz.TZDateTime(
          location, now.year, now.month, day + 7, hour, minute);
    }

    return candidate;
  }

  ({int hour, int minute}) _parseTimeString(String raw) {
    final s = raw.trim();
    if (s.isEmpty) throw const FormatException('Empty time string');

    // Wall-clock time: "HH:MM" or "HH:MM:SS"
    final parts = s.split(':');
    if (parts.length < 2) {
      throw FormatException('Invalid time format "$s" — expected HH:MM');
    }
    final hour   = int.tryParse(parts[0].trim());
    final minute = int.tryParse(parts[1].trim());
    if (hour == null || minute == null) {
      throw FormatException('Cannot parse hour/minute from "$s"');
    }
    if (hour < 0 || hour > 23) {
      throw FormatException('Hour $hour out of range 0–23 in "$s"');
    }
    if (minute < 0 || minute > 59) {
      throw FormatException('Minute $minute out of range 0–59 in "$s"');
    }
    return (hour: hour, minute: minute);
  }

  static const MethodChannel _ringtoneChannel =
      MethodChannel('app.sivakundalini.org/ringtone');

  /// Whether the user turned on "App Notification Sound". Defaults to false
  /// (system default sound) when unset or when the native side is unavailable.
  Future<bool> _isAppSoundEnabled() async {
    try {
      return await _ringtoneChannel.invokeMethod<bool>('checkAppNotification') ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<void> scheduleReminder({
    required int id,
    required String title,
    required String? message,
    required String reminderTime, // wall clock: "HH:MM" or "HH:MM:SS"
    required List<int> daysOfWeek, // 0=Sunday, 6=Saturday
  }) async {
    // Web: Skip scheduling
    if (kIsWeb) {
      debugPrint('ℹ️ ReminderNotificationService: Scheduling skipped on web');
      return;
    }

    if (!_initialized) await initialize();

    try {
      // Normalize to HH:MM — handles all formats the API may return:
      //   "06:00"                    → hour=6,  minute=0
      //   "06:00:00"                 → hour=6,  minute=0
      //   "1970-01-01T06:00:00.000Z" → hour=6,  minute=0
      //   "1970-01-01T06:00:00Z"     → hour=6,  minute=0
      final parsed = _parseTimeString(reminderTime);
      final hour   = parsed.hour;
      final minute = parsed.minute;

      final appSound = await _isAppSoundEnabled();
      // Cancel existing notification for this ID
      await cancelReminder(id);

      // Schedule for each day of the week
      for (final dayOfWeek in daysOfWeek) {
        final notificationId = notificationIdFor(id, dayOfWeek); // Unique ID per day
        
        // Next occurrence of this weekday and wall clock, in the device's
        // own zone (set in [initialize]).
        final scheduledDate = nextFireTime(
          location: tz.local,
          now: tz.TZDateTime.now(tz.local),
          hour: hour,
          minute: minute,
          dayOfWeek: dayOfWeek,
        );

        // Android notification details. The Sivoham sound is used only when
        // the user enabled "App Notification Sound"; otherwise the system
        // default sound plays. Android fixes a channel's sound at creation,
        // so each variant has its own channel id.
        // Use inexactAllowWhileIdle to work on all Android versions including
        // Android 12+ which restricts exactAllowWhileIdle without special permission.
        // For daily reminders, ~1 min accuracy is perfectly acceptable.
        final androidDetails = AndroidNotificationDetails(
          appSound ? 'reminders_channel' : 'reminders_channel_default',
          'Daily Reminders',
          channelDescription: 'Notifications for daily spiritual practice reminders',
          importance: Importance.high,
          priority: Priority.high,
          playSound: true,
          sound: appSound
              ? const RawResourceAndroidNotificationSound('sivoham_ringtone')
              : null,
          enableVibration: true,
          icon: '@mipmap/ic_launcher',
          fullScreenIntent: false,
        );
        // iOS notification details; a null sound plays the system default.
        final iosDetails = DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
          // Must match the resource actually bundled in ios/Runner — the iOS
          // UNNotificationSound name needs the real file name and extension.
          sound: appSound ? 'sivoham_ringtone.caf' : null,
        );
        final details = NotificationDetails(
          android: androidDetails,
          iOS: iosDetails,
        );

        // Schedule the notification — use exact alarm if available, fall back
        // to inexact on Android 12+ when SCHEDULE_EXACT_ALARM is not granted.
        try {
          await _notifications.zonedSchedule(
            notificationId,
            title,
            message ?? 'Time for your spiritual practice',
            scheduledDate,
            details,
            androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
            uiLocalNotificationDateInterpretation:
                UILocalNotificationDateInterpretation.absoluteTime,
            matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
          );
        } on PlatformException catch (pe) {
          // On Android 12+ the exact alarm permission may not be granted.
          // Fall back to an inexact (approximate) alarm — still fires, just
          // may be a few minutes off.
          debugPrint('⚠️ Exact alarm denied (${pe.code}), falling back to inexact: $pe');
          await _notifications.zonedSchedule(
            notificationId,
            title,
            message ?? 'Time for your spiritual practice',
            scheduledDate,
            details,
            androidScheduleMode: AndroidScheduleMode.inexact,
            uiLocalNotificationDateInterpretation:
                UILocalNotificationDateInterpretation.absoluteTime,
            matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
          );
        }

        debugPrint('✅ Scheduled reminder $notificationId: $title on day '
            '$dayOfWeek at $reminderTime ${tz.local.name} — next fire '
            '$scheduledDate');
      }
    } catch (e) {
      debugPrint('❌ Error scheduling reminder: $e');
      rethrow;
    }
  }

  Future<void> cancelReminder(int id) async {
    // Web: Skip cancellation
    if (kIsWeb) {
      debugPrint('ℹ️ ReminderNotificationService: Cancellation skipped on web');
      return;
    }

    try {
      // Cancel all day variations of this reminder
      for (int i = 0; i < 7; i++) {
        await _notifications.cancel(notificationIdFor(id, i));
      }
      debugPrint('✅ Cancelled reminder $id');
    } catch (e) {
      debugPrint('❌ Error cancelling reminder: $e');
    }
  }

  Future<void> cancelAllReminders() async {
    // Web: Skip cancellation
    if (kIsWeb) {
      debugPrint('ℹ️ ReminderNotificationService: Cancel all skipped on web');
      return;
    }

    try {
      await _notifications.cancelAll();
      debugPrint('✅ Cancelled all reminders');
    } catch (e) {
      debugPrint('❌ Error cancelling all reminders: $e');
    }
  }

  Future<List<PendingNotificationRequest>> getPendingNotifications() async {
    // Web: Return empty list
    if (kIsWeb) {
      return [];
    }

    try {
      return await _notifications.pendingNotificationRequests();
    } catch (e) {
      debugPrint('❌ Error getting pending notifications: $e');
      return [];
    }
  }
}
