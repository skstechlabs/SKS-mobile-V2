// Widget tests for the signed-out entry point into the theme setting
// (`.agents/tasks/dark-theme-overhaul/review.json`, finding F8).
//
// `/settings/theme` used to have exactly one entry point,
// `profile_screen.dart:348`, and Profile renders a `LoginGate` while signed
// out — so a signed-out user got System-following behaviour and could not
// override the OS in either direction, which is narrower than the brief's
// "have dark theme in our app settings itself". The first-run language
// screen is the pre-login surface that already carries a user preference of
// exactly this kind (both live in `SharedPreferences`, neither needs a
// session), so Appearance sits beside it there.
//
// In settings mode the entry is deliberately absent: the user arrived from
// Profile, which lists Appearance directly above Language.
//
// `LocalizationService` is not initialized under `flutter test`, so
// `context.tr(key)` returns the key itself — which is what the finders below
// look for, and which is also the assertion that the label goes through
// `tr`.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spiritual_app/core/theme/theme_manager.dart';
import 'package:spiritual_app/features/language/language_selection_screen.dart';
import 'package:spiritual_app/features/settings/theme_settings_page.dart';
import 'package:spiritual_app/main.dart' show themeManager;

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    // `themeManager` is a process-wide singleton, so each test starts from
    // the app default rather than from the previous test's selection.
    await themeManager.setPreference(ThemePreference.system);
    themeManager.onSystemBrightnessChanged(Brightness.light);
  });

  /// The screen at the route it actually occupies, with the theme route it
  /// pushes wired up, so the tap below exercises the real navigation rather
  /// than a stub callback.
  Widget buildApp({required bool fromSettings}) {
    final GoRouter router = GoRouter(
      initialLocation: '/language-selection',
      routes: <RouteBase>[
        GoRoute(
          path: '/language-selection',
          builder: (BuildContext context, GoRouterState state) =>
              LanguageSelectionScreen(isFromSettings: fromSettings),
        ),
        GoRoute(
          path: '/settings/theme',
          builder: (BuildContext context, GoRouterState state) =>
              const ThemeSettingsPage(),
        ),
        GoRoute(
          path: '/login',
          builder: (BuildContext context, GoRouterState state) =>
              const SizedBox.shrink(),
        ),
      ],
    );
    return MaterialApp.router(
      theme: themeManager.light,
      darkTheme: themeManager.dark,
      themeAnimationDuration: Duration.zero,
      routerConfig: router,
    );
  }

  group('the signed-out Appearance entry point (finding F8)', () {
    testWidgets('the first-run language screen offers Appearance',
        (tester) async {
      await tester.pumpWidget(buildApp(fromSettings: false));
      await tester.pumpAndSettle();

      expect(find.text('appearance'), findsOneWidget,
          reason: 'a signed-out user has no other way to reach '
              '/settings/theme: Profile renders a LoginGate');
      expect(find.byIcon(Icons.brightness_6_outlined), findsOneWidget);
    });

    testWidgets('tapping it opens the theme setting', (tester) async {
      await tester.pumpWidget(buildApp(fromSettings: false));
      await tester.pumpAndSettle();

      await tester.tap(find.text('appearance'));
      await tester.pumpAndSettle();

      expect(find.byType(ThemeSettingsPage), findsOneWidget);
      // The three options are there to be chosen with no session at all.
      expect(find.text('theme_system'), findsOneWidget);
      expect(find.text('theme_light'), findsOneWidget);
      expect(find.text('theme_dark'), findsOneWidget);
    });

    testWidgets('a preference chosen here applies with no session',
        (tester) async {
      await tester.pumpWidget(buildApp(fromSettings: false));
      await tester.pumpAndSettle();
      await tester.tap(find.text('appearance'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('theme_dark'));
      await tester.pumpAndSettle();

      expect(themeManager.preference, ThemePreference.dark);
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(ThemeManager.preferenceStorageKey), 'dark',
          reason: 'the choice has to survive the launch that follows, which '
              'is the whole point of offering it before sign-in');
    });

    testWidgets('settings mode does not repeat the entry', (tester) async {
      await tester.pumpWidget(buildApp(fromSettings: true));
      await tester.pumpAndSettle();

      expect(find.text('appearance'), findsNothing,
          reason: 'Profile already lists Appearance directly above the '
              'Language row that opens this screen');
    });
  });
}
