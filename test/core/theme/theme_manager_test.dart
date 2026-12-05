// Unit/widget tests for `ThemeManager` color-scheme generation (task 19.1).
//
// Validates Requirement 6.5: `ThemeManager._buildColorScheme`/`light`/`dark`
// produce a valid `ColorScheme`/`ThemeData` seeded from `DesignTokens`, and
// the resulting `ThemeData`'s `cardTheme`/`elevatedButtonTheme`/
// `outlinedButtonTheme`/`inputDecorationTheme`/`chipTheme` retain the same
// shape (border radius, elevation, padding) as `AppTheme.lightTheme`'s.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spiritual_app/core/services/secure_storage_service.dart';
import 'package:spiritual_app/core/theme/app_theme.dart';
import 'package:spiritual_app/core/theme/design_tokens.dart';
import 'package:spiritual_app/core/theme/theme_manager.dart';

import 'fake_secure_storage_channel.dart';

double _radiusOf(ShapeBorder? shape) {
  final border = shape as RoundedRectangleBorder;
  return (border.borderRadius as BorderRadius).topLeft.x;
}

void main() {
  // `ThemeManager.light`/`.dark` now resolve their font family/textTheme
  // through `google_fonts` (task 21.1), which needs `rootBundle` — i.e. a
  // live Flutter binding — even for the plain (non-`testWidgets`) `test()`
  // calls below and for the `group()`-body-level `themeManager.light` calls
  // that run at file-load time. `testWidgets` initializes this
  // automatically; plain `test()` does not, so it must be done explicitly
  // here, first, before any group/test body runs.
  TestWidgetsFlutterBinding.ensureInitialized();

  // Installed for the whole file (not just the persistence group below) so
  // that any `ThemeManager.setPreference` call — including in the
  // resolvedBrightness/onSystemBrightnessChanged groups, which call it only
  // to set up state and don't assert on persistence — round-trips through
  // an in-memory fake instead of hitting the missing platform plugin.
  setUp(installFakeSecureStorage);
  tearDown(uninstallFakeSecureStorage);

  final themeManager = ThemeManager();

  group('ThemeManager._buildColorScheme (via buildColorSchemeForTest)', () {
    test('light scheme is seeded from DesignTokens.light colors', () {
      final scheme =
          themeManager.buildColorSchemeForTest(Brightness.light);

      expect(scheme.brightness, Brightness.light);
      expect(scheme.primary, DesignTokens.light.colors.primary);
      expect(scheme.onPrimary, Colors.white);
      expect(scheme.onSecondary, Colors.white);
      expect(scheme.onSurface, AppTheme.textPrimary);
    });

    test('dark scheme is seeded from DesignTokens.dark colors', () {
      final scheme = themeManager.buildColorSchemeForTest(Brightness.dark);

      expect(scheme.brightness, Brightness.dark);
      expect(scheme.primary, DesignTokens.dark.colors.primary);
    });

    test('light and dark schemes are both valid ColorSchemes', () {
      for (final brightness in Brightness.values) {
        final scheme = themeManager.buildColorSchemeForTest(brightness);
        // A valid ColorScheme always resolves a non-null value for every
        // required role; spot-check a representative sample.
        expect(scheme.primary, isNotNull);
        expect(scheme.secondary, isNotNull);
        expect(scheme.surface, isNotNull);
        expect(scheme.error, isNotNull);
      }
    });
  });

  group('ThemeManager.light / ThemeManager.dark', () {
    test('light getter builds a ThemeData with a light brightness', () {
      final theme = themeManager.light;

      expect(theme.brightness, Brightness.light);
      expect(theme.primaryColor, DesignTokens.light.colors.primary);
      expect(theme.scaffoldBackgroundColor, DesignTokens.light.colors.background);
    });

    test('dark getter builds a ThemeData with a dark brightness', () {
      final theme = themeManager.dark;

      expect(theme.brightness, Brightness.dark);
      expect(theme.primaryColor, DesignTokens.dark.colors.primary);
    });

    test('light/dark ThemeData each carry a DesignTokensThemeExtension', () {
      final lightExt =
          themeManager.light.extension<DesignTokensThemeExtension>();
      final darkExt =
          themeManager.dark.extension<DesignTokensThemeExtension>();

      expect(lightExt, isNotNull);
      expect(lightExt!.tokens, same(DesignTokens.light));
      expect(darkExt, isNotNull);
      expect(darkExt!.tokens, same(DesignTokens.dark));
    });
  });

  group('shape parity with AppTheme.lightTheme (Requirement 6.5)', () {
    final legacy = AppTheme.lightTheme;
    final generated = themeManager.light;

    test('cardTheme keeps the same radius, elevation, and margin', () {
      expect(
        _radiusOf(generated.cardTheme.shape),
        _radiusOf(legacy.cardTheme.shape),
      );
      expect(generated.cardTheme.elevation, legacy.cardTheme.elevation);
      expect(generated.cardTheme.margin, legacy.cardTheme.margin);
    });

    test('elevatedButtonTheme keeps the same radius, elevation, and padding',
        () {
      final genStyle = generated.elevatedButtonTheme.style!;
      final legacyStyle = legacy.elevatedButtonTheme.style!;

      expect(
        _radiusOf(genStyle.shape?.resolve({})),
        _radiusOf(legacyStyle.shape?.resolve({})),
      );
      expect(
        genStyle.elevation?.resolve({}),
        legacyStyle.elevation?.resolve({}),
      );
      expect(
        genStyle.padding?.resolve({}),
        legacyStyle.padding?.resolve({}),
      );
    });

    test('outlinedButtonTheme keeps the same radius and border width', () {
      final genStyle = generated.outlinedButtonTheme.style!;
      final legacyStyle = legacy.outlinedButtonTheme.style!;

      expect(
        _radiusOf(genStyle.shape?.resolve({})),
        _radiusOf(legacyStyle.shape?.resolve({})),
      );
      expect(
        genStyle.side?.resolve({})?.width,
        legacyStyle.side?.resolve({})?.width,
      );
    });

    test('inputDecorationTheme keeps the same border radius and padding',
        () {
      final genBorder = generated.inputDecorationTheme.border
          as OutlineInputBorder;
      final legacyBorder = legacy.inputDecorationTheme.border
          as OutlineInputBorder;

      expect(
        genBorder.borderRadius.resolve(TextDirection.ltr).topLeft.x,
        legacyBorder.borderRadius.resolve(TextDirection.ltr).topLeft.x,
      );
      expect(
        generated.inputDecorationTheme.contentPadding,
        legacy.inputDecorationTheme.contentPadding,
      );
      expect(generated.inputDecorationTheme.filled, legacy.inputDecorationTheme.filled);
    });

    test('chipTheme keeps the same radius and padding', () {
      expect(
        _radiusOf(generated.chipTheme.shape),
        _radiusOf(legacy.chipTheme.shape),
      );
      expect(generated.chipTheme.padding, legacy.chipTheme.padding);
    });

    test('bottomNavigationBarTheme keeps the same type and elevation', () {
      expect(
        generated.bottomNavigationBarTheme.type,
        legacy.bottomNavigationBarTheme.type,
      );
      expect(
        generated.bottomNavigationBarTheme.elevation,
        legacy.bottomNavigationBarTheme.elevation,
      );
      // Colors are now sourced from DesignTokens rather than the AppTheme
      // literal, but should still match since both ultimately read the same
      // underlying AppTheme palette for the light tokens.
      expect(
        generated.bottomNavigationBarTheme.selectedItemColor,
        DesignTokens.light.colors.selectedIconColor,
      );
    });
  });

  testWidgets('light ThemeData renders without error in a MaterialApp',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: themeManager.light,
        home: const Scaffold(body: Text('hello')),
      ),
    );

    expect(find.text('hello'), findsOneWidget);
  });

  testWidgets('dark ThemeData renders without error in a MaterialApp',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: themeManager.dark,
        home: const Scaffold(body: Text('hello')),
      ),
    );

    expect(find.text('hello'), findsOneWidget);
  });

  group('ThemePreference.brightness', () {
    test('light and dark resolve to their fixed Brightness', () {
      expect(ThemePreference.light.brightness, Brightness.light);
      expect(ThemePreference.dark.brightness, Brightness.dark);
    });

    test('system has no fixed Brightness', () {
      expect(() => ThemePreference.system.brightness, throwsUnsupportedError);
    });
  });

  group('ThemeManager.resolvedBrightness (Requirement 14.2)', () {
    test('an explicit light/dark preference overrides system brightness',
        () {
      final manager = ThemeManager();
      manager.onSystemBrightnessChanged(Brightness.dark);

      manager
        ..setPreference(ThemePreference.light)
        ..onSystemBrightnessChanged(Brightness.dark);
      expect(manager.resolvedBrightness, Brightness.light);

      manager.setPreference(ThemePreference.dark);
      manager.onSystemBrightnessChanged(Brightness.light);
      expect(manager.resolvedBrightness, Brightness.dark);
    });

    test('system preference tracks the live system brightness', () {
      final manager = ThemeManager();
      manager.onSystemBrightnessChanged(Brightness.dark);
      expect(manager.resolvedBrightness, Brightness.dark);

      manager.onSystemBrightnessChanged(Brightness.light);
      expect(manager.resolvedBrightness, Brightness.light);
    });
  });

  group('ThemeManager.onSystemBrightnessChanged (Requirement 14.4)', () {
    test('notifies listeners synchronously when following system theme', () {
      final manager = ThemeManager()..setPreference(ThemePreference.system);
      var notified = false;
      manager.addListener(() => notified = true);

      manager.onSystemBrightnessChanged(Brightness.dark);

      // No await/pump: the rebuild-triggering notification must happen
      // synchronously within this call, which is how Requirement 14.4's
      // "within 1 second" budget is met in practice (next frame, not a
      // timer/delay).
      expect(notified, isTrue);
      expect(manager.resolvedBrightness, Brightness.dark);
    });

    test('does not notify listeners when an explicit preference is set', () {
      final manager = ThemeManager()..setPreference(ThemePreference.light);
      var notified = false;
      manager.addListener(() => notified = true);

      manager.onSystemBrightnessChanged(Brightness.dark);

      expect(notified, isFalse);
      // The system brightness is still tracked internally even though it
      // isn't applied, so switching back to "system" later reflects it.
      manager.setPreference(ThemePreference.system);
      expect(manager.resolvedBrightness, Brightness.dark);
    });
  });

  group('ThemeManager preference persistence (Requirement 14.3)', () {
    test('setPreference persists the preference and notifies listeners',
        () async {
      final manager = ThemeManager();
      var notified = false;
      manager.addListener(() => notified = true);

      await manager.setPreference(ThemePreference.dark);

      expect(manager.preference, ThemePreference.dark);
      expect(notified, isTrue);
      expect(
        await SecureStorageService()
            .read(ThemeManager.preferenceStorageKey),
        'dark',
      );
    });

    test('loadPersistedPreference restores a previously-saved preference',
        () async {
      await SecureStorageService()
          .write(ThemeManager.preferenceStorageKey, 'dark');

      final manager = ThemeManager();
      await manager.loadPersistedPreference();

      expect(manager.preference, ThemePreference.dark);
    });

    test('loadPersistedPreference defaults to system when nothing was saved',
        () async {
      final manager = ThemeManager();
      await manager.loadPersistedPreference();

      expect(manager.preference, ThemePreference.system);
    });

    test(
        'loadPersistedPreference defaults to system for an unparseable '
        'stored value', () async {
      await SecureStorageService()
          .write(ThemeManager.preferenceStorageKey, 'not-a-real-preference');

      final manager = ThemeManager();
      await manager.loadPersistedPreference();

      expect(manager.preference, ThemePreference.system);
    });

    test('a persisted preference survives across a new ThemeManager instance '
        '(simulating an app restart)', () async {
      final first = ThemeManager();
      await first.setPreference(ThemePreference.light);

      final second = ThemeManager();
      await second.loadPersistedPreference();

      expect(second.preference, ThemePreference.light);
    });
  });
}
