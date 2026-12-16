import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:go_router/go_router.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/design_tokens.dart';
import '../../core/services/onesignal_service.dart';
import '../../core/services/api_service.dart';
import 'auth_state.dart';
import 'auth_theme_helpers.dart';

class NotificationPermissionScreen extends StatefulWidget {
  const NotificationPermissionScreen({super.key});

  @override
  State<NotificationPermissionScreen> createState() => _NotificationPermissionScreenState();
}

class _NotificationPermissionScreenState extends State<NotificationPermissionScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _animController;
  late Animation<double> _fadeAnim;
  late Animation<double> _scaleAnim;

  bool _isLoading = false;
  bool _permissionAlreadyGranted = false;
  final OneSignalService _oneSignal = OneSignalService();
  final ApiService _apiService = ApiService();
  final AuthState _authState = AuthState();

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      duration: const Duration(milliseconds: 800),
      vsync: this,
    );
    _fadeAnim = Tween<double>(begin: 0, end: 1).animate(
      CurvedAnimation(parent: _animController, curve: Curves.easeIn),
    );
    _scaleAnim = Tween<double>(begin: 0.8, end: 1.0).animate(
      CurvedAnimation(parent: _animController, curve: Curves.easeOutBack),
    );
    _animController.forward();
    
    // Check permission status on load
    _checkPermissionStatus();
  }
  
  Future<void> _checkPermissionStatus() async {
    if (kIsWeb) return;
    
    try {
      final hasPermission = await _oneSignal.hasPermission();
      debugPrint('📊 Initial permission check: $hasPermission');
      
      if (hasPermission) {
        setState(() => _permissionAlreadyGranted = true);
      }
    } catch (e) {
      debugPrint('⚠️ Error checking permission status: $e');
    }
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  Future<void> _requestPermission() async {
    setState(() => _isLoading = true);

    try {
      debugPrint('🔔 Requesting notification permission...');
      
      // Check if running on web
      if (kIsWeb) {
        debugPrint('🌐 Running on web - OneSignal not supported, skipping to home');
        
        // Save permission to backend (only if user is logged in)
        final user = _authState.user;
        if (user != null) {
          try {
            debugPrint('💾 Saving permissions to backend...');
            await _apiService.savePermissions(
              camera: false,
              microphone: false,
              notifications: true,
            );
            debugPrint('✅ Permissions saved to backend');
          } catch (e) {
            debugPrint('⚠️ Failed to save permissions to backend: $e');
          }
        }
        
        if (mounted) {
          debugPrint('🏠 Navigating to home screen (web)');
          context.go('/');
        }
        return;
      }
      
      // Check current permission status first
      final currentPermission = await _oneSignal.hasPermission();
      debugPrint('📊 Current permission status: $currentPermission');
      
      if (currentPermission) {
        debugPrint('ℹ️ Permission already granted - showing info dialog');
        _showAlreadyGrantedDialog();
        return;
      }
      
      // Request OneSignal notification permission (mobile only)
      debugPrint('📱 Calling OneSignal.Notifications.requestPermission(true)...');
      final granted = await _oneSignal.requestPermission();
      
      debugPrint('🔔 Permission request result: $granted');

      if (granted) {
        debugPrint('✅ Notification permission granted');

        // Re-link external user ID + opt in together.
        // OneSignal.login() MUST be called again here because the push token
        // (FCM/APNs) is only registered AFTER the OS grants permission.
        // Calling login() before permission was granted linked to a
        // subscription that had no token yet — re-calling it now ensures
        // the external_id is bound to the live, token-backed subscription.
        final user = _authState.user;
        if (user != null) {
          await _oneSignal.setExternalUserId(user.uid);
          debugPrint('✅ OneSignal.login(${user.uid}) re-called after permission granted');
        }

        // Opt in to push notifications
        await _oneSignal.optIn();
        debugPrint('✅ Opted in to push notifications');

        // Save permission to backend (only if user is logged in)
        if (user != null) {
          try {
            debugPrint('💾 Saving permissions to backend...');
            await _apiService.savePermissions(
              camera: false,
              microphone: false,
              notifications: true,
            );
            debugPrint('✅ Permissions saved to backend');
          } catch (e) {
            // If backend call fails, continue anyway
            debugPrint('⚠️ Failed to save permissions to backend: $e');
          }
        } else {
          // Set guest tag if user skipped login
          debugPrint('👤 User is guest, setting guest tags...');
          await _oneSignal.setTags({
            'user_type': 'guest',
            'permission_granted': 'true',
          });
          debugPrint('✅ Guest tags set');
        }

        // Small delay to ensure everything is registered
        await Future.delayed(const Duration(milliseconds: 500));

        if (mounted) {
          debugPrint('🏠 Navigating to home screen');
          context.go('/');
        }
      } else {
        debugPrint('❌ Notification permission denied');
        // Show strict message
        _showDeniedDialog();
      }
    } catch (e, stackTrace) {
      debugPrint('❌ Error requesting notification permission: $e');
      debugPrint('Stack trace: $stackTrace');
      _showErrorDialog(e.toString());
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _showAlreadyGrantedDialog() {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Icon(Icons.check_circle,
                color: DesignTokens.of(context).colors.success, size: 28),
            const SizedBox(width: 12),
            const Flexible(child: Text('Already Enabled')),
          ],
        ),
        content: const Text(
          'Notification permissions are already enabled for this app. '
          'You\'re all set to receive updates from Gurudev!',
          style: TextStyle(fontSize: 15, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              Navigator.pop(context);
              // Re-link external ID even when permission was already granted.
              // Handles: re-install, app update, or cleared app data where
              // the OneSignal subscription lost its external_id binding.
              final user = _authState.user;
              if (user != null && !kIsWeb) {
                try {
                  await _oneSignal.setExternalUserId(user.uid);
                  await _oneSignal.optIn();
                  debugPrint('✅ OneSignal re-linked on already-granted path: ${user.uid}');
                } catch (e) {
                  debugPrint('⚠️ OneSignal re-link failed: $e');
                }
              }
              if (context.mounted) context.go('/');
            },
            child: Text('Continue',
              style: TextStyle(
                color: DesignTokens.of(context).colors.accentText,
                fontWeight: FontWeight.w600,
                fontSize: 15,
              )),
          ),
        ],
      ),
    );
  }

  void _showDeniedDialog() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Icon(Icons.warning_amber_rounded,
                color: DesignTokens.of(context).colors.warning, size: 28),
            const SizedBox(width: 12),
            const Flexible(child: Text('Permission Required')),
          ],
        ),
        content: const Text(
          'To connect with Gurudev and receive spiritual guidance, you must allow notifications. '
          'This is essential for staying connected with the community and receiving important updates.',
          style: TextStyle(fontSize: 15, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              _requestPermission();
            },
            child: Text('Allow Notifications',
              style: TextStyle(
                color: DesignTokens.of(context).colors.accentText,
                fontWeight: FontWeight.w600,
                fontSize: 15,
              )),
          ),
        ],
      ),
    );
  }

  void _showErrorDialog(String error) {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Error'),
        content: Text(
          'Failed to request notification permission.\n\nError: $error\n\nPlease make sure:\n'
          '1. OneSignal App ID is configured\n'
          '2. Internet connection is active\n'
          '3. Google Play Services is installed (Android)',
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              _requestPermission(); // Retry
            },
            child: Text('Retry',
                style: TextStyle(
                    color: DesignTokens.of(context).colors.accentText)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return PopScope(
      canPop: false, // Prevent back navigation
      child: Scaffold(
        body: Container(
          decoration: BoxDecoration(
            gradient: authBackgroundGradient(context),
          ),
          child: SafeArea(
            child: FadeTransition(
              opacity: _fadeAnim,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  return SingleChildScrollView(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: constraints.maxHeight,
                      ),
                      child: IntrinsicHeight(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            children: [
                              const Spacer(),

                              // Animated Icon
                              ScaleTransition(
                                scale: _scaleAnim,
                                child: Container(
                                  width: 120,
                                  height: 120,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: colors.primary.withValues(alpha: 0.1),
                                    boxShadow: [
                                      BoxShadow(
                                        color: colors.primary
                                            .withValues(alpha: 0.2),
                                        blurRadius: 30,
                                        spreadRadius: 5,
                                      ),
                                    ],
                                  ),
                                  child: Icon(
                                    Icons.notifications_active_outlined,
                                    size: 60,
                                    color: colors.primary,
                                  ),
                                ),
                              ),

                              const SizedBox(height: 40),

                              // Title
                              Text(
                                'Stay Connected with Gurudev',
                                style: Theme.of(context).textTheme.displayMedium?.copyWith(
                                      fontWeight: FontWeight.bold,
                                      color: colors.accentText,
                                    ),
                                textAlign: TextAlign.center,
                              ),

                              const SizedBox(height: 16),

                              // Description
                              Text(
                                'To receive spiritual guidance, event updates, and connect with the community, '
                                'you must enable notifications.',
                                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                                      color: authTextSecondary(context),
                                      height: 1.6,
                                    ),
                                textAlign: TextAlign.center,
                              ),

                              const SizedBox(height: 40),

                              // Benefits
                              _buildBenefitItem(
                                Icons.event_outlined,
                                'Event Reminders',
                                'Never miss important spiritual gatherings',
                              ),
                              const SizedBox(height: 16),
                              _buildBenefitItem(
                                Icons.auto_awesome_outlined,
                                'Daily Wisdom',
                                'Receive daily spiritual messages from Gurudev',
                              ),
                              const SizedBox(height: 16),
                              _buildBenefitItem(
                                Icons.people_outline,
                                'Community Updates',
                                'Stay connected with fellow seekers',
                              ),

                              const Spacer(),

                              // Strict Message
                              Container(
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: colors.warning.withValues(alpha: 0.10),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                      color:
                                          colors.warning.withValues(alpha: 0.4)),
                                ),
                                child: Row(
                                  children: [
                                    Icon(Icons.info_outline,
                                        color: colors.warning, size: 24),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        'Notifications are mandatory to use this app',
                                        style: TextStyle(
                                          color: colors.onSurface,
                                          fontWeight: FontWeight.w600,
                                          fontSize: 14,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),

                              const SizedBox(height: 24),

                              // Allow Button
                              SizedBox(
                                width: double.infinity,
                                child: ElevatedButton(
                                  onPressed: _isLoading ? null : _requestPermission,
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: colors.accentFill,
                                    foregroundColor: colors.onAccent,
                                    // 56 as a floor instead of the fixed
                                    // SizedBox height it replaces: same
                                    // resting height, but the label can
                                    // grow the button at large font sizes.
                                    minimumSize: const Size(0, 56),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(16),
                                    ),
                                  ),
                                  child: _isLoading
                                      ? SizedBox(
                                          width: 22,
                                          height: 22,
                                          child: CircularProgressIndicator(
                                            color: colors.onAccent,
                                            strokeWidth: 2.5,
                                          ),
                                        )
                                      : Text(
                                          _permissionAlreadyGranted 
                                              ? 'Continue (Already Enabled)' 
                                              : 'Allow Notifications',
                                          style: TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.w600,
                                            color: colors.onAccent,
                                          ),
                                        ),
                                ),
                              ),

                              const SizedBox(height: 16),
                              
                              // Show status if already granted
                              if (_permissionAlreadyGranted)
                                Text(
                                  'Notifications are already enabled',
                                  style: TextStyle(
                                    color: colors.success,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              
                              if (_permissionAlreadyGranted)
                                const SizedBox(height: 8),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBenefitItem(IconData icon, String title, String description) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: authSurface(context),
        borderRadius: BorderRadius.circular(12),
        boxShadow: [AppTheme.softShadow],
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: colors.primary.withValues(alpha: 0.1),
            ),
            child: Icon(icon, color: colors.primary, size: 24),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  description,
                  style: TextStyle(
                    color: authTextSecondary(context),
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
