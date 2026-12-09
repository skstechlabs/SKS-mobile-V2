import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;
import 'dart:convert';

/// On-device storage for daily reminders — the source of truth for the
/// reminder list and for local notification scheduling.
///
/// Daily Reminders is intrinsically a local feature (the alerts are OS-local
/// via `flutter_local_notifications`; the server was only remote storage), and
/// `GET /api/reminders` rejects every token this app can produce. So the list
/// lives here and the server is best-effort sync only — see
/// `lib/core/repositories/reminder_repository.dart`.
///
/// Row shape is exactly what the reminder widgets already read:
/// `{id, title, message, reminderTime, daysOfWeek, isActive}` plus the three
/// local-first fields `serverId`, `pendingSync` and `presetKey`.
class ReminderStorageService {
  static final ReminderStorageService _instance =
      ReminderStorageService._internal();
  factory ReminderStorageService() => _instance;
  ReminderStorageService._internal();

  static const String _storageKey = 'stored_reminders';
  static const String _idCounterKey = 'reminder_id_counter';

  /// Server ids of reminders deleted on this device whose `DELETE` has not
  /// been accepted yet — see [pendingServerDeletes].
  static const String _pendingDeletesKey = 'reminder_pending_server_deletes';

  /// Schema version of the persisted rows.
  ///
  /// v2 stores `reminderTime` as a wall-clock "HH:mm". v1 (or absent) could
  /// also hold a server ISO instant, which earlier builds read back through
  /// `DateTime.toUtc()` and therefore displayed and scheduled offset by the
  /// device's UTC offset — see [toWallClock] and [migratedLegacyTimes].
  static const String _schemaVersionKey = 'stored_reminders_schema_version';
  static const int _schemaVersion = 2;

  /// The two preset reminders, identified by a stored key rather than by
  /// their (localized, user-editable) title text.
  static const String presetMorningMeditation = 'morning_meditation';
  static const String presetEveningMeditation = 'evening_meditation';
  static const List<String> presetKeys = [
    presetMorningMeditation,
    presetEveningMeditation,
  ];

  /// Largest id the counter may hand out.
  ///
  /// `ReminderNotificationService` derives Android notification ids as
  /// `id * 10 + dayOfWeek`, which must fit a Java `int` (2147483647), so
  /// `id` has to stay at or below 214748364 — this is why ids come from a
  /// small persisted counter and not from epoch milliseconds.
  static const int maxReminderId = 214748364;

  List<Map<String, dynamic>> _reminders = [];
  List<int> _pendingServerDeletes = [];
  int _nextId = 1;
  bool _initialized = false;
  bool _migratedLegacyTimes = false;

  /// Server ids the user deleted on this device while the server could not be
  /// reached (every `/api/reminders` call is currently rejected).
  ///
  /// Kept as tombstones so the `DELETE` can be retried on the next successful
  /// sync and so [replaceServerRows] does not resurrect a row the user has
  /// already deleted here.
  List<int> get pendingServerDeletes => List.unmodifiable(_pendingServerDeletes);

  /// True when [initialize] rewrote legacy ISO times into wall clock, so the
  /// caller must cancel and re-apply every OS alarm once — the alarms still
  /// pending were scheduled from the wrong hour.
  bool get migratedLegacyTimes => _migratedLegacyTimes;

  /// A wall-clock "HH:mm" for any value that may have been stored.
  ///
  /// The server converts the wall clock it is sent into a true UTC instant and
  /// returns that instant (a 06:00 IST reminder comes back as
  /// `1970-01-01T00:30:00.000Z`), so an ISO value has to be read in the
  /// user's zone for them to get back the time they set. Plain
  /// "HH:mm"/"HH:mm:ss" values are already wall clock and are only padded.
  static String toWallClock(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return '06:00';

    if (s.contains('T')) {
      try {
        final local = _inSchedulingZone(DateTime.parse(s));
        return _hhmm(local.hour, local.minute);
      } catch (_) {
        return '06:00';
      }
    }

    final parts = s.split(':');
    final hour = int.tryParse(parts[0].trim());
    final minute = parts.length > 1 ? int.tryParse(parts[1].trim()) : 0;
    if (hour == null || minute == null || hour < 0 || hour > 23 ||
        minute < 0 || minute > 59) {
      return '06:00';
    }
    return _hhmm(hour, minute);
  }

  /// Whether [raw] is an absolute instant rather than a wall clock.
  ///
  /// An instant only pins the wall clock in the zone the reminder was created
  /// in: `1970-01-01T00:30:00.000Z` reads 06:00 in IST but 10:30 in Sydney, so
  /// [toWallClock] cannot recover "06:00" once the device has moved. It must
  /// therefore never overwrite a wall-clock value already stored on the
  /// device — see [replaceServerRows] and
  /// .agents/tasks/daily-reminders-timezone/server-contract.md.
  static bool isInstant(String raw) => raw.contains('T');

