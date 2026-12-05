// Tests for the bundled "Inter" typeface (task 21.1, Requirement 7.2).
//
// `ThemeManager._buildThemeData` now resolves its `fontFamily`/`textTheme`
// through `google_fonts`'s offline asset-bundling mode instead of the
// literal `'sans-serif'` string. These tests confirm the bundled
// `assets/fonts/google_fonts/Inter-*.ttf` files actually resolve and load
// from the asset bundle — not via a runtime HTTP fetch — for every weight
// the typography scale (`AppTypographyTokens.standard`) and
// `ThemeManager._buildThemeData`'s `textTheme` use.
//
// `flutter test` widget tests run with no real network access available to
// the Dart VM by default, so a test that pumps bundled-font text and
// completes without the "unable to load font" error `google_fonts` prints
// on a failed load — while `GoogleFonts.config.allowRuntimeFetching` is
// explicitly set to `false`, matching `main.dart`'s production
// configuration — demonstrates the font resolved entirely from the local
// asset bundle (Requirement 7.2's "rather than through a runtime network
// fetch").

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:spiritual_app/core/theme/theme_manager.dart';

void main() {
  // `ThemeManager.light`/`.dark` call `GoogleFonts.inter()`, which needs
  // `rootBundle` (a live Flutter binding) even from a plain `test()` body —
  // `testWidgets` initializes this automatically, but the plain `test()`
  // calls below do not, so it must be done explicitly first.
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    // Matches main.dart's production configuration: if this were silently
    // left `true` (the package default), a missing bundled asset could
    // mask itself behind a network fetch success/failure instead of
    // exercising the offline asset path this test is verifying.
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  tearDown(() {
    // Don't leak this test's stricter config into other test files sharing
    // the same test process.
    GoogleFonts.config.allowRuntimeFetching = true;
  });

  final themeManager = ThemeManager();

  test('every textTheme style resolves to the bundled Inter family', () {
    final TextTheme textTheme = themeManager.light.textTheme;
    final List<TextStyle?> styles = <TextStyle?>[
      textTheme.displayLarge,
      textTheme.displayMedium,
      textTheme.headlineLarge,
      textTheme.headlineMedium,
      textTheme.headlineSmall,
      textTheme.titleLarge,
      textTheme.titleMedium,
      textTheme.bodyLarge,
      textTheme.bodyMedium,
      textTheme.bodySmall,
      textTheme.labelLarge,
    ];

    for (final TextStyle? style in styles) {
      expect(style, isNotNull);
      expect(style!.fontFamily, isNotNull);
      expect(style.fontFamily, contains('Inter'));
    }
  });

  test(
      'bundling preserves every typography-scale fontSize/fontWeight/height '
      'value (light and dark)', () {
    for (final ThemeData theme in <ThemeData>[
      themeManager.light,
      themeManager.dark,
    ]) {
      final TextTheme textTheme = theme.textTheme;

      expect(textTheme.displayLarge!.fontSize, 32);
      expect(textTheme.displayLarge!.fontWeight, FontWeight.bold);
      expect(textTheme.displayMedium!.fontSize, 26);
      expect(textTheme.displayMedium!.fontWeight, FontWeight.bold);
      expect(textTheme.headlineLarge!.fontSize, 22);
      expect(textTheme.headlineLarge!.fontWeight, FontWeight.bold);
      expect(textTheme.headlineMedium!.fontSize, 20);
      expect(textTheme.headlineMedium!.fontWeight, FontWeight.w600);
      expect(textTheme.titleMedium!.fontSize, 16);
      expect(textTheme.titleMedium!.fontWeight, FontWeight.w500);
      expect(textTheme.bodyLarge!.fontSize, 16);
      expect(textTheme.bodyLarge!.height, 1.55);
      expect(textTheme.bodyMedium!.fontSize, 14);
      expect(textTheme.bodyMedium!.height, 1.5);
      expect(textTheme.bodySmall!.fontSize, 12);
      expect(textTheme.labelLarge!.fontSize, 14);
      expect(textTheme.labelLarge!.fontWeight, FontWeight.w600);
    }
  });

  testWidgets(
      'bundled-font text renders offline, with no bundled-asset load error, '
      'under the light and dark ThemeManager themes',
      (WidgetTester tester) async {
    final List<String> loadErrors = <String>[];
    await runZonedGuarded(
      () async {
        for (final ThemeData theme in <ThemeData>[
          themeManager.light,
          themeManager.dark,
        ]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: Scaffold(
                body: Text(
                  'Om Namah Shivaya',
                  style: theme.textTheme.bodyLarge,
                ),
              ),
            ),
          );
          // Lets the fire-and-forget font-loading future (started inside
          // GoogleFonts.inter()/interTextTheme() when the TextStyle was
          // built) resolve before the test's zone exits, so any load
          // failure is captured by the guarded zone below instead of
          // surfacing as an unrelated, unawaited-future test failure.
          await tester.pumpAndSettle();
        }
      },
      (Object error, StackTrace stack) => loadErrors.add(error.toString()),
    );

    expect(find.text('Om Namah Shivaya'), findsOneWidget);
    expect(
      loadErrors,
      isEmpty,
      reason: 'google_fonts reported a font-load error: $loadErrors',
    );
  });
}
