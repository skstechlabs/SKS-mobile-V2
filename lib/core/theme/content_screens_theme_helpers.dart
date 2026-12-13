// Token lookups shared by the content/utility screens (`BenefitsPage`,
// `EventsPage`, `GurujiConnectPage`, `NotificationsPage`,
// `NotificationDetailScreen`, `RemindersScreen`, `LearningsPage`).
//
// These screens used to read literal `AppTheme.*` color constants (or raw
// `Color`/`Colors.*` literals) for backgrounds, surfaces and text, so they
// stayed light-colored — and near-unreadable — on a dark canvas. The
// helpers below replaced those literals with a brightness branch, which
// only moved the problem: a branch here and a fixed fill at the call site
// is exactly the pairing the field report hit.
//
// The dark-theme overhaul (`.agents/tasks/dark-theme-overhaul/design.md`)
// makes every helper a PURE token lookup: one role in, one
// `AppColorTokens` field out, no brightness read anywhere in this file.
// The token layer is what carries the light/dark pair, and it is what the
// contrast matrix measures — so a helper can no longer be the place a
// light value survives into dark mode.
//
// Three of them (`contentMutedIcon`, `contentMutedText`,
// `contentMutedSurface`) still take the caller's old literal(s). Those
// parameters are IGNORED and exist only so the call sites keep compiling
// while their screens are migrated to direct `colors.*` reads; the
// returned color is a token in both themes.
library;

import 'package:flutter/material.dart';

import 'design_tokens.dart';

/// Primary heading/body text on a `surface` card or list item — and the
/// app-bar back/action-icon color on a `background` app bar, which shares
/// the same hex in both palettes.
Color contentTextPrimary(BuildContext context) =>
    DesignTokens.of(context).colors.onSurface;

/// Muted caption/subtitle text on any surface.
Color contentTextSecondary(BuildContext context) =>
    DesignTokens.of(context).colors.onSurfaceMuted;

/// Card/list-item background.
Color contentSurface(BuildContext context) =>
    DesignTokens.of(context).colors.surface;

/// Scaffold/app-bar canvas.
Color contentBackground(BuildContext context) =>
    DesignTokens.of(context).colors.background;

/// Decorative hairline/separator. Anything a user has to SEE in order to
/// operate it (a field border, a radio ring, the border that is a card's
/// only tap affordance) takes `colors.outline` at the call site instead.
Color contentDivider(BuildContext context) =>
    DesignTokens.of(context).colors.divider;

/// Muted/disabled icon tint — e.g. an empty- or error-state glyph.
///
/// [lightValue] is the grey literal the call site used to pass and is
/// ignored; the tint is `unselectedIconColor` in both themes.
Color contentMutedIcon(BuildContext context, Color lightValue) =>
    DesignTokens.of(context).colors.unselectedIconColor;

/// Muted/secondary text that used to be a grey literal.
///
/// [lightValue] is ignored — see [contentMutedIcon].
Color contentMutedText(BuildContext context, Color lightValue) =>
    DesignTokens.of(context).colors.onSurfaceMuted;

/// A muted surface or hairline that used to be a grey literal.
///
/// Both [lightValue] and [darkValue] are ignored: every call site passes a
/// `DesignTokens.of(context).colors.*` field as [darkValue], so the role it
/// already chose is the role this returns in both themes. Call sites read
/// that token directly as they migrate, and this helper goes away with the
/// last of them.
Color contentMutedSurface(
  BuildContext context,
  Color lightValue,
  Color darkValue,
) =>
    darkValue;

/// The fixed warm inset panel: quote cards, vision/mission/values bodies,
/// avatar discs, chips.
///
/// Text inside it MUST come from [onParchmentText]/[onParchmentMuted] —
/// those are the only foregrounds the contract measures against it.
Color parchmentPanel(BuildContext context) =>
    DesignTokens.of(context).colors.parchment;

/// The only legal primary text color inside a [parchmentPanel].
Color onParchmentText(BuildContext context) =>
    DesignTokens.of(context).colors.onParchment;

/// The only legal muted text color inside a [parchmentPanel].
Color onParchmentMuted(BuildContext context) =>
    DesignTokens.of(context).colors.onParchmentMuted;
