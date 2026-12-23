import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../theme/design_tokens.dart';
import '../../features/auth/auth_state.dart';
import 'login_gate.dart';
import '../services/localization_service.dart';

/// Wraps a widget that requires login.
/// - Not logged in → shows login prompt
/// - Logged in but blocked → shows blocked screen (cannot access classes)
/// - Logged in and not blocked → shows the child
///
/// On every mount it silently refreshes the block status from the server
/// so that admin block/unblock takes effect immediately without sign-out.
class AuthGuard extends StatefulWidget {
  final Widget child;
  /// Already-localized feature name. Falls back to a localized generic label.
  final String? featureName;

  const AuthGuard({
    super.key,
    required this.child,
    this.featureName,
  });

  @override
  State<AuthGuard> createState() => _AuthGuardState();
}

class _AuthGuardState extends State<AuthGuard> {
  final AuthState _authState = AuthState();

  @override
  void initState() {
    super.initState();
    _authState.addListener(_onAuthChanged);
    // Refresh block status every time this guard mounts (i.e. every time
    // the user navigates to a guarded screen like Classes).
    // Fire and forget — do NOT await so the screen renders immediately.
    _refreshBlockStatus();
  }

  @override
  void dispose() {
    _authState.removeListener(_onAuthChanged);
    super.dispose();
  }

  void _onAuthChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _refreshBlockStatus() async {
    if (_authState.isAuthenticated) {
      await _authState.refreshBlockStatus();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_authState.isAuthenticated) {
      return _buildLoginPrompt(context);
    }

    if (_authState.isBlocked) {
      return _buildBlockedScreen(context, _authState.user?.blockReason);
    }

    return widget.child;
  }

  // ── Not logged in — shared LoginGate ─────────────────────────────────────
  Widget _buildLoginPrompt(BuildContext context) {
    final String featureName =
        widget.featureName ?? context.tr('login_gate_this_feature');
    return LoginGate(
      title: featureName,
      featureHint: context
          .tr('login_gate_hint_access')
          .replaceAll('{feature}', featureName),
      showBackButton: true,
    );
  }

  // ── Blocked ────────────────────────────────────────────────────────────────
  Widget _buildBlockedScreen(BuildContext context, String? reason) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 120,
                  height: 120,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: colors.error.withValues(alpha: 0.1),
                  ),
                  child: Icon(Icons.block, size: 60, color: colors.error),
                ),
                const SizedBox(height: 32),
                Text(
                  context.tr('access_restricted'),
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: colors.error,
                      ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                Text(
                  context.tr('classes_access_restricted_message'),
                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        color: colors.onSurfaceMuted,
                        height: 1.5,
                      ),
                  textAlign: TextAlign.center,
                ),
                if (reason != null && reason.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: colors.error.withValues(alpha: 0.05),
                      borderRadius: BorderRadius.circular(12),
                      border:
                          Border.all(color: colors.error.withValues(alpha: 0.2)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.info_outline, color: colors.error, size: 20),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            reason,
                            style: TextStyle(
                              color: colors.error,
                              fontSize: 14,
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 32),
                Text(
                  context.tr('contact_support_if_mistake'),
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceMuted,
                      ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 32),
                // Task 30.9 (Requirement 7.5): a 56lp floor in the button's
                // own style rather than a fixed-height wrapper, so the label
                // grows the button instead of being clipped by it while the
                // resting height stays exactly where it was.
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () => context.go('/'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: colors.accentFill,
                      foregroundColor: colors.onAccent,
                      minimumSize: const Size(0, 56),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16)),
                    ),
                    child: Text(
                      context.tr('go_to_home'),
                      style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: colors.onAccent),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
