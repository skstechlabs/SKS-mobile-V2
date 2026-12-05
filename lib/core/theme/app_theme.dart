import 'package:flutter/material.dart';

/// SKS App Design System — based on the spiritual UI mockup
///
/// Palette extracted from the design:
///   Warm background:  #FEFAF4  (parchment/cream)
///   Card surface:     #FFFFFF  with soft shadow
///   Primary accent:   #C4622D  (warm terracotta/deep saffron)
///   Gold accent:      #D4A017  (sacred gold — from SKS logo)
///   Text primary:     #2C1810  (deep warm brown)
///   Text secondary:   #8B6B4E  (muted warm brown)
///   Divider/border:   #E8DDD0  (light warm gray)
///   Tag background:   #FFF3E8  (light saffron tint)
class AppTheme {
  // ── Core colors ────────────────────────────────────────────────────────────
  static const Color primary       = Color(0xFFC4622D);  // warm terracotta
  static const Color saffron       = Color(0xFFC4622D);  // alias
  static const Color lightSaffron  = Color(0xFFD4784A);  // lighter terracotta
  static const Color gold          = Color(0xFFD4A017);  // sacred gold
  static const Color cream         = Color(0xFFFEFAF4);  // parchment bg
  static const Color cardSurface   = Color(0xFFFFFFFF);
  static const Color beige         = Color(0xFFF5EDE2);  // warm beige tint
  static const Color white         = Color(0xFFFFFFFF);

  // ── Text colors ────────────────────────────────────────────────────────────
  static const Color textPrimary   = Color(0xFF2C1810);  // deep warm brown
  static const Color textSecondary = Color(0xFF8B6B4E);  // muted warm brown
  static const Color textHint      = Color(0xFFB89A82);  // lightest brown
  static const Color darkBrown     = Color(0xFF2C1810);

  // ── Task 31.2 (Requirement 13.3) contrast-fix colors ──────────────────────
  //
  // These are *additional* colors, not replacements: nothing above this
  // line is modified. Each one exists because computing the real WCAG
  // contrast ratio (`contrast_ratio.dart`'s `contrastRatio()`, see
  // `test/core/theme/text_contrast_test.dart`) found a specific existing
  // foreground/background pair that render too close in luminance to meet
  // WCAG AA, and the failing color also does double duty as an
  // already-verified-passing ICON color — so the icon-bearing color itself
  // must stay untouched (task 20.2's icon-contrast tests must keep passing
  // unchanged) and a text-only alternative is introduced instead.

  /// A dedicated caption/hint TEXT color, distinct from [textHint].
  /// [textHint] backs `AppColorTokens.dark.unselectedIconColor`, verified
  /// at >=3:1 against the dark background/surface by
  /// `test/core/theme/dark_mode_contrast_test.dart` (task 20.2) — that
  /// pairing must stay unchanged. But [textHint] itself, rendered as TEXT
  /// (12px `bodySmall` / 14px input hint, both normal weight) against
  /// `cream`/`cardSurface`/`inputBg`, only reaches ~2.3–2.6:1, far below
  /// the 4.5:1 WCAG AA floor for normal text (Requirement 13.3).
  /// [textCaption] is [textHint] darkened just enough to clear 4.5:1
  /// against those backgrounds while keeping the same warm-brown hue
  /// family, and is used only for caption/hint TEXT roles, never for icon
  /// colors.
  static const Color textCaption = Color(0xFF806B5B);

  /// [primary] darkened ~12% so it clears the 4.5:1 WCAG AA normal-text
  /// floor everywhere it is reused as a TEXT color at a size/weight that
  /// does not qualify for the 3:1 large-text exemption (18pt regular or
  /// 14pt bold) — e.g. an `OutlinedButton` label (15px, w600) or a `Chip`
  /// label (12px, w600), both of which measure ~3.75–4.09:1 with the
  /// unmodified [primary]. [primary] itself is left unchanged for icons,
  /// the app-bar title (already exempt: 20px bold is >=14pt-bold, so only
  /// needs 3:1, which it already clears), and other brand accents, so
  /// this color's use is confined to the specific text roles that failed.
  static const Color primaryButton = Color(0xFFAA5527);

