import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:onesignal_flutter/onesignal_flutter.dart';
import '../../core/theme/content_screens_theme_helpers.dart';
import '../../core/theme/design_tokens.dart';
import '../../core/services/notification_storage_service.dart';
import '../../core/services/onesignal_service.dart';
import '../../core/services/localization_service.dart';
import '../auth/auth_state.dart';
import 'package:intl/intl.dart';
import '../../core/widgets/bottom_chrome.dart';

class NotificationsPage extends StatefulWidget {
  const NotificationsPage({super.key});

  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  final NotificationStorageService _storageService =
      NotificationStorageService();
  final OneSignalService _oneSignalService = OneSignalService();
  List<NotificationModel> _notifications = [];
  int _unreadCount = 0;
  bool _hasPermission = false;
  bool _isCheckingPermission = true;

  @override
  void initState() {
    super.initState();
    _loadNotifications();
    _cleanupExpiredNotifications();
    _checkNotificationPermission();

    // Listen for notification changes
    _storageService.addListener(_onNotificationsChanged);
  }

  Future<void> _cleanupExpiredNotifications() async {
    // Trigger cleanup of expired notifications
    final allNotifications = await _storageService.getAll();
    debugPrint(
        '🗑️ Checking for expired notifications (showing ${allNotifications.length} active)');
  }

  Future<void> _checkNotificationPermission() async {
    final hasPermission = await _oneSignalService.hasPermission();
    setState(() {
      _hasPermission = hasPermission;
      _isCheckingPermission = false;
    });
  }

