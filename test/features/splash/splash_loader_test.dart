import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spiritual_app/core/services/localization_service.dart';
import 'package:spiritual_app/core/widgets/sks_loader.dart';
import 'package:spiritual_app/features/splash/splash_screen.dart';

/// Tears the splash down and lets its best-effort background work (the 15s
/// initialization timeout Timer, the 3s image-preload timeout) run out, so
/// nothing it started leaks into the next test's FakeAsync zone.
Future<void> _disposeSplash(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 20));
}

void main() {
  group('sksBrandWord()', () {
    // Tested as a plain function rather than through a pumped widget, so it
    // does not depend on which other test touched the LocalizationService
    // singleton first. This test runs BEFORE the widget group below, which is
    // what initializes the singleton.
    test('falls back to Sivoham when LocalizationService is not initialized',
        () {
      expect(LocalizationService().isInitialized, isFalse,
          reason: 'this test must run before anything initializes the '
              'LocalizationService singleton');

      final String word = sksBrandWord();

      expect(word, 'Sivoham');
      // translate() returns the KEY on a miss and the loader can render
      // before localization lands — neither may ever reach the screen.
      expect(word, isNot('splash_loading_brand'));
      expect(word, isNotEmpty);
    });
  });

  group('SplashScreen launch layout', () {
    testWidgets('logo stays 150x150 and centred, with the indicator and the '
        'word Sivoham directly below it', (WidgetTester tester) async {
      // Same preamble test/auth_test.dart documents: mock prefs so the
      // SharedPreferences read inside initialize() is cheap, and run the real
      // asset IO inside runAsync because testWidgets' FakeAsync zone cannot
      // resolve OS-level IO.
      SharedPreferences.setMockInitialValues({});
      await tester.runAsync(() => LocalizationService().initialize());

      await tester.pumpWidget(
        const MaterialApp(
          home: SplashScreen(),
        ),
      );
      // Everything is asserted on the FIRST frame — the frame the native
      // splash hands over to, which is the one that has to match it. No
      // pumpAndSettle: SivohamLoadingIndicator's controller repeats forever
      // by design, and letting the screen's own initialization resolve swaps
      // the indicator for the check mark (`_isLoading == false`) and leaves
      // the real-IO preload timers pending.
      final Finder logo = find.byWidgetPredicate(
          (Widget w) => w is Image && w.image == kSksLogoImage);
      final Finder indicator = find.byType(SivohamLoadingIndicator);
      final Finder word = find.text('Sivoham');

      expect(logo, findsOneWidget);
      expect(indicator, findsOneWidget);
      expect(word, findsOneWidget);
      // With localization loaded the word comes from the new
      // `splash_loading_brand` key, never from the raw key.
      expect(find.text('splash_loading_brand'), findsNothing);

      // The native splash hands over a 150 logical px, screen-centred logo —
      // this is the geometry contract that makes the hand-off seamless.
      final Size logoSize = tester.getSize(logo);
      expect(logoSize.width, 150);
      expect(logoSize.height, 150);
      final Size screen = tester.getSize(find.byType(MaterialApp));
      expect(tester.getCenter(logo).dx, closeTo(screen.width / 2, 0.5));
      expect(tester.getCenter(logo).dy, closeTo(screen.height / 2, 0.5));

      // The user's arrangement: indicator and word BELOW the logo.
      final double logoBottom = tester.getBottomLeft(logo).dy;
      expect(tester.getTopLeft(indicator).dy, greaterThan(logoBottom));
      expect(tester.getTopLeft(word).dy, greaterThan(logoBottom));
      await _disposeSplash(tester);
    });

    testWidgets('the below-logo block stays on screen at a 2x text scale on a '
        'short screen', (WidgetTester tester) async {
      // The block is positioned below a screen-centred logo, so on a short
      // screen at the maximum text scale the app allows (MediaQuery clamp in
      // main.dart: 0.85-2.0) it has ~151lp for ~215lp of content. Unbounded
      // inside the Stack's Clip.hardEdge that silently cut the last brand
      // line off; it must stay visible instead.
      SharedPreferences.setMockInitialValues({});
      await tester.runAsync(() => LocalizationService().initialize());
      tester.view.physicalSize = const Size(720, 1000); // 360x500 logical
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (BuildContext context) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(2)),
              child: const SplashScreen(),
            ),
          ),
        ),
      );
      // No RenderFlex overflow, and the last line is fully on screen.
      expect(tester.takeException(), isNull);
      final Finder subtitle = find.text('Sri Jeeveswara Yogi');
      expect(subtitle, findsOneWidget);
      expect(tester.getBottomLeft(subtitle).dy, lessThanOrEqualTo(500.0));
      expect(find.text('Sivoham'), findsOneWidget);
      await _disposeSplash(tester);
    });
  });
}
