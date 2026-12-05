// Theme_Manager — Phase 4 of the UI Modernization & Production Readiness
// initiative (`.kiro/specs/ui-modernization-production-readiness`, task 19).
//
// Scope of task 19.1: `_buildColorScheme(Brightness)` +
// `_buildThemeData(Brightness)` + the `light`/`dark` getters that use them.
//
// Scope of task 19.2 (THIS task): the `ThemePreference` enum, preference
// persistence (`setPreference`/`loadPersistedPreference`) via
// `SecureStorageService`, and the system-brightness listener
// (`onSystemBrightnessChanged`/`resolvedBrightness`).
//
// `flex_color_scheme` integration is deliberately narrow (Requirement 6.5):
// it is used only inside `_buildColorScheme` to turn the `DesignTokens` seed
// colors into a complete `ColorScheme`. Every `cardTheme`/
// `elevatedButtonTheme`/`outlinedButtonTheme`/`inputDecorationTheme`/
// `bottomNavigationBarTheme`/`dividerTheme`/`chipTheme`/`appBarTheme`/
// `textTheme` below keeps the exact shape and widget usage already defined
// in `AppTheme.lightTheme` — only the literal values that have a
// corresponding `DesignTokens` field are replaced with a reference to that
// field. The divider/border color now sources from `AppColorTokens.divider`
// (task 28.1, "Restyle dividers and navigation components"). The
// input-field fill color now sources from `AppColorTokens.inputFillColor`,
// and the input border colors (previously a hardcoded `AppTheme.softGray`
// literal that did not switch with the dark palette) now source from
// `AppColorTokens.divider` (task 28.2, "Add missing token values before
// use").
//
// Task 21.1 bundled the "Inter" typeface via `google_fonts`'s offline
// asset-bundling mode (see `_buildThemeData`'s `fontFamily`/`textTheme`
// fields below) — the typography scale's literal `fontSize`/`fontWeight`/
// `height` values are unchanged; only the font family changed.
//
// `main.dart` wiring and atomic-application verification are NOT
// implemented here — see the TODOs on `ThemeManager` below, which point at
// tasks 19.5/19.6 respectively.
library;

import 'package:flex_color_scheme/flex_color_scheme.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../services/secure_storage_service.dart';
import 'app_theme.dart';
import 'design_tokens.dart';

/// The user's theme choice: an explicit light/dark palette, or following
/// the device's system theme.
///
/// [name] (the enum member's identifier, e.g. `'light'`) is used as the
/// persisted storage value — see [ThemeManager.setPreference] and
/// [ThemeManager.loadPersistedPreference].
enum ThemePreference {
  light,
  dark,
  system;

  /// The fixed [Brightness] for an explicit [light]/[dark] preference.
  ///
  /// [system] has no single fixed brightness — it tracks whatever the
  /// device currently reports — so this throws for [system]; callers that
  /// need the brightness that actually applies (including the `system`
  /// case) should use [ThemeManager.resolvedBrightness] instead.
  Brightness get brightness {
    switch (this) {
      case ThemePreference.light:
        return Brightness.light;
      case ThemePreference.dark:
        return Brightness.dark;
      case ThemePreference.system:
        throw UnsupportedError(
          'ThemePreference.system has no fixed Brightness; use '
          'ThemeManager.resolvedBrightness instead.',
        );
    }
  }
}

/// Rides along with [ThemeData] so the active [DesignTokens] instance
/// switches atomically with `Theme.of(context)` — see design.md's
/// "Design_Tokens and Theme_Manager" section and Property 5/28's "no
/// intermediate mixed-theme frame" requirement.
///
/// NOTE: `DesignTokens.of(context)` itself does not read this extension yet
/// — `design_tokens.dart` documents that switch-over as its own TODO(task
/// 19), and `design_tokens.dart` is out of scope for this task.
@immutable
class DesignTokensThemeExtension
    extends ThemeExtension<DesignTokensThemeExtension> {
  const DesignTokensThemeExtension({required this.tokens});

  /// The [DesignTokens] instance active for this [ThemeData].
  final DesignTokens tokens;

  @override
  DesignTokensThemeExtension copyWith({DesignTokens? tokens}) =>
      DesignTokensThemeExtension(tokens: tokens ?? this.tokens);

  @override
  DesignTokensThemeExtension lerp(
    ThemeExtension<DesignTokensThemeExtension>? other,
    double t,
  ) {
    if (other is! DesignTokensThemeExtension) return this;
    // DesignTokens holds discrete role tokens (colors/scales), not
    // continuously-interpolatable values, so snap to whichever side of the
    // transition is closer instead of attempting a partial blend.
    return t < 0.5 ? this : other;
  }
}

