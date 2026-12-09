import 'package:flutter/foundation.dart';
import 'package:timezone/timezone.dart' as tz;
import '../services/api_service.dart';
import '../services/reminder_notification_service.dart';
import '../services/reminder_storage_service.dart';
import '../services/reminder_timezone_service.dart';
import '../utils/api_error_message.dart';

/// How the last best-effort server call went.
///
/// Derived from the response's `error_code` through [apiErrorMessageKey], so
/// the UI can show a localized notice and never the backend's own wording
/// (the reminders service answers every token this app can produce with
/// 401 `INVALID_TOKEN` / "Invalid token format").
enum SyncStatus { ok, unauthenticated, offline, serverError }

/// The kind of server write a local mutation wants mirrored upstream.
enum ReminderPushKind { create, update, delete, toggle }

/// A server write, described after the local mutation has been committed.
class ReminderPush {
  const ReminderPush({required this.kind, required this.row});

  final ReminderPushKind kind;

  /// The locally stored row the write is about.
  final Map<String, dynamic> row;
}

/// Reads the reminder list from the server.
typedef ReminderFetchCallback = Future<Map<String, dynamic>> Function();

/// Mirrors one local mutation to the server.
typedef ReminderPushCallback = Future<Map<String, dynamic>> Function(
    ReminderPush push);

/// Outcome of a best-effort server call. Never an error the UI must handle —
/// local data is already saved either way.
class ReminderSync {
  const ReminderSync({required this.status, required this.response});

  final SyncStatus status;

  /// The raw ApiService response. Pass it to `apiErrorMessage(context, …)`;
  /// never render `response['message']`.
  final Map<String, dynamic> response;

  bool get isOk => status == SyncStatus.ok;
}

/// Result of a local-first mutation: [reminder] is already stored and
/// scheduled, [sync] resolves later with the server's (irrelevant) opinion.
class ReminderMutation {
  const ReminderMutation({required this.reminder, required this.sync});

  /// The stored row after the mutation, or null when there was nothing to
  /// mutate. For a delete this is the row as it was before removal.
  final Map<String, dynamic>? reminder;

  /// Resolves when the fire-and-forget server call finishes. Awaiting it is
  /// optional — the UI must not block on it.
  final Future<ReminderSync> sync;
}

/// Local-first data access for daily reminders.
///
/// Owns its data sources the way `audio_repository.dart` does: on-device storage
/// ([ReminderStorageService]) is the source of truth, OS notifications are
/// scheduled from it ([ReminderNotificationService]), and [ApiService] is
/// best-effort sync that can never block or fail a mutation.
class ReminderRepository {
  ReminderRepository({
    ReminderStorageService? storage,
    ApiService? apiService,
    ReminderNotificationService? notificationService,
    ReminderTimezoneService? timezoneService,
  })  : _storage = storage ?? ReminderStorageService(),
        _apiService = apiService ?? ApiService(),
        _notifications = notificationService ?? ReminderNotificationService(),
        _timezone = timezoneService ?? ReminderTimezoneService();

  final ReminderStorageService _storage;
  final ApiService _apiService;
  final ReminderNotificationService _notifications;
  final ReminderTimezoneService _timezone;

  /// Test seam for the server read. Set it to inject a response (this project
  /// has no mockito/mocktail — see test/core/repositories/
  /// reminder_repository_test.dart).
  @visibleForTesting
  ReminderFetchCallback? fetchRemindersOverride;

  /// Test seam for server writes. See [fetchRemindersOverride].
  @visibleForTesting
  ReminderPushCallback? pushReminderOverride;

  /// Every stored reminder, presets included. Available with no network call.
  List<Map<String, dynamic>> get reminders => _storage.reminders;

  /// The preset rows (Morning/Evening Meditation), in [ReminderStorageService.presetKeys] order.
  List<Map<String, dynamic>> get presets {
    final rows = <Map<String, dynamic>>[];
    for (final key in ReminderStorageService.presetKeys) {
      final row = _storage.byPresetKey(key);
      if (row != null) rows.add(row);
    }
    return rows;
  }

