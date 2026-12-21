import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../theme/app_theme.dart';
import '../theme/design_tokens.dart';
import '../services/localization_service.dart';

/// Shared "not logged in" gate widget.
///
/// Used everywhere a feature requires authentication:
///   - ProfileScreen
///   - AuthGuard (Classes, etc.)
///   - MeditationJourneyPage
///   - MeditationHistoryPage / MeditationSessionsPage
///   - Any future gated screen
///
/// Always shows:
///   - Guruji logo + warm message about benefits of joining
///   - Login button
///   - Change Language option
///   - Help & Support option
///
/// Parameters:
///   [title]       — Screen heading, e.g. "My Profile"
///   [featureHint] — One short line specific to the feature, e.g. "track your meditation journey"
///   [useGoRouter] — true = context.go('/login'), false = context.push('/login')
///                   Default false (push) so back button works from inner screens
///   [showBackButton] — whether to show an appBar back button (default true)
class LoginGate extends StatelessWidget {
  final String title;
  final String? featureHint;
  final bool useGoRouter;
  final bool showBackButton;

  const LoginGate({
    super.key,
    required this.title,
    this.featureHint,
    this.useGoRouter = false,
    this.showBackButton = true,
  });

  @override
  Widget build(BuildContext context) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: showBackButton
            ? IconButton(
                icon: Icon(Icons.arrow_back_ios_rounded,
                    color: colors.onBackground, size: 20),
                tooltip: context.tr('go_back'),
                onPressed: () {
                  if (context.canPop())
                    context.pop();
                  else
                    context.go('/');
                },
              )
            : null,
        title: Text(
          title,
          style: TextStyle(
            color: colors.accentText,
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
        centerTitle: true,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                const SizedBox(height: 32),

                // ── Guruji logo ──────────────────────────────────────────
                Container(
                  width: 90,
                  height: 90,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      colors: [
                        colors.primary.withValues(alpha: 0.10),
                        colors.secondary.withValues(alpha: 0.08),
                      ],
                    ),
                    border: Border.all(
                        color: colors.primary.withValues(alpha: 0.25),
                        width: 2),
                  ),
                  child: ClipOval(
                    child: Image.asset(
                      'assets/images/Guruji_logo.JPG',
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Icon(
                          Icons.self_improvement,
                          size: 44,
                          color: colors.primary),
                    ),
                  ),
                ),

                const SizedBox(height: 24),

                // ── Headline ─────────────────────────────────────────────
                Text(
                  context.tr('welcome'),
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.bold,
                    color: colors.accentText,
                  ),
                ),

                const SizedBox(height: 6),

                Text(
                  context.tr('login_subtitle'),
                  style: TextStyle(
                      fontSize: 14, color: colors.onSurfaceMuted),
                  textAlign: TextAlign.center,
                ),

                const SizedBox(height: 24),

                // ── Benefits card ────────────────────────────────────────
                _BenefitsCard(featureHint: featureHint),

                const SizedBox(height: 28),

                // ── Login button ─────────────────────────────────────────
                // Task 30.9 (Requirement 7.5): no fixed height — the theme's
                // 52lp `minimumSize` floor keeps the resting height and lets
                // the label grow the button instead of being clipped by it.
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () {
                      if (useGoRouter) {
                        context.go('/login');
                      } else {
                        context.push('/login');
                      }
                    },
                    icon: Icon(Icons.login_rounded,
                        color: colors.onAccent, size: 20),
                    label: Text(
                      context.tr('login'),
                      style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: colors.onAccent),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: colors.accentFill,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14)),
                      elevation: 2,
                    ),
                  ),
                ),

                const SizedBox(height: 28),

                // ── Divider ──────────────────────────────────────────────
                Row(children: [
                  Expanded(
                      child: Divider(
                          color: colors.divider.withValues(alpha: 0.6))),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    // Full alpha: at the previous 0.7 this 12px label sat
                    // under the body-text floor on both canvases.
                    child: Text('or',
                        style: TextStyle(
                            fontSize: 12, color: colors.onSurfaceMuted)),
                  ),
                  Expanded(
                      child: Divider(
                          color: colors.divider.withValues(alpha: 0.6))),
                ]),

                const SizedBox(height: 20),

                // ── Quick-access options (no login needed) ───────────────
                _QuickTile(
                  icon: Icons.language_outlined,
                  title: context.tr('change_language'),
                  subtitle: context.tr('switch_language_subtitle'),
                  onTap: () => context.push('/settings/language'),
                ),
                const SizedBox(height: 10),
                _QuickTile(
                  icon: Icons.help_outline_rounded,
                  title: context.tr('help_support'),
                  subtitle: context.tr('contact_gurudev_team'),
                  onTap: () => context.push('/guruji-connect'),
                ),

                const SizedBox(height: 40),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── Benefits card ─────────────────────────────────────────────────────────────
class _BenefitsCard extends StatelessWidget {
  final String? featureHint;
  const _BenefitsCard({this.featureHint});

  @override
  Widget build(BuildContext context) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    final items = [
      if (featureHint != null && featureHint!.isNotEmpty) featureHint!,
      '🧘 Track your daily practice & meditation journey',
      '📊 See your progress, stats and leaderboard',
      '🔔 Get personalized spiritual reminders',
      '📚 Access your Kundalini Sadhana courses',
    ];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            colors.primary.withValues(alpha: 0.07),
            colors.secondary.withValues(alpha: 0.05),
          ],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
            color: colors.primary.withValues(alpha: 0.15), width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(Icons.emoji_events_rounded,
                color: colors.primary, size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                context.tr('login_gate_spiritual_family'),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  // Full alpha, as text: the previous 0.9 on this tinted
                  // card did not clear the body floor.
                  color: colors.accentText,
                ),
              ),
            ),
          ]),
          const SizedBox(height: 12),
          ...items.map((item) => Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.check_circle_rounded,
                        color: colors.primary, size: 15),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        item,
                        style: TextStyle(
                            fontSize: 13,
                            color: colors.onSurface,
                            height: 1.4),
                      ),
                    ),
                  ],
                ),
              )),
        ],
      ),
    );
  }
}

// ── Quick-access tile (no login needed) ───────────────────────────────────────
class _QuickTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _QuickTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Semantics(
      label: title,
      button: true,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: colors.divider),
            boxShadow: [AppTheme.softShadow],
          ),
          child: Row(children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: colors.parchment,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, size: 20, color: colors.primary),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: colors.onSurface)),
                  Text(subtitle,
                      style: TextStyle(
                          fontSize: 11, color: colors.onSurfaceMuted)),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded,
                color: colors.onSurfaceMuted, size: 18),
          ]),
        ),
      ),
    );
  }
}