/// Owns [ColorScheme]/[ThemeData] generation from [DesignTokens].
///
/// TODO(task 19.5): wire `light`/`dark` into `main.dart`'s
/// `MaterialApp.router` (`theme`/`darkTheme`/`themeMode`), and call
/// [onSystemBrightnessChanged] from `WidgetsBindingObserver
/// .didChangePlatformBrightness`.
/// TODO(task 19.6): verify atomic theme-color application across the
/// Icon_System, buttons, cards, and dialogs.
class ThemeManager extends ChangeNotifier {
  /// Storage key [setPreference]/[loadPersistedPreference] use via
  /// [SecureStorageService] (Requirement 14.3).
  @visibleForTesting
  static const String preferenceStorageKey = 'theme_preference';

  /// The user's current theme choice. Defaults to [ThemePreference.system]
  /// until [loadPersistedPreference] restores a previously-saved value.
  ThemePreference _preference = ThemePreference.system;

  /// The device's current system brightness, as last reported via
  /// [onSystemBrightnessChanged]. Defaults to [Brightness.light] until the
  /// first platform-brightness notification arrives.
  Brightness _systemBrightness = Brightness.light;

  /// The user's current theme choice.
  ThemePreference get preference => _preference;

  /// The [Brightness] that should actually be applied right now: the
  /// explicit preference's brightness, or the live system brightness when
  /// [preference] is [ThemePreference.system].
  Brightness get resolvedBrightness => _preference == ThemePreference.system
      ? _systemBrightness
      : _preference.brightness;

  /// Sets the user's theme preference, persists it via
  /// [SecureStorageService] so it survives App restarts (Requirement 14.3),
  /// and notifies listeners so the active theme updates immediately.
  Future<void> setPreference(ThemePreference pref) async {
    _preference = pref;
    await SecureStorageService().write(preferenceStorageKey, pref.name);
    notifyListeners();
  }

  /// Restores a previously-persisted theme preference (Requirement 14.3).
  ///
  /// Falls back to [ThemePreference.system] if nothing was ever persisted,
  /// or if the persisted value can't be parsed back into a
  /// [ThemePreference] (e.g. a future app version persisted an unknown
  /// value). Called explicitly by the app's startup sequence rather than
  /// from a constructor, so callers (and tests) can await it.
  Future<void> loadPersistedPreference() async {
    final String? stored =
        await SecureStorageService().read(preferenceStorageKey);
    _preference = ThemePreference.values.firstWhere(
      (ThemePreference p) => p.name == stored,
      orElse: () => ThemePreference.system,
    );
    notifyListeners();
  }

  /// Called from `WidgetsBindingObserver.didChangePlatformBrightness` (task
  /// 19.5's wiring) whenever the device's system theme changes.
  ///
  /// Only notifies listeners when [preference] is [ThemePreference.system]
  /// — an explicit light/dark preference is unaffected by system changes
  /// (Requirement 14.2). The synchronous [notifyListeners] call means any
  /// listening widget rebuilds on the very next frame, well within
  /// Requirement 14.4's 1-second budget.
  void onSystemBrightnessChanged(Brightness b) {
    _systemBrightness = b;
    if (_preference == ThemePreference.system) notifyListeners();
  }

  /// The light [ThemeData], built from [DesignTokens.light].
  ThemeData get light => _buildThemeData(Brightness.light);

  /// The dark [ThemeData], built from [DesignTokens.dark].
  ThemeData get dark => _buildThemeData(Brightness.dark);

