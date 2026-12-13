// Design_Tokens model — Phase 4 of the UI Modernization & Production
// Readiness initiative (`.kiro/specs/ui-modernization-production-readiness`,
// task 18).
//
// This file defines the full token shape described in design.md's
// "Design_Tokens and Theme_Manager" section: `AppColorTokens`,
// `AppTypographyTokens`, and the `DesignTokens` container that ties them
// together with the spacing/radius/elevation scales.
//
// The dark-theme overhaul (`.agents/tasks/dark-theme-overhaul/design.md`)
// made `AppColorTokens` the single source of truth for color: it carries
// the full 36-role contract, with an explicit light and dark hex per role
// and a measured WCAG ratio for every pair it forms.
//
// Relationship to other files in this directory:
//   - `app_theme.dart` holds the raw palette (hexes, gradient and shadow
//     geometry) and defines no semantics. Token values are written out
//     here rather than read from it, so each role can be audited against
//     design.md's contrast tables.
//   - `design_tokens_stub.dart` (task 10.1) is a temporary, narrower stand-in
//     for just the icon selected/unselected colors, used to unblock the
//     Icon_System ahead of this model. Task 20 replaces every reference to
//     the stub with `DesignTokens.of(context).colors`. This file does not
//     modify or depend on the stub.
//   - The `ThemeExtension` (`DesignTokensThemeExtension`) that rides along
//     with `ThemeData` lives in `theme_manager.dart`; `DesignTokens.of()`
//     reads it, and falls back to a brightness lookup only for a test
//     harness that registered no extension (see its doc comment).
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
// `DesignTokensThemeExtension` lives with the `ThemeData` that carries it;
// `DesignTokens.of` reads it, which is the one direction of this pair's
// mutual import.
import 'theme_manager.dart';

