// Test for task 31.2 (Requirement 13.3): fix contrast violations for TEXT
// colors (as opposed to task 20.2/Property 5, which covers icon colors).
//
// WCAG AA thresholds (Requirement 13.3): 4.5:1 for normal text; 3:1 for
// large text, defined as text at least 18pt (24 logical pixels) in regular
// weight or at least 14pt (18.66 logical pixels) in bold weight.
//
// This file enumerates every real foreground/background TEXT pair rendered
// by `AppTheme.lightTheme` and `ThemeManager._buildThemeData` (light and
// dark) — the "core chrome" styled by Design_Tokens/Theme_Manager — computes
// its actual contrast ratio via `contrast_ratio.dart`'s `contrastRatio()`,
// and asserts it meets whichever WCAG AA threshold applies to that pair's
// real rendered font size/weight.
//
// Scope note: this file checks TEXT pairs only. The existing icon-contrast
// tests (`dark_mode_contrast_test.dart`, `design_tokens_contrast_property_test.dart`,
// task 20.2) are untouched by task 31.2 and continue to cover
// `AppColorTokens.selectedIconColor`/`unselectedIconColor` against
// `background`/`surface`.
//
// Known, deferred finding (NOT asserted below — see `theme_manager.dart`'s
// `elevatedButtonTheme` comment and `app_theme.dart`'s matching
// `elevatedButtonTheme`): the white label on the primary `ElevatedButton`
// fill measures ~4.09:1 against `AppTheme.primary`/`colors.primary` — just
// under the 4.5:1 normal-text floor for its 15px/w600 label, which does not
// qualify for the 3:1 large-text exemption. Fixing it would require
// changing `colors.primary`/`AppTheme.primary` itself (the foreground is
// already pure white and cannot be adjusted to gain contrast), which would
// contradict `atomic_theme_application_test.dart`'s existing, intentional
// assertion that this fill equals `DesignTokens.{light,dark}.colors.primary`
// exactly (Requirement 14.6). This is recorded here, and in the task 31.2
// report, as a deferred finding for Approver review rather than silently
// changed.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spiritual_app/core/theme/app_theme.dart';
import 'package:spiritual_app/core/theme/contrast_ratio.dart';
import 'package:spiritual_app/core/theme/design_tokens.dart';
import 'package:spiritual_app/core/theme/theme_manager.dart';

/// WCAG AA contrast thresholds (Requirement 13.3).
const double _normalTextThreshold = 4.5;
const double _largeTextThreshold = 3.0;

/// Requirement 13.3's large-text size cutoffs, in logical pixels (the unit
/// Flutter's `TextStyle.fontSize` uses): 18pt == 24px regular weight, or
/// 14pt == 18.66px bold weight.
const double _largeTextRegularPx = 24.0;
const double _largeTextBoldPx = 18.66;

/// Returns the WCAG AA threshold that applies to text rendered at
/// [fontSize] logical pixels and [weight], per Requirement 13.3.
double _thresholdFor(double fontSize, FontWeight weight) {
  final bool isBold = weight.index >= FontWeight.bold.index; // >= w700
  final bool isLarge = isBold
      ? fontSize >= _largeTextBoldPx
      : fontSize >= _largeTextRegularPx;
  return isLarge ? _largeTextThreshold : _normalTextThreshold;
}

/// A single real text-color/background-color pair under test.
class _TextPair {
  const _TextPair({
    required this.description,
    required this.foreground,
    required this.background,
    required this.fontSize,
    this.weight = FontWeight.normal,
  });

  final String description;
  final Color foreground;
  final Color background;
  final double fontSize;
  final FontWeight weight;

  double get threshold => _thresholdFor(fontSize, weight);
}

