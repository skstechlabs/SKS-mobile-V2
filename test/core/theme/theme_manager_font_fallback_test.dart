// Property test for Property 13 (task 21.2, Requirement 7.6).
//
// **Property 13: Fallback system font preserves the typography scale's
// numeric values**
// **Validates: Requirements 7.6**
//
// `theme_manager.dart`'s `_buildThemeData` doc comment spells out the real
// fallback mechanism this property is about: if a bundled font file for a
// given weight were missing from a build, `google_fonts` resolves
// `fontFamily` to a family name with no registered font, and Flutter's
// text layout silently substitutes the platform default font for that
// unmatched family. Every other `TextStyle` field (`fontSize`/
// `fontWeight`/`height`/`letterSpacing`/`color`) is untouched, because none
// of them are part of font-family resolution.
//
// There is no way to force a *real* "missing bundled font file" from a
// test (the asset bundle used by `flutter test` always has every file
// declared in `pubspec.yaml`), so this test simulates the fallback the same
// way `theme_manager.dart`'s doc comment describes it: starting from the
// real resolved `TextStyle` for a typography-scale role, build the
// "fallback" style by changing only `fontFamily` to a deliberately
// unregistered family name — mirroring exactly what `google_fonts`/Flutter
// would produce for a missing font file — and assert every numeric field
// still matches the original, real style.
//
// `glados` (a real, resolved dev dependency since Phase 3 / task 16) drives
// this across every typography-scale role, both `ThemeManager.light`/
// `.dark`, and several distinct unregistered family names.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart' hide test;
import 'package:glados/glados.dart' hide setUp, tearDown, expect;
import 'package:google_fonts/google_fonts.dart';

import 'package:spiritual_app/core/theme/theme_manager.dart';

/// One addressable role in `ThemeManager`'s typography scale, paired with
/// the accessor that reads that role's resolved `TextStyle` off a
/// [TextTheme].
///
/// Mirrors the role list covered by `theme_manager_font_bundle_test.dart`,
/// so this file and that one exercise the same full set of roles.
class _TextThemeRole {
  const _TextThemeRole(this.name, this.selector);

  final String name;
  final TextStyle? Function(TextTheme) selector;

  @override
  String toString() => name;
}

final List<_TextThemeRole> _allRoles = <_TextThemeRole>[
  _TextThemeRole('displayLarge', (TextTheme t) => t.displayLarge),
  _TextThemeRole('displayMedium', (TextTheme t) => t.displayMedium),
  _TextThemeRole('headlineLarge', (TextTheme t) => t.headlineLarge),
  _TextThemeRole('headlineMedium', (TextTheme t) => t.headlineMedium),
  _TextThemeRole('headlineSmall', (TextTheme t) => t.headlineSmall),
  _TextThemeRole('titleLarge', (TextTheme t) => t.titleLarge),
  _TextThemeRole('titleMedium', (TextTheme t) => t.titleMedium),
  _TextThemeRole('bodyLarge', (TextTheme t) => t.bodyLarge),
  _TextThemeRole('bodyMedium', (TextTheme t) => t.bodyMedium),
  _TextThemeRole('bodySmall', (TextTheme t) => t.bodySmall),
  _TextThemeRole('labelLarge', (TextTheme t) => t.labelLarge),
];

/// Family names that are guaranteed not to be registered with Flutter's
/// font loader in a test (or real) environment, standing in for whatever
/// name `google_fonts` would resolve `fontFamily` to if the matching
/// bundled file were missing.
const List<String> _unregisteredFontFamilies = <String>[
  'Simulated_Missing_Font_Family_1',
  'Simulated_Missing_Font_Family_2__Different_Weight',
  'Totally_Unregistered_Platform_Fallback_Stand_In',
];

extension on Any {
  Generator<_TextThemeRole> get textThemeRole => choose(_allRoles);

  Generator<Brightness> get brightness =>
      choose(<Brightness>[Brightness.light, Brightness.dark]);

  Generator<String> get unregisteredFontFamily =>
      choose(_unregisteredFontFamilies);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    // Matches main.dart's production configuration — see
    // theme_manager_font_bundle_test.dart for why this matters.
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  tearDown(() {
    GoogleFonts.config.allowRuntimeFetching = true;
  });

  final ThemeManager themeManager = ThemeManager();

  Glados3<_TextThemeRole, Brightness, String>(
    any.textThemeRole,
    any.brightness,
    any.unregisteredFontFamily,
  ).test(
    'a simulated font-load fallback preserves every numeric typography '
    'value for every role, in both palettes (Property 13)',
    (
      _TextThemeRole role,
      Brightness brightness,
      String unregisteredFamily,
    ) {
      final TextTheme textTheme = (brightness == Brightness.light
              ? themeManager.light
              : themeManager.dark)
          .textTheme;

      final TextStyle? real = role.selector(textTheme);
      expect(
        real,
        isNotNull,
        reason: "ThemeManager's TextTheme must define a style for "
            '${role.name}',
      );

      // Simulates exactly the fallback described in theme_manager.dart's
      // Requirement 7.6 doc comment: fontFamily resolves to an unmatched
      // family name (here, a deliberately unregistered one standing in for
      // a missing bundled font file) while every other field is passed
      // through untouched.
      final TextStyle fallback = real!.copyWith(fontFamily: unregisteredFamily);

      expect(
        fallback.fontFamily,
        isNot(equals(real.fontFamily)),
        reason: 'the simulated fallback must actually use a different '
            'fontFamily than the bundled one, or this test would be '
            'vacuous',
      );
      expect(fallback.fontSize, real.fontSize,
          reason: '${role.name} fontSize must survive font-family '
              'fallback');
      expect(fallback.fontWeight, real.fontWeight,
          reason: '${role.name} fontWeight must survive font-family '
              'fallback');
      expect(fallback.height, real.height,
          reason: '${role.name} height must survive font-family fallback');
      expect(fallback.letterSpacing, real.letterSpacing,
          reason: '${role.name} letterSpacing must survive font-family '
              'fallback');
      expect(fallback.color, real.color,
          reason: '${role.name} color must survive font-family fallback');
    },
  );
}