  /// Generates a [ColorScheme] for [brightness], seeded from
  /// [DesignTokens]'s primary/secondary/surface/background colors via
  /// `flex_color_scheme` (Requirement 6.5).
  ColorScheme _buildColorScheme(Brightness brightness) {
    final DesignTokens tokens = _tokensFor(brightness);
    final AppColorTokens colors = tokens.colors;

    final FlexSchemeColor seed = FlexSchemeColor.from(
      primary: colors.primary,
      secondary: colors.secondary,
      brightness: brightness,
    );

    final FlexColorScheme flexScheme = brightness == Brightness.light
        ? FlexColorScheme.light(
            colors: seed,
            surface: colors.surface,
            scaffoldBackground: colors.background,
            useMaterial3: true,
          )
        : FlexColorScheme.dark(
            colors: seed,
            surface: colors.surface,
            scaffoldBackground: colors.background,
            useMaterial3: true,
          );

    final ColorScheme scheme = flexScheme.toScheme;

    // `AppTheme.lightTheme`'s existing `ColorScheme.light(...)` pins
    // onPrimary/onSecondary to white and onSurface to the app's
    // text-primary color; preserve that exact pairing for the light scheme
    // so this refactor does not change any already-rendered color. The dark
    // scheme has no prior `ThemeData` to preserve parity with, so it keeps
    // flex_color_scheme's own computed on-colors.
    if (brightness == Brightness.light) {
      return scheme.copyWith(
        onPrimary: Colors.white,
        onSecondary: Colors.white,
        onSurface: AppTheme.textPrimary,
      );
    }
    return scheme;
  }