  Future<void> _requestNotificationPermission() async {
    // Check current permission status
    final currentPermission = await _oneSignalService.getPermissionStatus();

    if (currentPermission == OSNotificationPermission.denied) {
      // Permission was permanently denied, need to open settings
      _showOpenSettingsDialog();
      return;
    }

    // Request permission
    final granted = await _oneSignalService.requestPermission();

    if (granted) {
      // Link user to OneSignal
      final authState = AuthState();
      if (authState.user != null) {
        await _oneSignalService.setExternalUserId(authState.user!.uid);
        await _oneSignalService.optIn();
      }

      setState(() {
        _hasPermission = true;
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            // The themed snackbar plate, with the severity carried by the
            // leading icon instead of a hand-painted background.
            content: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.check_circle,
                    size: 20, color: DesignTokens.of(context).colors.success),
                const SizedBox(width: 10),
                Expanded(
                    child: Text(context.tr('notifications_enabled_success'))),
              ],
            ),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } else {
      // Permission denied
      if (mounted) {
        _showPermissionDeniedDialog();
      }
    }
  }

  void _showOpenSettingsDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Container(
              padding: EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: DesignTokens.of(context)
                    .colors
                    .primary
                    .withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(Icons.notifications_active,
                  color: DesignTokens.of(context).colors.primary),
            ),
            SizedBox(width: 12),
            Expanded(child: Text(context.tr('enable_notifications'))),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.tr('notifications_settings_guide'),
              style: TextStyle(fontSize: 15, height: 1.5),
            ),
            SizedBox(height: 16),
            Container(
              padding: EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: DesignTokens.of(context)
                    .colors
                    .warning
                    .withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: DesignTokens.of(context)
                      .colors
                      .warning
                      .withValues(alpha: 0.3),
                ),
              ),
              child: Row(
                children: [
                  Icon(Icons.info_outline,
                      color: DesignTokens.of(context).colors.warning,
                      size: 20),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      context.tr('settings_path_guide'),
                      style: TextStyle(
                        fontSize: 13,
                        color: contentTextPrimary(context),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.tr('cancel')),
          ),
          ElevatedButton.icon(
            onPressed: () {
              Navigator.pop(context);
              // Open app settings
              // Note: Requires permission_handler package
            },
            icon: Icon(Icons.settings),
            label: Text(context.tr('open_settings')),
            style: ElevatedButton.styleFrom(
              backgroundColor: DesignTokens.of(context).colors.accentFill,
              foregroundColor: DesignTokens.of(context).colors.onAccent,
            ),
          ),
        ],
      ),
    );
  }

  void _showPermissionDeniedDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Icon(Icons.notifications_off,
                color: DesignTokens.of(context).colors.warning),
            SizedBox(width: 12),
            Expanded(child: Text(context.tr('notifications_disabled'))),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.tr('notification_benefits_message'),
              style: TextStyle(fontSize: 15, height: 1.5),
            ),
            SizedBox(height: 16),
            _buildBenefitItem(Icons.event, context.tr('benefit_events')),
            SizedBox(height: 8),
            _buildBenefitItem(
                Icons.auto_awesome, context.tr('benefit_new_content')),
            SizedBox(height: 8),
            _buildBenefitItem(
                Icons.celebration, context.tr('benefit_achievements')),
            SizedBox(height: 8),
            _buildBenefitItem(Icons.schedule, context.tr('benefit_reminders')),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.tr('maybe_later')),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(context);
              _requestNotificationPermission();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: DesignTokens.of(context).colors.accentFill,
              foregroundColor: DesignTokens.of(context).colors.onAccent,
            ),
            child: Text(context.tr('enable_now')),
          ),
        ],
      ),
    );
  }

  Widget _buildBenefitItem(IconData icon, String text) {
    return Row(
      children: [
        Container(
          padding: EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: DesignTokens.of(context)
                .colors
                .primary
                .withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Icon(icon,
              size: 16, color: DesignTokens.of(context).colors.primary),
        ),
        SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: TextStyle(fontSize: 14),
          ),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _storageService.removeListener(_onNotificationsChanged);
    super.dispose();
  }

  void _onNotificationsChanged(List<NotificationModel> notifications) {
    if (mounted) {
      setState(() {
        _notifications = notifications;
        _unreadCount = _storageService.getUnreadCount();
      });
    }
  }

  Future<void> _loadNotifications() async {
    // getAll() waits for the storage service's (now post-first-frame)
    // initialize() before answering, so this can no longer read an empty
    // list just because the page opened early.
    final notifications = await _storageService.getAll();
    if (!mounted) return;
    setState(() {
      _notifications = notifications;
      _unreadCount = _storageService.getUnreadCount();
    });
  }

  Future<void> _markAsRead(String notificationId) async {
    await _storageService.markAsRead(notificationId);
  }

  Future<void> _markAllAsRead() async {
    await _storageService.markAllAsRead();
  }

  Future<void> _deleteNotification(String notificationId) async {
    await _storageService.deleteNotification(notificationId);
  }

  Future<void> _clearAll() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('clear_all_notifications')),
        content: Text(context.tr('delete_all_notifications_confirm')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.tr('cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.tr('clear_all'),
                style:
                    TextStyle(color: DesignTokens.of(context).colors.error)),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await _storageService.clearAll();
    }
  }

  String _formatTime(DateTime dateTime) {
    final now = DateTime.now();
    final difference = now.difference(dateTime);

    if (difference.inMinutes < 1) {
      return context.tr('just_now');
    } else if (difference.inHours < 1) {
      return '${difference.inMinutes}${context.tr('minutes_ago')}';
    } else if (difference.inHours < 24) {
      return '${difference.inHours}${context.tr('hours_ago')}';
    } else if (difference.inDays < 7) {
      return '${difference.inDays}${context.tr('days_ago')}';
    } else {
      return DateFormat('MMM d, yyyy').format(dateTime);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    final hasNotifications = _notifications.isNotEmpty;

    return Scaffold(
      backgroundColor: contentBackground(context),
      appBar: AppBar(
        backgroundColor: contentBackground(context),
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: contentTextPrimary(context)),
          tooltip: context.tr('back'),
          onPressed: () => context.pop(),
        ),
        title: Row(
          children: [
            Flexible(
              child: Text(
                context.tr('notifications'),
                style: TextStyle(
                  color: contentTextPrimary(context),
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            if (_unreadCount > 0) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: colors.badge,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '$_unreadCount',
                  style: TextStyle(
                    color: colors.onBadge,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ],
        ),
        actions: hasNotifications
            ? [
                if (_unreadCount > 0)
                  TextButton(
                    onPressed: _markAllAsRead,
                    child: Text(context.tr('mark_all_read')),
                  ),
                PopupMenuButton<String>(
                  onSelected: (value) {
                    if (value == 'clear') {
                      _clearAll();
                    }
                  },
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: 'clear',
                      child: Text(context.tr('clear_all')),
                    ),
                  ],
                ),
              ]
            : null,
      ),
      body: Column(
        children: [
          // Permission Banner
          if (!_isCheckingPermission && !_hasPermission)
            _buildPermissionBanner(),

          // Main Content
          Expanded(
            child: hasNotifications
                ? RefreshIndicator(
                    onRefresh: () async {
                      _loadNotifications();
                      await _checkNotificationPermission();
                    },
                    child: ListView.builder(
                      padding: const EdgeInsets.symmetric(vertical: 8)
                          .copyWith(bottom: 8 + bottomContentInset(context)),
                      itemCount: _notifications.length,
                      itemBuilder: (context, index) {
                        final notification = _notifications[index];
                        return _buildNotificationItem(notification);
                      },
                    ),
                  )
                : SingleChildScrollView(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            context.tr('stay_updated_spiritual'),
                            style:
                                Theme.of(context).textTheme.bodyLarge?.copyWith(
                                      color: contentTextSecondary(context),
                                    ),
                          ),
                          const SizedBox(height: 60),
                          _buildEmptyState(context),
                          const SizedBox(height: 40),
                          _buildNotificationPreferences(context),
                        ],
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildPermissionBanner() {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Container(
      // Was a pale orange sheet (`Colors.orange.shade50/100`) that stayed
      // pale over the dark canvas. It is now a `warning` tint over the
      // page surface, so the bar's weight is the same in both palettes
      // and its text comes from the surface roles.
      decoration: BoxDecoration(
        color: colors.warning.withValues(alpha: 0.10),
        boxShadow: [
          BoxShadow(
            color: colors.shadowColor,
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colors.warning.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: colors.warning.withValues(alpha: 0.3),
                  ),
                ),
                child: Icon(
                  Icons.notifications_active,
                  color: colors.warning,
                  size: 28,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.tr('stay_connected'),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: colors.onSurface,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      context.tr('enable_notifications_message'),
                      style: TextStyle(
                        fontSize: 13,
                        color: colors.onSurfaceMuted,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _showNotificationBenefitsDialog(),
                  icon: Icon(Icons.info_outline, size: 18),
                  label: Text(context.tr('learn_more')),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: colors.accentText,
                    // The outline IS the button's edge, so it takes the
                    // role a user has to be able to see.
                    side: BorderSide(color: colors.outline),
                    padding: EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _requestNotificationPermission,
                  icon: Icon(Icons.notifications_active, size: 18),
                  label: Text(context.tr('enable_now')),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: colors.accentFill,
                    foregroundColor: colors.onAccent,
                    padding: EdgeInsets.symmetric(vertical: 12),
                    elevation: 2,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _showNotificationBenefitsDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Container(
              padding: EdgeInsets.all(10),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: DesignTokens.of(context).colors.accentGradientStops,
                ),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(Icons.auto_awesome,
                  color: DesignTokens.of(context).colors.onAccent, size: 24),
            ),
            SizedBox(width: 12),
            Expanded(
              child: Text(
                context.tr('why_enable_notifications'),
                style: TextStyle(fontSize: 18),
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.tr('notification_benefits_intro'),
                style: TextStyle(fontSize: 15, height: 1.5),
              ),
              SizedBox(height: 20),
              _buildDetailedBenefit(
                Icons.event,
                context.tr('benefit_events_title'),
                context.tr('benefit_events_desc'),
                DesignTokens.of(context).colors.primary,
              ),
              SizedBox(height: 16),
              _buildDetailedBenefit(
                Icons.auto_awesome,
                context.tr('benefit_content_title'),
                context.tr('benefit_content_desc'),
                DesignTokens.of(context).colors.secondaryText,
              ),
              SizedBox(height: 16),
              _buildDetailedBenefit(
                Icons.celebration,
                context.tr('benefit_achievements_title'),
                context.tr('benefit_achievements_desc'),
                DesignTokens.of(context).colors.warning,
              ),
              SizedBox(height: 16),
              _buildDetailedBenefit(
                Icons.schedule,
                context.tr('benefit_reminders_title'),
                context.tr('benefit_reminders_desc'),
                DesignTokens.of(context).colors.success,
              ),
              SizedBox(height: 20),
              Container(
                padding: EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: DesignTokens.of(context)
                      .colors
                      .primary
                      .withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                      color: DesignTokens.of(context)
                          .colors
                          .primary
                          .withValues(alpha: 0.3)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.privacy_tip_outlined,
                        color: DesignTokens.of(context).colors.primary,
                        size: 20),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        context.tr('privacy_message'),
                        style: TextStyle(
                            fontSize: 12, color: contentTextSecondary(context)),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.tr('maybe_later')),
          ),
          ElevatedButton.icon(
            onPressed: () {
              Navigator.pop(context);
              _requestNotificationPermission();
            },
            icon: Icon(Icons.notifications_active),
            label: Text(context.tr('enable_notifications')),
            style: ElevatedButton.styleFrom(
              backgroundColor: DesignTokens.of(context).colors.accentFill,
              foregroundColor: DesignTokens.of(context).colors.onAccent,
              padding: EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDetailedBenefit(
      IconData icon, String title, String description, Color color) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: color, size: 24),
        ),
        SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: contentTextPrimary(context),
                ),
              ),
              SizedBox(height: 4),
              Text(
                description,
                style: TextStyle(
                  fontSize: 13,
                  color: contentTextSecondary(context),
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildNotificationItem(NotificationModel notification) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Dismissible(
      key: Key(notification.id),
      direction: DismissDirection.endToStart,
      background: Container(
        // A destructive plate: `onAccent` is the contract's plate
        // foreground, so the glyph clears 4.5:1 on `error` in both themes.
        color: colors.error,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        child: Icon(Icons.delete, color: colors.onAccent),
      ),
      onDismissed: (direction) {
        _deleteNotification(notification.id);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.tr('notification_deleted'))),
        );
      },
      child: InkWell(
        onTap: () {
          if (!notification.isRead) {
            _markAsRead(notification.id);
          }
          // Navigate to notification detail screen
          context.push('/notifications/${notification.id}');
        },
        child: Container(
          color: notification.isRead
              ? contentSurface(context)
              : colors.primary.withValues(alpha: 0.08),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colors.primary.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.notifications,
                  color: colors.primary,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            notification.title,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: notification.isRead
                                  ? FontWeight.w500
                                  : FontWeight.bold,
                            ),
                          ),
                        ),
                        if (!notification.isRead)
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: colors.primary,
                              shape: BoxShape.circle,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      notification.body,
                      style: TextStyle(
                        fontSize: 14,
                        color: contentTextSecondary(context),
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _formatTime(notification.receivedAt),
                      style: TextStyle(
                        fontSize: 12,
                        color: contentTextSecondary(context).withValues(alpha: 0.7),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Center(
      child: Column(
        children: [
          Icon(
            Icons.notifications_off_outlined,
            size: 80,
            color: colors.unselectedIconColor,
          ),
          const SizedBox(height: 24),
          Text(
            context.tr('no_notifications_yet'),
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                ),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Text(
              context.tr('notifications_description'),
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                    color: contentTextSecondary(context),
                    height: 1.5,
                  ),
              textAlign: TextAlign.center,
            ),
          ),

          // Show enable button if permission not granted
          if (!_hasPermission) ...[
            const SizedBox(height: 32),
            Container(
              padding: EdgeInsets.all(20),
              margin: EdgeInsets.symmetric(horizontal: 32),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    colors.primary.withValues(alpha: 0.10),
                    colors.secondary.withValues(alpha: 0.10),
                  ],
                ),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: colors.primary.withValues(alpha: 0.3),
                  width: 2,
                ),
              ),
              child: Column(
                children: [
                  Icon(
                    Icons.notifications_active,
                    size: 48,
                    color: colors.primary,
                  ),
                  SizedBox(height: 12),
                  Text(
                    context.tr('enable_notifications_title'),
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: contentTextPrimary(context),
                    ),
                    textAlign: TextAlign.center,
                  ),
                  SizedBox(height: 8),
                  Text(
                    context.tr('enable_notifications_subtitle'),
                    style: TextStyle(
                      fontSize: 14,
                      color: contentTextSecondary(context),
                      height: 1.4,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  SizedBox(height: 20),
                  ElevatedButton.icon(
                    onPressed: _requestNotificationPermission,
                    icon: Icon(Icons.notifications_active),
                    label: Text(context.tr('enable_notifications')),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: colors.accentFill,
                      foregroundColor: colors.onAccent,
                      padding:
                          EdgeInsets.symmetric(horizontal: 32, vertical: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      elevation: 2,
                    ),
                  ),
                  SizedBox(height: 12),
                  TextButton.icon(
                    onPressed: _showNotificationBenefitsDialog,
                    icon: Icon(Icons.info_outline, size: 18),
                    label: Text(context.tr('why_enable')),
                    style: TextButton.styleFrom(
                      foregroundColor: colors.accentText,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildNotificationPreferences(BuildContext context) {
    return Column(
      children: [
        _buildPreferenceCard(
          context,
          icon: Icons.notifications_active,
          title: context.tr('events'),
          description: context.tr('get_notified_gatherings'),
        ),
        const SizedBox(height: 16),
        _buildPreferenceCard(
          context,
          icon: Icons.notifications_active,
          title: context.tr('new_content'),
          description: context.tr('stay_updated_new_content'),
        ),
      ],
    );
  }

  Widget _buildPreferenceCard(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String description,
  }) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: colors.primary.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              icon,
              color: colors.primary,
              size: 24,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                ),
                const SizedBox(height: 4),
                Text(
                  description,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: contentTextSecondary(context),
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