  /// The user's own reminders — everything that is not a preset.
  List<Map<String, dynamic>> get customReminders =>
      _storage.reminders.where((r) => r['presetKey'] == null).toList();

  /// The stored reminder with [id], or null.
  Map<String, dynamic>? byId(int id) => _storage.byId(id);

  /// Local rows, immediately: initializes storage and seeds the two presets.
  /// Cannot fail on auth, because it never touches the network.
  Future<List<Map<String, dynamic>>> loadLocal() async {
    await _storage.initialize();
    await _storage.seedPresetsIfAbsent();
    return _storage.reminders;
  }

  /// Re-apply the OS schedule for every stored reminder.
  ///
  /// Called at app start: Android drops all pending alarms on an app upgrade
  /// or a device reboot handled by the plugin's boot receiver, so the stored
  /// rows are the source of truth. Active rows are rescheduled, inactive ones
  /// cancelled. Never touches the network.
  ///
  /// [resolvedZone] is the zone this pass should treat as the device's.
  /// [reconcileTimezone] passes the zone it has already resolved, which is
  /// what keeps a cancel-and-reschedule atomic: a second, independently
  /// failing zone read must not be able to abandon the pass after the alarms
  /// have been cancelled.
  Future<void> rescheduleAllFromStorage({ResolvedZone? resolvedZone}) async {
    // Prefer the zone the notification service actually applied to tz.local
    // over a fresh read, so this pass judges the zone the alarms are being
    // computed in and not a second, independently failing lookup.
    final zone = resolvedZone ??
        _notifications.appliedZone ??
        await _timezone.resolveZone();

    if (zone.authoritative) {
      tz.setLocalLocation(zone.location);
    } else if (await _timezone.lastScheduledZone() != null) {
      // The device zone could not be read, so `zone.location` is an
      // offset guess. Rescheduling under it would replace alarms that are
      // already correct with alarms whose DST rules may not be, and would
      // leave the recorded zone disagreeing with them. Keep both and let the
      // next resume resolve properly.
      debugPrint('⚠️ Skipped rescheduling — the device timezone could not be '
          'read and the alarms already match the recorded zone');
      return;
    }
    // Nothing was ever recorded and the zone is a guess: still schedule, so a
    // fresh install gets alarms, but [recordCurrentZone] below leaves the
    // record empty so the next authoritative pass re-creates them properly.

    final rows = await loadLocal();

    // After the wall-clock migration the pending alarms were scheduled from
    // the wrong hour, so drop them before re-applying rather than relying on
    // same-id replacement.
    if (_storage.migratedLegacyTimes) {
      for (final row in rows) {
        await _cancelSchedule(row['id'] as int);
      }
      debugPrint('🔄 Cancelled alarms scheduled from legacy reminder times');
    }

    for (final row in rows) {
      await _applySchedule(row);
    }
    // The alarms now reflect whatever zone is local right now, so record it
    // — otherwise [reconcileTimezone] would reschedule once more on a clean
    // install.
    await _timezone.recordCurrentZone();
    debugPrint('✅ Rescheduled ${rows.length} stored reminder(s) from storage');
  }

