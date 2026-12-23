import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:just_audio/just_audio.dart';
import 'package:go_router/go_router.dart';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import '../../core/theme/design_tokens.dart';
import '../../core/icons/icon_system.dart';
import '../../core/repositories/reminder_repository.dart';
import '../../core/services/localization_service.dart';
import '../../core/widgets/bottom_chrome.dart';
import '../../core/widgets/press_scale.dart';

// ── Theme-aware color helpers (Checkpoint 32, Requirement 14.7) ───────────
//
// Mirrors the pattern already used by `home_page.dart`/`all_songs_page
// .dart`/`wallpaper_settings_page.dart`. `_surface` replaces this page's
// literal `AppTheme.white`/`Colors.white` card backgrounds with
// `DesignTokens.of(context).colors.surface` — `AppColorTokens.light
// .surface` is `AppTheme.cardSurface` (`0xFFFFFFFF`), i.e. exactly
// `AppTheme.white`/`Colors.white`, so this is a no-op in light mode while
// resolving to the dark palette's real surface color in dark mode.
// `_appTextPrimary`/`_appTextSecondary` cover the `AppTheme.textPrimary`/
// `textSecondary` literals, which have no corresponding `DesignTokens`
// color-role field.
Color _surface(BuildContext context) => DesignTokens.of(context).colors.surface;

Color _appTextPrimary(BuildContext context) =>
    DesignTokens.of(context).colors.onSurface;

Color _appTextSecondary(BuildContext context) =>
    DesignTokens.of(context).colors.onSurfaceMuted;

/// What a [_RingtoneSettingsPageState._snack] message is reporting. The
/// severity picks both the leading icon and its status token, so no call
/// site names a color.
enum _SnackSeverity { success, warning, error }

class RingtoneSettingsPage extends StatefulWidget {
  const RingtoneSettingsPage({super.key});

  @override
  State<RingtoneSettingsPage> createState() => _RingtoneSettingsPageState();
}

