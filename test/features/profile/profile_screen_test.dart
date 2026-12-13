// Widget test for task 30.1 ("Audit and fix clipped/overlapping elements")
// of the ui-modernization-production-readiness spec, Phase 5 task group 30
// ("Fix responsive layout issues").
//
// `ProfileScreen` has no pre-existing dedicated widget test, so this file
// adds the minimal smoke coverage task 30.1 needs: pump the screen at
// every width across the supported phone (360–480lp) and tablet
// (600–1280lp) ranges and confirm no `RenderFlex` overflow/clip exception
// occurs. Covers both reachable states:
//  - logged out (the `LoginGate` fallback), and
//  - logged in (`_buildContent()`, including its `AppImage.network`
//    avatar) — primed via `AuthState.setUser` the same way a real session
//    restore would populate it before `ProfileScreen._loadProfile()`'s own
//    (network-mocked-to-fail-in-tests) API call falls back to it.
//
// See `main_scaffold_test.dart` for why the viewport width is set via
// `tester.view.physicalSize`/`devicePixelRatio` rather than a wrapping
// ancestor `MediaQuery`, and `app_image_test.dart` for why `.network`
// images need the `path_provider`/`sqflite` mocking set up below.
//
// _Requirements: 12.1_
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:spiritual_app/core/theme/contrast_ratio.dart';
import 'package:spiritual_app/core/theme/design_tokens.dart';
import 'package:spiritual_app/core/theme/theme_manager.dart';
import 'package:spiritual_app/features/auth/auth_state.dart';
import 'package:spiritual_app/features/auth/user_model.dart';
import 'package:spiritual_app/features/profile/profile_screen.dart';

import '../../core/theme/fake_secure_storage_channel.dart';
import '../../core/theme/rendered_contrast.dart';