  /// Re-create the OS alarms when the device has moved to another timezone.
  ///
  /// `flutter_local_notifications` stores the zone a repeating alarm was
  /// scheduled under and keeps recomputing the repeat from it, so a user who
  /// flies from Delhi to London keeps being woken at 06:00 IST until the
  /// alarms are cancelled and re-created. Returns whether it rescheduled.
  ///
  /// Called on app resume, the only moment a device that crossed a zone
  /// without being restarted can be noticed. A cold start does not need it:
  /// [rescheduleAllFromStorage] re-creates every alarm under the freshly
  /// resolved zone unconditionally, which is also what migrates users off the
  /// build that hardcoded `Asia/Kolkata`. Never throws.
  Future<bool> reconcileTimezone() async {
    try {
      // Idempotent, and it is what loads the tz database.
      await _notifications.initialize();

      final zone = await _timezone.resolveZoneChange();
      if (!zone.authoritative) {
        // A momentary platform-channel failure is not travel. Acting on the
        // offset-matched substitute would cancel every alarm, re-create it
        // under a zone with someone else's DST rules and record that zone as
        // the truth; resume fires often, so simply waiting is free.
        debugPrint('⚠️ Device timezone unreadable — keeping the reminders '
            'scheduled in ${zone.recordedLabel}');
        return false;
      }
      if (!zone.changed) return false;

      debugPrint('🌍 Timezone changed ${zone.recordedLabel} → '
          '${zone.location.name} — rescheduling reminders');
      tz.setLocalLocation(zone.location);
      await _notifications.cancelAllReminders();
      await rescheduleAllFromStorage(resolvedZone: zone.zone);
      return true;
    } catch (e) {
      debugPrint('⚠️ Could not reconcile the reminder timezone: $e');
      return false;
    }
  }

  /// Best-effort refresh from the server.
  ///
  /// On success the server rows are merged into local storage and any local
  /// row that still needs pushing up is sent. On any failure local data is
  /// left completely untouched and the failure is only logged.
  Future<ReminderSync> syncFromServer() async {
    final response = await _fetch();

    if (response['success'] != true) {
      final status = _statusFor(response);
      debugPrint('⚠️ Reminder sync skipped ($status) — '
          'local reminders are unaffected');
      return ReminderSync(status: status, response: response);
    }

    try {
      final serverRows = List<Map<String, dynamic>>.from(
          (response['reminders'] as List?) ?? const []);
      // Retry the local changes first, and keep their rows out of the merge:
      // the fetched snapshot predates the push, so applying it would undo the
      // very edit that was just sent up.
      final locallyOwned = await _pushPendingChanges();
      final droppedIds = await _storage.replaceServerRows(
        serverRows,
        keepLocalIds: locallyOwned,
      );
      // The merge rewrites times, day sets and active flags and drops rows
      // deleted server-side, none of which touches the OS alarms — so
      // reconcile the schedule here or a stale alarm keeps firing.
      for (final id in droppedIds) {
        await _cancelSchedule(id);
      }
      for (final row in _storage.reminders) {
        await _applySchedule(row);
      }
    } catch (e) {
      debugPrint('⚠️ Error merging server reminders (local data kept): $e');
    }

    return ReminderSync(status: SyncStatus.ok, response: response);
  }

  /// [loadLocal] followed by [syncFromServer]. The local rows are readable
  /// from [reminders] as soon as [loadLocal] completes, so callers that must
  /// paint immediately should use the two halves separately.
  Future<ReminderSync> load() async {
    await loadLocal();
    return syncFromServer();
  }

  /// Store a new reminder, schedule it, then tell the server about it.
  Future<ReminderMutation> create({
    required String title,
    String? message,
    required String reminderTime,
    required List<int> daysOfWeek,
    bool isActive = true,
    String? presetKey,
  }) async {
    await _storage.initialize();

    final row = await _storage.add(
      title: title,
      message: message,
      reminderTime: reminderTime,
      daysOfWeek: daysOfWeek,
      isActive: isActive,
      presetKey: presetKey,
    );
    await _applySchedule(row);

    return ReminderMutation(
      reminder: row,
      sync: _pushAndRecord(ReminderPushKind.create, row),
    );
  }

  /// Update a stored reminder, reschedule it, then tell the server.
  Future<ReminderMutation> edit(
    int id, {
    String? title,
    String? message,
    bool clearMessage = false,
    String? reminderTime,
    List<int>? daysOfWeek,
    bool? isActive,
  }) async {
    await _storage.initialize();

    final row = await _storage.update(
      id,
      title: title,
      message: message,
      clearMessage: clearMessage,
      reminderTime: reminderTime,
      daysOfWeek: daysOfWeek,
      isActive: isActive,
      pendingSync: true,
    );
    if (row == null) {
      return ReminderMutation(reminder: null, sync: _noSyncNeeded());
    }
    await _applySchedule(row);

    return ReminderMutation(
      reminder: row,
      sync: _pushAndRecord(ReminderPushKind.update, row),
    );
  }

