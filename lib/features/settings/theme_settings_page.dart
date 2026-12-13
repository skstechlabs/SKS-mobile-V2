// Profile → Appearance → Theme: the in-app System / Light / Dark setting
// (`.agents/tasks/dark-theme-overhaul/design.md`, "Settings: System / Light
// / Dark").
//
// The page reads the top-level `themeManager` through a `ListenableBuilder`
// rather than a `setState`, so the checkmark moves on the same frame as the
// palette even though this widget is not the one that owns the rebuild.
// There is deliberately no preview pane: tapping an option applies it
// immediately to the page you are standing on, which *is* the preview.
library;

import 'package:flutter/material.dart';

import '../../core/services/localization_service.dart';
import '../../core/theme/design_tokens.dart';
import '../../core/theme/theme_manager.dart';
import '../../main.dart' show themeManager;

class ThemeSettingsPage extends StatelessWidget {
  const ThemeSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: themeManager,
      builder: (BuildContext context, Widget? child) {
        final AppColorTokens colors = DesignTokens.of(context).colors;
        return Scaffold(
          backgroundColor: colors.background,
          appBar: AppBar(
            title: Text(context.tr('theme_mode')),
          ),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: <Widget>[
                _ThemeOption(
                  preference: ThemePreference.system,
                  icon: Icons.brightness_auto_outlined,
                  title: context.tr('theme_system'),
                  subtitle: context.tr('theme_system_desc'),
                ),
                const SizedBox(height: 12),
                _ThemeOption(
                  preference: ThemePreference.light,
                  icon: Icons.light_mode_outlined,
                  title: context.tr('theme_light'),
                  subtitle: context.tr('theme_light_desc'),
                ),
                const SizedBox(height: 12),
                _ThemeOption(
                  preference: ThemePreference.dark,
                  icon: Icons.dark_mode_outlined,
                  title: context.tr('theme_dark'),
                  subtitle: context.tr('theme_dark_desc'),
                ),
                const SizedBox(height: 20),
                // The footnote explaining the System option, composed from
                // the two strings that already describe it rather than a
                // fourth untranslated sentence.
                Text(
                  '${context.tr('theme_system')} — '
                  '${context.tr('theme_system_desc')}',
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.5,
                    color: colors.onSurfaceMuted,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// One selectable row. Tapping it applies the preference immediately —
/// `setPreference` notifies before it persists, so the palette and this
/// row's checkmark both land on the next frame.
class _ThemeOption extends StatelessWidget {
  const _ThemeOption({
    required this.preference,
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final ThemePreference preference;
  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    final bool isSelected = themeManager.preference == preference;

    return Semantics(
      button: true,
      selected: isSelected,
      label: title,
      child: Material(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: () => themeManager.setPreference(preference),
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isSelected ? colors.accentText : colors.outline,
                width: isSelected ? 2 : 1,
              ),
            ),
            child: Row(
              children: <Widget>[
                Icon(
                  icon,
                  size: 24,
                  color: isSelected ? colors.accentText : colors.onSurfaceMuted,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight:
                              isSelected ? FontWeight.w600 : FontWeight.w500,
                          color: colors.onSurface,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.4,
                          color: colors.onSurfaceMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                if (isSelected) ...<Widget>[
                  const SizedBox(width: 12),
                  Icon(
                    Icons.check_circle,
                    size: 22,
                    color: colors.accentText,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
