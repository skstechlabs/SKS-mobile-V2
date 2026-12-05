// Theme-aware color helpers shared by the profile screens (Checkpoint 32
// follow-up, Requirement 14.7).
//
// `ProfileEditScreen`, `ProfilesListScreen`, and `ProfileSelectionScreen`
// each read literal `AppTheme.*` color constants (or raw `Color`/`Colors.*`
// literals) directly, with zero `DesignTokens.of(context)` usage. Those
// literals are tuned for the light palette only, so text and surfaces
// stayed light-colored (near-unreadable against a dark background) when
// the user switched to dark mode.
//
// These helpers follow the exact pattern already established by
// `home_page.dart`'s `_appTextPrimary`/`_appTextSecondary`/`_surface`,
// `all_songs_page.dart`'s equivalents, and `auth_theme_helpers.dart`'s
// shared-file approach (these three profile screens need the identical
// mapping, so it's factored into one shared file rather than each
// re-declaring the same private top-level functions). Every helper is
// byte-identical to the previous literal in light mode, so light-mode
// visual design is unchanged; only dark mode gains a real, contrast-vetted
// color.
library;

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/design_tokens.dart';

/// Replaces a literal `AppTheme.textPrimary`/`AppTheme.darkBrown` (the same
/// color, `0xFF2C1810`) heading/body text color.
Color profileTextPrimary(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? AppTheme.textPrimaryDark
        : AppTheme.textPrimary;

/// Replaces a literal `AppTheme.textSecondary` caption/subtitle text color.
Color profileTextSecondary(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? AppTheme.textSecondaryDark
        : AppTheme.textSecondary;

/// Replaces a literal `Colors.white`/`AppTheme.cardSurface` card/field
/// background with the active palette's `DesignTokens` surface color. In
/// light mode `AppColorTokens.light.surface` is `AppTheme.cardSurface`
/// (`0xFFFFFFFF`), i.e. exactly `Colors.white`, so this is a no-op in
/// light mode.
Color profileSurface(BuildContext context) =>
    DesignTokens.of(context).colors.surface;

/// Replaces a literal `AppTheme.cream` scaffold/app-bar background with
/// the active palette's `DesignTokens` background color. In light mode
/// `AppColorTokens.light.background` is `AppTheme.cream`, so this is a
/// no-op in light mode.
Color profileBackground(BuildContext context) =>
    DesignTokens.of(context).colors.background;

/// Replaces a literal `AppTheme.softGray` divider/unselected-border color
/// with the active palette's `DesignTokens` divider color. In light mode
/// `AppColorTokens.light.divider` is `AppTheme.softGray`, so this is a
/// no-op in light mode.
Color profileDivider(BuildContext context) =>
    DesignTokens.of(context).colors.divider;

/// Replaces a literal `Colors.grey.shade50` (used for a muted/disabled
/// surface — the edit screen's scaffold background and its read-only
/// field-card background). In light mode this returns the exact previous
/// literal, unchanged. `Colors.grey.shade50` is tuned for a light
/// background, so in dark mode it resolves to the active palette's own
/// background tone instead.
Color profileMutedSurface(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? DesignTokens.of(context).colors.background
        : Colors.grey.shade50;

/// Replaces a literal `Colors.grey.shade200` (used for a muted/disabled
/// border — the edit screen's read-only field-card border). In light mode
/// this returns the exact previous literal, unchanged. In dark mode it
/// resolves to the active palette's own divider color instead.
Color profileMutedBorder(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? DesignTokens.of(context).colors.divider
        : Colors.grey.shade200;

/// Replaces the root `Container`'s
/// `LinearGradient(colors: [AppTheme.white, AppTheme.beige.withValues(alpha: 0.2)])`
/// background used by `ProfileSelectionScreen`, following the identical
/// pattern already established by `auth_theme_helpers.dart`'s
/// `authBackgroundGradient` for this exact gradient shape.
///
/// In light mode this returns the exact previous gradient, unchanged. A
/// white-to-beige gradient would render as a near-white sheet over
/// dark-themed content in dark mode, so there it resolves to a flat
/// gradient between the dark palette's own background/surface tones
/// instead.
LinearGradient profileBackgroundGradient(BuildContext context) {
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
