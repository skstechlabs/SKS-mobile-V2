import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../core/repositories/reminder_repository.dart';
import '../../core/services/localization_service.dart';
import '../../core/services/reminder_notification_service.dart';
import '../../core/services/reminder_storage_service.dart';
import '../../core/theme/content_screens_theme_helpers.dart';
import '../../core/theme/design_tokens.dart';
import '../../core/utils/api_error_message.dart';
import '../../core/widgets/auth_guard.dart';
import 'widgets/preset_reminder_card.dart';
import '../../core/widgets/bottom_chrome.dart';

/// The leading status icon for a reminder row (task 31.5, Requirement
/// 13.6: "communicate every status conveyed by color ... using an
/// additional text label or icon cue, not color alone").
///
/// Before this fix, an active/inactive reminder row was distinguished only
/// by color (an orange-vs-grey icon tint and a black-vs-grey title) — the
/// icon shape (`Icons.alarm`) never changed, so a user who cannot
/// distinguish the two colors had no way to tell an enabled reminder from
/// a disabled one from the icon alone. Returning a different icon *shape*
/// per status gives a non-color cue; the existing color tint is kept as a
/// reinforcing cue alongside it, not removed.
///
/// Exposed as a top-level function (rather than inlined in `build`) so it
/// can be unit-tested directly without depending on this screen's
/// network-backed reminder loading.
IconData reminderStatusIcon(bool isActive) =>
    isActive ? Icons.alarm : Icons.alarm_off;

/// Resolves a reminder row's title/time text color.
///
/// The row's title used to be a literal `Colors.black`/`Colors.grey` and
/// its time/days line a literal `Colors.black87`/`Colors.grey`, both tuned
/// for a light card only, so an active reminder's text rendered as
/// near-invisible black-on-dark in dark mode. The brightness branch that
/// replaced them is gone too: an active row is `onSurface` and an inactive
/// one `onSurfaceMuted` in BOTH palettes, so the pair moves with the card
/// it sits on instead of being chosen here.
Color reminderRowTextColor(BuildContext context, bool isActive) {
  final AppColorTokens colors = DesignTokens.of(context).colors;
  return isActive ? colors.onSurface : colors.onSurfaceMuted;
}

/// Daily Reminders.
///
/// Local-first: the list and the OS notification schedule come from
/// [ReminderStorageService] through [ReminderRepository], so the screen works
/// in full even though every `/api/reminders` call is rejected with
/// 401 INVALID_TOKEN. Cloud sync is best-effort and its failures are never
/// rendered as backend text — see `lib/core/utils/api_error_message.dart`.
class RemindersScreen extends StatefulWidget {
  const RemindersScreen({super.key, this.repository});

  /// Injectable for tests; defaults to a repository over the app singletons.
  final ReminderRepository? repository;

