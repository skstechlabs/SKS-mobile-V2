// Design_Tokens model — Phase 4 of the UI Modernization & Production
// Readiness initiative (`.kiro/specs/ui-modernization-production-readiness`,
// task 18).
//
// This file defines the full token shape described in design.md's
// "Design_Tokens and Theme_Manager" section: `AppColorTokens`,
// `AppTypographyTokens`, and the `DesignTokens` container that ties them
// together with the spacing/radius/elevation scales.
//
// Relationship to other files in this directory:
//   - `app_theme.dart` remains the source of truth for the raw color/shadow
//     values; nothing here invents a new color — every value is read from
//     `AppTheme`.
//   - `design_tokens_stub.dart` (task 10.1) is a temporary, narrower stand-in
//     for just the icon selected/unselected colors, used to unblock the
//     Icon_System ahead of this model. Task 20 replaces every reference to
//     the stub with `DesignTokens.of(context).colors`. This file does not
//     modify or depend on the stub.
//   - The `ThemeExtension` (`DesignTokensThemeExtension`) that rides along
//     with `ThemeData` so `DesignTokens.of(context)` switches atomically
//     with `Theme.of(context)` is task 19's responsibility (`ThemeManager`).
//     Until that extension is registered, `DesignTokens.of()` below falls
//     back to a brightness-based default pair (see its doc comment).
//
// Design choice — per-brightness instances rather than a brightness-aware
// single class: `AppColorTokens` and `DesignTokens` each expose a `light`
// and a `dark` static instance (mirroring the stub's
// `Brightness`-parameterized approach) instead of taking a `Brightness`
// parameter on every accessor. This keeps `DesignTokens.of(context)` a
// simple lookup/selection (pick the right precomputed instance) rather than
// a class whose getters branch internally, which is the shape task 19's
// `ThemeExtension` wiring expects to plug in directly.
library;

import 'package:flutter/material.dart';

import 'app_theme.dart';

/// Color-role tokens referenced by the Theme_Manager and the Icon_System
/// (Requirements 6.1, 3.6, 3.7).
///
/// All values are sourced from the existing palette in [AppTheme] — none are
/// invented here.
@immutable
class AppColorTokens {
  const AppColorTokens({
    required this.primary,
    required this.secondary,
    required this.background,
    required this.surface,
    required this.selectedIconColor,
    required this.unselectedIconColor,
    required this.divider,
    required this.inputFillColor,
    required this.success,
    required this.badge,
  });

  /// Primary brand accent color.
  final Color primary;

  /// Secondary brand accent color.
  final Color secondary;

  /// App/scaffold background color.
  final Color background;

  /// Card/sheet/dialog surface color.
  final Color surface;

  /// Icon color for a selected/active icon under this palette.
  final Color selectedIconColor;

  /// Icon color for an unselected/inactive icon under this palette.
  final Color unselectedIconColor;

  /// Divider/separator and hairline-border color (Requirement 6.6, task
  /// 28.1). Backs `ThemeManager`'s `dividerTheme.color` so every divider
  /// (list separators, app-bar/nav hairlines, etc.) sources its color from
  /// Design_Tokens instead of a hardcoded `AppTheme` literal.
  final Color divider;

  /// Filled-input-field background color (Requirement 6.7, task 28.2).
  /// Backs `ThemeManager`'s `inputDecorationTheme.fillColor`, which
  /// previously had no corresponding `DesignTokens` field and fell back to
  /// a hardcoded `AppTheme.inputBg` literal (see `theme_manager.dart`'s
  /// task-19.1 comment).
  final Color inputFillColor;

  /// Success/confirmation status color (Requirement 6.7, task 28.2). Backs
  /// `SuccessFeedback`'s banner background (task 24.6), which previously
  /// had no corresponding `DesignTokens` field and fell back to a
  /// hardcoded `Colors.green[700]` literal (see `success_feedback.dart`'s
  /// "Visual-treatment note").
  final Color success;

  /// Unread-count badge background color (Requirement 6.7, task 28.2).
  /// Backs `main_scaffold.dart`'s notification-bell and chat-icon unread
  /// badges, which previously had no corresponding `DesignTokens` field
  /// and duplicated the same hardcoded `Color(0xFFFF3B30)` literal in two
  /// places (see `main_scaffold.dart`'s `_buildAppBar`).
  final Color badge;