void main() {
  const pathProviderChannel =
      MethodChannel('plugins.flutter.io/path_provider');
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      pathProviderChannel,
      (call) async => Directory.systemTemp.path,
    );
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  tearDownAll(() {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      pathProviderChannel,
      null,
    );
  });

  Widget buildApp() {
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => const ProfileScreen(),
        ),
        GoRoute(
          path: '/login',
          builder: (context, state) => const SizedBox.shrink(),
        ),
      ],
    );
    return MaterialApp.router(routerConfig: router);
  }

  /// The same app, pinned to one of `ThemeManager`'s two real
  /// `ThemeData`s — which is what carries the `DesignTokens` extension.
  Widget buildThemedApp({required bool dark}) {
    final ThemeManager manager = ThemeManager();
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(path: '/', builder: (context, state) => const ProfileScreen()),
        GoRoute(
          path: '/login',
          builder: (context, state) => const SizedBox.shrink(),
        ),
      ],
    );
    return MaterialApp.router(
      theme: manager.light,
      darkTheme: manager.dark,
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      routerConfig: router,
    );
  }

  group(
      'ProfileScreen responsive layout (logged out): no overflow across '
      'the supported width ranges (Requirement 12.1)', () {
    // 360/390/480lp cover the supported phone range, 600/900/1280lp cover
    // the supported tablet range.
    for (final width in <double>[360, 390, 480, 600, 900, 1280]) {
      testWidgets('renders with no overflow at ${width}lp width',
          (tester) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(buildApp());
        // `_loadProfile()`/`_loadMeditationStats()` are async API calls
        // that never resolve to a logged-in user here, so this never
        // settles into the authenticated `_buildContent()` branch — a few
        // bounded pumps (rather than `pumpAndSettle`) are enough to reach
        // the logged-out `LoginGate` fallback this test actually renders.
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }

        expect(tester.takeException(), isNull,
            reason: 'ProfileScreen (logged out) overflowed at ${width}lp '
                'width');
      });
    }
  });

  group(
      'ProfileScreen responsive layout (logged in): no overflow across '
      'the supported width ranges (Requirement 12.1)', () {
    const testUser = UserModel(
      uid: 'test-uid',
      mobile: '+919876543210',
      name: 'Test Sadhak',
      authProvider: 'phone',
      isProfileComplete: true,
      photo: 'https://this-domain-does-not-exist-sks-app-test.invalid/me.png',
    );

    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    for (final width in <double>[360, 390, 480, 600, 900, 1280]) {
      testWidgets('renders with no overflow at ${width}lp width',
          (tester) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await AuthState().setUser(testUser);
        addTearDown(() => AuthState().logout());

        await tester.pumpWidget(buildApp());
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }

        expect(tester.takeException(), isNull,
            reason:
                'ProfileScreen (logged in) overflowed at ${width}lp width');
      });
    }
  });

  // ── Dark-theme overhaul: token expectations, measured ────────────────
  //
  // `ProfileScreen` painted `AppTheme.cream`/`cardSurface`/`tagBg` and two
  // bespoke stat-chip hexes, with text colors from the theme on top of
  // them. This file previously asserted no colors at all, so these cases
  // are additions rather than edits: each pumps the screen in BOTH themes
  // and measures the rendered pair.
  group('ProfileScreen color roles in both themes', () {
    const testUser = UserModel(
      uid: 'test-uid',
      mobile: '+919876543210',
      name: 'Test Sadhak',
      authProvider: 'phone',
      isProfileComplete: true,
    );

    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      // `ProfileScreen._loadProfile()` reaches `ApiService.getProfile()`,
      // which reads the JWT from secure storage; with no platform
      // implementation that read throws a `MissingPluginException` instead
      // of resolving, and the screen never leaves its loading state.
      installFakeSecureStorage();
    });
    tearDown(uninstallFakeSecureStorage);

    Future<void> pumpThemed(WidgetTester tester, {required bool dark}) async {
      await AuthState().setUser(testUser);
      addTearDown(() => AuthState().logout());
      await tester.pumpWidget(buildThemedApp(dark: dark));
      // `_loadProfile()` awaits a real `ApiService.getProfile()` call,
      // which the test binding answers with a 400; the authenticated
      // branch only appears once that round trip has failed over to the
      // `AuthState` user primed above, so this needs more than the
      // layout tests' handful of frames.
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('my_journey'), findsOneWidget,
          reason: 'these cases measure the authenticated screen, not the '
              'LoginGate fallback');
    }

    for (final bool dark in <bool>[false, true]) {
      final String theme = dark ? 'dark' : 'light';
      final AppColorTokens tokens =
          dark ? AppColorTokens.dark : AppColorTokens.light;

      testWidgets('menu rows bind to the card they sit on in $theme',
          (tester) async {
        await pumpThemed(tester, dark: dark);
        final Finder label = find.text('my_journey');
        expect(label, findsOneWidget);
        final Color fg = renderedTextColor(tester, label);
        final Color bg = requireFlatBackground(tester, label);
        expect(fg, tokens.onSurface);
        expect(bg, tokens.surface);
        expect(contrastRatio(fg, bg), greaterThanOrEqualTo(4.5));
      });

      testWidgets('the avatar ring is the parchment plate in $theme',
          (tester) async {
        await pumpThemed(tester, dark: dark);
        final Iterable<Color?> fills = tester
            .widgetList<Container>(find.byType(Container))
            .map((Container c) {
          final Decoration? d = c.decoration;
          return d is BoxDecoration ? d.color : c.color;
        });
        expect(fills, contains(tokens.parchment));
        expect(fills, isNot(contains(const Color(0xFFFFF3E0))),
            reason: 'the bespoke stat-chip hex consolidates onto parchment');
        expect(fills, isNot(contains(const Color(0xFFE0F2F1))),
            reason: 'teal is not a role in this palette');
      });

      testWidgets('the meditation-time value is the success green in $theme',
          (tester) async {
        await pumpThemed(tester, dark: dark);
        final Finder value = find.textContaining('h ', findRichText: false);
        expect(value, findsWidgets);
        final Color fg = renderedTextColor(tester, value.first);
        expect(fg, tokens.success);
        expect(contrastRatio(fg, tokens.surface), greaterThanOrEqualTo(4.5));
      });

      testWidgets('the logout row is the error role, not raw red, in $theme',
          (tester) async {
        await pumpThemed(tester, dark: dark);
        final Finder logout = find.text('logout');
        expect(logout, findsOneWidget);
        final Color fg = renderedTextColor(tester, logout);
        final Color bg = requireFlatBackground(tester, logout);
        expect(fg, tokens.error);
        expect(bg, tokens.surface);
        expect(contrastRatio(fg, bg), greaterThanOrEqualTo(4.5));
      });
    }
  });
}