  @override
  State<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends State<RemindersScreen> {
  late final ReminderRepository _repository =
      widget.repository ?? ReminderRepository();
  final _notificationService = ReminderNotificationService();

  List<Map<String, dynamic>> _presets = [];
  List<Map<String, dynamic>> _reminders = [];
  bool _isLoading = true;

  /// Set when cloud sync reports an expired/rejected session. The feature
  /// still works, so this is a dismissible notice and not an error.
  bool _showDeviceOnlyNotice = false;

  @override
  void initState() {
    super.initState();
    _initializeNotifications();
    _loadReminders();
  }

  Future<void> _initializeNotifications() async {
    try {
      await _notificationService.initialize();
      await _notificationService.requestPermissions();
    } catch (e) {
      // Notification setup never blocks the list — reminders are stored
      // locally either way.
      debugPrint('⚠️ Reminder notification setup failed: $e');
    }
  }

  /// Local rows first (instant, cannot fail on auth), then a best-effort
  /// cloud refresh whose failure leaves the list exactly as it is.
  Future<void> _loadReminders() async {
    debugPrint('🔄 Loading reminders...');

    await _repository.loadLocal();
    if (!mounted) return;
    _applyRows(markLoaded: true);

    final sync = await _repository.syncFromServer();
    if (!mounted) return;
    _applyRows();
    _reportSync(sync);
  }

  /// Force refresh (called by pull-to-refresh)
  Future<void> _forceRefreshReminders() async {
    debugPrint('🔄 Force refreshing reminders...');
    final sync = await _repository.syncFromServer();
    if (!mounted) return;
    _applyRows();
    _reportSync(sync);
  }

  void _applyRows({bool markLoaded = false}) {
    setState(() {
      _presets = _repository.presets;
      _reminders = _repository.customReminders;
      if (markLoaded) _isLoading = false;
    });
  }

  /// Cloud sync outcome. Never an error dialog: the reminders are already on
  /// the device and the OS notifications are already scheduled.
  void _reportSync(ReminderSync sync) {
    switch (sync.status) {
      case SyncStatus.ok:
        return;
      case SyncStatus.unauthenticated:
        setState(() => _showDeviceOnlyNotice = true);
        return;
      case SyncStatus.offline:
      case SyncStatus.serverError:
        debugPrint('ℹ️ Reminder cloud sync unavailable '
            '(${sync.status}, ${apiErrorMessageKey(sync.response)}) — '
            'reminders remain on this device');
        return;
    }
  }

  /// Shown when a local mutation found nothing to change (for example the row
  /// was removed from another screen). There is no server response behind
  /// this, so it is the generic localized message — a failed cloud sync is
  /// reported by [_reportSync] instead, and never as backend text.
  void _showLocalFailure() {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: _snackContent(
          Icons.error_outline,
          DesignTokens.of(context).colors.error,
          context.tr('error_unknown'),
        ),
      ),
    );
  }

  /// A snackbar's content row.
  ///
  /// The screen's snackbars used to paint their own `Colors.red`/
  /// `Colors.green` plate, which left the themed `snackBarTheme` content
  /// color (`onSurface`) sitting on a saturated fill. They now take the
  /// themed plate and carry their severity in a leading [icon] tinted with
  /// the matching status token, which is a non-color cue as well as a
  /// token one.
  Widget _snackContent(IconData icon, Color tint, String message) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 20, color: tint),
        const SizedBox(width: 10),
        Expanded(child: Text(message)),
      ],
    );
  }

  Future<void> _toggleReminder(int id) async {
    if (!mounted) return;

    final mutation = await _repository.toggle(id);
    if (!mounted) return;

    if (mutation.reminder == null) {
      _showLocalFailure();
      return;
    }

    _applyRows();

    final newStatus = mutation.reminder!['isActive'] == true;
    // Requirement 13.10: no custom `SemanticsService.sendAnnouncement`
    // call is added here — Flutter's `SnackBar` already wraps its
    // content in `Semantics(liveRegion: true)` (see
    // `package:flutter/src/material/snack_bar.dart`), which causes
    // assistive technology to announce this message the moment it
    // becomes visible, satisfying 13.10 without a duplicate manual
    // announcement (task 31.5 audit finding).
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: _snackContent(
          newStatus ? Icons.alarm_on : Icons.alarm_off,
          DesignTokens.of(context).colors.success,
          context.tr(newStatus ? 'reminder_enabled' : 'reminder_disabled'),
        ),
        duration: const Duration(seconds: 2),
      ),
    );

    final sync = await mutation.sync;
    if (!mounted) return;
    _reportSync(sync);
  }

  Future<void> _deleteReminder(int id) async {
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Text(context.tr('delete_reminder')),
        content: Text(context.tr('delete_reminder_confirmation')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.tr('cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(
              foregroundColor: DesignTokens.of(context).colors.error,
            ),
            child: Text(context.tr('delete')),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    final mutation = await _repository.delete(id);
    if (!mounted) return;

    if (mutation.reminder == null) {
      _showLocalFailure();
      return;
    }

    _applyRows();

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: _snackContent(
          Icons.delete_outline,
          DesignTokens.of(context).colors.success,
          context.tr('reminder_deleted'),
        ),
        duration: const Duration(seconds: 2),
      ),
    );

    final sync = await mutation.sync;
    if (!mounted) return;
    _reportSync(sync);
  }

  String _formatDays(List<dynamic> days) {
    const dayNames = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
    if (days.length == 7) return 'Every day';
    return days.map((d) => dayNames[d as int]).join(', ');
  }

  /// Format a stored wall-clock time ("HH:MM" or "HH:MM:SS") for display.
  ///
  /// Rows always arrive as wall clock — `ReminderStorageService.toWallClock`
  /// converts any server ISO instant at the storage boundary.
  String _formatTime(String? timeStr) {
    if (timeStr == null || timeStr.isEmpty) return '';
    try {
      final parts = timeStr.split(':');
      if (parts.length >= 2) {
        final h = int.tryParse(parts[0]) ?? 0;
        final m = int.tryParse(parts[1]) ?? 0;
        final period = h >= 12 ? 'PM' : 'AM';
        final displayH = h == 0 ? 12 : (h > 12 ? h - 12 : h);
        return '${displayH.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')} $period';
      }
    } catch (_) {}
    return timeStr;
  }

  @override
  Widget build(BuildContext context) {
    return AuthGuard(
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            tooltip: context.tr('back'),
            onPressed: () => context.pop(),
          ),
          title: Text(context.tr('reminders')),
          actions: [
            IconButton(
              icon: const Icon(Icons.add),
              tooltip: context.tr('add_reminder'),
              onPressed: () async {
                await context.push('/reminders/add');
                _loadReminders();
              },
            ),
          ],
        ),
        // A prominent, labelled button: the app-bar "+" alone was too easy to
        // miss. Same navigation as the app-bar action.
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () async {
            await context.push('/reminders/add');
            _loadReminders();
          },
          backgroundColor: DesignTokens.of(context).colors.accentFill,
          foregroundColor: DesignTokens.of(context).colors.onAccent,
          icon: const Icon(Icons.add),
          label: Text(
            context.tr('add_reminder'),
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
        body: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: _forceRefreshReminders,
                child: ListView(
                  padding: const EdgeInsets.all(16)
                      // Extra 80 keeps the last card clear of the floating button.
                      .copyWith(bottom: 96 + bottomContentInset(context)),
                  children: [
                    if (_showDeviceOnlyNotice) _buildDeviceOnlyNotice(),
                    for (final preset in _presets) _buildPresetCard(preset),
                    if (_reminders.isEmpty)
                      _buildEmptyState()
                    else
                      for (final reminder in _reminders)
                        _buildReminderCard(reminder),
                  ],
                ),
              ),
      ),
    );
  }

  /// Cloud sync is unavailable but the feature is not: a neutral, dismissible
  /// notice with a login shortcut, never a red error.
  Widget _buildDeviceOnlyNotice() {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      decoration: BoxDecoration(
        color: colors.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.primary.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.cloud_off, color: colors.primary, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.tr('reminders_saved_on_device'),
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.4,
                    color: contentTextSecondary(context),
                  ),
                ),
                TextButton(
                  onPressed: () => context.push('/login'),
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(0, 36),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(context.tr('login')),
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close, size: 18),
            tooltip: context.tr('got_it'),
            onPressed: () => setState(() => _showDeviceOnlyNotice = false),
          ),
        ],
      ),
    );
  }

  /// One of the two built-in reminders, identified by its stored `presetKey`
  /// rather than by its (localized, editable) title text.
  Widget _buildPresetCard(Map<String, dynamic> preset) {
    final presetKey = preset['presetKey'] as String;
    final isMorning =
        presetKey == ReminderStorageService.presetMorningMeditation;
    final id = preset['id'] as int;

    return PresetReminderCard(
      title: context.tr(presetKey),
      description:
          '${_formatTime(preset['reminderTime'] as String?)} • ${_formatDays(preset['daysOfWeek'] as List)}',
      icon: isMorning ? Icons.wb_sunny : Icons.nightlight_round,
      // The two presets were told apart by a raw orange/indigo pair. They
      // keep two distinguishable hues, now from the brand roles that are
      // legible as text and as a tint in both palettes.
      color: isMorning
          ? DesignTokens.of(context).colors.secondaryText
          : DesignTokens.of(context).colors.accentText,
      isActive: preset['isActive'] as bool,
      onToggle: () => _toggleReminder(id),
      onConfigure: () async {
        await context.push('/reminders/edit/$id');
        _loadReminders();
      },
    );
  }

  Widget _buildEmptyState() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.alarm_off,
              size: 64,
              color: DesignTokens.of(context).colors.unselectedIconColor),
          const SizedBox(height: 16),
          Text(
            context.tr('no_reminders_yet'),
            style:
                TextStyle(fontSize: 18, color: contentTextSecondary(context)),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            context.tr('tap_to_create_reminder'),
            style: TextStyle(color: contentTextSecondary(context)),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildReminderCard(Map<String, dynamic> reminder) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    final isActive = reminder['isActive'] as bool;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        leading: Icon(
          reminderStatusIcon(isActive),
          color: isActive ? colors.primary : colors.unselectedIconColor,
        ),
        title: Text(
          reminder['title'] as String,
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: reminderRowTextColor(context, isActive),
          ),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 4),
            Text(
              '${_formatTime(reminder['reminderTime'] as String?)} • ${_formatDays(reminder['daysOfWeek'] as List)}',
              style: TextStyle(
                color: reminderRowTextColor(context, isActive),
              ),
            ),
            if (reminder['message'] != null &&
                (reminder['message'] as String).isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  reminder['message'] as String,
                  style: TextStyle(
                    fontSize: 12,
                    color: contentTextSecondary(context),
                  ),
                ),
              ),
          ],
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Switch(
              value: isActive,
              onChanged: (value) => _toggleReminder(reminder['id'] as int),
            ),
            PopupMenuButton(
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: 'edit',
                  child: Row(
                    children: [
                      const Icon(Icons.edit, size: 20),
                      const SizedBox(width: 8),
                      Flexible(child: Text(context.tr('edit'))),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'delete',
                  child: Row(
                    children: [
                      Icon(Icons.delete, size: 20, color: colors.error),
                      const SizedBox(width: 8),
                      Flexible(
                          child: Text(context.tr('delete'),
                              style: TextStyle(color: colors.error))),
                    ],
                  ),
                ),
              ],
              onSelected: (value) async {
                if (value == 'edit') {
                  await context.push('/reminders/edit/${reminder['id']}');
                  _loadReminders();
                } else if (value == 'delete') {
                  _deleteReminder(reminder['id'] as int);
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}
