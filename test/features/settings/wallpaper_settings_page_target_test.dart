// Widget test for task 8.7 of the ios-ringtone-wallpaper-fixes bugfix
// spec — "Update/extend `test/features/settings/
// wallpaper_settings_page_test.dart`" — covering the first of its four
// required coverage bullets:
//
//   "confirmation dialog renders exactly 3 `RadioListTile<WallpaperTarget>`
//   options defaulting to Home Screen"
//
// This is a SEPARATE file from `wallpaper_settings_page_test.dart` for the
// same reason `wallpaper_settings_page_preservation_test.dart` is: pumping
// `WallpaperSettingsPage` here loads the real `WallpaperService()`
// singleton's in-memory `_wallpapers` list, which would otherwise leak
// into `wallpaper_settings_page_test.dart`'s unrelated "responsive layout"
// tests (written assuming the grid never resolves — see that file's
// header comment). `wallpaper_settings_page_test.dart`'s existing
// sub-case 1f already opens this same dialog and checks it offers SOME
// Lock/Home/Both choice — it does not check the exact widget count or the
// default selection, which is what this file adds.
//
// The other three required coverage bullets (target threading through to
// the native channel call, the `PhotosPermissionDeniedException` dialog,
// and the `savedToPhotos`/`appliedDirectly` outcome branching) need the
// real `WallpaperService` singleton to actually download an image and
// invoke the native channel end-to-end — see
// `wallpaper_settings_page_outcome_test.dart` for that coverage, kept in
// its own file/isolate for the same reason `wallpaper_service_target_test
// .dart` is a separate file from `wallpaper_service_test.dart` (a shared
// local HttpServer/zone per file, not per test, and no stray outbound
// network attempts leaking between unrelated tests).
//
// This test deliberately never confirms the dialog (it taps "Cancel"), so
// it never reaches `WallpaperService.setWallpaperByIndex` — no network
// download or native channel call happens here at all.
//
// _Requirements: 2.6_
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:spiritual_app/core/services/wallpaper_service.dart';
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

  group('Task 8.7: wallpaper target picker dialog structure '
      '(Requirement 2.6)', () {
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
        'the "Set Wallpaper?" confirmation dialog renders exactly 3 '
        'RadioListTile<WallpaperTarget> options (Lock Screen / Home '
        'Screen / Both), with Home Screen selected by default',
        (tester) async {
      // Pre-seeding lets `WallpaperService.getAvailableWallpapers()`
      // resolve from cache instead of a real CDN call (which never
      // succeeds under flutter_test's faked HTTP client), so the grid
      // renders and a wallpaper card can be tapped to open the dialog —
      // same technique as sub-case 1f in `wallpaper_settings_page_test
      // .dart`. The non-existent `.invalid` domain resolves to a non-404
      // error under flutter_test's fake HTTP client, which `AppImage`
      // treats as non-fatal (keeps retrying) rather than hiding the card.
      SharedPreferences.setMockInitialValues({
        'wallpaper_cached_urls':
            '["https://example.invalid/fake-wallpaper-1.jpg"]',
      });

      await tester.pumpWidget(buildApp());

      await tester.runAsync(() async {
        for (var i = 0; i < 10; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 500));
          await tester.pump();
        }
      });

      expect(find.text('Image 1'), findsOneWidget,
          reason: 'Wallpaper grid did not render from the pre-seeded '
              'cache — cannot reach the confirmation dialog under test.');
      final card = find
          .ancestor(
            of: find.text('Image 1'),
            matching: find.byType(GestureDetector),
          )
          .first;

      await tester.ensureVisible(card);
      await tester.pump();
      await tester.tap(card);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Set Wallpaper?'), findsOneWidget,
          reason: 'Confirmation dialog did not open on tap.');

      final radioTiles = tester
          .widgetList<RadioListTile<WallpaperTarget>>(
              find.byType(RadioListTile<WallpaperTarget>))
          .toList();

      expect(radioTiles, hasLength(3),
          reason: 'Expected exactly 3 RadioListTile<WallpaperTarget> '
              'options (Lock Screen / Home Screen / Both) — found '
              '${radioTiles.length}.');

      final values = radioTiles.map((t) => t.value).toSet();
      expect(values, WallpaperTarget.values.toSet(),
          reason: 'The 3 RadioListTile options should cover every '
              'WallpaperTarget value exactly once — found values: '
              '$values.');

      // All 3 tiles belong to the same radio group, so their
      // `groupValue` is identical across all of them — checking it on
      // every tile both confirms the dialog's default selection and that
      // they really do share one group.
      for (final tile in radioTiles) {
        expect(tile.groupValue, WallpaperTarget.homeScreen,
            reason: 'The dialog should default to Home Screen selected, '
                'but the tile for ${tile.value} has groupValue '
                '${tile.groupValue}.');
      }

      // Dismiss without confirming so this test never reaches
      // `setWallpaperByIndex` (no network download or native channel
      // call) — see `wallpaper_settings_page_outcome_test.dart` for that
      // coverage.
      await tester.tap(find.text('Cancel'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    });
  });
}
