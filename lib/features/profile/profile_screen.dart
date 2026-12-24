import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/design_tokens.dart';
import '../../core/services/api_service.dart';
import '../../core/services/onesignal_service.dart';
import '../../core/services/localization_service.dart';
import '../../core/services/enhanced_audio_player_service.dart';
import '../../core/widgets/app_image.dart';
import '../auth/auth_service.dart';
import '../auth/auth_state.dart';
import '../auth/user_model.dart';
import '../../core/widgets/login_gate.dart';
import '../../core/widgets/bottom_chrome.dart';
import '../../core/widgets/app_bar_title.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final AuthService _authService = AuthService();
  final AuthState _authState = AuthState();
  final ApiService _apiService = ApiService();
  final OneSignalService _oneSignal = OneSignalService();

  bool _isLoading = false;
  UserModel? _user;
  Map<String, dynamic> _meditationStats = {};

  // ── Safe int parser — handles String, int, double from MSSQL BIGINT ────────
  static int _parseInt(dynamic v) {
    if (v == null) return 0;
    if (v is int) return v;
    if (v is double) return v.toInt();
    if (v is String) return int.tryParse(v) ?? 0;
    return 0;
  }

  @override
  void initState() {
    super.initState();
    _loadProfile();
    _loadMeditationStats();
    // Rebuild whenever the language changes
    LocalizationService().addListener(_onLocaleChanged);
  }

  @override
  void dispose() {
    LocalizationService().removeListener(_onLocaleChanged);
    super.dispose();
  }

  void _onLocaleChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadProfile() async {
    if (_isLoading) return;
    setState(() => _isLoading = true);
    try {
      final result = await _apiService.getProfile();
      if (result['success'] == true && result['user'] != null) {
        final user = UserModel.fromJson(result['user']);
        setState(() => _user = user);
        await _authState.setUser(user);
      } else {
        setState(() => _user = _authState.user);
      }
    } catch (e) {
      setState(() => _user = _authState.user);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// Opens Edit Profile and reloads the profile when it closes, so the
  /// updated name shows without a manual refresh.
  Future<void> _openEditProfile() async {
    await context.push('/edit-profile');
    if (mounted) _loadProfile();
  }

  Future<void> _loadMeditationStats() async {
    try {
      final result = await _apiService.getMeditationStats(period: 'all');
      if (result['success'] == true && mounted) {
        final lifetime = result['lifetime'] as Map<String, dynamic>? ?? {};
        final streak   = result['streak']   as Map<String, dynamic>? ?? {};
        setState(() => _meditationStats = {
          'currentStreak':        _parseInt(streak['current'] ?? result['current_streak']),
          'totalDurationSeconds': _parseInt(lifetime['total_duration_seconds']
              ?? result['summary']?['total_duration_seconds']),
          'totalSessions':        _parseInt(lifetime['total_sessions']
              ?? result['summary']?['total_sessions']),
          'totalDays':            _parseInt(lifetime['total_meditation_days']),
        });
      }
    } catch (_) {}
  }

  Future<void> _handleLogout() async {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        // No backgroundColor: the themed dialogTheme plate
        // (surfaceElevated + onSurface) is the measured pair.
        title: Text(
          context.tr('logout'),
          style:
              TextStyle(color: colors.onSurface, fontWeight: FontWeight.bold),
        ),
        content: Text(
          context.tr('logout_confirmation'),
          style: TextStyle(color: colors.onSurfaceMuted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              context.tr('cancel'),
              style: TextStyle(color: colors.onSurfaceMuted),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              context.tr('logout'),
              style:
                  TextStyle(color: colors.error, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _isLoading = true);
    try {
      // Stop all playing audio immediately on logout
      await EnhancedAudioPlayerService().stop();
      await _apiService.logout();
      await _oneSignal.removeExternalUserId();
      await _authService.signOut();
      await _authState.logout();
      if (mounted) context.go('/login');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.tr('logout_failed'))),
        );
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    // Not logged in — return the shared gate directly
    if (!_isLoading && _user == null) {
      return LoginGate(
        title: context.tr('profile'),
        featureHint: context.tr('login_gate_hint_profile'),
        showBackButton: true,
      );
    }

    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        elevation: 0,
        scrolledUnderElevation: 0,
        toolbarHeight: appBarToolbarHeight(context, titleFontSize: 22),
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios_rounded,
              color: colors.onBackground, size: 20),
          tooltip: context.tr('back'),
          onPressed: () => context.pop(),
        ),
        title: AppBarTitleText(
          context.tr('profile'),
          textAlign: TextAlign.center,
          style: TextStyle(
            color: colors.accentText,
            fontSize: 22,
            fontWeight: FontWeight.bold,
          ),
        ),
        centerTitle: true,
      ),
      body: _isLoading
          ? Center(child: CircularProgressIndicator(color: colors.primary))
          : _buildContent(),
    );
  }

  // ── Main profile content ──────────────────────────────────────────────────
  Widget _buildContent() {
    final user = _user!;
    final displayName = user.name.isNotEmpty ? user.name : 'Sadhak';

    final streakDays   = _parseInt(_meditationStats['currentStreak']);
    final totalMinutes = _parseInt(_meditationStats['totalDurationSeconds']) ~/ 60;
    final hours = totalMinutes ~/ 60;
    final mins  = totalMinutes % 60;
    final AppColorTokens colors = DesignTokens.of(context).colors;

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      // Task 30.9 (Requirement 12.7): the last item clears the device's own
      // bottom inset — the iOS home indicator, or Android's navigation bar,
      // which is widest in 3-button mode. This screen is a top-level route,
      // so there is no footer to reserve for; `bottomContentInset` resolves
      // to whichever of the two applies.
      padding: EdgeInsets.only(bottom: bottomContentInset(context)),
      child: Column(
        children: [
          const SizedBox(height: 8),

          // ── Avatar ──────────────────────────────────────────────────
          Center(
            child: Stack(
              children: [
                Container(
                  width: 120,
                  height: 120,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: colors.parchment,
                    border:
                        Border.all(color: colors.parchmentBorder, width: 2.5),
                  ),
                  child: ClipOval(
                    child: user.photo.isNotEmpty
                        ? AppImage.network(
                            user.photo,
                            width: 120,
                            height: 120,
                            fit: BoxFit.cover,
                          )
                        : Container(
                            color: colors.parchment,
                            child: Icon(Icons.person_rounded,
                                size: 60, color: colors.primary),
                          ),
                  ),
                ),
                Positioned(
                  bottom: 2,
                  right: 2,
                  child: Semantics(
                    label: context.tr('edit_profile'),
                    button: true,
                    child: GestureDetector(
                    onTap: _openEditProfile,
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: colors.surface,
                        shape: BoxShape.circle,
                        border: Border.all(
                            color: colors.parchmentBorder, width: 1.5),
                        boxShadow: [AppTheme.softShadow],
                      ),
                      child: Icon(Icons.edit_rounded,
                          size: 15, color: colors.primary),
                    ),
                  ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),

          // ── Name + subtitle ─────────────────────────────────────────
          Text(
            displayName,
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.bold,
              color: colors.accentText,
            ),
          ),
          const SizedBox(height: 4),

          // ── Unique user id (users.uid) with a copy button ───────────
          if (user.uid.isNotEmpty) _buildUidRow(user.uid, colors),
          // Text(
          //   context.tr('seeker_of_truth'),
          //   style: TextStyle(fontSize: 14, color: colors.onSurfaceMuted),
          // ),

          const SizedBox(height: 24),

          // ── Stats row ───────────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  child: _StatCard(
                    icon: '🔥',
                    iconBg: colors.parchment,
                    label: context.tr('sadhana_streak'),
                    value: '$streakDays ${context.tr('days')}',
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _StatCard(
                    icon: '⏱',
                    iconBg: colors.surfaceElevated,
                    label: context.tr('meditation_time'),
                    value: '${hours}h ${mins}m',
                    // Teal is not a role in this palette; `success` is the
                    // only green it defines, and the old #00897B measured
                    // 3.73:1 on the chip it was paired with.
                    valueColor: colors.success,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 24),

          // ── Menu items ──────────────────────────────────────────────
          _buildMenuSection([
            _MenuItem(
              icon: Icons.route_outlined,
              label: context.tr('my_journey'),
              subtitle: context.tr('track_your_progress'),
              onTap: () => context.push('/meditation/history'),
            ),
          ]),

          const SizedBox(height: 12),

          _buildMenuSection([
            _MenuItem(
              icon: Icons.edit_outlined,
              label: context.tr('edit_profile'),
              subtitle: context.tr('update_your_information'),
              onTap: _openEditProfile,
            ),
            _MenuItem(
              icon: Icons.brightness_6_outlined,
              label: context.tr('appearance'),
              subtitle: context.tr('appearance_subtitle'),
              onTap: () => context.push('/settings/theme'),
            ),
            _MenuItem(
              icon: Icons.language_outlined,
              label: context.tr('change_language'),
              subtitle: context.tr('app_language_preferences'),
              onTap: () => context.push('/settings/language'),
            ),
            _MenuItem(
              icon: Icons.help_outline_rounded,
              label: context.tr('help_support'),
              subtitle: context.tr('contact_guruji_team'),
              onTap: () => context.push('/guruji-connect'),
            ),
          ]),

          const SizedBox(height: 12),

          // ── Logout ──────────────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Semantics(
              label: context.tr('logout'),
              button: true,
              child: GestureDetector(
              onTap: _handleLogout,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 15),
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(14),
                  border:
                      Border.all(color: colors.error.withValues(alpha: 0.2)),
                  boxShadow: [AppTheme.softShadow],
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.logout_rounded, color: colors.error, size: 20),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        context.tr('logout'),
                        style: TextStyle(
                          color: colors.error,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              ),
            ),
          ),

          const SizedBox(height: 40),
        ],
      ),
    );
  }

  /// The user's unique id (`users.uid`, e.g. SKS-261221-00001) shown under the
  /// name, with a small button that copies it to the clipboard.
  Widget _buildUidRow(String uid, AppColorTokens colors) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: SelectableText(
            uid,
            maxLines: 1,
            style: TextStyle(
              fontSize: 13,
              letterSpacing: 0.3,
              color: colors.onSurfaceMuted,
            ),
          ),
        ),
        IconButton(
          icon: Icon(Icons.copy_rounded, size: 16, color: colors.onSurfaceMuted),
          tooltip: context.tr('copy_user_id'),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
          visualDensity: VisualDensity.compact,
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: uid));
            if (!mounted) return;
            ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(
                SnackBar(content: Text(context.tr('user_id_copied'))),
              );
          },
        ),
      ],
    );
  }

  Widget _buildMenuSection(List<_MenuItem> items) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [AppTheme.softShadow],
      ),
      child: Column(
        children: items.asMap().entries.map((e) {
          final i = e.key;
          final item = e.value;
          return Column(
            children: [
              _buildMenuItem(item),
              if (i < items.length - 1)
                Divider(
                  height: 1,
                  indent: 58,
                  color: colors.divider.withValues(alpha: 0.6),
                ),
            ],
          );
        }).toList(),
      ),
    );
  }

  Widget _buildMenuItem(_MenuItem item) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Semantics(
      label: item.label,
      button: true,
      child: GestureDetector(
      onTap: item.onTap,
      child: Container(
        // token-exempt: no fill at all — a transparent hit-test surface
        color: Colors.transparent,
        padding: const EdgeInsets.symmetric(
            horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: colors.parchment,
                borderRadius: BorderRadius.circular(10),
              ),
              // Bound to the parchment tile, not to the card behind it.
              child: Icon(item.icon, size: 20, color: colors.onParchment),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.label,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: colors.onSurface,
                    ),
                  ),
                  if (item.subtitle != null)
                    Text(
                      item.subtitle!,
                      style: TextStyle(
                          fontSize: 11, color: colors.onSurfaceMuted),
                    ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded,
                color: colors.onSurfaceMuted, size: 18),
          ],
        ),
      ),
      ),
    );
  }
}

// ── Stat card widget ──────────────────────────────────────────────────────────
class _StatCard extends StatelessWidget {
  final String icon;
  final Color iconBg;
  final String label;
  final String value;
  final Color? valueColor;

  const _StatCard({
    required this.icon,
    required this.iconBg,
    required this.label,
    required this.value,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [AppTheme.softShadow],
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: iconBg,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Center(
              child: Text(icon,
                  style: const TextStyle(fontSize: 22)),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style:
                      TextStyle(fontSize: 11, color: colors.onSurfaceMuted),
                ),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: valueColor ?? colors.onSurface,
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

// ── Menu item data class ──────────────────────────────────────────────────────
class _MenuItem {
  final IconData icon;
  final String label;
  final String? subtitle;
  final VoidCallback onTap;
  const _MenuItem({
    required this.icon,
    required this.label,
    this.subtitle,
    required this.onTap,
  });
}