  /// Dark-palette heading/body text color, used only when
  /// `ThemeManager._buildThemeData(Brightness.dark)` builds its
  /// `textTheme`. The dark theme previously rendered `displayLarge`
  /// through `bodyLarge` using the light-palette-tuned [textPrimary]
  /// literal directly against the dark background/surface —
  /// `contrastRatio(textPrimary, Color(0xFF1A1512))` measures ~1.07:1, far
  /// below the 4.5:1 floor and effectively unreadable. This value replaces
  /// [textPrimary] for dark-mode heading/body text only; every icon color
  /// (`AppColorTokens.dark.selectedIconColor`/`unselectedIconColor`) is
  /// untouched.
  static const Color textPrimaryDark = Color(0xFFF5EDE2);

  /// Dark-palette `bodyMedium` text color, replacing [textSecondary] for
  /// the same reason as [textPrimaryDark]: `textSecondary` against the
  /// dark background/surface measures ~3.4–3.7:1, below the 4.5:1 floor
  /// `bodyMedium` (14px, normal weight) requires.
  static const Color textSecondaryDark = Color(0xFFC9B29C);

  // ── UI surface colors ──────────────────────────────────────────────────────
  static const Color softGray      = Color(0xFFE8DDD0);  // warm divider
  static const Color tagBg         = Color(0xFFFFF3E8);  // light saffron tint
  static const Color tagBorder     = Color(0xFFEDD5BC);
  static const Color inputBg       = Color(0xFFFDF6EE);  // input field bg

  // ── Status colors ──────────────────────────────────────────────────────────
  // `success` matches Material's `Colors.green[700]` (0xFF388E3C), the value
  // every save/payment-confirmation SnackBar/banner in this codebase already
  // used as a literal (see `AppColorTokens.success`'s doc comment, added for
  // task 28.2 of the ui-modernization-production-readiness initiative).
  static const Color success       = Color(0xFF388E3C);

  // `badge` is the iOS-system-red (0xFFFF3B30) unread-count badge color
  // introduced by `main_scaffold.dart`'s notification/chat icon badges
  // (task 13 icon migration). It had no corresponding `AppTheme`
  // constant — both badges hardcoded the same literal directly — so it is
  // added here, following the `success` precedent, rather than leaving
  // the duplicated literal in the widget (Requirement 6.7, task 28.2; see
  // `AppColorTokens.badge`'s doc comment).
  static const Color badge         = Color(0xFFFF3B30);

