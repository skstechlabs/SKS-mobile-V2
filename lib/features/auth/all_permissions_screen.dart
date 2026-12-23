import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:go_router/go_router.dart';
import 'package:onesignal_flutter/onesignal_flutter.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/design_tokens.dart';
import '../../core/services/onesignal_service.dart';
import '../../core/services/api_service.dart';
import 'auth_state.dart';
import 'auth_theme_helpers.dart';
import '../../core/services/localization_service.dart';

/// Key stored in SharedPreferences once the user grants notification permission.
/// This lets us skip the permission screen on subsequent app launches
/// without relying on OneSignal's synchronous .permission getter.
const String _kNotificationPermissionGrantedKey = 'notification_permission_granted';

class AllPermissionsScreen extends StatefulWidget {
  const AllPermissionsScreen({super.key});

  @override
  State<AllPermissionsScreen> createState() => _AllPermissionsScreenState();
}

class _AllPermissionsScreenState extends State<AllPermissionsScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late AnimationController _animController;
  late Animation<double> _fadeAnim;

  bool _isLoading = false;
  final OneSignalService _oneSignal = OneSignalService();
  final ApiService _apiService = ApiService();
  final AuthState _authState = AuthState();

  bool _notificationGranted = false;
  bool _notificationPermanentlyDenied = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    _animController = AnimationController(
      duration: const Duration(milliseconds: 800),
      vsync: this,
    );
    _fadeAnim = Tween<double>(begin: 0, end: 1).animate(
      CurvedAnimation(parent: _animController, curve: Curves.easeIn),
    );
    _animController.forward();

    // Mark the permission screen as "seen" so the splash screen won't
    // redirect here again on subsequent cold restarts (even if not granted).
    SharedPreferences.getInstance().then((prefs) {
      prefs.setBool('notification_permission_seen', true);
    });

    _checkPermissions();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _animController.dispose();
    super.dispose();
  }

  // Re-check when user returns from system settings
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Short delay for OS to sync permission state after returning from Settings
      Future.delayed(const Duration(milliseconds: 500), _checkPermissions);
    }
  }

  Future<void> _checkPermissions() async {
    // Web: skip permission screen
    if (kIsWeb) {
      if (mounted) context.go('/');
      return;
    }

    // Query the OS directly via permission_handler — this is always accurate
    // regardless of OneSignal SDK initialization state.
    // No delay needed: permission_handler calls the OS synchronously.
    final status = await Permission.notification.status;
    final bool granted = status.isGranted;

    if (mounted) {
      setState(() {
        _notificationGranted = granted;
        _notificationPermanentlyDenied = false; // reset; update below if needed
      });
    }

    if (granted) {
      await _persistPermissionGranted();
      await _setupOneSignalUser();
      if (mounted) context.go('/');
      return;
    }

    // Not granted — check if permanently denied (user tapped "Don't ask again")
    if (mounted) {
      setState(() {
        _notificationPermanentlyDenied = status.isPermanentlyDenied;
      });
    }
  }

  /// Persist that notification permission was granted.
  /// This is the source of truth used by the splash screen to skip this screen.
  Future<void> _persistPermissionGranted() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_kNotificationPermissionGrantedKey, true);
      debugPrint('✅ Notification permission flag persisted');
    } catch (e) {
      debugPrint('⚠️ Could not persist permission flag: $e');
    }
  }

  Future<void> _setupOneSignalUser() async {
    try {
      final user = _authState.user;
      if (user != null) {
        // login() links identity; optIn() enables push delivery now that permission is granted
        OneSignal.login(user.uid);
        OneSignal.User.pushSubscription.optIn();
        await _oneSignal.setTags({
          'auth_provider': user.authProvider,
          'has_notifications': 'true',
        });
        debugPrint('✅ OneSignal.login(${user.uid}) + optIn() called after permission granted');

        // Register device with backend so the subscription ID is linked
        // server-side. Fire-and-forget — never block UI on this.
        final apiService = ApiService();
        _oneSignal.registerDeviceWithBackend(user.uid, apiService).catchError((e) {
          debugPrint('⚠️ registerDeviceWithBackend (permission screen) failed: $e');
        });
      }
      // Save to backend
      if (user != null) {
        await _apiService.savePermissions(
          camera: false,
          microphone: false,
          notifications: true,
        ).catchError((_) => <String, dynamic>{'success': false});
      }
    } catch (e) {
      debugPrint('❌ OneSignal setup error: $e');
    }
  }

  Future<void> _requestPermission() async {
    if (!mounted) return;
    setState(() => _isLoading = true);

    try {
      if (_notificationGranted) {
        // Already granted — just go home
        await _persistPermissionGranted();
        await _setupOneSignalUser();
        if (mounted) context.go('/');
        return;
      }

      if (_notificationPermanentlyDenied) {
        setState(() => _isLoading = false);
        _showOpenSettingsDialog();
        return;
      }

      debugPrint('🔔 Requesting notification permission...');
      final granted = await _oneSignal.requestPermission();
      debugPrint('🔔 Result: $granted');

      if (!mounted) return;
      setState(() => _notificationGranted = granted);

      if (granted) {
        await _persistPermissionGranted();
        await _setupOneSignalUser();
        if (mounted) context.go('/');
      } else {
        // Check OS state to distinguish "denied this time" vs "permanently denied"
        final status = await Permission.notification.status;
        if (mounted) {
          setState(() {
            _notificationPermanentlyDenied = status.isPermanentlyDenied;
            _isLoading = false;
          });
        }
        _showPermissionDeniedDialog();
      }
    } catch (e) {
      debugPrint('❌ Permission request error: $e');
      if (mounted) setState(() => _isLoading = false);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _showPermissionDeniedDialog() {
    if (!mounted) return;
    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (_) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Icon(Icons.notifications_off,
                color: DesignTokens.of(context).colors.warning, size: 28),
            const SizedBox(width: 12),
            Expanded(child: Text(context.tr('enable_notifications'))),
          ],
        ),
        content: Text(
          context.tr('allow_notifications_blessings_updates'),
          style: const TextStyle(fontSize: 15, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              _skipPermission();
            },
            child: Text(context.tr('skip_for_now')),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              _requestPermission();
            },
            child: Text(context.tr('allow_notifications')),
          ),
        ],
      ),
    );
  }

  /// Let the user skip the notification permission and go straight to home.
  /// The permission screen will not be shown again until the next app update.
  void _skipPermission() {
    if (!mounted) return;
    // Persist the "seen" flag so splash doesn't redirect here again.
    SharedPreferences.getInstance().then((prefs) {
      prefs.setBool('notification_permission_seen', true);
    });
    context.go('/');
  }

  void _showOpenSettingsDialog() {
    if (!mounted) return;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Icon(Icons.settings,
                color: DesignTokens.of(context).colors.primary, size: 28),
            const SizedBox(width: 12),
            Expanded(child: Text(context.tr('enable_notifications'))),
          ],
        ),
        content: const Text(
          'Notifications are required to receive updates from Gurudev.\n\n'
          'Please go to Settings → App → Notifications and enable them.',
          style: TextStyle(fontSize: 15, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.tr('cancel')),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: DesignTokens.of(context).colors.accentFill,
              foregroundColor: DesignTokens.of(context).colors.onAccent,
            ),
            onPressed: () {
              Navigator.pop(context);
              openAppSettings();
            },
            child: Text(context.tr('open_settings')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _skipPermission();
      },
      child: Scaffold(
        body: Container(
          decoration: BoxDecoration(
            gradient: authBackgroundGradient(context),
          ),
          child: SafeArea(
            child: FadeTransition(
              opacity: _fadeAnim,
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: LayoutBuilder(
                  // Scrolls (instead of overflowing) when the page is given less
                  // height than its content, e.g. a short screen, a large font
                  // scale or when it is shown under the shell header/footer.
                  builder: (context, constraints) => SingleChildScrollView(
                    child: ConstrainedBox(
                      constraints:
                          BoxConstraints(minHeight: constraints.maxHeight),
                      child: IntrinsicHeight(
                        child: Column(
                          children: [
                            const Spacer(),

                            // Icon
                            Container(
                              width: 120,
                              height: 120,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: colors.primary.withValues(alpha: 0.1),
                              ),
                              child: Icon(Icons.notifications_active_outlined,
                                  size: 60, color: colors.primary),
                            ),

                            const SizedBox(height: 32),

                            Text(
                              context.tr('stay_connected'),
                              style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: colors.accentText,
                              ),
                              textAlign: TextAlign.center,
                            ),

                            const SizedBox(height: 12),

                            Text(
                              context.tr('allow_notifications_blessings_updates'),
                              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                                color: authTextSecondary(context),
                                height: 1.6,
                              ),
                              textAlign: TextAlign.center,
                            ),

                            const SizedBox(height: 40),

                            // Status card
                            Container(
                              padding: const EdgeInsets.all(20),
                              decoration: BoxDecoration(
                                color: authSurface(context),
                                borderRadius: BorderRadius.circular(16),
                                boxShadow: [AppTheme.softShadow],
                                border: Border.all(
                                  color: _notificationGranted
                                      ? colors.success
                                      : _notificationPermanentlyDenied
                                          ? colors.error
                                          : authDivider(context),
                                  width: 1.5,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 52,
                                    height: 52,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: _notificationGranted
                                          ? colors.success.withValues(alpha: 0.1)
                                          : _notificationPermanentlyDenied
                                              ? colors.error.withValues(alpha: 0.1)
                                              : colors.primary.withValues(alpha: 0.1),
                                    ),
                                    child: Icon(
                                      _notificationGranted
                                          ? Icons.check_circle
                                          : _notificationPermanentlyDenied
                                              ? Icons.block
                                              : Icons.notifications_outlined,
                                      color: _notificationGranted
                                          ? colors.success
                                          : _notificationPermanentlyDenied
                                              ? colors.error
                                              : colors.primary,
                                      size: 28,
                                    ),
                                  ),
                                  const SizedBox(width: 16),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(context.tr('notifications'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                                        const SizedBox(height: 3),
                                        Text(
                                          _notificationGranted
                                              ? context.tr('permission_notification_allowed')
                                              : _notificationPermanentlyDenied
                                                  ? context.tr('permission_notification_blocked')
                                                  : context.tr('permission_notification_required'),
                                          style: TextStyle(
                                            fontSize: 13,
                                            color: _notificationGranted
                                                ? colors.success
                                                : _notificationPermanentlyDenied
                                                    ? colors.error
                                                    : authTextSecondary(context),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (_notificationGranted)
                                    Icon(Icons.check_circle,
                                        color: colors.success, size: 22),
                                ],
                              ),
                            ),

                            const Spacer(),

                            // Continue button
                            SizedBox(
                              width: double.infinity,
                              child: ElevatedButton(
                                onPressed: _isLoading ? null : _requestPermission,
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: colors.accentFill,
                                  foregroundColor: colors.onAccent,
                                  // 56 as a floor instead of the fixed SizedBox
                                  // height it replaces, so a long label grows the
                                  // button rather than being clipped by it.
                                  minimumSize: const Size(0, 56),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                                  elevation: 2,
                                ),
                                child: _isLoading
                                    ? SizedBox(
                                        width: 22, height: 22,
                                        child: CircularProgressIndicator(color: colors.onAccent, strokeWidth: 2.5),
                                      )
                                    : Text(
                                        _notificationPermanentlyDenied
                                            ? context.tr('open_settings')
                                            : _notificationGranted
                                                ? context.tr('continue')
                                                : context.tr('allow_notifications'),
                                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: colors.onAccent),
                                      ),
                              ),
                            ),

                            const SizedBox(height: 24),

                            // Skip option — lets users proceed without granting permission
                            TextButton(
                              onPressed: _skipPermission,
                              child: Text(
                                context.tr('skip_for_now'),
                                style: TextStyle(color: authTextSecondary(context), fontSize: 14),
                              ),
                            ),

                            const SizedBox(height: 16),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
