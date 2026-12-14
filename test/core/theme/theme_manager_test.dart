// Unit/widget tests for `ThemeManager` color-scheme generation (task 19.1).
//
// Validates Requirement 6.5: `ThemeManager._buildColorScheme`/`light`/`dark`
// produce a valid `ColorScheme`/`ThemeData` seeded from `DesignTokens`, and
// the resulting `ThemeData`'s `cardTheme`/`elevatedButtonTheme`/
// `outlinedButtonTheme`/`inputDecorationTheme`/`chipTheme` retain their
// shape (border radius, elevation, padding) while every color resolves
// through `AppColorTokens`.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:spiritual_app/core/services/secure_storage_service.dart';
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
  // an in-memory store instead of hitting the missing platform plugin.
  // The preference now lives in `SharedPreferences`; the secure-storage fake
  // is still needed for the one `migrateFromSecureStorage` case, which reads
  // the legacy key an older build wrote.
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    installFakeSecureStorage();
  });
  tearDown(uninstallFakeSecureStorage);

  final themeManager = ThemeManager();

  group('ThemeManager._buildColorScheme (via buildColorSchemeForTest)', () {
    test('light scheme is written out from DesignTokens.light colors', () {
      final scheme =
          themeManager.buildColorSchemeForTest(Brightness.light);
      final colors = DesignTokens.light.colors;

      expect(scheme.brightness, Brightness.light);
      expect(scheme.primary, colors.accentFill);
      expect(scheme.onPrimary, colors.onAccent);
      expect(scheme.onSecondary, colors.onAccent);
      expect(scheme.onSurface, colors.onSurface);
    });

    test('dark scheme is written out from DesignTokens.dark colors', () {
      final scheme = themeManager.buildColorSchemeForTest(Brightness.dark);
      final colors = DesignTokens.dark.colors;

      expect(scheme.brightness, Brightness.dark);
      expect(scheme.primary, colors.accentFill);
      expect(scheme.onPrimary, colors.onAccent);
      expect(scheme.onSurface, colors.onSurface);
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

    // Every field in design.md's "ColorScheme field -> token" table is
    // written explicitly, because an omitted field is not unset — it
    // resolves through an SDK fallback getter to a derived value no
    // contrast row measures. `outline` and `surfaceTint` are the two that
    // prove it: unwritten they would be `onBackground` (near-white in
    // dark) and `primary`.
    for (final brightness in Brightness.values) {
      final paletteName =
          brightness == Brightness.dark ? 'dark' : 'light';

      test('$paletteName scheme writes every field the contract names',
          () {
        final scheme = themeManager.buildColorSchemeForTest(brightness);
        final colors = (brightness == Brightness.dark
                ? DesignTokens.dark
                : DesignTokens.light)
            .colors;

        expect(scheme.outline, colors.outline);
        expect(scheme.outline, isNot(colors.onBackground));
        expect(scheme.surfaceTint, Colors.transparent);
        expect(scheme.outlineVariant, colors.divider);
        expect(scheme.primaryContainer, colors.parchment);
        expect(scheme.onPrimaryContainer, colors.accentText);
        expect(scheme.secondary, colors.secondary);
        expect(scheme.tertiary, colors.secondary);
        expect(scheme.onTertiary, colors.onAccent);
        expect(scheme.onSurfaceVariant, colors.onSurfaceMuted);
        expect(scheme.surfaceContainerLowest, colors.background);
        expect(scheme.surfaceContainerLow, colors.surface);
        expect(scheme.surfaceContainer, colors.surfaceElevated);
        expect(scheme.surfaceContainerHigh, colors.surfaceElevated);
        expect(scheme.surfaceContainerHighest, colors.surfaceElevated);
        expect(scheme.error, colors.error);
        expect(scheme.onError, colors.onAccent);
        expect(scheme.errorContainer, colors.parchment);
        expect(scheme.onErrorContainer, colors.error);
        expect(scheme.inverseSurface, colors.inverseSurface);
        expect(scheme.onInverseSurface, colors.onInverseSurface);
        expect(scheme.inversePrimary, colors.accentText);
        expect(scheme.scrim, colors.scrim);
        expect(scheme.shadow, colors.shadowColor);
      });
    }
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

  // Sub-theme SHAPE (radius/elevation/padding/type) is what the dark-theme
  // overhaul promised not to touch — only colors moved. These were
  // previously compared against `AppTheme.lightTheme`, the duplicate
  // `ThemeData` that overhaul deleted, so the expected values are inlined
  // here: they are the constants `app_theme.dart` carried.
  group('sub-theme shape is unchanged (Requirement 6.5)', () {
    final generated = themeManager.light;

    test('cardTheme keeps the same radius, elevation, and margin', () {
      expect(_radiusOf(generated.cardTheme.shape), 16.0);
      expect(generated.cardTheme.elevation, 0);
      expect(
        generated.cardTheme.margin,
        const EdgeInsets.only(bottom: 12),
      );
    });

    test('elevatedButtonTheme keeps the same radius, elevation, and padding',
        () {
      final genStyle = generated.elevatedButtonTheme.style!;

      expect(_radiusOf(genStyle.shape?.resolve({})), 12.0);
      expect(genStyle.elevation?.resolve({}), 0);
      expect(
        genStyle.padding?.resolve({}),
        const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
      );
    });

    test('outlinedButtonTheme keeps the same radius and border width', () {
      final genStyle = generated.outlinedButtonTheme.style!;

      expect(_radiusOf(genStyle.shape?.resolve({})), 12.0);
      expect(genStyle.side?.resolve({})?.width, 1.5);
    });

    test('inputDecorationTheme keeps the same border radius and padding',
        () {
      final genBorder = generated.inputDecorationTheme.border
          as OutlineInputBorder;

      expect(
        genBorder.borderRadius.resolve(TextDirection.ltr).topLeft.x,
        12.0,
      );
      expect(
        generated.inputDecorationTheme.contentPadding,
        const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      );
      expect(generated.inputDecorationTheme.filled, isTrue);
    });

    test('chipTheme keeps the same radius and padding', () {
      expect(_radiusOf(generated.chipTheme.shape), 8.0);
      expect(
        generated.chipTheme.padding,
        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      );
    });

    test('bottomNavigationBarTheme keeps the same type and elevation', () {
      expect(
        generated.bottomNavigationBarTheme.type,
        BottomNavigationBarType.fixed,
      );
      expect(generated.bottomNavigationBarTheme.elevation, 0);
      expect(
        generated.bottomNavigationBarTheme.selectedItemColor,
        DesignTokens.light.colors.selectedIconColor,
      );
    });
  });

  // `dialogTheme`/`snackBarTheme` did not exist before the overhaul, so a
  // `Dialog`/`SnackBar` took a `ColorScheme`-derived surface instead of a
  // measured one.
  group('dialog and snackbar sub-themes exist and are token-colored', () {
    for (final brightness in Brightness.values) {
      final paletteName =
          brightness == Brightness.dark ? 'dark' : 'light';

      test('$paletteName dialog/snackbar sit on surfaceElevated', () {
        final theme =
            brightness == Brightness.dark ? themeManager.dark : themeManager.light;
        final colors = (brightness == Brightness.dark
                ? DesignTokens.dark
                : DesignTokens.light)
            .colors;

        expect(theme.dialogTheme.backgroundColor, colors.surfaceElevated);
        expect(theme.dialogTheme.titleTextStyle?.color, colors.onSurface);
        expect(theme.dialogTheme.contentTextStyle?.color, colors.onSurface);
        expect(theme.snackBarTheme.backgroundColor, colors.surfaceElevated);
        expect(
          theme.snackBarTheme.contentTextStyle?.color,
          colors.onSurface,
        );
        expect(theme.snackBarTheme.actionTextColor, colors.accentText);
      });
    }
  });

  // The sub-themes that used to pin a light-palette literal, which is what
  // produced dark-on-dark app-bar icons and a cream chip plate on the dark
  // canvas.
  group('retargeted sub-themes resolve per palette', () {
    for (final brightness in Brightness.values) {
      final paletteName =
          brightness == Brightness.dark ? 'dark' : 'light';

      test('$paletteName app bar, chip, nav bar and inputs read tokens', () {
        final theme =
            brightness == Brightness.dark ? themeManager.dark : themeManager.light;
        final colors = (brightness == Brightness.dark
                ? DesignTokens.dark
                : DesignTokens.light)
            .colors;

        expect(theme.appBarTheme.iconTheme?.color, colors.onBackground);
        expect(theme.chipTheme.backgroundColor, colors.parchment);
        expect(
          (theme.chipTheme.shape as RoundedRectangleBorder).side.color,
          colors.parchmentBorder,
        );
        expect(theme.chipTheme.labelStyle?.color, colors.accentText);
        expect(
          theme.bottomNavigationBarTheme.backgroundColor,
          colors.surfaceElevated,
        );
        expect(theme.textTheme.labelLarge?.color, colors.onAccent);
        expect(
          theme.elevatedButtonTheme.style?.backgroundColor?.resolve({}),
          colors.accentFill,
        );
        expect(
          theme.elevatedButtonTheme.style?.foregroundColor?.resolve({}),
          colors.onAccent,
        );
        expect(
          (theme.inputDecorationTheme.enabledBorder as OutlineInputBorder)
              .borderSide
              .color,
          colors.outline,
        );
        expect(theme.inputDecorationTheme.errorStyle?.color, colors.error);
      });
    }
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
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final manager = ThemeManager();
      var notified = false;
      manager.addListener(() => notified = true);

      await manager.setPreference(ThemePreference.dark);

      expect(manager.preference, ThemePreference.dark);
      expect(notified, isTrue);
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(ThemeManager.preferenceStorageKey), 'dark');
    });

    test('loadFromPrefs restores a previously-saved preference', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        ThemeManager.preferenceStorageKey: 'dark',
      });

      final manager = ThemeManager();
      await manager.loadFromPrefs();

      expect(manager.preference, ThemePreference.dark);
      expect(manager.hasStoredPreference, isTrue);
    });

    test('loadFromPrefs defaults to system when nothing was saved', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});

      final manager = ThemeManager();
      await manager.loadFromPrefs();

      expect(manager.preference, ThemePreference.system);
      // Nothing stored, so the one-time secure-storage migration is still
      // allowed to run.
      expect(manager.hasStoredPreference, isFalse);
    });

    test('loadFromPrefs defaults to system for an unparseable stored value',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        ThemeManager.preferenceStorageKey: 'not-a-real-preference',
      });

      final manager = ThemeManager();
      await manager.loadFromPrefs();

      expect(manager.preference, ThemePreference.system);
      // The value IS stored, however unparseable, so the migration must not
      // run — and the stored bytes are left untouched for a re-upgrade.
      expect(manager.hasStoredPreference, isTrue);
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString(ThemeManager.preferenceStorageKey),
        'not-a-real-preference',
      );
    });

    test(
        'a persisted preference survives across a new ThemeManager instance '
        '(simulating an app restart)', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final first = ThemeManager();
      await first.setPreference(ThemePreference.light);

      final second = ThemeManager();
      await second.loadFromPrefs();

      expect(second.preference, ThemePreference.light);
    });

    test('a read slower than the budget is still applied before the first '
        'frame', () async {
      // The launch path: `main()` awaits `loadFromPrefs` before `runApp`, so
      // however long the read takes, no frame has painted when it lands and
      // the stored choice must survive. A `Duration.zero` budget makes every
      // read "slow" by definition here — the timer fires before the
      // platform-channel read can answer on a device, and the assertion
      // below is about what happens then.
      SharedPreferences.setMockInitialValues(<String, Object>{
        ThemeManager.preferenceStorageKey: 'dark',
      });
      final manager = ThemeManager();
      var notified = false;
      manager.addListener(() => notified = true);

      await manager.loadFromPrefs(budget: Duration.zero);

      expect(manager.preference, ThemePreference.dark,
          reason: 'a slow read used to be discarded, which rendered the whole '
              'launch as `system` — pref Dark on an OS-light device came up '
              'light');
      expect(manager.hasStoredPreference, isTrue);
      expect(notified, isTrue);
    });

    test('a read that lands after the first frame is recorded but not '
        'applied', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final manager = ThemeManager();
      await manager.loadFromPrefs();
      expect(manager.preference, ThemePreference.system);

      // The app has painted; from here an assignment is something the user
      // would watch happen.
      manager.markFirstFrameRendered();
      SharedPreferences.setMockInitialValues(<String, Object>{
        ThemeManager.preferenceStorageKey: 'dark',
      });
      var notified = false;
      manager.addListener(() => notified = true);

      await manager.loadFromPrefs();

      // The palette for this launch stays on what was decided before the
      // first frame, and nothing notifies — a notification here would reach
      // `_SpiritualAppState._onThemeChanged` as a post-first-frame setState,
      // i.e. exactly the mid-session flip this is documented not to do...
      expect(manager.preference, ThemePreference.system);
      expect(notified, isFalse);
      // ...but `hasStoredPreference` is assigned from the value itself,
      // BEFORE the first-frame check, so the post-frame migration does not
      // run on a device that already has a prefs value.
      expect(manager.hasStoredPreference, isTrue);
    });

    test(
        'migrateFromSecureStorage restores a value written by an older '
        'build, writes prefs and drops the secure key', () async {
      // The upgrade launch, end to end: the only copy of the user's choice
      // lives in secure storage.
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await SecureStorageService()
          .write(ThemeManager.preferenceStorageKey, 'dark');

      final manager = ThemeManager();
      var notified = false;
      manager.addListener(() => notified = true);

      await manager.loadFromPrefs();
      expect(manager.preference, ThemePreference.system);
      expect(manager.hasStoredPreference, isFalse);

      await manager.migrateFromSecureStorage();

      expect(manager.preference, ThemePreference.dark);
      expect(manager.hasStoredPreference, isTrue);
      expect(notified, isTrue);
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(ThemeManager.preferenceStorageKey), 'dark');
      expect(
        await SecureStorageService().read(ThemeManager.preferenceStorageKey),
        isNull,
      );
    });
  });
}
