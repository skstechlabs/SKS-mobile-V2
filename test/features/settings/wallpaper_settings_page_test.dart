// Widget test for task 30.1 ("Audit and fix clipped/overlapping elements")
// of the ui-modernization-production-readiness spec, Phase 5 task group 30
// ("Fix responsive layout issues").
//
// `WallpaperSettingsPage` has no pre-existing dedicated widget test, so
// this file adds the minimal smoke coverage task 30.1 needs: pump the
// screen at every width across the supported phone (360–480lp) and tablet
// (600–1280lp) ranges and confirm no `RenderFlex` overflow/clip exception
// occurs. The page's `WallpaperService.getAvailableWallpapers()` call
// never resolves in this test environment (no real network/CDN), so this
// only ever reaches the page's loading-spinner state — still useful for
// the page's `Scaffold`/`AppBar` chrome, which is otherwise untested.
//
// See `main_scaffold_test.dart` for why the viewport width is set via
// `tester.view.physicalSize`/`devicePixelRatio` rather than a wrapping
// ancestor `MediaQuery`.
//
// _Requirements: 12.1_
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

  group(
      'WallpaperSettingsPage responsive layout: no overflow across the '
      'supported width ranges (Requirement 12.1)', () {
    // 360/390/480lp cover the supported phone range, 600/900/1280lp cover
    // the supported tablet range.
    for (final width in <double>[360, 390, 480, 600, 900, 1280]) {
      testWidgets('renders with no overflow at ${width}lp width',
          (tester) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(buildApp());
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }

        expect(tester.takeException(), isNull,
            reason: 'WallpaperSettingsPage overflowed at ${width}lp width');
      });
    }
  });

  // ──────────────────────────────────────────────────────────────────────
  // Bug condition exploration test (ios-ringtone-wallpaper-fixes spec,
  // task 1 — "Write bug condition exploration tests (BEFORE any fix)").
  //
  // Sub-case 1f encodes design.md's Property 6 — the EXPECTED (fixed)
  // behavior — and is run here against the current UNFIXED code. It is
  // expected to FAIL on unfixed code; the failure is the counterexample
  // confirming bug 1.6 exists (no Lock/Home/Both choice is offered by the
  // confirmation dialog on either platform).
  //
  // Pre-seeding `wallpaper_cached_urls` lets `WallpaperService
  // .getAvailableWallpapers()` resolve from cache instead of a real CDN
  // call (which never succeeds under flutter_test's faked HTTP client),
  // so the grid actually renders and a wallpaper card can be tapped to
  // open `_setSpecificWallpaper`'s confirmation dialog. `path_provider`/
  // `sqflite` are mocked for the same reason `app_image_test.dart` mocks
  // them: `AppImage.network`'s underlying cache manager needs both, even
  // though the fake image itself never successfully loads.
  //
  // _Requirements: 1.6_
  group('Bug condition exploration (Task 1, Property 6)', () {
    const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');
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
        '1f: the "Set Wallpaper?" confirmation dialog SHALL offer a '
        'Lock Screen / Home Screen / Both target choice (Property 6)',
        (tester) async {
      SharedPreferences.setMockInitialValues({
        'wallpaper_cached_urls':
            '["https://example.invalid/fake-wallpaper-1.jpg"]',
      });

      await tester.pumpWidget(buildApp());

      // The grid resolves from the pre-seeded cache (no real network), but
      // `AppImage.network`'s ported retry/backoff logic still schedules
      // real `Future.delayed` calls for the (fake, non-200) HTTP response
      // underneath it — those only progress against the real event loop,
      // not the widget-test frame clock, hence `runAsync` (see
      // `app_image_test.dart`).
      await tester.runAsync(() async {
        for (var i = 0; i < 10; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 500));
          await tester.pump();
        }
      });

      // `_buildWallpaperCard` renders a bottom label 'Image <n>' (1-based)
      // on every grid card; tap its ancestor GestureDetector to open the
      // confirmation dialog.
      expect(find.text('Image 1'), findsOneWidget,
          reason: 'Wallpaper grid did not render from the pre-seeded cache '
              '— cannot reach the confirmation dialog under test.');
      final card = find.ancestor(
        of: find.text('Image 1'),
        matching: find.byType(GestureDetector),
      ).first;

      await tester.ensureVisible(card);
      await tester.pump();
      await tester.tap(card);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Set Wallpaper?'), findsOneWidget,
          reason: 'Confirmation dialog did not open on tap.');

      expect(
        find.textContaining('Lock'),
        findsWidgets,
        reason: 'BUG CONFIRMED (1.6): the confirmation dialog offers no '
            'Lock Screen choice — it only shows Cancel/"Set Wallpaper".',
      );
      expect(
        find.textContaining('Home'),
        findsWidgets,
        reason: 'BUG CONFIRMED (1.6): the confirmation dialog offers no '
            'Home Screen choice — it only shows Cancel/"Set Wallpaper".',
      );
      expect(
        find.textContaining('Both'),
        findsWidgets,
        reason: 'BUG CONFIRMED (1.6): the confirmation dialog offers no '
            '"Both" choice — it only shows Cancel/"Set Wallpaper".',
      );

      // Dismiss without confirming so the test doesn't attempt a real
      // wallpaper-set (network download + native channel call).
      await tester.tap(find.text('Cancel'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    });
  });
}
