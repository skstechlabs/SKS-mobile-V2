import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/services/localization_service.dart';
import '../../core/theme/content_screens_theme_helpers.dart';
import '../../core/theme/design_tokens.dart';
import '../../core/widgets/app_image.dart';
import '../../core/widgets/bottom_chrome.dart';
import 'about_widgets.dart';

/// "About SKS": the organisation's intro, then circles that open About Gurudev
/// (the journey slides) and Our Ashrams on the first row, and Our Mission, Our
/// Vision and Our Values on the second.
///
/// Every container grows with its text (no fixed heights, no ellipsis), and a
/// row's circles are sized from the available width, so nothing is clipped at
/// large OS font sizes on Android or iOS.
class AboutSksPage extends StatelessWidget {
  const AboutSksPage({super.key});

  @override
  Widget build(BuildContext context) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Scaffold(
      backgroundColor: contentBackground(context),
      appBar: aboutAppBar(context, context.tr('about_sks_title')),
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding:
            EdgeInsets.fromLTRB(16, 0, 16, 28 + bottomContentInset(context)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ── Hero ────────────────────────────────────────────────────
            Center(
              child: DivineGlow(
                size: 132,
                child: GoldRingCircle(
                  diameter: 132,
                  child: dimmedInDark(
                    context,
                    Image.asset(
                      'assets/images/Guruji_logo.JPG',
                      width: 126,
                      height: 126,
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
              ),
            ),
            Text(
              context.tr('about_sks_org_name'),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: colors.accentText,
                  ),
            ),
            const SizedBox(height: 14),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 40),
              child: GoldOrnament(),
            ),
            const SizedBox(height: 18),

            // ── Intro text ──────────────────────────────────────────────
            AboutPanel(
              child: Text(
                context.tr('about_sks_intro'),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      height: 1.75,
                      letterSpacing: 0.2,
                      color: colors.onSurface,
                    ),
              ),
            ),
            const SizedBox(height: 28),

            Text(
              context.tr('about_sks_explore'),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: colors.onBackground,
                  ),
            ),
            const SizedBox(height: 16),

            // ── Row 1: About Gurudev, Our Ashrams ───────────────────────
            _CircleRow(
              maxDiameter: 112,
              items: [
                _CircleItem(
                  label: context.tr('about_gurudev_title'),
                  onTap: () => context.push('/guru-journey'),
                  icon: (d) => dimmedInDark(
                    context,
                    Image.asset(
                      'assets/images/icons/guruji-icon.png',
                      width: d,
                      height: d,
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
                _CircleItem(
                  label: context.tr('about_ashrams_title'),
                  onTap: () => context.push('/about-sks/ashrams'),
                  icon: (d) => Icon(
                    kAshramsIcon,
                    size: d * 0.66,
                    color: colors.secondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),

            // ── Row 2: Mission, Vision, Values ──────────────────────────
            _CircleRow(
              maxDiameter: 96,
              items: [
                _CircleItem(
                  label: context.tr('our_mission'),
                  onTap: () => context.push('/about-sks/mission'),
                  icon: (d) => Icon(
                    kMissionIcon,
                    size: d * 0.58,
                    color: colors.secondary,
                  ),
                ),
                _CircleItem(
                  label: context.tr('our_vision'),
                  onTap: () => context.push('/about-sks/vision'),
                  icon: (d) => Icon(
                    kVisionIcon,
                    size: d * 0.58,
                    color: colors.secondary,
                  ),
                ),
                _CircleItem(
                  label: context.tr('our_values'),
                  onTap: () => context.push('/about-sks/values'),
                  icon: (d) => Icon(
                    kValuesIcon,
                    size: d * 0.58,
                    color: colors.secondary,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CircleItem {
  const _CircleItem({
    required this.label,
    required this.onTap,
    required this.icon,
  });

  final String label;
  final VoidCallback onTap;

  /// Builds the icon for a circle of the given inner diameter.
  final Widget Function(double diameter) icon;
}

/// A centered row of equal-width circles that wraps instead of overflowing.
class _CircleRow extends StatelessWidget {
  const _CircleRow({required this.items, required this.maxDiameter});

  final List<_CircleItem> items;
  final double maxDiameter;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const double gap = 12;
        final int n = items.length;
        final double itemWidth = (constraints.maxWidth - gap * (n - 1)) / n;
        final double diameter =
            itemWidth - 8 < maxDiameter ? itemWidth - 8 : maxDiameter;
        return Wrap(
          spacing: gap,
          runSpacing: 24,
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.start,
          children: [
            for (final _CircleItem item in items)
              SizedBox(
                width: itemWidth,
                child: _CircleLink(item: item, diameter: diameter),
              ),
          ],
        );
      },
    );
  }
}

/// One tappable circle with a gold ring and a label that wraps below it.
class _CircleLink extends StatelessWidget {
  const _CircleLink({required this.item, required this.diameter});

  final _CircleItem item;
  final double diameter;

  @override
  Widget build(BuildContext context) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Semantics(
      label: item.label,
      button: true,
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: item.onTap,
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                GoldRingCircle(
                  diameter: diameter,
                  child: item.icon(diameter - 6),
                ),
                const SizedBox(height: 10),
                Text(
                  item.label,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: colors.accentText,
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
