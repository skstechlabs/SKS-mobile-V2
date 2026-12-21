import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/design_tokens.dart';
import '../../core/services/api_service.dart';
import 'auth_theme_helpers.dart';
import '../../core/services/localization_service.dart';

class _PermissionItem {
  final String title;
  final String description;
  final IconData icon;
  final Permission permission;
  PermissionStatus status;

  _PermissionItem({
    required this.title,
    required this.description,
    required this.icon,
    required this.permission,
    PermissionStatus? initialStatus,
  }) : status = initialStatus ?? PermissionStatus.denied;
}

class PermissionScreen extends StatefulWidget {
  const PermissionScreen({super.key});

  @override
  State<PermissionScreen> createState() => _PermissionScreenState();
}

class _PermissionScreenState extends State<PermissionScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _animController;
  late Animation<double> _fadeAnim;

  bool _isLoading = false;
  final ApiService _apiService = ApiService();

  final List<_PermissionItem> _permissions = [
    _PermissionItem(
      title: 'Camera',
      description: 'Required for video sessions and profile photo',
      icon: Icons.videocam_outlined,
      permission: Permission.camera,
    ),
    _PermissionItem(
      title: 'Microphone',
      description: 'Required for live sessions and audio features',
      icon: Icons.mic_outlined,
      permission: Permission.microphone,
    ),
    _PermissionItem(
      title: 'Notifications',
      description: 'Stay updated with events, programs and reminders',
      icon: Icons.notifications_outlined,
      permission: Permission.notification,
    ),
  ];

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      duration: const Duration(milliseconds: 600),
      vsync: this,
    );
    _fadeAnim = Tween<double>(begin: 0, end: 1).animate(
      CurvedAnimation(parent: _animController, curve: Curves.easeIn),
    );
    _animController.forward();
    _checkCurrentStatuses();
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  Future<void> _checkCurrentStatuses() async {
    if (kIsWeb) return; // permission_handler not supported on web
    for (final item in _permissions) {
      final status = await item.permission.status;
      if (mounted) setState(() => item.status = status);
    }
  }

  Future<void> _requestAll() async {
    if (kIsWeb) {
      // On web skip permissions and go to notification permission
      await _savePermissionsToBackend(true, true, true);
      if (mounted) context.go('/notification-permission');
      return;
    }

    setState(() => _isLoading = true);

    for (final item in _permissions) {
      if (!item.status.isGranted) {
        final result = await item.permission.request();
        if (mounted) setState(() => item.status = result);
      }
    }

    // Save permissions to backend
    final cameraGranted = _permissions[0].status.isGranted;
    final micGranted = _permissions[1].status.isGranted;
    final notifGranted = _permissions[2].status.isGranted;
    
    await _savePermissionsToBackend(cameraGranted, micGranted, notifGranted);

    setState(() => _isLoading = false);

    final allGranted = _permissions.every((p) => p.status.isGranted);
    if (allGranted) {
      // Navigate to mandatory notification permission screen
      if (mounted) context.go('/notification-permission');
    } else {
      _showDeniedDialog();
    }
  }

  Future<void> _savePermissionsToBackend(bool camera, bool microphone, bool notifications) async {
    final result = await _apiService.savePermissions(
      camera: camera,
      microphone: microphone,
      notifications: notifications,
    );

    if (result['success'] != true) {
      // Log error but don't block user flow
      debugPrint('Failed to save permissions: ${result['message']}');
    }
  }

  void _showDeniedDialog() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(context.tr('permissions_required')),
        content: Text(
          context.tr('all_permissions_required_message'),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              openAppSettings();
            },
            child: Text(context.tr('open_settings'),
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
    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: authBackgroundGradient(context),
        ),
        child: SafeArea(
          child: FadeTransition(
            opacity: _fadeAnim,
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  const Spacer(),

                  // Icon
                  Container(
                    width: 80, height: 80,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: colors.primary.withValues(alpha: 0.1),
                    ),
                    child: Icon(Icons.security_outlined,
                        size: 40, color: colors.primary),
                  ),
                  const SizedBox(height: 24),

                  Text(context.tr('app_permissions'),
                    style: Theme.of(context).textTheme.displayMedium?.copyWith(
                      fontWeight: FontWeight.bold, color: colors.accentText,
                    )),
                  const SizedBox(height: 8),
                  Text(
                    'We need the following permissions\nto give you the best experience',
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: authTextSecondary(context),
                    ),
                    textAlign: TextAlign.center,
                  ),

                  const SizedBox(height: 40),

                  // Permission cards
                  ..._permissions.map((item) => _buildPermissionCard(item)),

                  const Spacer(),

                  // Grant All button
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: _isLoading ? null : _requestAll,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: colors.accentFill,
                        foregroundColor: colors.onAccent,
                        // 56 as a floor instead of the fixed SizedBox height
                        // it replaces, so 'Grant All Permissions' grows the
                        // button rather than being clipped by it.
                        minimumSize: const Size(0, 56),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      child: _isLoading
                          ? SizedBox(width: 22, height: 22,
                              child: CircularProgressIndicator(color: colors.onAccent, strokeWidth: 2.5))
                          : Text(context.tr('grant_all_permissions'),
                              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: colors.onAccent)),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPermissionCard(_PermissionItem item) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    final isGranted = item.status.isGranted;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: authSurface(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isGranted ? colors.success : authDivider(context),
          width: 1.5,
        ),
        boxShadow: [AppTheme.softShadow],
      ),
      child: Row(
        children: [
          Container(
            width: 48, height: 48,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isGranted
                  ? colors.success.withValues(alpha: 0.1)
                  : colors.primary.withValues(alpha: 0.1),
            ),
            child: Icon(item.icon,
                color: isGranted ? colors.success : colors.primary, size: 24),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.title,
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
                const SizedBox(height: 2),
                Text(item.description,
                  style: TextStyle(color: authTextSecondary(context), fontSize: 13)),
              ],
            ),
          ),
          Icon(
            isGranted ? Icons.check_circle : Icons.radio_button_unchecked,
            color: isGranted ? colors.success : colors.outline,
            size: 24,
          ),
        ],
      ),
    );
  }
}