  // ── Gradients ──────────────────────────────────────────────────────────────
  static LinearGradient get bgGradient => const LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFFFEFAF4), Color(0xFFF8F0E6)],
  );

  static LinearGradient get primaryGradient => const LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFC4622D), Color(0xFFE07840)],
  );

  static LinearGradient get goldGradient => const LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFD4A017), Color(0xFFEDBB35)],
  );

  static LinearGradient get saffronGradient => primaryGradient;

  static LinearGradient get spiritualGradient => bgGradient;

  static LinearGradient get cardGradient => const LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFFFFFFF), Color(0xFFFFF8F2)],
  );

  // ── Shadows ────────────────────────────────────────────────────────────────
  static BoxShadow get softShadow => BoxShadow(
    color: const Color(0xFF8B6B4E).withValues(alpha: 0.10),
    blurRadius: 12,
    offset: const Offset(0, 4),
  );

  static BoxShadow get cardShadow => BoxShadow(
    color: const Color(0xFF8B6B4E).withValues(alpha: 0.08),
    blurRadius: 16,
    spreadRadius: 0,
    offset: const Offset(0, 4),
  );

  static BoxShadow get glowShadow => BoxShadow(
    color: primary.withValues(alpha: 0.25),
    blurRadius: 20,
    spreadRadius: 2,
  );

  // ── ThemeData ──────────────────────────────────────────────────────────────
  static ThemeData get lightTheme {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      primaryColor: primary,
      scaffoldBackgroundColor: cream,

      colorScheme: ColorScheme.light(
        primary: primary,
        secondary: gold,
        surface: cardSurface,
        onPrimary: Colors.white,
        onSecondary: Colors.white,
        onSurface: textPrimary,
      ),

      // Use a warm system font — Noto Serif or system default
      fontFamily: 'sans-serif',

      textTheme: const TextTheme(
        displayLarge: TextStyle(
          fontSize: 32, fontWeight: FontWeight.bold, color: textPrimary,
          letterSpacing: -0.5,
        ),
        displayMedium: TextStyle(
          fontSize: 26, fontWeight: FontWeight.bold, color: textPrimary,
          letterSpacing: -0.3,
        ),
        headlineLarge: TextStyle(
          fontSize: 22, fontWeight: FontWeight.bold, color: textPrimary,
        ),
        headlineMedium: TextStyle(
          fontSize: 20, fontWeight: FontWeight.w600, color: textPrimary,
        ),
        headlineSmall: TextStyle(
          fontSize: 18, fontWeight: FontWeight.w600, color: textPrimary,
        ),
        titleLarge: TextStyle(
          fontSize: 18, fontWeight: FontWeight.w600, color: textPrimary,
        ),
        titleMedium: TextStyle(
          fontSize: 16, fontWeight: FontWeight.w500, color: textPrimary,
        ),
        bodyLarge: TextStyle(
          fontSize: 16, color: textPrimary, height: 1.55,
        ),
        bodyMedium: TextStyle(
          fontSize: 14, color: textSecondary, height: 1.5,
        ),
        bodySmall: TextStyle(
          // Task 31.2 (Requirement 13.3): textHint measures ~2.5:1 as a
          // 12px text color against cream/cardSurface; textCaption clears
          // the 4.5:1 normal-text floor. textHint itself is left for icon
          // use (see `AppColorTokens`/`contrast_ratio.dart`).
          fontSize: 12, color: textCaption,
        ),
        labelLarge: TextStyle(
          fontSize: 14, fontWeight: FontWeight.w600, color: Colors.white,
        ),
      ),

      appBarTheme: const AppBarTheme(
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: cream,
        surfaceTintColor: Colors.transparent,
        iconTheme: IconThemeData(color: textPrimary),
        titleTextStyle: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.bold,
          color: primary,
          letterSpacing: 0.2,
        ),
      ),

      cardTheme: CardThemeData(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        color: cardSurface,
        margin: const EdgeInsets.only(bottom: 12),
      ),

      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: Colors.white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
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
          // Task 31.2 (Requirement 13.3): `primary` as a 15px/w600 label
          // measures ~3.9–4.1:1 against cream/cardSurface, below the
          // 4.5:1 normal-text floor (15px doesn't qualify for the 3:1
          // large-text exemption). `primaryButton` clears it.
          foregroundColor: primaryButton,
          side: const BorderSide(color: primaryButton, width: 1.5),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),

      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: inputBg,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: softGray, width: 1),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: softGray, width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: primary, width: 1.5),
        ),
        // Task 31.2 (Requirement 13.3): textHint measures ~2.5:1 as a 14px
        // hint-text color against inputBg; textCaption clears 4.5:1.
        hintStyle: const TextStyle(color: textCaption, fontSize: 14),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      ),

      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: cardSurface,
        selectedItemColor: primary,
        unselectedItemColor: textSecondary,
        showSelectedLabels: true,
        showUnselectedLabels: true,
        type: BottomNavigationBarType.fixed,
        elevation: 0,
        // Task 31.2 (Requirement 13.3): the selected label inherits
        // `selectedItemColor` (`primary`) unless overridden here; as a 12px
        // text label `primary` measures ~4.1:1 against cardSurface, below
        // the 4.5:1 normal-text floor even though it clears the icon's 3:1
        // floor. Overriding just the label's color (not `selectedItemColor`,
        // which still governs the icon) keeps the icon-contrast tests
        // (task 20.2) unaffected.
        selectedLabelStyle: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: primaryButton,
        ),
        unselectedLabelStyle: TextStyle(fontSize: 12),
      ),

      dividerTheme: const DividerThemeData(
        color: softGray,
        thickness: 1,
        space: 1,
      ),

      chipTheme: ChipThemeData(
        backgroundColor: tagBg,
        // Task 31.2 (Requirement 13.3): `primary` as a 12px/w600 chip
        // label measures ~3.75:1 against tagBg, below the 4.5:1
        // normal-text floor; `primaryButton` clears it.
        labelStyle: const TextStyle(
            color: primaryButton, fontSize: 12, fontWeight: FontWeight.w600),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: const BorderSide(color: tagBorder),
        ),
      ),
    );
  }
}