  /// [instant] read in the same zone the OS alarms are computed in —
  /// `tz.local`, pointed at the device's zone by
  /// `ReminderNotificationService.initialize`. Using `DateTime.toLocal()`
  /// here instead would disagree with the fire time whenever zone resolution
  /// fell back to UTC while the host OS zone was something else.
  ///
  /// Falls back to the host zone when the tz database has not been
  /// initialized yet (storage can be read before the deferred startup task
  /// runs), where the two are the same anyway.
  static DateTime _inSchedulingZone(DateTime instant) {
    try {
      return tz.TZDateTime.from(instant, tz.local);
    } catch (_) {
      return instant.toLocal();
    }
  }

  static String _hhmm(int hour, int minute) =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

  /// All stored reminders, presets included, in insertion order.
  List<Map<String, dynamic>> get reminders => List.unmodifiable(_reminders);

  /// Load stored reminders and the id counter.
  Future<void> initialize() async {
    if (_initialized) return;
    await _load();
    _initialized = true;
  }

  /// Load reminders from storage.
  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final String? remindersJson = prefs.getString(_storageKey);

      if (remindersJson != null) {
        final List<dynamic> decoded = jsonDecode(remindersJson);
        _reminders = decoded
            .map((row) => _normalize(Map<String, dynamic>.from(row as Map)))
            .toList();
        debugPrint('✅ Loaded ${_reminders.length} reminders from storage');
      }

      _nextId = prefs.getInt(_idCounterKey) ?? 1;
      if (_nextId < 1) _nextId = 1;

      _pendingServerDeletes = (prefs.getStringList(_pendingDeletesKey) ?? [])
          .map(int.tryParse)
          .whereType<int>()
          .toList();

