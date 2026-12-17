// About SKS hub + the Mission / Vision / Values pages it opens: order,
// navigation and back navigation, contrast on the parchment panels, and no
// overflow with the last item reachable at large OS text sizes.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:spiritual_app/core/icons/app_icon_registry_init.dart';
import 'package:spiritual_app/core/theme/contrast_ratio.dart';
import 'package:spiritual_app/core/theme/design_tokens.dart';
import 'package:spiritual_app/core/theme/theme_manager.dart';
import 'package:spiritual_app/features/about/about_section_page.dart';
import 'package:spiritual_app/features/about/about_widgets.dart';
import 'package:spiritual_app/features/about/about_sks_page.dart';
import 'package:spiritual_app/features/about/ashrams_page.dart';

import '../../core/theme/rendered_contrast.dart';

void main() {
  Widget buildApp({bool dark = false, double textScale = 1.0}) {
    final ThemeManager manager = ThemeManager();
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => const Scaffold(
            body: Center(child: Text('HOME-MARKER')),
          ),
          routes: [
            GoRoute(
              path: 'about-sks',
              builder: (context, state) => const AboutSksPage(),
              routes: [
                GoRoute(
                  path: 'ashrams',
                  builder: (context, state) => const AshramsPage(),
                ),
                GoRoute(
                  path: 'mission',
                  builder: (context, state) => const AboutSectionPage(
                      section: AboutSection.mission),
                ),
                GoRoute(
                  path: 'vision',
                  builder: (context, state) => const AboutSectionPage(
                      section: AboutSection.vision),
                ),
                GoRoute(
                  path: 'values',
                  builder: (context, state) => const AboutSectionPage(
                      section: AboutSection.coreValues),
                ),
              ],
            ),
            GoRoute(
              path: 'guru-journey',
              builder: (context, state) =>
                  const Scaffold(body: Text('JOURNEY-MARKER')),
            ),
          ],
        ),
      ],
    );
    return MaterialApp.router(
      theme: manager.light,
      darkTheme: manager.dark,
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      routerConfig: router,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
    );
  }

  /// Pumps the app and pushes `/about-sks` over home, like the app does.
  Future<GoRouter> openAbout(WidgetTester tester,
      {bool dark = false, double textScale = 1.0}) async {
    tester.view.physicalSize = const Size(1080, 2160); // 360x720 dp @3x
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(buildApp(dark: dark, textScale: textScale));
    await tester.pump();
    final BuildContext ctx = tester.element(find.text('HOME-MARKER'));
    GoRouter.of(ctx).push('/about-sks');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    return GoRouter.of(tester.element(find.byType(AboutSksPage)));
  }

  setUpAll(initializeAppIconRegistry);

  testWidgets('shows the intro, then the four circles in order',
      (tester) async {
    await openAbout(tester);
    double lastY = -1;
    for (final String key in <String>[
      'about_sks_intro',
      'about_gurudev_title',
      'about_ashrams_title',
      'our_mission',
      'our_vision',
      'our_values',
    ]) {
      final Finder f = find.text(key);
      await tester.scrollUntilVisible(f, 200,
          scrollable: find.byType(Scrollable).first);
      expect(f, findsOneWidget, reason: key);
      final double y = tester.getTopLeft(f).dy;
      // The 2x2 grid puts items on the same row, so compare by row order.
      expect(y, greaterThanOrEqualTo(lastY - 1), reason: '$key out of order');
      lastY = y;
    }
  });

  for (final (String label, String marker) in <(String, String)>[
    ('our_mission', 'mission_text'),
    ('our_vision', 'vision_text'),
    ('our_values', 'value_surrenderance'),
  ]) {
    testWidgets('$label circle opens its page and Back returns to About SKS',
        (tester) async {
      await openAbout(tester);
      final Finder circle = find.text(label);
      await tester.scrollUntilVisible(circle, 200,
          scrollable: find.byType(Scrollable).first);
      await tester.tap(circle);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(AboutSectionPage), findsOneWidget);
      expect(find.text(marker), findsOneWidget);

      await tester.tap(find.byIcon(Icons.arrow_back).last);
      await tester.pumpAndSettle();
      expect(find.byType(AboutSectionPage), findsNothing);
      expect(find.byType(AboutSksPage), findsOneWidget);
    });
  }

  testWidgets('About Gurudev circle opens the journey and Back returns',
      (tester) async {
    await openAbout(tester);
    final Finder circle = find.text('about_gurudev_title');
    await tester.scrollUntilVisible(circle, 200,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(circle);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('JOURNEY-MARKER'), findsOneWidget);

    final BuildContext ctx = tester.element(find.text('JOURNEY-MARKER'));
    GoRouter.of(ctx).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(AboutSksPage), findsOneWidget);
  });

  testWidgets('the circles show themed Mission / Vision / Values icons',
      (tester) async {
    await openAbout(tester);
    const AppColorTokens tokens = AppColorTokens.light;
    for (final IconData icon in <IconData>[
      kMissionIcon,
      kVisionIcon,
      kValuesIcon,
    ]) {
      final Finder f = find.byIcon(icon);
      await tester.scrollUntilVisible(f, 200,
          scrollable: find.byType(Scrollable).first);
      expect(f, findsOneWidget, reason: '$icon');
      expect(tester.widget<Icon>(f).color, tokens.secondary,
          reason: 'the icon follows the theme gold');
    }
  });

  for (final bool dark in <bool>[false, true]) {
    final String theme = dark ? 'dark' : 'light';
    final AppColorTokens tokens =
        dark ? AppColorTokens.dark : AppColorTokens.light;

    for (final (String label, List<String> keys) in <(String, List<String>)>[
      ('our_mission', ['mission_text']),
      ('our_vision', ['vision_text']),
      ('our_values', [
        'value_surrenderance',
        'value_practice',
        'value_service',
        'value_gratitude',
        'value_acceptance_forgiveness',
      ]),
    ]) {
      testWidgets('$label page text clears 4.5:1 on its panel in $theme',
          (tester) async {
        await openAbout(tester, dark: dark);
        final Finder circle = find.text(label);
        await tester.scrollUntilVisible(circle, 200,
            scrollable: find.byType(Scrollable).first);
        await tester.tap(circle);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        for (final String key in keys) {
          final Finder body = find.text(key);
          await tester.scrollUntilVisible(body, 200,
              scrollable: find.byType(Scrollable).first);
          final Color fg = renderedTextColor(tester, body);
          final Color bg = requireFlatBackground(tester, body);
          expect(bg, tokens.parchment, reason: key);
          expect(contrastRatio(fg, bg), greaterThanOrEqualTo(4.5),
              reason: '$key in $theme');
        }
      });
    }
  }

  // No overflow at large OS text, and the last circle reachable.
  for (final double scale in <double>[1.0, 2.0, 3.0]) {
    testWidgets('hub: no overflow, Our Values reachable at ${scale}x text',
        (tester) async {
      await openAbout(tester, textScale: scale);
      expect(tester.takeException(), isNull);
      final Finder last = find.text('our_values');
      await tester.scrollUntilVisible(last, 200,
          scrollable: find.byType(Scrollable).first);
      await tester.pump();
      expect(tester.takeException(), isNull);
      final Rect r = tester.getRect(last);
      expect(r.bottom, lessThanOrEqualTo(720.0));
      expect(r.left, greaterThanOrEqualTo(0));
      expect(r.right, lessThanOrEqualTo(360.0));
    });

    testWidgets('values page: no overflow, last value reachable at ${scale}x',
        (tester) async {
      await openAbout(tester, textScale: scale);
      final Finder circle = find.text('our_values');
      await tester.scrollUntilVisible(circle, 200,
          scrollable: find.byType(Scrollable).first);
      await tester.tap(circle);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final Finder last = find.text('value_acceptance_forgiveness');
      await tester.scrollUntilVisible(last, 200,
          scrollable: find.byType(Scrollable).first);
      await tester.pump();
      expect(tester.takeException(), isNull);
      final Rect r = tester.getRect(last);
      expect(r.bottom, lessThanOrEqualTo(720.0));
      expect(r.right, lessThanOrEqualTo(360.0));
    });
  }

  testWidgets('Our Ashrams circle opens the ashrams page; Back returns',
      (tester) async {
    await openAbout(tester);
    final Finder circle = find.text('about_ashrams_title');
    await tester.scrollUntilVisible(circle, 200,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(circle);
    await tester.pumpAndSettle();
    expect(find.byType(AshramsPage), findsOneWidget);
    for (final String key in <String>[
      'ashram_himalayas_name',
      'ashram_himalayas_address',
      'ashram_karnataka_name',
      'ashram_karnataka_address',
      'ashram_karnataka_distance',
      'bliss_centres_title',
      'bliss_centre_name',
      'bliss_centre_address',
    ]) {
      final Finder f = find.text(key);
      await tester.scrollUntilVisible(f, 200,
          scrollable: find.byType(Scrollable).first);
      expect(f, findsOneWidget, reason: key);
    }
    // Two places have a Google Maps link, so two buttons.
    expect(find.text('open_in_maps'), findsNWidgets(2));

    await tester.tap(find.byIcon(Icons.arrow_back).last);
    await tester.pumpAndSettle();
    expect(find.byType(AshramsPage), findsNothing);
    expect(find.byType(AboutSksPage), findsOneWidget);
  });

  for (final double scale in <double>[1.0, 2.0, 3.0]) {
    testWidgets('ashrams page: no overflow, last card reachable at ${scale}x',
        (tester) async {
      await openAbout(tester, textScale: scale);
      final Finder circle = find.text('about_ashrams_title');
      await tester.scrollUntilVisible(circle, 200,
          scrollable: find.byType(Scrollable).first);
      await tester.tap(circle);
      await tester.pumpAndSettle();
      final Finder last = find.text('bliss_centre_address');
      await tester.scrollUntilVisible(last, 200,
          scrollable: find.byType(Scrollable).first);
      await tester.pump();
      expect(tester.takeException(), isNull);
      final Rect r = tester.getRect(last);
      expect(r.bottom, lessThanOrEqualTo(720.0));
      expect(r.right, lessThanOrEqualTo(360.0));
    });
  }
}