  /// Delete a stored reminder, cancel its notifications, then tell the server.
  Future<ReminderMutation> delete(int id) async {
    await _storage.initialize();

    final row = _storage.byId(id);
    if (row == null) {
      return ReminderMutation(reminder: null, sync: _noSyncNeeded());
    }

    // Leaves a tombstone when the row had a serverId, so a failed DELETE is
    // retried on the next successful sync instead of letting the server
    // resurrect the row.
    await _storage.remove(id);
    await _cancelSchedule(id);

    return ReminderMutation(
      reminder: row,
      sync: _pushDelete(row),
    );
  }

  /// Flip a stored reminder on or off, (re)schedule it, then tell the server.
  Future<ReminderMutation> toggle(int id) async {
    await _storage.initialize();

    final current = _storage.byId(id);
    if (current == null) {
      return ReminderMutation(reminder: null, sync: _noSyncNeeded());
    }

    final row = await _storage.setActive(id, current['isActive'] != true);
    if (row == null) {
      return ReminderMutation(reminder: null, sync: _noSyncNeeded());
    }
    await _applySchedule(row);

    return ReminderMutation(
      reminder: row,
      sync: _pushAndRecord(ReminderPushKind.toggle, row),
    );
  }

  // ── server plumbing ────────────────────────────────────────────────────────

  Future<Map<String, dynamic>> _fetch() async {
    final fetch = fetchRemindersOverride ?? _fetchFromApi;
    try {
      return await fetch();
    } catch (e) {
      debugPrint('⚠️ Reminder fetch threw (local data kept): $e');
      return {'success': false, 'error_code': 'NETWORK_ERROR'};
    }
  }

  Future<Map<String, dynamic>> _fetchFromApi() =>
      _apiService.getReminders(forceRefresh: true);

  /// Mirror one local mutation upstream and record the outcome on the row.
  /// Never throws and never undoes the local mutation.
  Future<ReminderSync> _pushAndRecord(
    ReminderPushKind kind,
    Map<String, dynamic> row,
  ) async {
    final push = pushReminderOverride ?? _pushToApi;

    Map<String, dynamic> response;
    try {
      response = await push(ReminderPush(kind: kind, row: row));
    } catch (e) {
      debugPrint('⚠️ Reminder push threw (kept on device): $e');
      response = {'success': false, 'error_code': 'NETWORK_ERROR'};
    }

    final status = _statusFor(response);
    final id = row['id'] as int?;

    if (id != null && _storage.byId(id) != null) {
      if (status == SyncStatus.ok) {
        await _storage.update(
          id,
          serverId: _serverIdFrom(response),
          pendingSync: false,
        );
      } else {
        await _storage.update(id, pendingSync: true);
      }
    }

    if (status != SyncStatus.ok) {
      debugPrint('⚠️ Reminder $kind not synced ($status) — '
          'saved on this device and marked pendingSync');
    }

    return ReminderSync(status: status, response: response);
  }

  Future<Map<String, dynamic>> _pushToApi(ReminderPush push) {
    final row = push.row;
    final serverId = row['serverId'] as int?;
    // A retried delete is described by a tombstone that carries nothing but
    // its serverId, so every other field has to tolerate being absent.
    final title = row['title'] as String? ?? '';
    final message = row['message'] as String?;
    final reminderTime = row['reminderTime'] as String? ?? '06:00';
    final daysOfWeek =
        List<int>.from(row['daysOfWeek'] as List? ?? const <int>[]);
    final isActive = row['isActive'] as bool? ?? false;

    switch (push.kind) {
      case ReminderPushKind.create:
        return _apiService.createReminder(
          title: title,
          message: message,
          reminderTime: reminderTime,
          daysOfWeek: daysOfWeek,
          isActive: isActive,
        );
      case ReminderPushKind.update:
      case ReminderPushKind.toggle:
        if (serverId == null) {
          // Never reached the server in the first place — create it instead.
          return _apiService.createReminder(
            title: title,
            message: message,
            reminderTime: reminderTime,
            daysOfWeek: daysOfWeek,
            isActive: isActive,
          );
        }
        return _apiService.updateReminder(
          id: serverId,
          title: title,
          message: message,
          reminderTime: reminderTime,
          daysOfWeek: daysOfWeek,
          isActive: isActive,
        );
      case ReminderPushKind.delete:
        if (serverId == null) {
          return Future.value(<String, dynamic>{'success': true});
        }
        return _apiService.deleteReminder(serverId);
    }
  }