  /// Builds a [ThemeData] for [brightness] whose sub-theme shapes mirror
  /// `AppTheme.lightTheme` exactly; only the literal values that have a
  /// corresponding [DesignTokens] field are replaced with a token
  /// reference.
  ThemeData _buildThemeData(Brightness brightness) {
    final DesignTokens tokens = _tokensFor(brightness);
    final AppColorTokens colors = tokens.colors;
    final List<double> radius = tokens.radius; // [8, 12, 16]
    final ColorScheme colorScheme = _buildColorScheme(brightness);
    final bool isDark = brightness == Brightness.dark;

    // Task 31.2 (Requirement 13.3): brightness-specific TEXT colors for the
    // heading/body/caption roles below. The dark palette cannot reuse the
    // light-tuned `AppTheme.textPrimary`/`textSecondary` literals as TEXT
    // colors — e.g. `contrastRatio(AppTheme.textPrimary, colors.background)`
    // measures ~1.07:1 in the dark palette, far below the 4.5:1 floor.
    // `AppTheme.textHint` is left alone for `bodySmall`/dark: it already
    // measures >=6.3:1 against the dark background/surface, so no
    // replacement is needed there, and it must stay unchanged either way
    // since it also backs `colors.unselectedIconColor` (task 20.2).
    final Color headingTextColor =
        isDark ? AppTheme.textPrimaryDark : AppTheme.textPrimary;
    final Color bodyMediumTextColor =
        isDark ? AppTheme.textSecondaryDark : AppTheme.textSecondary;
    final Color captionTextColor =
        isDark ? AppTheme.textHint : AppTheme.textCaption;

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      primaryColor: colors.primary,
      scaffoldBackgroundColor: colors.background,
      colorScheme: colorScheme,
      extensions: <ThemeExtension<dynamic>>[
        DesignTokensThemeExtension(tokens: tokens),
      ],

      // Task 21.1 (Requirements 7.2, 7.6): the typeface is "Inter", loaded
      // through `google_fonts`'s offline asset-bundling mode rather than its
      // default runtime-HTTP mode. The actual `.ttf` files live under
      // `assets/fonts/google_fonts/` (declared in `pubspec.yaml`'s `assets:`
      // list, per `google_fonts`' bundling convention — NOT the `fonts:`
      // section, which `google_fonts` does not use for asset-matched files),
      // and `main.dart` sets `GoogleFonts.config.allowRuntimeFetching = false`
      // before the first frame so a missing bundled file can never fall back
      // to a network fetch.
      //
      // `GoogleFonts.inter()`/`interTextTheme()` only ever change
      // `fontFamily` — every `fontSize`/`fontWeight`/`color`/`letterSpacing`/
      // `height` value below is passed through unchanged via `textStyle:`,
      // preserving the exact typography scale already defined here.
      //
      // Requirement 7.6 fallback: if a bundled font file for a given weight
      // were missing from a build, `google_fonts` resolves `fontFamily` to a
      // family name with no registered font, and Flutter's text layout
      // silently substitutes the platform default font for that unmatched
      // family — every other TextStyle field (size/weight/height) is
      // untouched because it was never part of font resolution. This
      // fallback is Flutter's standard behavior for an unmatched
      // `fontFamily` (no bundled-font-specific code is needed to implement
      // it) and is verified by the Property 13 test in
      // `test/core/theme/theme_manager_font_fallback_test.dart`.
      fontFamily: GoogleFonts.inter().fontFamily,
      textTheme: GoogleFonts.interTextTheme(
        TextTheme(
          displayLarge: TextStyle(
            fontSize: 32,
            fontWeight: FontWeight.bold,
            color: headingTextColor,
            letterSpacing: -0.5,
          ),
          displayMedium: TextStyle(
            fontSize: 26,
            fontWeight: FontWeight.bold,
            color: headingTextColor,
            letterSpacing: -0.3,
          ),
          headlineLarge: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.bold,
            color: headingTextColor,
          ),
          headlineMedium: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w600,
            color: headingTextColor,
          ),
          headlineSmall: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w600,
            color: headingTextColor,
          ),
          titleLarge: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w600,
            color: headingTextColor,
          ),
          titleMedium: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w500,
            color: headingTextColor,
          ),
          bodyLarge: TextStyle(
            fontSize: 16,
            color: headingTextColor,
            height: 1.55,
          ),
          bodyMedium: TextStyle(
            fontSize: 14,
            color: bodyMediumTextColor,
            height: 1.5,
          ),
          bodySmall: TextStyle(
            fontSize: 12,
            color: captionTextColor,
          ),
          labelLarge: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: Colors.white,
          ),
        ),
      ),

      appBarTheme: AppBarTheme(
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: colors.background,
        surfaceTintColor: Colors.transparent,
        iconTheme: const IconThemeData(color: AppTheme.textPrimary),
        titleTextStyle: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.bold,
          color: colors.primary,
          letterSpacing: 0.2,
        ),
      ),

      cardTheme: CardThemeData(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius[2]), // 16
        ),
        color: colors.surface,
        margin: const EdgeInsets.only(bottom: 12),
      ),

      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          // NOTE (task 31.2, Requirement 13.3): the white label on this
          // fill measures ~4.09:1 (15px/w600 label, which does not reach
          // the 18.66px-bold/24px-regular size needed for the 3:1
          // large-text exemption), just under the 4.5:1 normal-text
          // floor. Unlike the OutlinedButton/Chip/nav-label fixes above,
          // this is NOT swapped to `AppTheme.primaryButton` here: both
          // `test/core/theme/atomic_theme_application_test.dart` and the
          // design.md "Design_Tokens and Theme_Manager" contract pin this
          // exact fill to `DesignTokens.{light,dark}.colors.primary` as
          // the verified Requirement 14.6 atomic-theme-switch behavior,
          // and the foreground (white) cannot be adjusted without
          // lowering contrast further. Recorded as a known, deferred
          // finding for Approver review rather than silently changing an
          // already-verified color — see the task 31.2 report.
          backgroundColor: colors.primary,
          foregroundColor: colorScheme.onPrimary,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radius[1]), // 12
          ),
          textStyle: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.3,
          ),
        ),
      ),

      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          // Task 31.2 (Requirement 13.3): `colors.primary` as a 15px/w600
          // label measures ~3.9–4.4:1 against background/surface in both
          // palettes, below the 4.5:1 normal-text floor (15px doesn't
          // qualify for the 3:1 large-text exemption). Darkening it
          // (`AppTheme.primaryButton`) clears 4.5:1 against the LIGHT
          // palette's light background/surface, but would make contrast
          // *worse* against the DARK palette's dark background/surface
          // (darkening a foreground only helps against a light
          // background). The dark palette instead reuses `AppTheme.gold`
          // — already its accent color for `selectedIconColor` — which
          // measures >=6.9:1 as text against the dark background/surface.
          // `colors.primary` itself is unchanged for icons/titles/accents.
          foregroundColor:
              isDark ? AppTheme.gold : AppTheme.primaryButton,
          side: BorderSide(
            color: isDark ? AppTheme.gold : AppTheme.primaryButton,
            width: 1.5,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radius[1]), // 12
          ),
          textStyle: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),

      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        // Task 28.2: sourced from AppColorTokens.inputFillColor (was a
        // hardcoded AppTheme.inputBg literal).
        fillColor: colors.inputFillColor,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius[1]), // 12
          // Task 28.2: sourced from AppColorTokens.divider (was a hardcoded
          // AppTheme.softGray literal that stayed light-palette-colored
          // under the dark theme).
          borderSide: BorderSide(color: colors.divider, width: 1),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius[1]),
          borderSide: BorderSide(color: colors.divider, width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius[1]),
          borderSide: BorderSide(color: colors.primary, width: 1.5),
        ),
        // Task 31.2 (Requirement 13.3): `AppTheme.textHint` measures ~2.5:1
        // as a 14px hint-text color against the light `inputFillColor`;
        // `AppTheme.textCaption` clears 4.5:1. The dark palette's
        // `inputFillColor` is already near-black, against which
        // `textHint` itself measures >=6.5:1, so it is kept for dark (it
        // also still backs `colors.unselectedIconColor`, task 20.2).
        hintStyle: TextStyle(
          color: isDark ? AppTheme.textHint : AppTheme.textCaption,
          fontSize: 14,
        ),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      ),

      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: colors.surface,
        selectedItemColor: colors.selectedIconColor,
        unselectedItemColor: colors.unselectedIconColor,
        showSelectedLabels: true,
        showUnselectedLabels: true,
        type: BottomNavigationBarType.fixed,
        elevation: 0,
        // Task 31.2 (Requirement 13.3): the selected label inherits
        // `selectedItemColor` unless overridden here. In the light
        // palette that's `colors.selectedIconColor` (`AppTheme.primary`),
        // which measures ~4.1:1 as a 12px text label — below the 4.5:1
        // normal-text floor even though it clears the icon's 3:1 floor.
        // The dark palette's `selectedIconColor` (`AppTheme.gold`)
        // already measures >=6.9:1 as text, so it is left unoverridden
        // (`null` falls back to `selectedItemColor`, leaving the icon's
        // color — task 20.2 — completely untouched either way).
        selectedLabelStyle: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: isDark ? null : AppTheme.primaryButton,
        ),
        unselectedLabelStyle: const TextStyle(fontSize: 12),
      ),

      dividerTheme: DividerThemeData(
        color: colors.divider,
        thickness: 1,
        space: 1,
      ),

      chipTheme: ChipThemeData(
        backgroundColor: AppTheme.tagBg,
        // Task 31.2 (Requirement 13.3): `colors.primary` as a 12px/w600
        // chip label measures ~3.75:1 against `AppTheme.tagBg`, below the
        // 4.5:1 normal-text floor; `AppTheme.primaryButton` clears it.
        labelStyle: const TextStyle(
          color: AppTheme.primaryButton,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius[0]), // 8
          side: const BorderSide(color: AppTheme.tagBorder),
        ),
      ),
    );
  }

  DesignTokens _tokensFor(Brightness brightness) =>
      brightness == Brightness.dark ? DesignTokens.dark : DesignTokens.light;

  /// Exposed for testing — [_buildColorScheme] is private so tests can't
  /// reach it directly from outside this library.
  @visibleForTesting
  ColorScheme buildColorSchemeForTest(Brightness brightness) =>
      _buildColorScheme(brightness);
}