      // _normalize has already rewritten any legacy ISO time into wall clock;
      // persist that and tell the caller to re-apply the OS alarms, which are
      // still pending at the old (offset) hour.
      final storedVersion = prefs.getInt(_schemaVersionKey) ?? 1;
      if (storedVersion < _schemaVersion) {
        _migratedLegacyTimes = _reminders.isNotEmpty;
        await prefs.setInt(_schemaVersionKey, _schemaVersion);
        if (_reminders.isNotEmpty) {
          await prefs.setString(_storageKey, jsonEncode(_reminders));
          debugPrint('🔄 Migrated ${_reminders.length} reminder(s) to '
              'wall-clock times (schema v$_schemaVersion)');
        }
      }
    } catch (e) {
      debugPrint('❌ Error loading reminders: $e');
      _reminders = [];
    }
  }

  /// Save reminders and the id counter to storage.
  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_storageKey, jsonEncode(_reminders));
      await prefs.setInt(_idCounterKey, _nextId);
      await prefs.setStringList(_pendingDeletesKey,
          _pendingServerDeletes.map((id) => id.toString()).toList());
      debugPrint('✅ Saved ${_reminders.length} reminders to storage');
    } catch (e) {
      debugPrint('❌ Error saving reminders: $e');
    }
  }

  /// Take the next local id. Ids are never reused — the counter only moves
  /// forward (wrapping at [maxReminderId] so notification ids stay in range).
  int _takeNextId() {
    final id = _nextId;
    _nextId = id >= maxReminderId ? 1 : id + 1;
    return id;
  }

  /// Fill in defaults for rows written by an older build.
  Map<String, dynamic> _normalize(Map<String, dynamic> row) {
    return <String, dynamic>{
      'id': row['id'] as int,
      'title': row['title'] as String? ?? '',
      'message': row['message'] as String?,
      'reminderTime': toWallClock(row['reminderTime'] as String? ?? '06:00'),
      'daysOfWeek': List<int>.from(row['daysOfWeek'] as List? ?? const []),
      'isActive': row['isActive'] as bool? ?? false,
      'serverId': row['serverId'] as int?,
      'pendingSync': row['pendingSync'] as bool? ?? false,
      'presetKey': row['presetKey'] as String?,
    };
  }

  /// The stored reminder with [id], or null.
  Map<String, dynamic>? byId(int id) {
    final index = _reminders.indexWhere((r) => r['id'] == id);
    return index == -1 ? null : Map<String, dynamic>.from(_reminders[index]);
  }

  /// The stored reminder carrying [presetKey], or null.
  Map<String, dynamic>? byPresetKey(String presetKey) {
    final index = _reminders.indexWhere((r) => r['presetKey'] == presetKey);
    return index == -1 ? null : Map<String, dynamic>.from(_reminders[index]);
  }

  /// Store a new reminder and return the stored row.
  Future<Map<String, dynamic>> add({
    required String title,
    String? message,
    required String reminderTime,
    required List<int> daysOfWeek,
    bool isActive = true,
    String? presetKey,
  }) async {
    final row = <String, dynamic>{
      'id': _takeNextId(),
      'title': title,
      'message': message,
      'reminderTime': reminderTime,
      'daysOfWeek': List<int>.from(daysOfWeek),
      'isActive': isActive,
      'serverId': null,
      'pendingSync': true,
      'presetKey': presetKey,
    };
    _reminders.add(row);
    await _save();
    debugPrint('✅ Added reminder ${row['id']}: $title');
    return Map<String, dynamic>.from(row);
  }

  /// Update the reminder with [id]. Omitted fields are left untouched.
  /// Returns the updated row, or null when no such reminder exists.
  Future<Map<String, dynamic>?> update(
    int id, {
    String? title,
    String? message,
    bool clearMessage = false,
    String? reminderTime,
    List<int>? daysOfWeek,
    bool? isActive,
    int? serverId,
    bool? pendingSync,
  }) async {
    final index = _reminders.indexWhere((r) => r['id'] == id);
    if (index == -1) {
      debugPrint('⚠️ Cannot update reminder $id — not found');
      return null;
    }

    final row = _reminders[index];
    if (title != null) row['title'] = title;
    if (clearMessage) {
      row['message'] = null;
    } else if (message != null) {
      row['message'] = message;
    }
    if (reminderTime != null) row['reminderTime'] = reminderTime;
    if (daysOfWeek != null) row['daysOfWeek'] = List<int>.from(daysOfWeek);
    if (isActive != null) row['isActive'] = isActive;
    if (serverId != null) row['serverId'] = serverId;
    if (pendingSync != null) row['pendingSync'] = pendingSync;

    await _save();
    debugPrint('✅ Updated reminder $id');
    return Map<String, dynamic>.from(row);
  }

  /// Delete the reminder with [id].
  ///
  /// A row the server knows about leaves a tombstone in
  /// [pendingServerDeletes] so the `DELETE` survives a failed push and is
  /// retried on the next successful sync.
  Future<void> remove(int id) async {
    final index = _reminders.indexWhere((r) => r['id'] == id);
    if (index != -1) {
      final serverId = _reminders[index]['serverId'] as int?;
      if (serverId != null && !_pendingServerDeletes.contains(serverId)) {
        _pendingServerDeletes.add(serverId);
      }
      _reminders.removeAt(index);
    }
    await _save();
    debugPrint('✅ Removed reminder $id');
  }

  /// Forget the tombstone for [serverId] — the server has accepted the delete.
  Future<void> clearPendingServerDelete(int serverId) async {
    if (!_pendingServerDeletes.remove(serverId)) return;
    await _save();
    debugPrint('✅ Server accepted delete of reminder $serverId');
  }

  /// Enable or disable the reminder with [id].
  Future<Map<String, dynamic>?> setActive(int id, bool isActive) =>
      update(id, isActive: isActive, pendingSync: true);

  /// Merge the rows the server returned into local storage.
  ///
  /// Server rows are matched to local rows on `serverId`. Local rows that have
  /// no `serverId` yet are kept (they still need pushing up); local rows whose
  /// `serverId` is absent from [serverRows] were deleted server-side and are
  /// dropped. Server rows with a tombstone in [pendingServerDeletes] are
  /// ignored — the user deleted them here and the `DELETE` is still pending.
  /// Never called unless the fetch actually succeeded.
  ///
  /// Local rows listed in [keepLocalIds] are left exactly as they are and are
  /// never dropped — the caller has just pushed them up, so the fetched
  /// snapshot is older than they are.
  ///
  /// `reminderTime` is the one field the server cannot win: it answers with a
  /// UTC instant, which no longer names the right wall clock once the device
  /// has changed timezone, so the stored value is kept — see [_mergedTime].
  ///
  /// Returns the local ids that are no longer stored, so the caller can cancel
  /// their OS alarms (the schedule is not part of this merge).
  Future<List<int>> replaceServerRows(
    List<Map<String, dynamic>> serverRows, {
    Set<int> keepLocalIds = const <int>{},
  }) async {
    final byServerId = <int, Map<String, dynamic>>{};
    for (final row in serverRows) {
      final serverId = row['id'] as int?;
      if (serverId == null) continue;
      if (_pendingServerDeletes.contains(serverId)) continue;
      byServerId[serverId] = row;
    }

    final merged = <Map<String, dynamic>>[];
    final matched = <int>{};
    final droppedIds = <int>[];

    for (final local in _reminders) {
      final serverId = local['serverId'] as int?;
      if (serverId == null || keepLocalIds.contains(local['id'] as int)) {
        if (serverId != null) matched.add(serverId);
        merged.add(local);
        continue;
      }
      final server = byServerId[serverId];
      if (server == null) {
        debugPrint('🗑️ Reminder ${local['id']} was deleted on the server');
        droppedIds.add(local['id'] as int);
        continue;
      }
      matched.add(serverId);
      merged.add(<String, dynamic>{
        ...local,
        'title': server['title'] as String? ?? local['title'],
        'message': server['message'] as String?,
        'reminderTime': _mergedTime(
          server: server['reminderTime'] as String?,
          local: local['reminderTime'] as String,
        ),
        'daysOfWeek': List<int>.from(
            server['daysOfWeek'] as List? ?? local['daysOfWeek'] as List),
        'isActive': server['isActive'] as bool? ?? local['isActive'],
        'pendingSync': false,
      });
    }

    for (final entry in byServerId.entries) {
      if (matched.contains(entry.key)) continue;
      final server = entry.value;
      merged.add(<String, dynamic>{
        'id': _takeNextId(),
        'title': server['title'] as String? ?? '',
        'message': server['message'] as String?,
        'reminderTime': toWallClock(server['reminderTime'] as String? ?? '06:00'),
        'daysOfWeek': List<int>.from(server['daysOfWeek'] as List? ?? const []),
        'isActive': server['isActive'] as bool? ?? false,
        'serverId': entry.key,
        'pendingSync': false,
        'presetKey': null,
      });
    }

    _reminders = merged;
    await _save();
    debugPrint('✅ Merged ${serverRows.length} server reminders '
        '(${_reminders.length} stored)');
    return droppedIds;
  }

  /// The wall clock to store for a row that already exists on this device.
  ///
  /// The local value wins whenever the server answers with an absolute
  /// instant, because that instant is only correct in the zone the reminder
  /// was created in: a user who sets 06:00 in Delhi and opens the app in
  /// Sydney would otherwise see — and be woken at — 10:30. A server value that
  /// is a real wall clock is taken as the newer edit.
  static String _mergedTime({
    required String? server,
    required String local,
  }) {
    if (server == null) return toWallClock(local);
    if (isInstant(server)) {
      final fromInstant = toWallClock(server);
      if (fromInstant != local) {
        debugPrint('🕒 Kept local reminder time $local — the server sent the '
            'instant $server, which reads $fromInstant in this timezone');
      }
      return toWallClock(local);
    }
    return toWallClock(server);
  }

  /// Create the Morning/Evening Meditation presets if they are not stored yet.
  ///
  /// Idempotent across restarts: a preset is only inserted when no row already
  /// carries its `presetKey`, so a user who disabled or retimed a preset keeps
  /// their own row.
  Future<void> seedPresetsIfAbsent() async {
    var seeded = false;

    if (byPresetKey(presetMorningMeditation) == null) {
      _reminders.add(<String, dynamic>{
        'id': _takeNextId(),
        'title': 'Morning Meditation',
        'message': null,
        'reminderTime': '06:00',
        'daysOfWeek': <int>[0, 1, 2, 3, 4, 5, 6],
        'isActive': false,
        'serverId': null,
        'pendingSync': false,
        'presetKey': presetMorningMeditation,
      });
      seeded = true;
    }

    if (byPresetKey(presetEveningMeditation) == null) {
      _reminders.add(<String, dynamic>{
        'id': _takeNextId(),
        'title': 'Evening Meditation',
        'message': null,
        'reminderTime': '19:00',
        'daysOfWeek': <int>[0, 1, 2, 3, 4, 5, 6],
        'isActive': false,
        'serverId': null,
        'pendingSync': false,
        'presetKey': presetEveningMeditation,
      });
      seeded = true;
    }

    if (seeded) {
      await _save();
      debugPrint('✅ Seeded preset reminders');
    }
  }

  /// Drop everything, including the id counter. Test/troubleshooting only.
  @visibleForTesting
  Future<void> clearAll() async {
    _reminders = [];
    _pendingServerDeletes = [];
    _nextId = 1;
    _initialized = false;
    _migratedLegacyTimes = false;
    await _save();
  }

  /// Discard in-memory state and re-read storage — the singleton equivalent
  /// of a fresh app start, so a test can prove rows were persisted.
  @visibleForTesting
  Future<void> reloadFromStorage() async {
    _reminders = [];
    _pendingServerDeletes = [];
    _nextId = 1;
    _initialized = false;
    _migratedLegacyTimes = false;
    await initialize();
  }
}