  /// Delete [row] upstream and drop its tombstone once the server agrees.
  Future<ReminderSync> _pushDelete(Map<String, dynamic> row) async {
    final sync = await _pushAndRecord(ReminderPushKind.delete, row);
    final serverId = row['serverId'] as int?;
    if (sync.isOk && serverId != null) {
      await _storage.clearPendingServerDelete(serverId);
    }
    return sync;
  }

  /// Retry every local change the server has not accepted yet: the deletes
  /// first (so the create/update pass cannot re-upload a row the user has
  /// already deleted here), then the rows a user action left `pendingSync` —
  /// creates for rows the server has never seen, updates for the rest. An
  /// untouched seeded preset is never uploaded.
  ///
  /// Returns the local ids of the rows it pushed, which the caller must keep
  /// out of the merge for this pass.
  Future<Set<int>> _pushPendingChanges() async {
    for (final serverId in _storage.pendingServerDeletes) {
      await _pushDelete(<String, dynamic>{'id': null, 'serverId': serverId});
    }

    final pending =
        _storage.reminders.where((r) => r['pendingSync'] == true).toList();
    final pushedIds = <int>{};

    for (final row in pending) {
      await _pushAndRecord(
        row['serverId'] == null
            ? ReminderPushKind.create
            : ReminderPushKind.update,
        row,
      );
      pushedIds.add(row['id'] as int);
    }

    return pushedIds;
  }

  int? _serverIdFrom(Map<String, dynamic> response) {
    final reminder = response['reminder'];
    if (reminder is Map && reminder['id'] is int) return reminder['id'] as int;
    final data = response['data'];
    if (data is Map && data['id'] is int) return data['id'] as int;
    if (response['id'] is int) return response['id'] as int;
    return null;
  }

  SyncStatus _statusFor(Map<String, dynamic> response) {
    if (response['success'] == true) return SyncStatus.ok;
    switch (apiErrorMessageKey(response)) {
      case 'session_expired_login_again':
        return SyncStatus.unauthenticated;
      case 'network_error_check_connection':
        return SyncStatus.offline;
      default:
        return SyncStatus.serverError;
    }
  }

  Future<ReminderSync> _noSyncNeeded() => Future.value(
        const ReminderSync(
          status: SyncStatus.ok,
          response: <String, dynamic>{'success': true},
        ),
      );

  // ── OS notification plumbing ───────────────────────────────────────────────

  /// Schedule or cancel the OS notifications for [row]. A platform failure
  /// here is logged, never surfaced — the row is already stored.
  Future<void> _applySchedule(Map<String, dynamic> row) async {
    final id = row['id'] as int;
    try {
      if (row['isActive'] == true) {
        await _notifications.scheduleReminder(
          id: id,
          title: row['title'] as String,
          message: row['message'] as String?,
          reminderTime: row['reminderTime'] as String,
          daysOfWeek: List<int>.from(row['daysOfWeek'] as List),
        );
      } else {
        await _notifications.cancelReminder(id);
      }
    } catch (e) {
      debugPrint('⚠️ Could not (re)schedule reminder $id: $e');
    }
  }

  Future<void> _cancelSchedule(int id) async {
    try {
      await _notifications.cancelReminder(id);
    } catch (e) {
      debugPrint('⚠️ Could not cancel reminder $id: $e');
    }
  }
}
