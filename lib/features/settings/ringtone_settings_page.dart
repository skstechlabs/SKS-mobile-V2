import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:just_audio/just_audio.dart';
import 'package:go_router/go_router.dart';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/design_tokens.dart';
import '../../core/icons/icon_system.dart';
import '../../core/services/localization_service.dart';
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
    Theme.of(context).brightness == Brightness.dark
        ? AppTheme.textPrimaryDark
        : AppTheme.textPrimary;

Color _appTextSecondary(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? AppTheme.textSecondaryDark
        : AppTheme.textSecondary;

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

  static const _channel = MethodChannel('com.spiritual.app/ringtone');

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
      _snack('Could not play preview', Colors.orange);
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
        title: const Row(
          children: [
            Icon(Icons.info_outline, color: AppTheme.saffron),
            SizedBox(width: 10),
            Text('Not Available on iOS'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              "iOS doesn't provide apps a way to set the phone's system "
              'ringtone. You can still set it manually:',
              style: TextStyle(fontSize: 14, height: 1.5),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.saffron.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Steps:',
                      style:
                          TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                  SizedBox(height: 4),
                  Text('1. Open the Settings app',
                      style: TextStyle(fontSize: 13)),
                  Text('2. Go to Sounds & Haptics → Ringtone',
                      style: TextStyle(fontSize: 13)),
                  Text('3. Choose or sync a custom ringtone from there',
                      style: TextStyle(fontSize: 13)),
                ],
              ),
            ),
          ],
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.saffron,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8)),
            ),
            child: const Text('Got it'),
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
        _snack('Sivoham set successfully ✓', Colors.green);
      } else {
        _snack('Failed to set. Please try again.', Colors.red);
      }
    } catch (e) {
      _snack('Error: $e', Colors.red);
    } finally {
      if (mounted) setState(() => _loadingType = null);
    }
  }

  // ── Disable / reset a sound type ──────────────────────────────────────────

  Future<void> _disable(String type) async {
    if (!Platform.isAndroid) return;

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
        _snack('Reset to system default', Colors.orange);
      } else {
        _snack('Failed to reset. Please try again.', Colors.red);
      }
    } catch (e) {
      _snack('Error: $e', Colors.red);
    } finally {
      if (mounted) setState(() => _loadingType = null);
    }
  }

  // ── Permission dialog ──────────────────────────────────────────────────────
  // Key fix: use a local BuildContext from the dialog builder, and use
  // Navigator.of(dialogContext) to pop — avoids navigating the main route.

  void _showPermissionDialog(String type) {
    final names = {
      'ringtone': 'phone ringtone',
      'appNotification': 'app notification sound',
    };

    showDialog(
      context: context,
      barrierDismissible: false, // prevent accidental dismiss
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.settings, color: AppTheme.saffron),
            SizedBox(width: 10),
            Text('Permission Required'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'To set the ${names[type] ?? 'sound'} to Sivoham, '
              'grant "Modify system settings" permission.',
              style: const TextStyle(fontSize: 14, height: 1.5),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.saffron.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Platform.isAndroid
                  ? const Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Steps:',
                            style: TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 13)),
                        SizedBox(height: 4),
                        Text('1. Tap "Open Settings"',
                            style: TextStyle(fontSize: 13)),
                        Text('2. Enable "Allow modifying system settings"',
                            style: TextStyle(fontSize: 13)),
                        Text(
                            '3. Press Back — app will continue automatically',
                            style: TextStyle(fontSize: 13)),
                      ],
                    )
                  : const Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Steps:',
                            style: TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 13)),
                        SizedBox(height: 4),
                        Text('1. Tap "Open Settings"',
                            style: TextStyle(fontSize: 13)),
                        Text('2. Go to Notifications → SKS',
                            style: TextStyle(fontSize: 13)),
                        Text('3. Enable "Allow Notifications"',
                            style: TextStyle(fontSize: 13)),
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
            child: const Text('Cancel'),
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
            label: const Text('Open Settings'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.saffron,
              foregroundColor: Colors.white,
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
            const Text('Disable Sivoham?'),
          ],
        ),
        content: Text(
          'This will reset "$title" back to your device\'s default sound.',
          style: const TextStyle(fontSize: 14, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.of(dialogContext).pop();
              _disable(type);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red.shade400,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8)),
            ),
            child: const Text('Disable'),
          ),
        ],
      ),
    );
  }

  // ── Snackbar ───────────────────────────────────────────────────────────────

  void _snack(String msg, Color color) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: color,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      duration: const Duration(seconds: 3),
    ));
  }

  // ── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _surface(context),
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Back',
          onPressed: () => context.pop(),
        ),
        title: Text(context.tr('sivoham_ringtone_page_title')),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: SingleChildScrollView(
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
                      colors: [
                        AppTheme.saffron,
                        AppTheme.saffron.withValues(alpha: 0.8)
                      ],
                    ),
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: [
                      BoxShadow(
                        color: AppTheme.saffron.withValues(alpha: 0.3),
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
                          color: Colors.white.withValues(alpha: 0.2),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.music_note,
                            color: Colors.white, size: 40),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        context.tr('sivoham_ringtone_page_title'),
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 24,
                            fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        context.tr('sacred_mantra_device'),
                        style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.9),
                            fontSize: 14),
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
                            backgroundColor: AppTheme.cream,
                            foregroundColor: AppTheme.saffron,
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
                  color: Colors.blue,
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
                  color: Colors.purple,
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
                    color: Colors.blue.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                    border:
                        Border.all(color: Colors.blue.withValues(alpha: 0.25)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.info_outline,
                          color: Colors.blue, size: 20),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Tap SET to activate Sivoham for that sound type. '
                          'Tap the ON badge to disable it. '
                          'Some devices require "Modify system settings" permission — '
                          'the app will guide you automatically.',
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(
                                  color: Colors.blue.shade700, height: 1.4),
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
    if (_ringtoneEnabled) activeNames.add('Ringtone');
    if (_appNotificationEnabled) activeNames.add('App Notification');

    return Container(
      margin: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.green.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.green.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          const Icon(Icons.check_circle, color: Colors.green, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Sivoham active for: ${activeNames.join(', ')}',
              style: const TextStyle(
                color: Colors.green,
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
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      decoration: BoxDecoration(
        color: isEnabled ? color.withValues(alpha: 0.06) : _surface(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isEnabled ? color : Colors.grey.shade200,
          width: isEnabled ? 1.5 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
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
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            'RECOMMENDED',
                            style: TextStyle(
                                color: color,
                                fontSize: 8,
                                fontWeight: FontWeight.bold),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  // Caption role (`textTheme.bodySmall`, 12/normal) —
                  // sourced from the typography scale (Requirement 7.4)
                  // instead of a duplicated literal.
                  Text(
                    isEnabled ? '✓ Sivoham is active' : description,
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
                          color: Colors.grey.shade200,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: Colors.grey.shade400),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.info_outline,
                                color: Colors.grey.shade600, size: 16),
                            const SizedBox(width: 5),
                            Text(
                              'N/A',
                              style: TextStyle(
                                color: Colors.grey.shade600,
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
                label: 'Disable $title ringtone',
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
                label: 'Set $title ringtone',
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
                          color: _loadingType != null
                              ? Colors.grey.shade300
                              : color,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          'SET',
                          style: TextStyle(
                            color: _loadingType != null
                                ? Colors.grey.shade600
                                : Colors.white,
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