  /// Light-palette color tokens.
  ///
  /// `selectedIconColor`/`unselectedIconColor` match the values already used
  /// by `AppTheme.lightTheme.bottomNavigationBarTheme` and by
  /// `design_tokens_stub.dart`'s light branch, so adopting this model does
  /// not change any already-approved icon color. `divider` matches
  /// `AppTheme.softGray`, the warm light-gray divider color already used by
  /// `AppTheme.lightTheme.dividerTheme` prior to task 28.1.
  ///
  /// `inputFillColor` matches `AppTheme.inputBg`, the input-field background
  /// already used by `AppTheme.lightTheme.inputDecorationTheme` (task
  /// 28.2). `success` matches `AppTheme.success` (`Colors.green[700]`), the
  /// literal `SuccessFeedback` (task 24.6) already used for its banner
  /// background (task 28.2) — like `primary`/`secondary`, this is a brand/
  /// semantic color rather than a surface tone, so it is shared, unchanged,
  /// across both the light and dark instances rather than getting a
  /// separate dark-specific value.
  ///
  /// `badge` matches `AppTheme.badge` (`0xFFFF3B30`), the iOS-system-red
  /// literal `main_scaffold.dart`'s unread-count badges already used
  /// (task 28.2) — like `success`, this is a fixed status color rather
  /// than a surface tone, so it is likewise shared, unchanged, across
  /// both the light and dark instances.
  static const AppColorTokens light = AppColorTokens(
    primary: AppTheme.primary,
    secondary: AppTheme.gold,
    background: AppTheme.cream,
    surface: AppTheme.cardSurface,
    selectedIconColor: AppTheme.primary,
    unselectedIconColor: AppTheme.textSecondary,
    divider: AppTheme.softGray,
    inputFillColor: AppTheme.inputBg,
    success: AppTheme.success,
    badge: AppTheme.badge,
  );

  /// Dark-palette color tokens.
  ///
  /// `background`/`surface` are real dark, warm-neutral colors (not carried
  /// over from the light palette) consistent with the app's warm
  /// terracotta/gold aesthetic rather than a cold pure-black. Both were
  /// chosen so that `selectedIconColor` (`AppTheme.gold`) and
  /// `unselectedIconColor` (`AppTheme.textHint`) each maintain at least a
  /// 3:1 WCAG contrast ratio against both, per Requirements 3.9/13.3/14.1
  /// (verified via `contrast_ratio.dart`'s `contrastRatio()` and asserted by
  /// `test/core/theme/design_tokens_contrast_property_test.dart`).
  ///
  /// `divider` follows the same warm-neutral dark palette: a step lighter
  /// than `surface` (`0xFF241D18`) so a divider stays visible as a subtle
  /// separator against both `background` and `surface`, without the cold
  /// pure-gray a generic Material dark divider would use.
  ///
  /// `inputFillColor` (`0xFF201A15`) follows the same warm-neutral
  /// progression: positioned between `background` (`0xFF1A1512`) and
  /// `surface` (`0xFF241D18`), mirroring the light palette's
  /// `inputFillColor` sitting between `background` and `surface` in
  /// luminance, so a filled input stays visually distinct from both the
  /// scaffold and card surfaces in dark mode too.
  ///
  /// `success` reuses the same value as the light instance — see the
  /// `light` doc comment above for why this role is shared rather than
  /// given a separate dark-specific value. `badge` likewise reuses the
  /// same value as the light instance, for the same reason.
  static const AppColorTokens dark = AppColorTokens(
    primary: AppTheme.primary,
    secondary: AppTheme.gold,
    background: Color(0xFF1A1512),
    surface: Color(0xFF241D18),
    selectedIconColor: AppTheme.gold,
    unselectedIconColor: AppTheme.textHint,
    divider: Color(0xFF3A3028),
    inputFillColor: Color(0xFF201A15),
    success: AppTheme.success,
    badge: AppTheme.badge,
  );
}

/// Typography-scale tokens (Requirement 7.1): exactly 4 heading levels
/// (H1–H4), 1 body style, and 1 caption style, each carrying a font size, a
/// font weight, and a line height.
///
/// Values are sourced from `AppTheme.lightTheme.textTheme`'s existing
/// `displayLarge`/`displayMedium`/`headlineLarge`/`headlineMedium`/
/// `bodyLarge`/`bodySmall` styles. Line-height values that `app_theme.dart`
/// did not previously specify for the heading styles are added here (per
/// Requirement 6.7's "add the missing value to the Design_Tokens rather
/// than hardcoding a literal") using conventional Material type-scale
/// ratios; `body`/`caption` reuse the line heights `bodyLarge`/`bodyMedium`
/// already declared.
@immutable
class AppTypographyTokens {
  const AppTypographyTokens({
    required this.h1,
    required this.h2,
    required this.h3,
    required this.h4,
    required this.body,
    required this.caption,
  });

  /// Heading level 1. Sourced from `textTheme.displayLarge` (32, bold).
  final TextStyle h1;

  /// Heading level 2. Sourced from `textTheme.displayMedium` (26, bold).
  final TextStyle h2;