/// Color-role tokens referenced by the Theme_Manager and the Icon_System
/// (Requirements 6.1, 3.6, 3.7).
///
/// This class is the single source of truth for every color role in the
/// app: each field carries an explicit light value and an explicit dark
/// value, and every foreground/background pair it forms has a measured WCAG
/// ratio in `.agents/tasks/dark-theme-overhaul/design.md`'s token tables
/// (asserted by `test/core/theme/token_contrast_matrix_test.dart`).
///
/// The hexes below are therefore written out literally rather than read off
/// [AppTheme], which stays the raw-palette file: a role whose value is only
/// reachable through a palette constant cannot be audited against a
/// contrast table. Where a light value is byte-identical to an [AppTheme]
/// constant the constant is named in a comment, so "the light theme does
/// not move" stays checkable by eye as well as by
/// `test/core/theme/light_palette_golden_test.dart`.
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
    required this.surfaceElevated,
    required this.parchment,
    required this.parchmentBorder,
    required this.onParchment,
    required this.onParchmentMuted,
    required this.onBackground,
    required this.onSurface,
    required this.onSurfaceMuted,
    required this.accentFill,
    required this.onAccent,
    required this.accentText,
    required this.secondaryText,
    required this.outline,
    required this.warning,
    required this.error,
    required this.onBadge,
    required this.inverseSurface,
    required this.onInverseSurface,
    required this.scrim,
    required this.shadowColor,
    required this.mediaDimArtwork,
    required this.mediaDimPhoto,
    required this.mediaControlPlate,
    required this.onMediaControl,
    required this.thumbnailPlaceholderBase,
    required this.accentGradientStops,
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

  // ── Surfaces ───────────────────────────────────────────────────────────
  //
  // The top step of the elevation ladder (`background` -> `surface` ->
  // `surfaceElevated`): dialogs, bottom navigation, menus, snackbars. In
  // dark the ladder is a lightness step rather than a border, which is what
  // removes the "outlined boxes on brown" look.

  /// Dialog/menu/bottom-navigation/snackbar surface — the top elevation
  /// step above [surface].
  final Color surfaceElevated;

  // ── Parchment: the bound fixed-panel pair ──────────────────────────────
  //
  // The invariant this pair exists for: a fixed warm inset panel carries
  // its OWN text colors ([onParchment]/[onParchmentMuted]), so it can never
  // be paired with a text color that flips with the theme while the panel
  // does not. That pairing is the field-reported defect (the vision/mission
  // /values and quote panels).

  /// Fixed warm inset panel: quote card, vision/mission/values bodies,
  /// avatar discs, chips.
  final Color parchment;

  /// Border of a [parchment] panel.
  final Color parchmentBorder;

  /// The only legal primary text color inside a [parchment] panel.
  final Color onParchment;

  /// The only legal secondary/muted text color inside a [parchment] panel.
  final Color onParchmentMuted;

  // ── Content on surfaces ────────────────────────────────────────────────

  /// Primary text/icon color on [background].
  final Color onBackground;

  /// Primary text color on [surface]/[surfaceElevated].
  final Color onSurface;

  /// Muted/secondary text and non-selected icon color on any surface. This
  /// consolidates the two previous muted-text roles (`AppTheme
  /// .textSecondary` and `AppTheme.textCaption`) into one.
  final Color onSurfaceMuted;

  // ── Accent ─────────────────────────────────────────────────────────────

  /// Accent used as a FILL that carries content: filled buttons, icon
  /// tiles, FABs. Distinct from [primary], which is the icon/stroke accent.
  final Color accentFill;

  /// The only legal foreground on [accentFill]/[accentGradientStops].
  final Color onAccent;

  /// Accent used as TEXT: outlined-button labels, links, chip labels.
  final Color accentText;

  /// Gold used as text or as a meaning-bearing icon. [secondary] itself
  /// stays decorative.
  final Color secondaryText;

  // ── Lines, icons, status ───────────────────────────────────────────────

  /// Border/ring color for anything a user must see in order to operate it:
  /// text-field borders, radio/checkbox rings, toggle tracks, and the
  /// border of a card whose only tap affordance is that border. [divider]
  /// stays the decorative hairline.
  final Color outline;

  /// Warning status color. A foreground-only role (streak glyphs, leading
  /// snackbar icons), which is why it has no bound on-color.
  final Color warning;

  /// Error status color — text, icons, and `InputDecorationTheme
  /// .errorStyle`.
  final Color error;

  /// The only legal foreground on a [badge] plate.
  final Color onBadge;

  /// The toast/offline plate: the one surface in the app that is
  /// deliberately the opposite polarity of the page.
  final Color inverseSurface;

  /// The only legal foreground on [inverseSurface].
  final Color onInverseSurface;

  // ── Scrim and media ────────────────────────────────────────────────────

  /// Modal barriers and the strong end of any text-over-image gradient.
  /// Alpha-carrying (`0x8C` == 0.55); the same value in both themes,
  /// because what it has to beat is the image, not the theme.
  final Color scrim;

  /// Shadow color for `AppTheme.softShadow`/`cardShadow`/`glowShadow`,
  /// whose offset/blur geometry is unchanged. Alpha-carrying.
  final Color shadowColor;

  /// `BlendMode.modulate` multiplier for OPAQUE brand artwork (the
  /// no-alpha icon PNGs whose baked white plate reads at 18.65:1 against
  /// the dark canvas). `null` in light — no dimming is applied there.
  final Color? mediaDimArtwork;

  /// `BlendMode.modulate` multiplier for PHOTOGRAPHIC media. `null` in
  /// light.
  final Color? mediaDimPhoto;

  /// Play/pause control discs that sit ON MEDIA rather than on a theme
  /// surface. Alpha-carrying, and identical in both themes: the plate's
  /// backdrop is a photo, so it cannot flip, so neither may the glyph bound
  /// to it ([onMediaControl]) — the same invariant as the parchment pair.
  final Color mediaControlPlate;

  /// The only legal glyph color on [mediaControlPlate].
  final Color onMediaControl;

  /// HSL base that `youtube_playlist_section.dart`'s per-video placeholder
  /// gradient is derived from (hue +/- 20 degrees, lightness - 0.1).
  final Color thumbnailPlaceholderBase;

  /// Content-bearing accent gradient, `[start, end]`. A `List<Color>`
  /// rather than a `LinearGradient` so the token layer stays pure color
  /// data and each call site keeps its own geometry.
  final List<Color> accentGradientStops;

  /// Every token in this contract, keyed by field name.
  ///
  /// The contrast tests iterate this map rather than a hand-listed set of
  /// pairs, so a token that has no contrast row (or no documented `decor`
  /// exemption) fails `design_tokens_contrast_property_test.dart`. A field
  /// added to this class MUST be added here too — the same test asserts the
  /// map covers the whole contract.
  @visibleForTesting
  Map<String, Object?> get tokenMap => <String, Object?>{
        'primary': primary,
        'secondary': secondary,
        'background': background,
        'surface': surface,
        'selectedIconColor': selectedIconColor,
        'unselectedIconColor': unselectedIconColor,
        'divider': divider,
        'inputFillColor': inputFillColor,
        'success': success,
        'badge': badge,
        'surfaceElevated': surfaceElevated,
        'parchment': parchment,
        'parchmentBorder': parchmentBorder,
        'onParchment': onParchment,
        'onParchmentMuted': onParchmentMuted,
        'onBackground': onBackground,
        'onSurface': onSurface,
        'onSurfaceMuted': onSurfaceMuted,
        'accentFill': accentFill,
        'onAccent': onAccent,
        'accentText': accentText,
        'secondaryText': secondaryText,
        'outline': outline,
        'warning': warning,
        'error': error,
        'onBadge': onBadge,
        'inverseSurface': inverseSurface,
        'onInverseSurface': onInverseSurface,
        'scrim': scrim,
        'shadowColor': shadowColor,
        'mediaDimArtwork': mediaDimArtwork,
        'mediaDimPhoto': mediaDimPhoto,
        'mediaControlPlate': mediaControlPlate,
        'onMediaControl': onMediaControl,
        'thumbnailPlaceholderBase': thumbnailPlaceholderBase,
        'accentGradientStops': accentGradientStops,
      };

  /// Light-palette color tokens.
  ///
  /// Eight roles moved off their previous light values, each because it
  /// failed a measured WCAG threshold — the muted-text consolidation
  /// (`#8B6B4E`/`#806B5B` -> `#6E5A4A`), the filled-button fill
  /// (`#C4622D` -> `#AA5527`), the accent gradient under content, the
  /// unselected nav icon, gold-as-text (`#D4A017` -> `#856608`), the unread
  /// badge (`#FF3B30` -> `#C62828`), the status green (`#388E3C` ->
  /// `#2E7D32`) and control borders (`#E8DDD0` -> `#8E7F6D`). That list is
  /// the allowlist asserted by `light_palette_golden_test.dart`; every other
  /// light value below is byte-identical to the one it replaced.
  static const AppColorTokens light = AppColorTokens(
    // Surfaces.
    background: Color(0xFFFEFAF4), // == AppTheme.cream
    surface: Color(0xFFFFFFFF), // == AppTheme.cardSurface
    surfaceElevated: Color(0xFFF7F1E8),
    parchment: Color(0xFFFFF3E8), // == AppTheme.tagBg
    parchmentBorder: Color(0xFFEDD5BC), // == AppTheme.tagBorder
    inputFillColor: Color(0xFFFDF6EE), // == AppTheme.inputBg
    // Content.
    onBackground: Color(0xFF2C1810), // == AppTheme.textPrimary
    onSurface: Color(0xFF2C1810),
    onSurfaceMuted: Color(0xFF6E5A4A),
    onParchment: Color(0xFF2C1810),
    onParchmentMuted: Color(0xFF6E5A4A),
    // Accent.
    primary: Color(0xFFC4622D), // == AppTheme.primary
    accentFill: Color(0xFFAA5527),
    onAccent: Color(0xFFFFFFFF),
    accentText: Color(0xFFAA5527),
    secondary: Color(0xFFD4A017), // == AppTheme.gold
    secondaryText: Color(0xFF856608),
    accentGradientStops: <Color>[Color(0xFFAA5527), Color(0xFFB85C25)],
    // Lines, icons, status.
    divider: Color(0xFFE8DDD0), // == AppTheme.softGray
    outline: Color(0xFF8E7F6D),
    selectedIconColor: Color(0xFFC4622D),
    unselectedIconColor: Color(0xFF6E5A4A),
    success: Color(0xFF2E7D32),
    warning: Color(0xFF8F5600),
    error: Color(0xFFC62828),
    badge: Color(0xFFC62828),
    onBadge: Color(0xFFFFFFFF),
    inverseSurface: Color(0xFF323232),
    onInverseSurface: Color(0xFFFFFFFF),
    // Scrim and media.
    scrim: Color(0x8C000000),
    shadowColor: Color(0x1A8B6B4E),
    mediaDimArtwork: null,
    mediaDimPhoto: null,
    mediaControlPlate: Color(0xEBFFFFFF),
    onMediaControl: Color(0xFFAA5527),
    thumbnailPlaceholderBase: Color(0xFFC4622D),
  );

  /// Dark-palette color tokens.
  ///
  /// A calm, elevation-stepped warm neutral: the canvas is a warm
  /// near-black (R>G>B) rather than the neutral-violet a generic Material
  /// dark theme would use, because every brand accent here is terracotta or
  /// gold and a violet-leaning canvas makes them read dirty. Elevation is
  /// the lightness step `#151210` -> `#1E1A17` -> `#262120`, not a border,
  /// and `divider` sits deliberately just above the surface it separates.
  ///
  /// `mediaDimArtwork`/`mediaDimPhoto` are dark-only: they are the
  /// `BlendMode.modulate` multipliers that bring the no-alpha artwork PNGs
  /// down from 18.65:1 against this canvas while keeping each
  /// illustration's own ink at >= 3:1 against its plate.
  static const AppColorTokens dark = AppColorTokens(
    // Surfaces.
    background: Color(0xFF151210),
    surface: Color(0xFF1E1A17),
    surfaceElevated: Color(0xFF262120),
    parchment: Color(0xFF2A2521),
    parchmentBorder: Color(0xFF3A332C),
    inputFillColor: Color(0xFF1A1715),
    // Content.
    onBackground: Color(0xFFE8E3DC),
    onSurface: Color(0xFFE8E3DC),
    onSurfaceMuted: Color(0xFFADA49A),
    onParchment: Color(0xFFE8E3DC),
    onParchmentMuted: Color(0xFFBFB4A8),
    // Accent.
    primary: Color(0xFFD98250),
    accentFill: Color(0xFFD98250),
    onAccent: Color(0xFF1A120C),
    accentText: Color(0xFFEBA978),
    secondary: Color(0xFFD7B268),
    secondaryText: Color(0xFFD7B268),
    accentGradientStops: <Color>[Color(0xFFD98250), Color(0xFFC2703F)],
    // Lines, icons, status.
    divider: Color(0xFF2C2622),
    outline: Color(0xFF7D7268),
    selectedIconColor: Color(0xFFD7B268),
    unselectedIconColor: Color(0xFFADA49A),
    success: Color(0xFF6FBF73),
    warning: Color(0xFFE0B050),
    error: Color(0xFFF08C7A),
    badge: Color(0xFFF08C7A),
    onBadge: Color(0xFF1A120C),
    inverseSurface: Color(0xFF3A332C),
    onInverseSurface: Color(0xFFE8E3DC),
    // Scrim and media.
    scrim: Color(0x8C000000),
    shadowColor: Color(0x73000000),
    mediaDimArtwork: Color(0xFFA79F96),
    mediaDimPhoto: Color(0xFFC2BAB0),
    mediaControlPlate: Color(0xEBFFFFFF),
    onMediaControl: Color(0xFFAA5527),
    thumbnailPlaceholderBase: Color(0xFF3A2A22),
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
  /// Reads `ThemeManager`'s `DesignTokensThemeExtension` off the ambient
  /// `ThemeData`, which is what makes the tokens switch atomically with
  /// `Theme.of(context)` and what makes an in-app `themeMode` behave
  /// identically to an OS theme change — including inside a subtree whose
  /// `Theme` was overridden, which a brightness lookup cannot honor.
  ///
  /// The brightness fallback exists only for bare
  /// `MaterialApp(theme: ThemeData.light())` test harnesses, which carry no
  /// extension; it logs in debug so a missing extension in the real app is
  /// visible rather than silently papered over.
  static DesignTokens of(BuildContext context) {
    final DesignTokensThemeExtension? ext =
        Theme.of(context).extension<DesignTokensThemeExtension>();
    if (ext != null) return ext.tokens;
    assert(() {
      debugPrint(
        '⚠️ DesignTokensThemeExtension missing — using brightness fallback',
      );
      return true;
    }());
    return Theme.of(context).brightness == Brightness.dark ? dark : light;
  }
}