void main() {
  // `ThemeManager.light`/`.dark` resolve their font family/textTheme
  // through `google_fonts` (task 21.1), which needs `rootBundle` — i.e. a
  // live Flutter binding — even for the plain (non-`testWidgets`) `test()`
  // calls below (mirrors `theme_manager_test.dart`'s same requirement).
  TestWidgetsFlutterBinding.ensureInitialized();

  group(
    'Text contrast (Requirement 13.3) — AppTheme.lightTheme (legacy, '
    'light-only)',
    () {
      final ThemeData theme = AppTheme.lightTheme;
      final List<_TextPair> pairs = <_TextPair>[
        _TextPair(
          description: 'textTheme.bodyLarge (textPrimary) on cream',
          foreground: theme.textTheme.bodyLarge!.color!,
          background: AppTheme.cream,
          fontSize: theme.textTheme.bodyLarge!.fontSize!,
          weight: theme.textTheme.bodyLarge!.fontWeight ?? FontWeight.normal,
        ),
        _TextPair(
          description: 'textTheme.bodyLarge (textPrimary) on cardSurface',
          foreground: theme.textTheme.bodyLarge!.color!,
          background: AppTheme.cardSurface,
          fontSize: theme.textTheme.bodyLarge!.fontSize!,
          weight: theme.textTheme.bodyLarge!.fontWeight ?? FontWeight.normal,
        ),
        _TextPair(
          description: 'textTheme.bodyMedium (textSecondary) on cream',
          foreground: theme.textTheme.bodyMedium!.color!,
          background: AppTheme.cream,
          fontSize: theme.textTheme.bodyMedium!.fontSize!,
          weight: theme.textTheme.bodyMedium!.fontWeight ?? FontWeight.normal,
        ),
        _TextPair(
          description: 'textTheme.bodyMedium (textSecondary) on cardSurface',
          foreground: theme.textTheme.bodyMedium!.color!,
          background: AppTheme.cardSurface,
          fontSize: theme.textTheme.bodyMedium!.fontSize!,
          weight: theme.textTheme.bodyMedium!.fontWeight ?? FontWeight.normal,
        ),
        _TextPair(
          description: 'textTheme.bodySmall (textCaption) on cream',
          foreground: theme.textTheme.bodySmall!.color!,
          background: AppTheme.cream,
          fontSize: theme.textTheme.bodySmall!.fontSize!,
          weight: theme.textTheme.bodySmall!.fontWeight ?? FontWeight.normal,
        ),
        _TextPair(
          description: 'textTheme.bodySmall (textCaption) on cardSurface',
          foreground: theme.textTheme.bodySmall!.color!,
          background: AppTheme.cardSurface,
          fontSize: theme.textTheme.bodySmall!.fontSize!,
          weight: theme.textTheme.bodySmall!.fontWeight ?? FontWeight.normal,
        ),
        _TextPair(
          description: 'inputDecorationTheme.hintStyle (textCaption) on '
              'inputBg',
          foreground: theme.inputDecorationTheme.hintStyle!.color!,
          background: AppTheme.inputBg,
          fontSize: theme.inputDecorationTheme.hintStyle!.fontSize!,
        ),
        _TextPair(
          description: 'outlinedButtonTheme label (primaryButton) on cream',
          foreground:
              theme.outlinedButtonTheme.style!.foregroundColor!.resolve({})!,
          background: AppTheme.cream,
          fontSize: theme.outlinedButtonTheme.style!.textStyle
              ?.resolve({})?.fontSize ?? 15,
          weight: theme.outlinedButtonTheme.style!.textStyle
                  ?.resolve({})?.fontWeight ??
              FontWeight.w600,
        ),
        _TextPair(
          description: 'outlinedButtonTheme label (primaryButton) on '
              'cardSurface',
          foreground:
              theme.outlinedButtonTheme.style!.foregroundColor!.resolve({})!,
          background: AppTheme.cardSurface,
          fontSize: theme.outlinedButtonTheme.style!.textStyle
              ?.resolve({})?.fontSize ?? 15,
          weight: theme.outlinedButtonTheme.style!.textStyle
                  ?.resolve({})?.fontWeight ??
              FontWeight.w600,
        ),
        _TextPair(
          description: 'bottomNavigationBarTheme.selectedLabelStyle '
              '(primaryButton) on cardSurface',
          foreground: theme.bottomNavigationBarTheme.selectedLabelStyle!.color!,
          background: AppTheme.cardSurface,
          fontSize:
              theme.bottomNavigationBarTheme.selectedLabelStyle!.fontSize!,
          weight: theme.bottomNavigationBarTheme.selectedLabelStyle!
                  .fontWeight ??
              FontWeight.normal,
        ),
        _TextPair(
          description: 'bottomNavigationBarTheme.unselectedLabelStyle '
              '(textSecondary) on cardSurface',
          foreground: theme.bottomNavigationBarTheme.unselectedItemColor!,
          background: AppTheme.cardSurface,
          fontSize:
              theme.bottomNavigationBarTheme.unselectedLabelStyle!.fontSize!,
          weight: theme.bottomNavigationBarTheme.unselectedLabelStyle!
                  .fontWeight ??
              FontWeight.normal,
        ),
        _TextPair(
          description: 'chipTheme.labelStyle (primaryButton) on tagBg',
          foreground: theme.chipTheme.labelStyle!.color!,
          background: AppTheme.tagBg,
          fontSize: theme.chipTheme.labelStyle!.fontSize!,
          weight: theme.chipTheme.labelStyle!.fontWeight ?? FontWeight.normal,
        ),
      ];

      for (final _TextPair pair in pairs) {
        test('${pair.description} meets its ${pair.threshold}:1 threshold',
            () {
          final double ratio = contrastRatio(pair.foreground, pair.background);

          expect(
            ratio,
            greaterThanOrEqualTo(pair.threshold),
            reason: '${pair.description}: foreground ${pair.foreground} '
                'against background ${pair.background} at '
                '${pair.fontSize}px has contrast ratio $ratio, below the '
                'required ${pair.threshold}:1 (Requirement 13.3)',
          );
        });
      }
    },
  );

  group(
    'Text contrast (Requirement 13.3) — ThemeManager._buildThemeData '
    '(light + dark)',
    () {
      final ThemeManager manager = ThemeManager();

      for (final Brightness brightness in Brightness.values) {
        final ThemeData theme =
            brightness == Brightness.dark ? manager.dark : manager.light;
        final AppColorTokens colors = (brightness == Brightness.dark
                ? DesignTokens.dark
                : DesignTokens.light)
            .colors;
        final String paletteName = brightness == Brightness.dark
            ? 'dark'
            : 'light';

        final List<_TextPair> pairs = <_TextPair>[
          _TextPair(
            description: '$paletteName textTheme.bodyLarge on background',
            foreground: theme.textTheme.bodyLarge!.color!,
            background: colors.background,
            fontSize: theme.textTheme.bodyLarge!.fontSize!,
            weight: theme.textTheme.bodyLarge!.fontWeight ?? FontWeight.normal,
          ),
          _TextPair(
            description: '$paletteName textTheme.bodyLarge on surface',
            foreground: theme.textTheme.bodyLarge!.color!,
            background: colors.surface,
            fontSize: theme.textTheme.bodyLarge!.fontSize!,
            weight: theme.textTheme.bodyLarge!.fontWeight ?? FontWeight.normal,
          ),
          _TextPair(
            description: '$paletteName textTheme.headlineLarge on '
                'background',
            foreground: theme.textTheme.headlineLarge!.color!,
            background: colors.background,
            fontSize: theme.textTheme.headlineLarge!.fontSize!,
            weight:
                theme.textTheme.headlineLarge!.fontWeight ?? FontWeight.normal,
          ),
          _TextPair(
            description: '$paletteName textTheme.bodyMedium on background',
            foreground: theme.textTheme.bodyMedium!.color!,
            background: colors.background,
            fontSize: theme.textTheme.bodyMedium!.fontSize!,
            weight:
                theme.textTheme.bodyMedium!.fontWeight ?? FontWeight.normal,
          ),
          _TextPair(
            description: '$paletteName textTheme.bodyMedium on surface',
            foreground: theme.textTheme.bodyMedium!.color!,
            background: colors.surface,
            fontSize: theme.textTheme.bodyMedium!.fontSize!,
            weight:
                theme.textTheme.bodyMedium!.fontWeight ?? FontWeight.normal,
          ),
          _TextPair(
            description: '$paletteName textTheme.bodySmall on background',
            foreground: theme.textTheme.bodySmall!.color!,
            background: colors.background,
            fontSize: theme.textTheme.bodySmall!.fontSize!,
            weight:
                theme.textTheme.bodySmall!.fontWeight ?? FontWeight.normal,
          ),
          _TextPair(
            description: '$paletteName textTheme.bodySmall on surface',
            foreground: theme.textTheme.bodySmall!.color!,
            background: colors.surface,
            fontSize: theme.textTheme.bodySmall!.fontSize!,
            weight:
                theme.textTheme.bodySmall!.fontWeight ?? FontWeight.normal,
          ),
          _TextPair(
            description: '$paletteName inputDecorationTheme.hintStyle on '
                'inputFillColor',
            foreground: theme.inputDecorationTheme.hintStyle!.color!,
            background: colors.inputFillColor,
            fontSize: theme.inputDecorationTheme.hintStyle!.fontSize!,
          ),
          _TextPair(
            description: '$paletteName appBarTheme.titleTextStyle on '
                'background',
            foreground: theme.appBarTheme.titleTextStyle!.color!,
            background: colors.background,
            fontSize: theme.appBarTheme.titleTextStyle!.fontSize!,
            weight: theme.appBarTheme.titleTextStyle!.fontWeight ??
                FontWeight.normal,
          ),
          _TextPair(
            description: '$paletteName outlinedButtonTheme label on '
                'background',
            foreground:
                theme.outlinedButtonTheme.style!.foregroundColor!.resolve({})!,
            background: colors.background,
            fontSize: theme.outlinedButtonTheme.style!.textStyle
                ?.resolve({})?.fontSize ?? 15,
            weight: theme.outlinedButtonTheme.style!.textStyle
                    ?.resolve({})?.fontWeight ??
                FontWeight.w600,
          ),
          _TextPair(
            description: '$paletteName outlinedButtonTheme label on '
                'surface',
            foreground:
                theme.outlinedButtonTheme.style!.foregroundColor!.resolve({})!,
            background: colors.surface,
            fontSize: theme.outlinedButtonTheme.style!.textStyle
                ?.resolve({})?.fontSize ?? 15,
            weight: theme.outlinedButtonTheme.style!.textStyle
                    ?.resolve({})?.fontWeight ??
                FontWeight.w600,
          ),
          _TextPair(
            description: '$paletteName bottomNavigationBarTheme selected '
                'label on surface',
            foreground: theme.bottomNavigationBarTheme.selectedLabelStyle
                    ?.color ??
                theme.bottomNavigationBarTheme.selectedItemColor!,
            background: colors.surface,
            fontSize:
                theme.bottomNavigationBarTheme.selectedLabelStyle!.fontSize!,
            weight: theme.bottomNavigationBarTheme.selectedLabelStyle!
                    .fontWeight ??
                FontWeight.normal,
          ),
          _TextPair(
            description: '$paletteName bottomNavigationBarTheme '
                'unselected label on surface',
            foreground: theme.bottomNavigationBarTheme.unselectedItemColor!,
            background: colors.surface,
            fontSize: theme.bottomNavigationBarTheme.unselectedLabelStyle!
                .fontSize!,
            weight: theme.bottomNavigationBarTheme.unselectedLabelStyle!
                    .fontWeight ??
                FontWeight.normal,
          ),
          _TextPair(
            description: '$paletteName chipTheme.labelStyle on tagBg',
            foreground: theme.chipTheme.labelStyle!.color!,
            background: AppTheme.tagBg,
            fontSize: theme.chipTheme.labelStyle!.fontSize!,
            weight: theme.chipTheme.labelStyle!.fontWeight ?? FontWeight.normal,
          ),
        ];

        for (final _TextPair pair in pairs) {
          test('${pair.description} meets its ${pair.threshold}:1 threshold',
              () {
            final double ratio =
                contrastRatio(pair.foreground, pair.background);

            expect(
              ratio,
              greaterThanOrEqualTo(pair.threshold),
              reason: '${pair.description}: foreground ${pair.foreground} '
                  'against background ${pair.background} at '
                  '${pair.fontSize}px has contrast ratio $ratio, below the '
                  'required ${pair.threshold}:1 (Requirement 13.3)',
            );
          });
        }
      }
    },
  );
}
