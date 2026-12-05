// Theme-aware color helpers shared by six content/utility screens
// (Checkpoint 32 follow-up, Requirement 14.7):
// `BenefitsPage`, `EventsPage`, `GurujiConnectPage`, `NotificationsPage`,
// `NotificationDetailScreen`, and `RemindersScreen`.
//
// Each of these screens read literal `AppTheme.*` color constants (or raw
// `Color`/`Colors.*` literals) directly for backgrounds, surfaces, and
// text, with zero `DesignTokens.of(context)` usage. Those literals are
// tuned for the light palette only, so text and surfaces stayed
// light-colored (near-unreadable against a dark background) when the user
// switched to dark mode.
//
// These helpers follow the exact pattern already established by
// `home_page.dart`'s `_appTextPrimary`/`_appTextSecondary`/`_surface`,
// and the shared-file approach of `auth_theme_helpers.dart` /
// `profile_theme_helpers.dart` — this file exists because the six
// screens above don't share a single feature folder, so there's no
// single existing `<feature>_theme_helpers.dart` to extend. Every helper
// is byte-identical to the previous literal in light mode, so light-mode
// visual design is unchanged; only dark mode gains a real,
// contrast-vetted color.
library;

import 'package:flutter/material.dart';

import 'app_theme.dart';
import 'design_tokens.dart';

/// Replaces a literal `AppTheme.textPrimary`/`AppTheme.darkBrown` (the
/// same color, `0xFF2C1810`) heading/body text color, and a literal
/// `Colors.black` app-bar back/action-icon color on a `cream`/background
/// app bar (matching the pattern already used by
/// `profile_edit_screen.dart`'s `profileTextPrimary(context)` back icon).
Color contentTextPrimary(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? AppTheme.textPrimaryDark
        : AppTheme.textPrimary;

/// Replaces a literal `AppTheme.textSecondary` caption/subtitle text
/// color.
Color contentTextSecondary(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? AppTheme.textSecondaryDark
        : AppTheme.textSecondary;

/// Replaces a literal `Colors.white`/`AppTheme.cardSurface` card/list-item
/// background with the active palette's `DesignTokens` surface color. In
/// light mode `AppColorTokens.light.surface` is `AppTheme.cardSurface`
/// (`0xFFFFFFFF`), i.e. exactly `Colors.white`, so this is a no-op in
/// light mode.
Color contentSurface(BuildContext context) =>
    DesignTokens.of(context).colors.surface;

/// Replaces a literal `AppTheme.cream` scaffold/app-bar background with
/// the active palette's `DesignTokens` background color. In light mode
/// `AppColorTokens.light.background` is `AppTheme.cream`, so this is a
/// no-op in light mode.
Color contentBackground(BuildContext context) =>
    DesignTokens.of(context).colors.background;

/// Replaces a literal `Colors.grey.shade200`/`Colors.grey.shade300`
/// hairline-border/divider color with the active palette's
/// `DesignTokens` divider color. Unlike `contentSurface`/
/// `contentBackground`, these literals were never `AppTheme.softGray` to
/// begin with, so this is NOT a no-op in light mode for every call site —
/// callers that must stay byte-identical in light mode use
/// `contentMutedSurface` below instead and pass the exact prior literal.
Color contentDivider(BuildContext context) =>
    DesignTokens.of(context).colors.divider;

/// Resolves a muted/disabled icon tint that currently uses a literal grey
/// shade (e.g. `Colors.grey[400]`) for an icon not otherwise read from
/// `AppTheme`/`DesignTokens` (for example, an empty-state or error-state
/// icon). In light mode this returns [lightValue] unchanged; in dark mode
/// it resolves to the active palette's `unselectedIconColor` token
/// instead, so the icon stays visible against a dark background.
Color contentMutedIcon(BuildContext context, Color lightValue) =>
    Theme.of(context).brightness == Brightness.dark
        ? DesignTokens.of(context).colors.unselectedIconColor
        : lightValue;

/// Resolves a muted/secondary grey TEXT color (e.g. `Colors.grey[500]`/
/// `Colors.grey[600]`) not otherwise read from `AppTheme`. In light mode
/// this returns [lightValue] unchanged; in dark mode it resolves to
/// [AppTheme.textSecondaryDark], the same dark value `contentTextSecondary`
/// uses.
Color contentMutedText(BuildContext context, Color lightValue) =>
    Theme.of(context).brightness == Brightness.dark
        ? AppTheme.textSecondaryDark
        : lightValue;

/// Resolves a light-only grey surface/hairline-border literal (e.g.
/// `Colors.grey[50]`, `Colors.grey.shade200`) used for a card-like
/// background or a border. In light mode this returns [lightValue]
/// unchanged; in dark mode it resolves to [darkValue] — the call site
/// picks whichever of the active palette's `background`/`surface`/
/// `divider` tokens best matches the literal's role, per the mapping
/// documented at each call site.
Color contentMutedSurface(
  BuildContext context,
  Color lightValue,
  Color darkValue,
) =>
    Theme.of(context).brightness == Brightness.dark ? darkValue : lightValue;
