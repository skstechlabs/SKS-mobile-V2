// Widget test for task 8.7 of the ios-ringtone-wallpaper-fixes bugfix
// spec — "Update/extend `test/features/settings/
// wallpaper_settings_page_test.dart`" — covering the remaining three of
// its four required coverage bullets (the first, dialog structure/default
// selection, is covered without any network/channel activity in the
// sibling file `wallpaper_settings_page_target_test.dart`):
//
//   - "confirming the dialog calls `setWallpaperByIndex` with the chosen
//     `target`"
//   - "a `PhotosPermissionDeniedException` thrown by the service surfaces
//     a Settings-guiding dialog, not the generic red error snackbar"
//   - "a `savedToPhotos` outcome shows the success snackbar followed by
//     the tailored instructional dialog; an `appliedDirectly` outcome
//     shows only the existing success snackbar"
//
// SEPARATE FILE rationale (mirrors `wallpaper_service_target_test.dart`'s
// header, which documents the identical problem for its own, non-widget
// coverage of the same `setWallpaperByIndex` fix):
//
//   1. `WallpaperService` is a true singleton (`factory WallpaperService()
//      => _instance`) whose in-memory `_wallpapers`/`_isLoaded` fields —
//      and its lazily-created `Dio`/`HttpClient` — persist across every
//      test *within one file/isolate*. Giving this dynamic, real-network
//      coverage its own file keeps it from leaking into
//      `wallpaper_settings_page_test.dart`'s "responsive layout" tests
//      (which assume the grid never resolves) or
//      `wallpaper_settings_page_target_test.dart`'s dialog-structure test.
//   2. The one `testWidgets` body below runs both of its scenarios (the
//      `savedToPhotos` success path, then the `PhotosPermissionDenied
//      Exception` path) back to back rather than as two separate
//      `testWidgets` blocks, for the same reason
//      `wallpaper_service_test.dart`'s sub-case 1e keeps its two
//      scenarios in one body: `WallpaperService`'s `Dio` instance is
//      created (and its `createHttpClient` factory invoked) lazily on
//      first use and then cached for the lifetime of the singleton. If
//      that first use happened outside this test's `HttpOverrides
//      .runZoned` scope — e.g. in a separate `testWidgets` block that ran
//      first — the resulting `HttpClient` would be permanently bound to
//      flutter_test's global fake override (which answers every request
//      with a bare 400), and this file's real local `HttpServer` would
//      then be unreachable for every later block. Driving `pumpWidget`
//      itself from *inside* `tester.runAsync`/`HttpOverrides.runZoned`
//      (not just the delay/pump loop around it, as other widget tests in
//      this spec do) is what lets `WallpaperSettingsPage`'s very first
//      `_loadStatus()` call — and therefore `WallpaperService`'s very
//      first `Dio` use — see the real local server from the start.
//
// `WallpaperSettingsPage._setSpecificWallpaper` unconditionally calls
// `_loadStatus()` again (`getAvailableWallpapers(forceRefresh: true)`)
// after a *successful* `setWallpaperByIndex` outcome. Because
// `forceRefresh` unconditionally clears the in-memory "loaded" flag
// regardless of the cached list's freshness, this second call cannot take
// the fast cache-only path the very first page load does (that path only
// applies while the in-memory wallpaper list is still empty) — it always
// retries the real `/api/wallpapers` CDN fetch. Reaching the real
// `app.sivakundalini.org` host is neither possible nor desirable from a
// test, so `realHttpClient.connectionTimeout` is set to a short, fixed
// duration below: this bounds every attempt at that unreachable host to a
// fast, deterministic failure (instead of an indeterminate OS-level
// connect timeout) while leaving genuine requests to this file's own
// loopback server — which complete near-instantly — unaffected. The
// request still runs through the full 3-attempt retry-with-backoff loop
// `_loadWallpapersFromAPIWithRetry` already has (task 2b/7.5 — unrelated
// to this task, and deliberately left unchanged), which is why the pump
// loop below allows a generous amount of real wall-clock time.
//
// _Requirements: 2.5, 2.6_
import 'dart:convert';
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
  TestWidgetsFlutterBinding.ensureInitialized();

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

  const pathProviderChannel =
      MethodChannel('plugins.flutter.io/path_provider');
  const wallpaperChannel = MethodChannel('com.spiritual.app/wallpaper');

  // A genuine, tiny, decodable 1x1 transparent GIF (the well-known
  // "tracking pixel" byte sequence) — served by the local HttpServer
  // below as the wallpaper's "image" bytes. It needs to actually decode
  // successfully: this same URL backs both the grid's `AppImage.network`
  // thumbnail (which hides a card from the grid on a *fatal*, e.g.
  // undecodable-image, error — see `wallpaper_settings_page_preservation
  // _test.dart`'s sub-case 2d) and `WallpaperService`'s raw-bytes
  // download for the actual "wallpaper" file, so it must satisfy both.
  final fakeImageBytes = base64Decode(
    'R0lGODlhAQABAIAAAAAAAP///ywAAAAAAQABAAACAUwAOw==',
  );

  testWidgets(
      'Task 8.7: confirming the dialog threads the chosen target through '
      'to the native call and branches outcome/exception handling '
      'correctly (Requirements 2.5, 2.6)', (tester) async {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      pathProviderChannel,
      (call) async => Directory.systemTemp.path,
    );
    addTearDown(() => binding.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, null));
    addTearDown(() => binding.defaultBinaryMessenger
        .setMockMethodCallHandler(wallpaperChannel, null));

    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;

    final capturedArgs = <Map<Object?, Object?>>[];
    // Scenario A (set first, before the first pump — see the file header
    // for why `WallpaperService`'s first `Dio` use must happen inside the
    // zone established below): native call succeeds, capturing the args
    // it was invoked with.
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      wallpaperChannel,
      (call) async {
        capturedArgs.add(Map<Object?, Object?>.from(call.arguments as Map));
        return true;
      },
    );

    await tester.runAsync(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) {
        request.response.statusCode = 200;
        request.response.headers.contentType = ContentType('image', 'gif');
        request.response.add(fakeImageBytes);
        request.response.close();
      });
      addTearDown(() => server.close(force: true));

      final fakeWallpaperUrl =
          'http://127.0.0.1:${server.port}/fake-wallpaper.gif';
      SharedPreferences.setMockInitialValues({
        'wallpaper_cached_urls': '["$fakeWallpaperUrl"]',
        'wallpaper_list_fetched_at': DateTime.now().toIso8601String(),
      });

      final previousGlobalOverride = HttpOverrides.current;
      HttpOverrides.global = null;
      final realHttpClient = HttpClient()
        // See the file header: bounds any attempt at the real
        // (unreachable, and undesirable to actually hit) CDN host to a
        // fast, deterministic failure instead of an indeterminate
        // OS-level connect timeout. Loopback requests to this test's own
        // local server complete in well under this.
        ..connectionTimeout = const Duration(milliseconds: 500);
      HttpOverrides.global = previousGlobalOverride;

      await HttpOverrides.runZoned(
        () async {
          await tester.pumpWidget(buildApp());

          for (var i = 0; i < 10; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 500));
            await tester.pump();
          }

          expect(find.text('Image 1'), findsOneWidget,
              reason: 'Wallpaper grid did not render from the '
                  'pre-seeded cache — cannot reach the confirmation '
                  'dialog under test.');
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

          // --- Scenario A: pick a NON-default target (Lock Screen), ---
          // --- confirm, and verify it is threaded all the way through -
          // --- to the native call's arguments, and that the resulting -
          // --- savedToPhotos outcome shows the success snackbar AND --
          // --- the tailored "Saved to Photos" instructional dialog. --
          await tester.tap(find.widgetWithText(
              RadioListTile<WallpaperTarget>, 'Lock Screen'));
          await tester.pump();

          await tester.tap(find.widgetWithText(ElevatedButton, 'Set Wallpaper'));
          await tester.pump();

          // Covers the download + native channel call + the forced
          // `_loadStatus()` refetch described in the file header (bounded
          // by the short connectionTimeout set above) — generous real
          // wall-clock time is allowed for all of it.
          for (var i = 0; i < 30; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 500));
            await tester.pump();
          }

          expect(capturedArgs, hasLength(1),
              reason: 'Expected exactly one native setWallpaper call.');
          expect(
            capturedArgs.single['target'],
            'lock',
            reason: 'Selecting "Lock Screen" in the dialog and confirming '
                'should thread WallpaperTarget.lockScreen through to '
                "setWallpaperByIndex's native channel call as "
                "target: 'lock' — observed args were: "
                '${capturedArgs.single}',
          );

          expect(
            find.text('Wallpaper set successfully!'),
            findsOneWidget,
            reason: 'A savedToPhotos outcome should still show the '
                'existing green success snackbar.',
          );
          expect(
            find.text('Saved to Photos'),
            findsOneWidget,
            reason: 'A savedToPhotos outcome should follow the success '
                'snackbar with the tailored "Saved to Photos" '
                'instructional dialog (this test host\'s '
                'Platform.isAndroid is always false, so '
                'setWallpaperByIndex always takes the iOS-shaped, '
                'savedToPhotos branch here — see the source-pinning '
                'group below for the Android-only appliedDirectly '
                'branch, which this host cannot exercise dynamically).',
          );
          expect(
            find.textContaining('Lock Screen'),
            findsWidgets,
            reason: 'The instructional dialog text should be tailored to '
                'the chosen Lock Screen target.',
          );

          // Dismiss the instructional dialog before starting Scenario B.
          // `pumpAndSettle` is safe here (unlike around the network/
          // channel calls above): the page is no longer in its
          // indefinitely-animating loading-spinner state, so there is no
          // risk of it looping until its internal timeout.
          await tester.tap(find.widgetWithText(TextButton, 'Got it'));
          await tester.pumpAndSettle();

          // --- Scenario B: native call now reports a denied Photos ----
          // --- permission — confirming the dialog (default Home ------
          // --- Screen target this time) should surface the Settings- --
          // --- guiding "Permission Required" dialog, NOT the generic --
          // --- red "Error: ..." snackbar. ------------------------------
          binding.defaultBinaryMessenger.setMockMethodCallHandler(
            wallpaperChannel,
            (call) async =>
                throw PlatformException(code: 'PHOTOS_PERMISSION_DENIED'),
          );

          // Scenario A's success path triggered `_loadStatus()`, which —
          // since this sandbox turns out to have real network access —
          // actually refetched the real CDN wallpaper list (visible from
          // the "Loaded N wallpapers from CDN" debug log), replacing the
          // single-item grid with a much longer, differently laid-out
          // one. Re-locating *any* wallpaper card fresh (rather than
          // reusing the earlier `card` finder/offset, which may now
          // point off-screen) and re-scrolling it into view keeps this
          // scenario robust to that — it doesn't matter which wallpaper
          // index is re-selected, only that confirming the dialog again
          // reaches the (still mocked) native channel call.
          final anyCard = find
              .ancestor(
                of: find.textContaining('Image '),
                matching: find.byType(GestureDetector),
              )
              .first;
          await tester.ensureVisible(anyCard);
          await tester.pumpAndSettle();
          await tester.tap(anyCard);
          await tester.pumpAndSettle();
          expect(find.text('Set Wallpaper?'), findsOneWidget,
              reason: 'Confirmation dialog did not re-open for '
                  'Scenario B.');

          await tester.tap(find.widgetWithText(ElevatedButton, 'Set Wallpaper'));
          await tester.pump();

          // A real wallpaper image may need downloading this time (see
          // the comment above) before the (still mocked) native channel
          // call throws — generous real wall-clock time is allowed.
          for (var i = 0; i < 30; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 500));
            await tester.pump();
          }

          // Scope the "Permission Required" dialog's own buttons rather
          // than matching "Cancel" text anywhere on screen, in case any
          // other widget happens to share that label.
          final permissionDialog = find.ancestor(
            of: find.text('Permission Required'),
            matching: find.byType(AlertDialog),
          );
          expect(
            permissionDialog,
            findsOneWidget,
            reason: 'A PhotosPermissionDeniedException should surface '
                'the Settings-guiding "Permission Required" dialog.',
          );
          expect(
            find.textContaining('Error:'),
            findsNothing,
            reason: 'A PhotosPermissionDeniedException should NOT fall '
                'through to the generic red "Error: ..." snackbar.',
          );

          await tester.tap(find.descendant(
            of: permissionDialog,
            matching: find.widgetWithText(TextButton, 'Cancel'),
          ));
          await tester.pumpAndSettle();
        },
        createHttpClient: (SecurityContext? context) => realHttpClient,
      );
    });
  });

  // Static source-pinning: the dynamic coverage above can only exercise
  // the savedToPhotos branch (this host's Platform.isAndroid is always
  // false — see `wallpaper_service_target_test.dart`'s identical
  // limitation note). This confirms, by reading the fixed source text,
  // that the appliedDirectly (Android) branch shows ONLY the existing
  // green success snackbar — it never calls the instructional dialog —
  // without fabricating a dynamic assertion this host cannot actually
  // exercise.
  group('Source-pinning: appliedDirectly shows only the success snackbar '
      '(Requirements 2.5, 2.6)', () {
    late String pageSource;
    setUpAll(() {
      pageSource = File(
        'lib/features/settings/wallpaper_settings_page.dart',
      ).readAsStringSync();
    });

    test(
        'the appliedDirectly branch body contains the success snackbar '
        'but does not call _showSavedToPhotosInstructionsDialog', () {
      final appliedDirectlyStart =
          pageSource.indexOf('if (outcome.appliedDirectly) {');
      final savedToPhotosStart =
          pageSource.indexOf('} else if (outcome.savedToPhotos) {');
      expect(appliedDirectlyStart, greaterThanOrEqualTo(0),
          reason: 'Expected an `if (outcome.appliedDirectly)` branch in '
              'wallpaper_settings_page.dart.');
      expect(savedToPhotosStart, greaterThan(appliedDirectlyStart),
          reason: 'Expected an `else if (outcome.savedToPhotos)` branch '
              'immediately following the appliedDirectly branch.');

      final appliedDirectlyBody = pageSource.substring(
          appliedDirectlyStart, savedToPhotosStart);

      expect(appliedDirectlyBody, contains('Wallpaper set successfully!'),
          reason: 'The appliedDirectly (Android) branch should show the '
              'existing green success snackbar.');
      expect(
        appliedDirectlyBody,
        isNot(contains('_showSavedToPhotosInstructionsDialog')),
        reason: 'The appliedDirectly (Android) branch should show ONLY '
            'the existing success snackbar — it must not also show the '
            'iOS-only "Saved to Photos" instructional dialog.',
      );
    });

    test(
        'the savedToPhotos branch body contains both the success '
        'snackbar and the tailored instructional dialog call', () {
      final savedToPhotosStart =
          pageSource.indexOf('} else if (outcome.savedToPhotos) {');
      // The savedToPhotos branch is the last `if`/`else if` in this
      // method — bound its body by the next top-level closing of the
      // enclosing `if (mounted) { ... }` block, i.e. the first
      // `_showSavedToPhotosInstructionsDialog` call followed shortly by
      // the method's own closing braces. Simpler and robust: just assert
      // both expected statements occur, in order, after this branch
      // starts and before the next `} on PhotosPermissionDeniedException`
      // clause (the next structural landmark in the source).
      final nextLandmark =
          pageSource.indexOf('} on PhotosPermissionDeniedException');
      expect(savedToPhotosStart, greaterThanOrEqualTo(0));
      expect(nextLandmark, greaterThan(savedToPhotosStart));

      final savedToPhotosBody =
          pageSource.substring(savedToPhotosStart, nextLandmark);

      expect(savedToPhotosBody, contains('Wallpaper set successfully!'),
          reason: 'The savedToPhotos (iOS) branch should still show the '
              'success snackbar first.');
      expect(
        savedToPhotosBody,
        contains('_showSavedToPhotosInstructionsDialog(chosenTarget)'),
        reason: 'The savedToPhotos (iOS) branch should follow the '
            'success snackbar with the tailored instructional dialog, '
            'passing the chosen target through.',
      );
    });
  });
}
