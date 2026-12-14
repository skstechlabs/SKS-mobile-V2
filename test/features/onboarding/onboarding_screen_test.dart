// Widget tests for the onboarding slides
// (`.agents/tasks/dark-theme-overhaul/design.md`).
//
// This screen had no test file and no theme awareness at all: it carried a
// six-constant private palette (`_kCardBg`, `_kTextDark`, `_kTextMid`,
// `_kGold`, `_kGoldLight`, `_kSaffron`), so every slide rendered
// cream-on-warm-brown whatever the theme was, and it hand-built a
// `SystemUiOverlayStyle` in `initState` that it never put back. Both halves
// are covered here:
//
//   * pump-twice token assertions — the panel, the titles and the bodies
//     resolve to `background`/`onBackground`/`onSurfaceMuted` in the ACTIVE
//     palette, which is what makes the two pumps differ at all;
//   * the overlay style — `SystemUiOverlayStyle.light` while the slides are
//     up (full-bleed photography), and the themed
//     `overlayStyleFor(themeManager.resolvedBrightness)` restored once the
//     screen is disposed.
//
// `LocalizationService` is not initialized under `flutter test`, so
// `context.tr(key)` returns the key itself — which is therefore what
// renders, and what the finders below look for.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spiritual_app/core/theme/design_tokens.dart';
import 'package:spiritual_app/core/theme/system_overlay.dart';
import 'package:spiritual_app/core/theme/theme_manager.dart';
import 'package:spiritual_app/features/onboarding/onboarding_screen.dart';
import 'package:spiritual_app/main.dart' show themeManager;

import '../../core/theme/rendered_contrast.dart';

