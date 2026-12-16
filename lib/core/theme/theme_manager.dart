// Theme_Manager — Phase 4 of the UI Modernization & Production Readiness
// initiative (`.kiro/specs/ui-modernization-production-readiness`, task 19).
//
// Scope of task 19.1: `_buildColorScheme(Brightness)` +
// `_buildThemeData(Brightness)` + the `light`/`dark` getters that use them.
//
// Scope of task 19.2 (THIS task): the `ThemePreference` enum, preference
// persistence (`setPreference`/`loadFromPrefs`) via `SharedPreferences`,
// and the system-brightness listener (`onSystemBrightnessChanged`/
// `resolvedBrightness`). The dark-theme overhaul moved this preference off
// `SecureStorageService` — which is the token store, with a KeyStore
// round-trip probe too slow and too failure-prone for a value the first
// frame depends on — onto `SharedPreferences`, the home
// `LocalizationService` already uses for user UI preferences.
// `migrateFromSecureStorage` carries a pre-existing value across, once.
//
// The dark-theme overhaul (`.agents/tasks/dark-theme-overhaul/design.md`)
// replaced the generated `ColorScheme` with one written out field by field
// from `AppColorTokens`. A field left unwritten is not "unset" — it is an
// SDK fallback getter (`outline ?? onBackground`, `surfaceTint ??
// primary`), i.e. a derived value no contrast table measures, which in dark
// would have produced a near-white outline and an accent surface tint. So
// `_buildColorScheme` writes every field in design.md's
// "`ColorScheme` field -> token" table, not only the nine the constructor
// requires.
//
// Every `cardTheme`/`elevatedButtonTheme`/`outlinedButtonTheme`/
// `inputDecorationTheme`/`bottomNavigationBarTheme`/`dividerTheme`/
// `chipTheme`/`appBarTheme`/`textTheme` below keeps its existing shape
// (radius, elevation, padding, type scale); only colors moved, and each one
// moved onto a token so it cannot stay light-palette-colored under the dark
// theme. `dialogTheme` and `snackBarTheme` are additions: without them a
// `Dialog`/`SnackBar` falls back to a `ColorScheme`-derived surface that no
// row of the contract measures.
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

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/secure_storage_service.dart';
import 'design_tokens.dart';

