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
import 'package:spiritual_app/features/auth/auth_state.dart';
import 'package:spiritual_app/features/auth/user_model.dart';
import 'package:spiritual_app/features/profile/profile_screen.dart';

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
}