  /// Heading level 3. Sourced from `textTheme.headlineLarge` (22, bold).
  final TextStyle h3;

  /// Heading level 4. Sourced from `textTheme.headlineMedium` (20, w600).
  final TextStyle h4;

  /// Body text. Sourced from `textTheme.bodyLarge` (16, height 1.55).
  final TextStyle body;

  /// Caption text. Sourced from `textTheme.bodySmall` (12).
  final TextStyle caption;

  /// The 4 heading levels, H1 through H4, in order.
  List<TextStyle> get headings => [h1, h2, h3, h4];

  /// The standard typography scale shared by both the light and dark
  /// [DesignTokens] instances. Color is deliberately omitted from these
  /// styles — callers merge in the active [AppColorTokens] text color
  /// separately, the same way `AppTheme.lightTheme.textTheme` styles carry
  /// their own color today.
  static const AppTypographyTokens standard = AppTypographyTokens(
    h1: TextStyle(fontSize: 32, fontWeight: FontWeight.bold, height: 1.25),
    h2: TextStyle(fontSize: 26, fontWeight: FontWeight.bold, height: 1.3),
    h3: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, height: 1.3),
    h4: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, height: 1.3),
    body: TextStyle(
      fontSize: 16,
      fontWeight: FontWeight.normal,
      height: 1.55,
    ),
    caption: TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.normal,
      height: 1.4,
    ),
  );
}

/// The complete Design_Tokens model (Requirements 6.1, 6.2, 7.1): color
/// roles, the spacing/radius/elevation scales, and the typography scale,
/// tied together behind a single [DesignTokens.of] lookup.
@immutable
class DesignTokens {
  const DesignTokens({
    required this.colors,
    required this.spacing,
    required this.radius,
    required this.elevation,
    required this.typography,
  });

  /// Primary/secondary/background/surface + icon-state colors.
  final AppColorTokens colors;

  /// Spacing scale, in logical pixels. At least 4 distinct values
  /// (Requirement 6.2).
  final List<double> spacing;

  /// Border-radius scale, in logical pixels. At least 3 distinct values
  /// (Requirement 6.2).
  final List<double> radius;

  /// Shadow/elevation scale. At least 3 distinct levels (Requirement 6.2).
  final List<BoxShadow> elevation;

  /// H1–H4 + body + caption typography scale (Requirement 7.1).
  final AppTypographyTokens typography;

  /// Spacing scale: 4, 8, 16, 24, 32 logical pixels.
  static const List<double> defaultSpacing = [4, 8, 16, 24, 32];

  /// Border-radius scale: 8, 12, 16 logical pixels.
  ///
  /// These match the radii already used by `AppTheme.lightTheme`'s
  /// `cardTheme`/`elevatedButtonTheme`/`inputDecorationTheme`
  /// (`BorderRadius.circular(16)`/`circular(12)`), plus an 8lp "small"
  /// radius matching `chipTheme`'s `circular(8)`.
  static const List<double> defaultRadius = [8, 12, 16];

  /// Shadow/elevation scale, sourced directly from `AppTheme`'s existing
  /// shadow getters, ordered from lowest to highest elevation.
  static List<BoxShadow> get defaultElevation => [
        AppTheme.softShadow,
        AppTheme.cardShadow,
        AppTheme.glowShadow,
      ];

  /// The complete light-palette Design_Tokens instance.
  static final DesignTokens light = DesignTokens(
    colors: AppColorTokens.light,
    spacing: defaultSpacing,
    radius: defaultRadius,
    elevation: defaultElevation,
    typography: AppTypographyTokens.standard,
  );

  /// The complete dark-palette Design_Tokens instance.
  static final DesignTokens dark = DesignTokens(
    colors: AppColorTokens.dark,
    spacing: defaultSpacing,
    radius: defaultRadius,
    elevation: defaultElevation,
    typography: AppTypographyTokens.standard,
  );

  /// Resolves the active [DesignTokens] for [context].
  ///
  /// TODO(task 19): once `ThemeManager` registers a `DesignTokensThemeExtension`
  /// on `ThemeData`, this SHOULD become:
  /// ```dart
  /// Theme.of(context).extension<DesignTokensThemeExtension>()!.tokens
  /// ```
  /// which is what makes the tokens switch atomically with `Theme.of(context)`
  /// (no separate `InheritedWidget`/provider to fall out of sync — see
  /// design.md's Property 5/28 discussion). Until that extension exists,
  /// this falls back to selecting [light] or [dark] directly from the
  /// ambient `Theme`'s brightness, so call sites can start adopting
  /// `DesignTokens.of(context)` immediately without waiting on task 19.
  static DesignTokens of(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return brightness == Brightness.dark ? dark : light;
  }
}
