// Preservation property test (ios-ringtone-wallpaper-fixes spec,
// task 2 — "Write preservation property tests (BEFORE implementing
// fix)"). Sub-case 2d (broken-URL hiding), encoding design.md's
// Property 10 (Requirement 3.6).
//
// This is a SEPARATE file from `wallpaper_settings_page_test.dart` for a
// concrete, observed reason: `WallpaperService` is a true singleton
// (`factory WallpaperService() => _instance`), so its in-memory
// `_wallpapers`/`_isLoaded` fields persist across every test *within one
// file* (tests in the same file share a single isolate). When this test
// was first drafted directly inside `wallpaper_settings_page_test.dart`
// (even placed first, ahead of every other group), successfully loading
// one wallpaper into the singleton here left it non-empty for the
// following "responsive layout" tests in that file — which, per that
// file's own comment, were written assuming
// `WallpaperService.getAvailableWallpapers()` *never* resolves under
// `flutter_test` (no real network) and therefore the page stays on its
// loading spinner for the whole test. With a non-empty `_wallpapers` list
// left behind, the grid actually rendered instead, and several of those
// width-overflow checks started failing — an observed regression to
// unrelated, already-passing tests that this spec must not introduce (see
// the equivalent note in `wallpaper_service_preservation_test.dart`, where
// the same root cause was found affecting `wallpaper_service_test.dart`'s
// sub-case 1e test). Putting this test in its own file (its own isolate,
// so a pristine `WallpaperService` singleton) avoids the cross-test
// contamination entirely while leaving `wallpaper_settings_page_test.dart`
// itself untouched.
//
// _Requirements: 3.6_
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:spiritual_app/features/settings/wallpaper_settings_page.dart';

void main() {
  Widget buildApp() {
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => const WallpaperSettingsPage(),
        ),
      ],
    );
    return MaterialApp.router(routerConfig: router);
  }

  group('Preservation (Task 2, Property 10 — sub-case 2d): broken wallpaper '
      'URL hiding unchanged', () {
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

    testWidgets(
        '2d: a wallpaper URL that fails to decode (HTTP 404, a fatal '
        'error per AppImage) is removed from the grid, on either '
        'platform, observed on unfixed code', (tester) async {
      // Mirrors the real-local-HttpServer dance `wallpaper_service_test
      // .dart`'s sub-case 1e test and this spec's other preservation
      // tests use: flutter_test's global HttpClient override fakes every
      // request with a 400 (not fatal per `AppImage`'s `_isFatalError`,
      // which specifically checks for 404), so a real `HttpClient`
      // pointed at a local, in-process `HttpServer` (loopback only, no
      // real network) is used to serve a deterministic 404 instead.
      await tester.runAsync(() async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((request) {
          request.response.statusCode = 404;
          request.response.close();
        });
        addTearDown(() => server.close(force: true));

        final brokenUrl = 'http://127.0.0.1:${server.port}/broken.jpg';
        SharedPreferences.setMockInitialValues({
          'wallpaper_cached_urls': '["$brokenUrl"]',
        });

        final previousGlobalOverride = HttpOverrides.current;
        HttpOverrides.global = null;
        final realHttpClient = HttpClient();
        HttpOverrides.global = previousGlobalOverride;

        await HttpOverrides.runZoned(
          () async {
            await tester.pumpWidget(buildApp());

            // The grid initially renders "Image 1" (one broken URL,
            // loading); keep pumping against the real event loop until
            // AppImage's fatal-error path fires and the post-frame
            // callback removes it from `_brokenUrls`.
            for (var i = 0; i < 10; i++) {
              await Future<void>.delayed(const Duration(milliseconds: 300));
              await tester.pump();
            }
          },
          createHttpClient: (SecurityContext? context) => realHttpClient,
        );
      });

      expect(
        find.text('Image 1'),
        findsNothing,
        reason: 'REGRESSION: a wallpaper URL that fails with a fatal '
            '(404) error should be hidden from the grid via the existing '
            '_brokenUrls tracking, exactly as it is today.',
      );
    });
  });
}
