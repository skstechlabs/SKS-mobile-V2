import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/content_screens_theme_helpers.dart';
import '../../core/theme/design_tokens.dart';
import '../../core/widgets/app_bar_title.dart';
import '../../core/services/localization_service.dart';

/// Icons for the About SKS sections. Plain Material glyphs tinted with the
/// theme's gold, so they follow the light and dark themes like the rest of the
/// app instead of using baked-in artwork.
const IconData kMissionIcon = Icons.flag_rounded;
const IconData kVisionIcon = Icons.visibility_rounded;
const IconData kValuesIcon = Icons.favorite_rounded;
const IconData kAshramsIcon = Icons.temple_hindu;

/// Back that works whether the page was pushed (normal) or is the only route
/// (deep link): pops when it can, otherwise goes home.
void aboutBack(BuildContext context) {
  if (context.canPop()) {
    context.pop();
  } else {
    context.go('/');
  }
}

/// Shared app bar for the About SKS pages. The title wraps instead of
/// ellipsizing and the toolbar grows with the OS text size.
PreferredSizeWidget aboutAppBar(BuildContext context, String title) {
  return AppBar(
    backgroundColor: contentBackground(context),
    elevation: 0,
    scrolledUnderElevation: 0,
    toolbarHeight: appBarToolbarHeight(context, titleFontSize: 18),
    leading: IconButton(
      icon: Icon(Icons.arrow_back, color: contentTextPrimary(context)),
      tooltip: context.tr('back'),
      onPressed: () => aboutBack(context),
    ),
    title: AppBarTitleText(
      title,
      style: TextStyle(
        color: contentTextPrimary(context),
        fontSize: 18,
        fontWeight: FontWeight.bold,
      ),
    ),
  );
}

/// Soft golden glow behind a hero element, so the page reads as "lit from
/// within" in both light and dark themes.
class DivineGlow extends StatelessWidget {
  const DivineGlow({super.key, required this.size, required this.child});

  final double size;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return SizedBox(
      width: size * 1.5,
      height: size * 1.5,
      child: Stack(
        alignment: Alignment.center,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  colors.secondary.withValues(alpha: 0.30),
                  colors.secondary.withValues(alpha: 0.0),
                ],
              ),
            ),
            child: SizedBox(width: size * 1.5, height: size * 1.5),
          ),
          child,
        ],
      ),
    );
  }
}

/// A circle with a gold ring around [child].
class GoldRingCircle extends StatelessWidget {
  const GoldRingCircle({
    super.key,
    required this.diameter,
    required this.child,
    this.ring = 3,
  });

  final double diameter;
  final double ring;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Container(
      width: diameter,
      height: diameter,
      padding: EdgeInsets.all(ring),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: AppTheme.goldGradient,
        boxShadow: [
          BoxShadow(
            color: colors.secondary.withValues(alpha: 0.35),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Container(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: colors.parchment,
        ),
        child: ClipOval(child: Center(child: child)),
      ),
    );
  }
}

/// A thin gold rule with a diamond in the middle.
class GoldOrnament extends StatelessWidget {
  const GoldOrnament({super.key});

  @override
  Widget build(BuildContext context) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    Widget line(bool fadeLeft) => Expanded(
          child: Container(
            height: 1.5,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: fadeLeft ? Alignment.centerLeft : Alignment.centerRight,
                end: fadeLeft ? Alignment.centerRight : Alignment.centerLeft,
                colors: [
                  colors.secondary.withValues(alpha: 0.0),
                  colors.secondary,
                ],
              ),
            ),
          ),
        );
    return Row(
      children: [
        line(true),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Icon(Icons.auto_awesome, size: 16, color: colors.secondary),
        ),
        line(false),
      ],
    );
  }
}

/// A bordered content panel that grows with its child.
class AboutPanel extends StatelessWidget {
  const AboutPanel({super.key, required this.child, this.padding = 20});

  final Widget child;
  final double padding;

  @override
  Widget build(BuildContext context) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(padding),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
            color: colors.secondary.withValues(alpha: 0.45), width: 1.2),
        boxShadow: [AppTheme.softShadow],
      ),
      child: child,
    );
  }
}
