// Token lookups shared by the profile screens (`ProfileEditScreen`,
// `ProfilesListScreen`, `ProfileSelectionScreen`).
//
// These screens read literal `AppTheme.*` constants (or raw `Color`/
// `Colors.*` literals) for every color, so they stayed light-colored on a
// dark canvas. The helpers below used to wrap those literals in a
// brightness branch; the dark-theme overhaul
// (`.agents/tasks/dark-theme-overhaul/design.md`) replaces each body with
// a PURE token lookup, so the light/dark pair lives in `AppColorTokens` —
// where the contrast matrix can measure it — and no brightness read
// survives in this file.
library;

import 'package:flutter/material.dart';

import '../../core/theme/design_tokens.dart';

/// Primary heading/body text on a `surface` card or field.
Color profileTextPrimary(BuildContext context) =>
    DesignTokens.of(context).colors.onSurface;

/// Muted caption/subtitle text.
Color profileTextSecondary(BuildContext context) =>
    DesignTokens.of(context).colors.onSurfaceMuted;

/// Card/field background.
Color profileSurface(BuildContext context) =>
    DesignTokens.of(context).colors.surface;

/// Scaffold/app-bar canvas.
Color profileBackground(BuildContext context) =>
    DesignTokens.of(context).colors.background;

/// Decorative hairline/unselected-border color.
Color profileDivider(BuildContext context) =>
    DesignTokens.of(context).colors.divider;

/// The muted/disabled surface behind a read-only field (and the edit
/// screen's scaffold) — one elevation step off the card it sits among,
/// which is the role `Colors.grey.shade50` was standing in for.
Color profileMutedSurface(BuildContext context) =>
    DesignTokens.of(context).colors.surfaceElevated;

/// The border of that read-only field card.
Color profileMutedBorder(BuildContext context) =>
    DesignTokens.of(context).colors.divider;

/// The root background gradient used by `ProfileSelectionScreen`: a flat
/// one-step wash from the canvas to the card surface, which reads the same
/// way in either palette instead of laying a white-to-beige sheet over
/// dark-themed content.
LinearGradient profileBackgroundGradient(BuildContext context) {
  final AppColorTokens colors = DesignTokens.of(context).colors;
  return LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: <Color>[colors.surface, colors.background],
  );
}
