// Token lookups shared by the pre-login/permission auth screens
// (`ProfileSetupScreen`, `LoginScreen`, `PermissionScreen`,
// `AllPermissionsScreen`, `NotificationPermissionScreen`,
// `EnhancedProfileSetupScreen`).
//
// These screens read the literal `AppTheme.*` constants directly wherever
// a color was not already derived from the theme, so text and surfaces
// stayed light-colored on a dark canvas. The helpers below used to wrap
// those literals in a brightness branch; the dark-theme overhaul
// (`.agents/tasks/dark-theme-overhaul/design.md`) replaces each body with
// a PURE token lookup, so the light/dark pair lives in `AppColorTokens` —
// where the contrast matrix can measure it — and no brightness read
// survives in this file.
library;

import 'package:flutter/material.dart';

import '../../core/theme/design_tokens.dart';

/// Primary heading/body text.
Color authTextPrimary(BuildContext context) =>
    DesignTokens.of(context).colors.onSurface;

/// Muted caption/subtitle text.
Color authTextSecondary(BuildContext context) =>
    DesignTokens.of(context).colors.onSurfaceMuted;

/// Card/field background.
Color authSurface(BuildContext context) =>
    DesignTokens.of(context).colors.surface;

/// Scaffold/app-bar canvas.
Color authBackground(BuildContext context) =>
    DesignTokens.of(context).colors.background;

/// Decorative hairline/unselected-border color.
Color authDivider(BuildContext context) =>
    DesignTokens.of(context).colors.divider;

/// Filled-input background.
Color authInputFill(BuildContext context) =>
    DesignTokens.of(context).colors.inputFillColor;

/// The root background gradient used by every one of these screens: a flat
/// one-step wash from the card surface to the canvas, which reads the same
/// way in either palette instead of laying a near-white sheet over
/// dark-themed content.
LinearGradient authBackgroundGradient(BuildContext context) {
  final AppColorTokens colors = DesignTokens.of(context).colors;
  return LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: <Color>[colors.surface, colors.background],
  );
}
