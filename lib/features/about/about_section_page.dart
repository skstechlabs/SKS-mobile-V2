import 'package:flutter/material.dart';

import '../../core/services/localization_service.dart';
import '../../core/theme/content_screens_theme_helpers.dart';
import '../../core/theme/design_tokens.dart';
import '../../core/widgets/bottom_chrome.dart';
import 'about_widgets.dart';

/// Which About SKS section a [AboutSectionPage] shows.
enum AboutSection { mission, vision, coreValues }

/// Our Mission, Our Vision and Our Values, each on its own page, opened from
/// the circles on the About SKS page.
class AboutSectionPage extends StatelessWidget {
  const AboutSectionPage({super.key, required this.section});

  final AboutSection section;

  String _title(BuildContext context) {
    switch (section) {
      case AboutSection.mission:
        return context.tr('our_mission');
      case AboutSection.vision:
        return context.tr('our_vision');
      case AboutSection.coreValues:
        return context.tr('our_values');
    }
  }

  IconData get _icon {
    switch (section) {
      case AboutSection.mission:
        return kMissionIcon;
      case AboutSection.vision:
        return kVisionIcon;
      case AboutSection.coreValues:
        return kValuesIcon;
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    final String title = _title(context);
    return Scaffold(
      backgroundColor: contentBackground(context),
      appBar: aboutAppBar(context, title),
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
            16, 0, 16, 28 + bottomContentInset(context)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: DivineGlow(
                size: 124,
                child: GoldRingCircle(
                  diameter: 124,
                  child: Icon(_icon, size: 68, color: colors.secondary),
                ),
              ),
            ),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: colors.accentText,
                  ),
            ),
            const SizedBox(height: 14),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 40),
              child: GoldOrnament(),
            ),
            const SizedBox(height: 20),
            AboutPanel(child: _content(context, colors)),
          ],
        ),
      ),
    );
  }

  Widget _content(BuildContext context, AppColorTokens colors) {
    if (section == AboutSection.coreValues) {
      final List<(String, IconData)> values = <(String, IconData)>[
        (context.tr('value_surrenderance'), Icons.favorite_border),
        (context.tr('value_practice'), Icons.self_improvement),
        (context.tr('value_service'), Icons.volunteer_activism),
        (context.tr('value_gratitude'), Icons.spa),
        (context.tr('value_acceptance_forgiveness'), Icons.healing),
      ];
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: colors.parchment,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (int i = 0; i < values.length; i++) ...[
              if (i > 0) const SizedBox(height: 16),
              _ValueRow(values[i].$1, values[i].$2),
            ],
          ],
        ),
      );
    }
    final String body = section == AboutSection.mission
        ? context.tr('mission_text')
        : context.tr('vision_text');
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.parchment,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(
        body,
        textAlign: TextAlign.justify,
        // token-exempt: typography reuse only, the colour is overridden below
        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
              height: 1.8,
              letterSpacing: 0.2,
              color: colors.onParchmentMuted,
            ),
      ),
    );
  }
}

class _ValueRow extends StatelessWidget {
  const _ValueRow(this.title, this.icon);

  final String title;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Row(
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: colors.accentGradientStops),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(icon, color: colors.onAccent, size: 22),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Text(
            title,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: colors.onParchment,
                ),
          ),
        ),
      ],
    );
  }
}