void main() {
  /// Every `SystemChrome.setSystemUIOverlayStyle` call the screen makes, in
  /// order. `SystemChrome` applies the style in a post-frame callback, so a
  /// `pump()` is needed after the triggering action before reading this.
  late List<Map<Object?, Object?>> overlayStyleCalls;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    // `themeManager` is a process-wide singleton, so each test starts from
    // the app default rather than from the previous test's selection.
    await themeManager.setPreference(ThemePreference.system);
    themeManager.onSystemBrightnessChanged(Brightness.light);

    overlayStyleCalls = <Map<Object?, Object?>>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform,
            (MethodCall call) async {
      if (call.method == 'SystemChrome.setSystemUIOverlayStyle') {
        overlayStyleCalls
            .add(Map<Object?, Object?>.from(call.arguments as Map));
      }
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  /// The screen under the same theme wiring `main.dart` gives it. The
  /// palette is selected through `themeManager`, not by passing a
  /// `ThemeMode` directly, because `dispose()` restores
  /// `overlayStyleFor(themeManager.resolvedBrightness)` — so the rendered
  /// palette and the restored overlay style have to come from one source.
  Widget buildApp() {
    return MaterialApp(
      theme: themeManager.light,
      darkTheme: themeManager.dark,
      themeMode: switch (themeManager.preference) {
        ThemePreference.light => ThemeMode.light,
        ThemePreference.dark => ThemeMode.dark,
        ThemePreference.system => ThemeMode.system,
      },
      themeAnimationDuration: Duration.zero,
      home: const OnboardingScreen(),
    );
  }

  /// Pumps the first slide and settles the entry animation. The slide
  /// images are network-backed; under the test binding every request fails,
  /// so `CachedNetworkImage` falls through to its emoji placeholder and no
  /// frame ever waits on the network.
  Future<AppColorTokens> pumpFirstSlide(
    WidgetTester tester, {
    required ThemePreference preference,
  }) async {
    await themeManager.setPreference(preference);
    await tester.pumpWidget(buildApp());
    await tester.pump(const Duration(milliseconds: 700));
    final BuildContext context =
        tester.element(find.byType(OnboardingScreen).first);
    return DesignTokens.of(context).colors;
  }

  group('token colors, pumped in both themes', () {
    testWidgets('the wave panel is the active palette\'s background',
        (tester) async {
      for (final ThemePreference mode in <ThemePreference>[
        ThemePreference.light,
        ThemePreference.dark
      ]) {
        final AppColorTokens colors =
            await pumpFirstSlide(tester, preference: mode);

        final Color panel =
            requireFlatBackground(tester, find.text('onb_slide1_title'));

        expect(panel, colors.background,
            reason: 'the slide panel must be the canvas of the palette in '
                'force, not the fixed cream it used to paint ($mode)');
      }
    });

    testWidgets('the slide title and body take the canvas text roles',
        (tester) async {
      for (final ThemePreference mode in <ThemePreference>[
        ThemePreference.light,
        ThemePreference.dark
      ]) {
        final AppColorTokens colors =
            await pumpFirstSlide(tester, preference: mode);

        expect(renderedTextColor(tester, find.text('onb_slide1_title')),
            colors.onBackground,
            reason: 'slide title ($mode)');
        expect(renderedTextColor(tester, find.text('onb_slide1_body')),
            colors.onSurfaceMuted,
            reason: 'slide body ($mode)');
      }
    });

    testWidgets('the tag pill label is the gold TEXT role, not gold decor',
        (tester) async {
      for (final ThemePreference mode in <ThemePreference>[
        ThemePreference.light,
        ThemePreference.dark
      ]) {
        final AppColorTokens colors =
            await pumpFirstSlide(tester, preference: mode);

        expect(renderedTextColor(tester, find.text('ONB_TAG_WELCOME')),
            colors.secondaryText,
            reason: 'gold as a label has to clear 4.5:1, which the '
                'decorative gold does not ($mode)');
      }
    });

    testWidgets('light and dark actually differ', (tester) async {
      final AppColorTokens light =
          await pumpFirstSlide(tester, preference: ThemePreference.light);
      final Color lightTitle =
          renderedTextColor(tester, find.text('onb_slide1_title'));

      final AppColorTokens dark =
          await pumpFirstSlide(tester, preference: ThemePreference.dark);
      final Color darkTitle =
          renderedTextColor(tester, find.text('onb_slide1_title'));

      expect(light.background, isNot(dark.background));
      expect(lightTitle, isNot(darkTitle),
          reason: 'the screen used to paint the same ink in both themes');
    });
  });

  group('system overlay style', () {
    testWidgets('applies the light overlay style for the full-bleed media',
        (tester) async {
      await pumpFirstSlide(tester, preference: ThemePreference.light);

      expect(overlayStyleCalls, isNotEmpty);
      // White status-bar icons over the photograph: on Android that is
      // statusBarIconBrightness = light, which the platform channel encodes
      // as 'Brightness.light'.
      expect(overlayStyleCalls.first['statusBarIconBrightness'],
          'Brightness.light');
    });

    testWidgets('restores the themed style on dispose, in each theme',
        (tester) async {
      for (final ThemePreference mode in <ThemePreference>[
        ThemePreference.light,
        ThemePreference.dark
      ]) {
        final AppColorTokens colors =
            await pumpFirstSlide(tester, preference: mode);
        overlayStyleCalls.clear();

        // Replace the screen: its State is disposed, and dispose() must put
        // the themed style back without reading Theme.of(context).
        await tester.pumpWidget(const MaterialApp(home: SizedBox()));
        await tester.pump();

        expect(overlayStyleCalls, isNotEmpty,
            reason: 'dispose() must restore an overlay style ($mode)');
        final Map<Object?, Object?> restored = overlayStyleCalls.last;
        final SystemUiOverlayStyle expected =
            overlayStyleFor(themeManager.resolvedBrightness);

        expect(restored['systemNavigationBarColor'],
            expected.systemNavigationBarColor?.toARGB32(),
            reason: 'the restored nav bar must be the palette canvas ($mode)');
        expect(restored['systemNavigationBarColor'],
            colors.background.toARGB32());
        expect(restored['statusBarIconBrightness'],
            expected.statusBarIconBrightness.toString());
      }
    });

    testWidgets(
        'restores the style for the brightness in force AT DISPOSE, not the '
        'one captured on entry', (tester) async {
      // Under a `system` preference the OS theme can flip while the slides
      // are on screen. `dispose()` computes the style then, so the chrome it
      // puts back is the post-flip one; capturing it in `initState` restored
      // the pre-flip chrome instead.
      await pumpFirstSlide(tester, preference: ThemePreference.system);
      themeManager.onSystemBrightnessChanged(Brightness.dark);
      await tester.pump();
      overlayStyleCalls.clear();

      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      await tester.pump();

      expect(overlayStyleCalls, isNotEmpty);
      final Map<Object?, Object?> restored = overlayStyleCalls.last;
      expect(
        restored['systemNavigationBarColor'],
        AppColorTokens.dark.background.toARGB32(),
        reason: 'the OS went dark while onboarding was up, so the dark '
            'canvas is the chrome to restore',
      );
      expect(
        restored['statusBarIconBrightness'],
        overlayStyleFor(Brightness.dark).statusBarIconBrightness.toString(),
      );
    });
  });
}
