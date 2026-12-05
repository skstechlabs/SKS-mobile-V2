// Theme-aware color helpers shared by the pre-login/permission auth
// screens (Checkpoint 32 follow-up, Requirement 14.7).
//
// `ProfileSetupScreen`, `LoginScreen`, `PermissionScreen`,
// `AllPermissionsScreen`, `NotificationPermissionScreen`, and
// `EnhancedProfileSetupScreen` each read the literal `AppTheme.*` color
// constants directly wherever a color wasn't already derived from
// `Theme.of(context)` (e.g. the `AppFormField`/`AppDropdownField`/
// `AppOtpField`/`AppSubmitButton` Form_Component widgets used by
// `LoginScreen`/`EnhancedProfileSetupScreen` since task 26.8 already read
// `DesignTokens`/`Theme.of(context)` internally and are unaffected). Those
// `AppTheme.*` constants are tuned for the light palette only, so text and
// surfaces stayed light-colored (near-unreadable against a dark
// background) when the user switched to dark mode.
//
// These helpers follow the exact pattern already established by
// `home_page.dart`'s `_appTextPrimary`/`_appTextSecondary`/`_surface` and
// `all_songs_page.dart`'s equivalents, factored into one shared file since
// all six auth screens need the identical mapping rather than each
// re-declaring the same private top-level functions. Every helper is
// byte-identical to the previous literal in light mode, so light-mode
// visual design is unchanged; only dark mode gains a real, contrast-vetted
// color.
library;

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/design_tokens.dart';

/// Replaces a literal `AppTheme.textPrimary` heading/body text color.
Color authTextPrimary(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? AppTheme.textPrimaryDark
        : AppTheme.textPrimary;

/// Replaces a literal `AppTheme.textSecondary` caption/subtitle text color.
Color authTextSecondary(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? AppTheme.textSecondaryDark
        : AppTheme.textSecondary;

/// Replaces a literal `Colors.white`/`AppTheme.cardSurface` card/field
/// background with the active palette's `DesignTokens` surface color. In
/// light mode `AppColorTokens.light.surface` is `AppTheme.cardSurface`
/// (`0xFFFFFFFF`), i.e. exactly `Colors.white`, so this is a no-op in
/// light mode.
Color authSurface(BuildContext context) =>
    DesignTokens.of(context).colors.surface;

/// Replaces a literal `AppTheme.cream` scaffold/app-bar background with
/// the active palette's `DesignTokens` background color. In light mode
/// `AppColorTokens.light.background` is `AppTheme.cream`, so this is a
/// no-op in light mode.
Color authBackground(BuildContext context) =>
    DesignTokens.of(context).colors.background;

/// Replaces a literal `AppTheme.softGray` divider/unselected-border color
/// with the active palette's `DesignTokens` divider color. In light mode
/// `AppColorTokens.light.divider` is `AppTheme.softGray`, so this is a
/// no-op in light mode.
Color authDivider(BuildContext context) =>
    DesignTokens.of(context).colors.divider;

/// Replaces a literal `AppTheme.inputBg` filled-input background with the
/// active palette's `DesignTokens` input-fill color. In light mode
/// `AppColorTokens.light.inputFillColor` is `AppTheme.inputBg`, so this is
/// a no-op in light mode.
Color authInputFill(BuildContext context) =>
    DesignTokens.of(context).colors.inputFillColor;

/// Replaces the root `Container`'s
/// `LinearGradient(colors: [AppTheme.white, AppTheme.beige.withValues(alpha: 0.2)])`
/// background used by every one of these screens.
///
/// In light mode this returns the exact previous gradient, unchanged. A
/// light-to-beige gradient would render as a near-white sheet over
/// dark-themed content in dark mode, so there it resolves to a flat
/// gradient between the dark palette's own background/surface tones
/// instead.
LinearGradient authBackgroundGradient(BuildContext context) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  if (!isDark) {
    return LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [AppTheme.white, AppTheme.beige.withValues(alpha: 0.2)],
    );
  }
  final tokens = DesignTokens.of(context).colors;
  return LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [tokens.background, tokens.surface],
  );
}