/// The user's theme choice: an explicit light/dark palette, or following
/// the device's system theme.
///
/// [name] (the enum member's identifier, e.g. `'light'`) is used as the
/// persisted storage value — see [ThemeManager.setPreference],
/// [ThemeManager.loadFromPrefs] and [ThemeManager.parsePreference].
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
/// `DesignTokens.of(context)` resolves the active tokens by reading this
/// extension, which is what makes an in-app theme change and an OS theme
/// change produce identical pixels.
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
  /// Storage key [setPreference]/[loadFromPrefs] use via
  /// [SharedPreferences] (Requirement 14.3).
  ///
  /// [migrateFromSecureStorage] reads and deletes this same key out of
  /// [SecureStorageService] exactly once, on the first launch after the
  /// upgrade: the migration is key-for-key, only the store changed.
  @visibleForTesting
  static const String preferenceStorageKey = 'theme_preference';

  /// The user's current theme choice. Defaults to [ThemePreference.system]
  /// until [loadFromPrefs] restores a previously-saved value.
  ThemePreference _preference = ThemePreference.system;

  /// Whether [loadFromPrefs] found a stored value — including on the
  /// discarded late path, so the one-time migration cannot run on a device
  /// that already has a prefs value.
  bool _hasStoredPreference = false;

  /// Set by [loadFromPrefs]'s own [Timer] once the budget elapses. Only a
  /// diagnostic: a slow read is still applied, as long as the first frame
  /// has not painted yet.
  bool _budgetElapsed = false;

  /// Whether the app has already painted its first frame, as reported by
  /// [markFirstFrameRendered].
  ///
  /// This — not the read budget — is what decides whether a [loadFromPrefs]
  /// result may still be applied: before the first frame nobody can see the
  /// assignment, after it the same assignment is a visible mid-session
  /// theme flip.
  bool _firstFrameRendered = false;

  /// The device's current system brightness, as last reported via
  /// [onSystemBrightnessChanged]. Defaults to [Brightness.light] until the
  /// first platform-brightness notification arrives.
  Brightness _systemBrightness = Brightness.light;

  /// The user's current theme choice.
  ThemePreference get preference => _preference;

  /// Whether [SharedPreferences] already holds a theme preference.
  ///
  /// The guard `main.dart` uses to decide whether to run the one-time
  /// [migrateFromSecureStorage] after the first frame.
  bool get hasStoredPreference => _hasStoredPreference;

  /// The single point where a stored string becomes a [ThemePreference].
  ///
  /// An exact-name match with an `orElse` of [ThemePreference.system]
  /// rejects everything that is not one of the three enum names — including
  /// a value written by a future build and then downgraded onto — so no
  /// separate validation is needed at any call site.
  static ThemePreference parsePreference(String? v) =>
      ThemePreference.values.firstWhere(
        (ThemePreference p) => p.name == v,
        orElse: () {
          if (v != null) {
            debugPrint('⚠️ Unknown theme_preference "$v" — using system');
          }
          return ThemePreference.system;
        },
      );

  /// The [Brightness] that should actually be applied right now: the
  /// explicit preference's brightness, or the live system brightness when
  /// [preference] is [ThemePreference.system].
  Brightness get resolvedBrightness => _preference == ThemePreference.system
      ? _systemBrightness
      : _preference.brightness;

  /// Sets the user's theme preference, persists it to [SharedPreferences]
  /// so it survives App restarts (Requirement 14.3), and notifies listeners
  /// so the active theme updates immediately.
  ///
  /// [notifyListeners] runs BEFORE the write is awaited, so the repaint is
  /// not gated on disk I/O. A failed write therefore cannot roll the UI
  /// back: the selection stays applied for the session and silently reverts
  /// on the next launch, which is better than a toast on a theme tap.
  Future<void> setPreference(ThemePreference pref) async {
    _preference = pref;
    notifyListeners();
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(preferenceStorageKey, pref.name);
    } catch (e) {
      debugPrint('⚠️ Failed to persist theme preference: $e');
    }
  }

  /// Restores a previously-persisted theme preference from
  /// [SharedPreferences] (Requirement 14.3).
  ///
  /// Awaited before `runApp`, so the palette for the whole launch is decided
  /// before the first frame exists — and that, not the clock, is the gate: a
  /// read that takes longer than [budget] is **still applied**, because on
  /// the pre-`runApp` path no frame has painted and no listener is attached
  /// yet, so the assignment cannot be seen as a flip. An earlier version
  /// discarded a late read, which on slow hardware paid the full read
  /// latency and then rendered the whole launch as [ThemePreference.system]
  /// anyway — i.e. lost the user's choice for that launch.
  ///
  /// The only result that is discarded is one landing after
  /// [markFirstFrameRendered]: applying it then would reach
  /// `_SpiritualAppState._onThemeChanged` as a post-first-frame `setState`,
  /// which is exactly the mid-session theme flip this is documented not to
  /// do. Such a result still records [hasStoredPreference] (the migration
  /// guard stays honest) and applies from the next launch.
  ///
  /// [budget] now only decides when the slow read is reported. The log line
  /// goes through [debugPrint], which routes to `print` in every build mode,
  /// so a slow read on a user's device is visible in `logcat`/`oslog`.
  ///
  /// Falls back to [ThemePreference.system] if nothing was ever persisted or
  /// the stored value is unparseable; the stored bytes are left untouched,
  /// so a re-upgrade still honors them.
  Future<void> loadFromPrefs({
    Duration budget = const Duration(milliseconds: 300),
  }) async {
    final Timer timer = Timer(budget, () => _budgetElapsed = true);
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? value = prefs.getString(preferenceStorageKey);
      // The read happened, whatever the clock says: record it so the
      // post-frame migration does not run on a device that already has a
      // prefs value.
      _hasStoredPreference = value != null;
      if (_budgetElapsed) {
        debugPrint('⚠️ theme_preference read exceeded $budget');
      }
      if (_firstFrameRendered) {
        debugPrint('⚠️ theme_preference read landed after the first frame — '
            'applying next launch');
        return; // too late to apply without a visible flip
      }
      _preference = parsePreference(value);
      notifyListeners();
    } finally {
      timer.cancel();
    }
  }

  /// Called from a post-frame callback on the app's first frame
  /// (`_SpiritualAppState.initState`).
  ///
  /// From this point on a [loadFromPrefs] result is deferred to the next
  /// launch instead of being applied, because the user would see the change
  /// happen.
  void markFirstFrameRendered() {
    _firstFrameRendered = true;
  }

  /// Carries a theme preference written by an older build's secure-storage
  /// persistence across to [SharedPreferences], exactly once.
  ///
  /// Unbounded and scheduled in a post-frame callback, never on the
  /// pre-`runApp` path: [SecureStorageService] has a KeyStore round-trip
  /// probe and a broken-KeyStore fallback, so bounding this read is what
  /// would drop the saved choice on the single launch it exists for. If it
  /// lands, the theme flips once after the first frame, on that launch only.
  ///
  /// **The order is load-bearing**: the secure key is deleted only after the
  /// prefs write has succeeded. Deleting first — or unconditionally — loses
  /// the user's choice permanently on a device where the write fails; with
  /// this order the secure value survives and the migration simply retries
  /// on the next launch.
  Future<void> migrateFromSecureStorage() async {
    final String? stored =
        await SecureStorageService().read(preferenceStorageKey);
    if (stored == null) return;

    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(preferenceStorageKey, stored);
    } catch (e) {
      debugPrint('⚠️ Theme migration write failed, keeping secure key: $e');
      return;
    }

    await SecureStorageService().delete(preferenceStorageKey);
    _hasStoredPreference = true;
    debugPrint('↻ Migrated theme_preference to prefs');

    final ThemePreference migrated = parsePreference(stored);
    if (migrated == _preference) return;
    _preference = migrated;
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

  /// Builds the [ColorScheme] for [brightness] from [AppColorTokens],
  /// field by field.
  ///
  /// Every field design.md's "`ColorScheme` field -> token" table names is
  /// written explicitly — including the ones the unnamed `ColorScheme(...)`
  /// constructor treats as optional — because an omitted field resolves
  /// through an SDK fallback getter to a value no contrast row measures.
  /// Each pairing below holds in BOTH palettes by construction, since
  /// `colors` is the token set for the brightness being built.
  ColorScheme _buildColorScheme(Brightness brightness) {
    final DesignTokens tokens = _tokensFor(brightness);
    final AppColorTokens colors = tokens.colors;

    return ColorScheme(
      brightness: brightness,
      // `primary` is the field widgets FILL with, so it takes the
      // content-bearing accent rather than the icon/stroke accent.
      primary: colors.accentFill,
      onPrimary: colors.onAccent,
      primaryContainer: colors.parchment,
      onPrimaryContainer: colors.accentText,
      secondary: colors.secondary,
      onSecondary: colors.onAccent,
      // No third brand hue exists; defaulting tertiary to secondary is what
      // the SDK would do anyway — stated here rather than inherited.
      tertiary: colors.secondary,
      onTertiary: colors.onAccent,
      surface: colors.surface,
      onSurface: colors.onSurface,
      onSurfaceVariant: colors.onSurfaceMuted,
      // The elevation ladder, bottom to top.
      surfaceContainerLowest: colors.background,
      surfaceContainerLow: colors.surface,
      surfaceContainer: colors.surfaceElevated,
      surfaceContainerHigh: colors.surfaceElevated,
      surfaceContainerHighest: colors.surfaceElevated,
      // M3 tint-on-elevation is off in this app — the ladder above IS the
      // elevation signal, and `appBarTheme.surfaceTintColor` is already
      // zeroed. Left unset this would be `primary`.
      surfaceTint: Colors.transparent,
      // Left unset this would be `onBackground` (`#E8E3DC` in dark), i.e.
      // a near-white outline on every bordered control.
      outline: colors.outline,
      outlineVariant: colors.divider,
      error: colors.error,
      onError: colors.onAccent,
      errorContainer: colors.parchment,
      onErrorContainer: colors.error,
      inverseSurface: colors.inverseSurface,
      onInverseSurface: colors.onInverseSurface,
      inversePrimary: colors.accentText,
      scrim: colors.scrim,
      shadow: colors.shadowColor,
    );
  }

  /// Builds a [ThemeData] for [brightness]. Sub-theme shapes (radius,
  /// elevation, padding, type scale) are unchanged; every color resolves
  /// through [AppColorTokens] for the brightness being built.
  ThemeData _buildThemeData(Brightness brightness) {
    final DesignTokens tokens = _tokensFor(brightness);
    final AppColorTokens colors = tokens.colors;
    final List<double> radius = tokens.radius; // [8, 12, 16]
    final ColorScheme colorScheme = _buildColorScheme(brightness);
    final bool isDark = brightness == Brightness.dark;

    // The heading/body/caption text roles, resolved from tokens rather than
    // from a per-brightness pair of `AppTheme` literals. `onSurfaceMuted`
    // is the single muted-text role: `textSecondary` and `textCaption` were
    // two muted roles with no rule distinguishing them, which is how
    // `bodyMedium` ended up on a fixed cream panel at 1.86:1 in dark.
    final Color headingTextColor = colors.onSurface;
    final Color bodyMediumTextColor = colors.onSurfaceMuted;
    final Color captionTextColor = colors.onSurfaceMuted;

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
          // `labelLarge` is the button-label role, so it takes the only
          // legal foreground on an accent fill.
          labelLarge: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: colors.onAccent,
          ),
        ),
      ),

      appBarTheme: AppBarTheme(
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: colors.background,
        surfaceTintColor: Colors.transparent,
        // Was pinned to the light-palette `AppTheme.textPrimary`, which
        // rendered at 1.1:1 on the dark app bar.
        iconTheme: IconThemeData(color: colors.onBackground),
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
          // This closes the finding deferred under task 31.2: white on
          // `colors.primary` measured 4.09:1 for a 15px/w600 label, under
          // the 4.5 floor. `accentFill` is the content-bearing accent —
          // 5.20:1 with white in light, and in dark a soft terracotta
          // plate with a near-black label at 6.39:1 (white on any accent
          // light enough to read as "accent" on a dark canvas cannot
          // clear 4.5:1 — white on `#D98250` is 2.89:1).
          backgroundColor: colors.accentFill,
          foregroundColor: colors.onAccent,
          elevation: 0,
          // The 52lp resting height ten screens used to get by wrapping the
          // button in a fixed-height SizedBox, moved into the theme as a
          // FLOOR so the label can grow past it at large OS font sizes
          // instead of being clipped. Width stays 0 — it still comes from
          // the caller's SizedBox(width: double.infinity) or the button's
          // own intrinsic width.
          minimumSize: const Size(0, 52),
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
          // An outlined-button label is accent-used-as-text, which is
          // exactly what `accentText` is for: 5.00/9.31 on `background`
          // and 5.20/8.62 on `surface`. In light it is the same
          // `#AA5527` this button already rendered. The border keeps the
          // label's color, as it does today.
          foregroundColor: colors.accentText,
          side: BorderSide(color: colors.accentText, width: 1.5),
          // Same 52lp floor as the elevated button, for the same reason —
          // see the comment there.
          minimumSize: const Size(0, 52),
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
        fillColor: colors.inputFillColor,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius[1]), // 12
          // A field border is something the user must see in order to
          // operate the control, so it takes `outline` (3.62/3.80 on
          // `inputFillColor`) rather than the decorative hairline
          // `divider`, which measured 1.34:1 in light — effectively an
          // invisible field border.
          borderSide: BorderSide(color: colors.outline, width: 1),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius[1]),
          borderSide: BorderSide(color: colors.outline, width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius[1]),
          borderSide: BorderSide(color: colors.primary, width: 1.5),
        ),
        // A filled field is a TEXT background: both the hint and the
        // error message render on `inputFillColor` (6.08/7.27 and
        // 5.25/7.42).
        hintStyle: TextStyle(color: colors.onSurfaceMuted, fontSize: 14),
        errorStyle: TextStyle(color: colors.error),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      ),

      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        // The nav bar is the top elevation step, alongside dialogs and
        // snackbars; its icon/label rows are measured against
        // `surfaceElevated`.
        backgroundColor: colors.surfaceElevated,
        selectedItemColor: colors.selectedIconColor,
        unselectedItemColor: colors.unselectedIconColor,
        showSelectedLabels: true,
        showUnselectedLabels: true,
        type: BottomNavigationBarType.fixed,
        elevation: 0,
        // The selected label inherits `selectedItemColor` unless
        // overridden here. In light that is `colors.selectedIconColor`
        // (`#C4622D`), which measures 4.09:1 as a 12px text label — below
        // the 4.5 floor even though it clears the icon's 3:1 — so the
        // label (not the icon) takes `accentText`, 4.63:1 on
        // `surfaceElevated`. In dark `selectedIconColor` is the gold
        // `#D7B268`, already 7.92:1 as text there, so the label is left
        // to inherit it and icon and label stay the same color.
        selectedLabelStyle: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: isDark ? null : colors.accentText,
        ),
        unselectedLabelStyle: const TextStyle(fontSize: 12),
      ),

      dividerTheme: DividerThemeData(
        color: colors.divider,
        thickness: 1,
        space: 1,
      ),

      chipTheme: ChipThemeData(
        // A chip is a parchment panel: was the fixed cream `AppTheme.tagBg`
        // with a fixed `#AA5527` label, which in dark put accent text on a
        // light-theme plate. The pair moves together — `parchment` is
        // `#FFF3E8` in light, so no light pixel moves.
        backgroundColor: colors.parchment,
        labelStyle: TextStyle(
          color: colors.accentText,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius[0]), // 8
          side: BorderSide(color: colors.parchmentBorder),
        ),
      ),

      // Dialogs and snackbars had no sub-theme at all, so both fell back
      // to a `ColorScheme`-derived surface. Both are the top elevation
      // step (`onSurface | surfaceElevated` 15.02/12.46), and the
      // snackbar action is accent-as-text (4.63/7.93). The type sizes
      // mirror `textTheme`'s `headlineMedium`/`bodyMedium`.
      dialogTheme: DialogThemeData(
        backgroundColor: colors.surfaceElevated,
        titleTextStyle: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w600,
          color: colors.onSurface,
        ),
        contentTextStyle: TextStyle(
          fontSize: 14,
          height: 1.5,
          color: colors.onSurface,
        ),
      ),

      snackBarTheme: SnackBarThemeData(
        backgroundColor: colors.surfaceElevated,
        contentTextStyle: TextStyle(
          fontSize: 14,
          height: 1.5,
          color: colors.onSurface,
        ),
        actionTextColor: colors.accentText,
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