class _RingtoneSettingsPageState extends State<RingtoneSettingsPage>
    with WidgetsBindingObserver {
  final AudioPlayer _audioPlayer = AudioPlayer();
  bool _isPlaying = false;
  String? _loadingType; // which card is currently loading

  // Current enabled state for each type
  bool _ringtoneEnabled = false;
  bool _appNotificationEnabled = false;

  // Pending action to retry after returning from system settings
  String? _pendingType;

  static const _channel = MethodChannel('app.sivakundalini.org/ringtone');

  // ── Lifecycle ──────────────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkAllStates();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _audioPlayer.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Always refresh states when returning to app (e.g. from system settings)
      _checkAllStates();
      // If user went to settings for a pending action, retry it
      if (_pendingType != null) {
        final type = _pendingType!;
        _pendingType = null;
        Future.delayed(const Duration(milliseconds: 600), () => _set(type));
      }
    }
  }

  // ── State checks ───────────────────────────────────────────────────────────

  Future<void> _checkAllStates() async {
    try {
      final appNotificationEnabled = await _channel
              .invokeMethod<bool>('checkAppNotification')
              .catchError((_) => false) ??
          false;

      bool ringtoneEnabled = false;
      if (Platform.isAndroid) {
        ringtoneEnabled = await _channel
                .invokeMethod<bool>('checkRingtone')
                .catchError((_) => false) ??
            false;
      }

      if (mounted) {
        setState(() {
          _ringtoneEnabled = ringtoneEnabled;
          _appNotificationEnabled = appNotificationEnabled;
        });
      }
    } catch (e) {
      debugPrint('checkAllStates error: $e');
    }
  }

  /// Reminder alarms bake in their sound/channel when scheduled, so re-apply
  /// them after the app notification sound is switched on or off.
  Future<void> _rescheduleReminders() async {
    try {
      await ReminderRepository().rescheduleAllFromStorage();
    } catch (e) {
      debugPrint('rescheduleReminders error: $e');
    }
  }

  // ── Preview ────────────────────────────────────────────────────────────────

  Future<void> _togglePreview() async {
    try {
      if (_isPlaying) {
        await _audioPlayer.stop();
        if (mounted) setState(() => _isPlaying = false);
        return;
      }
      if (mounted) setState(() => _isPlaying = true);
      await _audioPlayer.setAudioSource(
          AudioSource.asset('assets/audio/Sivoham_ringtone.mp3'));
      await _audioPlayer.play();
      _audioPlayer.playerStateStream.listen((s) {
        if (s.processingState == ProcessingState.completed && mounted) {
          setState(() => _isPlaying = false);
        }
      });
    } catch (e) {
      if (mounted) setState(() => _isPlaying = false);
      _snack(_t('ringtone_preview_failed'), _SnackSeverity.warning);
    }
  }

  // ── Copy asset to external storage ────────────────────────────────────────

  Future<File> _copyAsset() async {
    final data = await rootBundle.load('assets/audio/Sivoham_ringtone.mp3');
    final dir = await getExternalStorageDirectory();
    final file = File('${dir!.path}/Sivoham_ringtone.mp3');
    await file.writeAsBytes(data.buffer.asUint8List());
    return file;
  }

  // ── Set a sound type ───────────────────────────────────────────────────────

  Future<void> _set(String type) async {
    if (_loadingType != null) return; // already busy

    if (!Platform.isAndroid) {
      if (type == 'ringtone') {
        // iOS has no API for apps to set the system ringtone — show
        // honest guidance instead of touching the native channel.
        _showIOSRingtoneGuidanceDialog();
        return;
      }
      if (type == 'appNotification') {
        bool hasPermission = false;
        try {
          hasPermission =
              await _channel.invokeMethod<bool>('checkNotificationPermission') ??
                  false;
        } catch (_) {}

        if (!hasPermission) {
          // Store pending action BEFORE opening settings dialog
          _pendingType = 'appNotification';
          _showPermissionDialog(type);
          return;
        }

        await _executeSet(type);
      }
      return;
    }

    // Android branches below — unchanged from today.
    // App notification doesn't need WRITE_SETTINGS
    if (type != 'appNotification') {
      bool hasPermission = false;
      try {
        hasPermission =
            await _channel.invokeMethod<bool>('checkPermission') ?? false;
      } catch (_) {}

      if (!hasPermission) {
        // Store pending action BEFORE opening settings dialog
        _pendingType = type;
        _showPermissionDialog(type);
        return;
      }
    }

    await _executeSet(type);
  }

  // ── iOS ringtone guidance dialog ───────────────────────────────────────
  // iOS has no public API for an app to set the system phone ringtone, so
  // instead of attempting (and silently failing) a native call, explain
  // the OS limitation and point to the manual Settings path. There is no
  // permission to grant here, so unlike `_showPermissionDialog` this has
  // no "Open Settings" deep-link — just a single dismiss action.

  void _showIOSRingtoneGuidanceDialog() {
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Icon(Icons.info_outline,
                color: DesignTokens.of(dialogContext).colors.primary),
            const SizedBox(width: 10),
            Flexible(child: Text(context.tr('not_available_on_ios'))),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.tr('ringtone_ios_guidance_intro'),
              style: const TextStyle(fontSize: 14, height: 1.5),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: DesignTokens.of(dialogContext)
                    .colors
                    .primary
                    .withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(context.tr('ringtone_steps_heading'),
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 13)),
                  const SizedBox(height: 4),
                  Text(context.tr('ringtone_ios_guidance_step_1'),
                      style: const TextStyle(fontSize: 13)),
                  Text(context.tr('ringtone_ios_guidance_step_2'),
                      style: const TextStyle(fontSize: 13)),
                  Text(context.tr('ringtone_ios_guidance_step_3'),
                      style: const TextStyle(fontSize: 13)),
                ],
              ),
            ),
          ],
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            style: ElevatedButton.styleFrom(
              backgroundColor:
                  DesignTokens.of(dialogContext).colors.accentFill,
              foregroundColor: DesignTokens.of(dialogContext).colors.onAccent,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8)),
            ),
            child: Text(context.tr('got_it')),
          ),
        ],
      ),
    );
  }

  Future<void> _executeSet(String type) async {
    final methodMap = {
      'ringtone': 'setRingtone',
      'appNotification': 'setAppNotification',
    };

    if (mounted) setState(() => _loadingType = type);
    try {
      final file = await _copyAsset();
      final ok = await _channel.invokeMethod<bool>(methodMap[type]!, {
            'path': file.path,
            'title': 'Sivoham',
          }) ??
          false;

      if (ok) {
        await _checkAllStates();
        if (type == 'appNotification') await _rescheduleReminders();
        _snack(_t('ringtone_set_successfully'), _SnackSeverity.success);
      } else {
        _snack(_t('ringtone_set_failed'), _SnackSeverity.error);
      }
    } catch (e) {
      _snack(_t('ringtone_error_message').replaceAll('{error}', '$e'), _SnackSeverity.error);
    } finally {
      if (mounted) setState(() => _loadingType = null);
    }
  }

  // ── Disable / reset a sound type ──────────────────────────────────────────

  Future<void> _disable(String type) async {
    // iOS can only reset the app notification sound (no system ringtone).
    if (!Platform.isAndroid && type == 'ringtone') return;

    if (type != 'appNotification') {
      bool hasPermission = false;
      try {
        hasPermission =
            await _channel.invokeMethod<bool>('checkPermission') ?? false;
      } catch (_) {}
      if (!hasPermission) {
        _pendingType = null; // no pending action for disable
        _showPermissionDialog(type);
        return;
      }
    }

    final methodMap = {
      'ringtone': 'resetRingtone',
      'appNotification': 'resetAppNotification',
    };

    if (mounted) setState(() => _loadingType = type);
    try {
      final ok = await _channel.invokeMethod<bool>(methodMap[type]!) ?? false;
      if (ok) {
        await _checkAllStates();
        if (type == 'appNotification') await _rescheduleReminders();
        _snack(_t('ringtone_reset_done'), _SnackSeverity.warning);
      } else {
        _snack(_t('ringtone_reset_failed'), _SnackSeverity.error);
      }
    } catch (e) {
      _snack(_t('ringtone_error_message').replaceAll('{error}', '$e'), _SnackSeverity.error);
    } finally {
      if (mounted) setState(() => _loadingType = null);
    }
  }

  // ── Permission dialog ──────────────────────────────────────────────────────
  // Key fix: use a local BuildContext from the dialog builder, and use
  // Navigator.of(dialogContext) to pop — avoids navigating the main route.

  void _showPermissionDialog(String type) {
    final names = {
      'ringtone': context.tr('ringtone_sound_name_phone'),
      'appNotification': context.tr('ringtone_sound_name_app'),
    };

    showDialog(
      context: context,
      barrierDismissible: false, // prevent accidental dismiss
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Icon(Icons.settings,
                color: DesignTokens.of(dialogContext).colors.primary),
            const SizedBox(width: 10),
            Flexible(child: Text(context.tr('permission_required'))),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.tr('ringtone_permission_intro').replaceAll('{sound}',
                  names[type] ?? context.tr('ringtone_sound_name_app')),
              style: const TextStyle(fontSize: 14, height: 1.5),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: DesignTokens.of(dialogContext)
                    .colors
                    .primary
                    .withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Platform.isAndroid
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(context.tr('ringtone_steps_heading'),
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 13)),
                        const SizedBox(height: 4),
                        Text(context.tr('ringtone_permission_step_1'),
                            style: const TextStyle(fontSize: 13)),
                        Text(context.tr('ringtone_permission_android_step_2'),
                            style: const TextStyle(fontSize: 13)),
                        Text(context.tr('ringtone_permission_android_step_3'),
                            style: const TextStyle(fontSize: 13)),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(context.tr('ringtone_steps_heading'),
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 13)),
                        const SizedBox(height: 4),
                        Text(context.tr('ringtone_permission_step_1'),
                            style: const TextStyle(fontSize: 13)),
                        Text(context.tr('ringtone_permission_ios_step_2'),
                            style: const TextStyle(fontSize: 13)),
                        Text(context.tr('ringtone_permission_ios_step_3'),
                            style: const TextStyle(fontSize: 13)),
                      ],
                    ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              _pendingType = null; // cancel pending
              Navigator.of(dialogContext).pop();
            },
            child: Text(context.tr('cancel')),
          ),
          ElevatedButton.icon(
            onPressed: () async {
              // Close dialog first, THEN open settings
              Navigator.of(dialogContext).pop();
              try {
                await _channel.invokeMethod('openSettings');
              } catch (e) {
                debugPrint('openSettings error: $e');
              }
              // didChangeAppLifecycleState(resumed) will retry _pendingType
            },
            icon: const Icon(Icons.open_in_new, size: 16),
            label: Text(context.tr('open_settings')),
            style: ElevatedButton.styleFrom(
              backgroundColor:
                  DesignTokens.of(dialogContext).colors.accentFill,
              foregroundColor: DesignTokens.of(dialogContext).colors.onAccent,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8)),
            ),
          ),
        ],
      ),
    );
  }

  // ── Confirm disable dialog ─────────────────────────────────────────────────

  void _confirmDisable(String type, String title, Color color) {
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Icon(Icons.music_off, color: color, size: 24),
            const SizedBox(width: 10),
            Flexible(child: Text(context.tr('disable_sivoham_title'))),
          ],
        ),
        content: Text(
          context
              .tr('ringtone_reset_confirm')
              .replaceAll('{title}', title),
          style: const TextStyle(fontSize: 14, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(context.tr('cancel')),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.of(dialogContext).pop();
              _disable(type);
            },
            style: ElevatedButton.styleFrom(
              // A destructive fill: `onAccent` is the contract's
              // plate-foreground, near-black in dark and white in light,
              // so it clears 4.5:1 on `error` in both palettes.
              backgroundColor: DesignTokens.of(dialogContext).colors.error,
              foregroundColor: DesignTokens.of(dialogContext).colors.onAccent,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8)),
            ),
            child: Text(context.tr('disable')),
          ),
        ],
      ),
    );
  }

  // ── Snackbar ───────────────────────────────────────────────────────────────

  /// Looks a key up without a [BuildContext], so it is safe after an
  /// `await`.
  String _t(String key) => LocalizationService().translate(key);

  /// Shows [msg] on the themed snackbar plate.
  ///
  /// These snackbars used to paint their own orange/green/red
  /// `backgroundColor` under the themed `snackBarTheme` content color,
  /// which left dark-on-saturated text in light mode and a bright bar in
  /// dark mode. The plate now comes from the theme and the severity is
  /// carried by the leading [icon], tinted with its status token — a
  /// non-color cue as well as a token one.
  void _snack(String msg, _SnackSeverity severity) {
    if (!mounted) return;
    final AppColorTokens colors = DesignTokens.of(context).colors;
    final IconData icon;
    final Color tint;
    switch (severity) {
      case _SnackSeverity.success:
        icon = Icons.check_circle_outline;
        tint = colors.success;
      case _SnackSeverity.warning:
        icon = Icons.warning_amber_rounded;
        tint = colors.warning;
      case _SnackSeverity.error:
        icon = Icons.error_outline;
        tint = colors.error;
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 20, color: tint),
          const SizedBox(width: 10),
          Expanded(child: Text(msg)),
        ],
      ),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      duration: const Duration(seconds: 3),
    ));
  }

  // ── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Scaffold(
      backgroundColor: _surface(context),
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: context.tr('back'),
          onPressed: () => context.pop(),
        ),
        title: Text(context.tr('sivoham_ringtone_page_title')),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: SingleChildScrollView(
            // Task 30.9 (Requirement 12.7): the page's trailing 40lp gap
            // clears the iOS home indicator but not Android's 3-button
            // navigation bar, so the real inset is added on top of it.
            padding: EdgeInsets.only(bottom: bottomContentInset(context)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ── Header card ──────────────────────────────────────────────
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.all(20),
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: colors.accentGradientStops,
                    ),
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: [
                      BoxShadow(
                        color: colors.shadowColor,
                        blurRadius: 20,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Column(
                    children: [
                      Container(
                        width: 80,
                        height: 80,
                        decoration: BoxDecoration(
                          color: colors.onAccent.withValues(alpha: 0.2),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(Icons.music_note,
                            color: colors.onAccent, size: 40),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        context.tr('sivoham_ringtone_page_title'),
                        style: TextStyle(
                            color: colors.onAccent,
                            fontSize: 24,
                            fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        context.tr('sacred_mantra_device'),
                        style: TextStyle(color: colors.onAccent, fontSize: 14),
                      ),
                      const SizedBox(height: 20),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed:
                              _loadingType != null ? null : _togglePreview,
                          icon:
                              Icon(_isPlaying ? Icons.stop : Icons.play_arrow),
                          label: Text(_isPlaying
                              ? context.tr('stop_preview')
                              : context.tr('play_preview')),
                          style: ElevatedButton.styleFrom(
                            // A surface plate sitting ON the accent card,
                            // with the accent as its label.
                            backgroundColor: colors.surface,
                            foregroundColor: colors.accentText,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 24, vertical: 12),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // ── Active summary banner ────────────────────────────────────
                _buildActiveSummary(),

                // ── Section title ────────────────────────────────────────────
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.tr('set_device_sound'),
                        style: Theme.of(context)
                            .textTheme
                            .headlineMedium
                            ?.copyWith(
                                fontSize: 20, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        context.tr('choose_sacred_sound'),
                        style: Theme.of(context)
                            .textTheme
                            .bodyMedium
                            ?.copyWith(color: _appTextSecondary(context)),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 12),

                // ── Sound type cards ─────────────────────────────────────────
                _buildCard(
                  icon: Icons.phone_in_talk,
                  iconId: 'settings.phone-ringtone',
                  title: context.tr('phone_ringtone'),
                  description: context.tr('set_default_ringtone'),
                  // The two cards were told apart by a raw blue/purple
                  // pair. They keep two distinguishable hues, now from the
                  // brand roles, each of which carries `onAccent` as its
                  // plate foreground.
                  color: colors.accentFill,
                  type: 'ringtone',
                  isEnabled: _ringtoneEnabled,
                  isAvailableOnPlatform: Platform.isAndroid,
                  index: 0,
                ),
                _buildCard(
                  icon: Icons.notifications,
                  iconId: 'action.notification-bell',
                  title: context.tr('app_notification_sound'),
                  description: context.tr('set_app_notification_only'),
                  color: colors.secondaryText,
                  type: 'appNotification',
                  isEnabled: _appNotificationEnabled,
                  isRecommended: true,
                  index: 1,
                ),

                // ── Info note ────────────────────────────────────────────────
                Container(
                  margin: const EdgeInsets.all(20),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    // Informational, not a status: the elevated surface
                    // step with the palette's own divider around it.
                    color: colors.surfaceElevated,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: colors.divider),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.info_outline,
                          color: colors.primary, size: 20),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          context.tr('ringtone_help_tip'),
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(
                                  color: colors.onSurface, height: 1.4),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 40),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ── Active summary banner ──────────────────────────────────────────────────

  Widget _buildActiveSummary() {
    final activeCount = [
      _ringtoneEnabled,
      _appNotificationEnabled,
    ].where((e) => e).length;

    if (activeCount == 0) return const SizedBox.shrink();

    final activeNames = <String>[];
    if (_ringtoneEnabled) activeNames.add(context.tr('ringtone_active_name_ringtone'));
    if (_appNotificationEnabled) activeNames.add(context.tr('ringtone_active_name_app'));

    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: colors.success.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.success.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(Icons.check_circle, color: colors.success, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              context
                  .tr('ringtone_active_summary')
                  .replaceAll('{names}', activeNames.join(', ')),
              style: TextStyle(
                color: colors.success,
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Card widget ────────────────────────────────────────────────────────────

  Widget _buildCard({
    required IconData icon,
    AppIconId? iconId,
    required String title,
    required String description,
    required Color color,
    required String type,
    required bool isEnabled,
    bool isRecommended = false,
    bool isAvailableOnPlatform = true,
    int index = 0,
  }) {
    final isLoading = _loadingType == type;

    return _buildCardContent(
      icon: icon,
      iconId: iconId,
      title: title,
      description: description,
      color: color,
      type: type,
      isEnabled: isEnabled,
      isRecommended: isRecommended,
      isLoading: isLoading,
      isAvailableOnPlatform: isAvailableOnPlatform,
    )
        // Card-appearance entrance: fade + slide-in, staggered per card
        // (Requirement 8.1 — card appearances; 8.2 — ≤600ms per animation).
        //
        // Task 29.6 (Requirement 8.7): non-essential, so while
        // reduce-motion is enabled both the delay and duration collapse to
        // zero — the card appears in its final state immediately instead
        // of fading/sliding in.
        .animate()
        .fadeIn(
            delay: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : (80 * index).ms,
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : 300.ms)
        .slideY(
            begin: 0.1,
            end: 0,
            delay: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : (80 * index).ms,
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : 300.ms,
            curve: Curves.easeOut);
  }

  Widget _buildCardContent({
    required IconData icon,
    AppIconId? iconId,
    required String title,
    required String description,
    required Color color,
    required String type,
    required bool isEnabled,
    required bool isRecommended,
    required bool isLoading,
    bool isAvailableOnPlatform = true,
  }) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      decoration: BoxDecoration(
        color: isEnabled ? color.withValues(alpha: 0.06) : _surface(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isEnabled ? color : colors.divider,
          width: isEnabled ? 1.5 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: colors.shadowColor,
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            // Icon
            iconId != null
                ? SizedBox(
                    width: 56,
                    height: 56,
                    child: Center(child: AppIcon(iconId, size: 56)),
                  )
                : Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: isEnabled ? 0.18 : 0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(icon, color: color, size: 24),
                  ),
            const SizedBox(width: 14),

            // Text
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 15,
                            color: isEnabled ? color : _appTextPrimary(context),
                          ),
                        ),
                      ),
                      if (isRecommended && !isEnabled)
                        // Capped so a long translation cannot push the card
                        // title out of the row.
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 80),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: color.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              context.tr('ringtone_recommended_badge'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  color: color,
                                  fontSize: 8,
                                  fontWeight: FontWeight.bold),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  // Caption role (`textTheme.bodySmall`, 12/normal) —
                  // sourced from the typography scale (Requirement 7.4)
                  // instead of a duplicated literal.
                  Text(
                    isEnabled
                        ? context.tr('ringtone_sivoham_active')
                        : description,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: isEnabled ? color : _appTextSecondary(context),
                          fontWeight:
                              isEnabled ? FontWeight.w500 : FontWeight.normal,
                        ),
                  ),
                ],
              ),
            ),

            const SizedBox(width: 12),

            // Action button
            if (isLoading)
              SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2, color: color),
              )
            else if (!isAvailableOnPlatform)
              // Neutral "not available on this platform" info pill — Task
              // 6.5 (Requirement 2.3, Property 3): visually distinct from
              // both the orange SET button and the green ON badge below.
              // Still taps through to `_set(type)` so the iOS ringtone
              // guidance dialog from task 6.3 remains reachable.
              Semantics(
                label: '$title not available on this platform',
                button: true,
                child: PressScale(
                child: GestureDetector(
                  onTap: _loadingType != null ? null : () => _set(type),
                  behavior: HitTestBehavior.opaque,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 7),
                        decoration: BoxDecoration(
                          color: colors.surfaceElevated,
                          borderRadius: BorderRadius.circular(20),
                          // The pill's border is its only edge, so the
                          // user has to be able to see it: `outline`.
                          border: Border.all(color: colors.outline),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.info_outline,
                                color: colors.onSurfaceMuted, size: 16),
                            const SizedBox(width: 5),
                            Text(
                              'N/A',
                              style: TextStyle(
                                color: colors.onSurfaceMuted,
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                ),
              )
            else if (isEnabled)
              // ON badge — tap to disable
              Semantics(
                label: context.tr('ringtone_disable_semantics').replaceAll('{title}', title),
                button: true,
                child: PressScale(
                child: GestureDetector(
                  onTap: () => _confirmDisable(type, title, color),
                  // Task 30.4 (Requirement 12.3): the pill badge below
                  // visually measures well under 48x48lp. `opaque` makes
                  // the enlarged `ConstrainedBox` below (not just the
                  // badge itself) respond to taps, matching the pattern
                  // used for the SET button below.
                  behavior: HitTestBehavior.opaque,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 7),
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(20),
                          border:
                              Border.all(color: color.withValues(alpha: 0.3)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.check_circle, color: color, size: 16),
                            const SizedBox(width: 5),
                            Text(
                              'ON',
                              style: TextStyle(
                                color: color,
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                ),
              )
            else
              // SET button
              Semantics(
                label: context.tr('ringtone_set_semantics').replaceAll('{title}', title),
                button: true,
                child: PressScale(
                child: GestureDetector(
                  onTap: _loadingType != null ? null : () => _set(type),
                  // Task 30.4 (Requirement 12.3): same enlarged-hit-area
                  // pattern as the ON badge above — the visible pill stays
                  // its existing compact size, but the actual tap target
                  // is grown to >=48x48lp via the ConstrainedBox below.
                  behavior: HitTestBehavior.opaque,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 7),
                        decoration: BoxDecoration(
                          color:
                              _loadingType != null ? colors.divider : color,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          'SET',
                          style: TextStyle(
                            color: _loadingType != null
                                ? colors.onSurfaceMuted
                                : colors.onAccent,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
