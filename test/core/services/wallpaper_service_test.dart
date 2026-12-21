// Bug condition exploration test (ios-ringtone-wallpaper-fixes spec,
// task 1 — "Write bug condition exploration tests (BEFORE any fix)"),
// re-verified in task 7.6 — "Verify bug condition exploration sub-case 1e
// now passes".
//
// Sub-case 1e encodes design.md's Property 5 — the EXPECTED (fixed)
// behavior. It originally ran against the UNFIXED
// `WallpaperService.setWallpaperByIndex` and FAILED there, which was the
// counterexample confirming bug 1.5 existed (an iOS call to
// `setWallpaper` on the `app.sivakundalini.org/wallpaper` channel, which had
// no iOS native handler, let a raw `MissingPluginException` propagate
// uncaught).
//
// Tasks 3–5 have since added and registered a real native
// `WallpaperChannel.swift` handler for `app.sivakundalini.org/wallpaper` on
// iOS (see `AppDelegate.swift`). That means the channel is no longer
// "unregistered" in the reality this test must simulate — leaving it
// completely unmocked, as sub-case 1e originally did, would only ever
// reproduce the OLD pre-fix state (no handler at all), not the post-fix
// one. A pure-Dart `flutter test` cannot execute the real Swift code, so
// each scenario below now registers a mock handler for
// `app.sivakundalini.org/wallpaper` that stands in for that real native
// handler's behavior (success, or a `PHOTOS_PERMISSION_DENIED`
// `PlatformException`), which is the only way to exercise the fixed
// Dart-side exception handling in `setWallpaperByIndex` end-to-end here.
// The original `MissingPluginException` → `fail()` assertion is kept as a
// safety net in both scenarios below — it simply no longer triggers now
// that a handler is mocked.
//
// To reach the native channel call at all, `setWallpaperByIndex` must
// first succeed at downloading the "wallpaper" image from the CDN
// (`_downloadImageFromCDN`). flutter_test overrides the global
// `HttpClient` to fake every request with a 400 response (see
// `app_image_test.dart`'s comment on the same mechanism), which would
// make the download throw before ever reaching the platform channel —
// so this test runs the download step inside `HttpOverrides.runZoned`
// with a real `HttpClient`, pointed at a local, in-process `HttpServer`
// (loopback only, no real network) that serves fixed bytes instantly.
//
// Both scenarios below (success, then permission-denied) are kept inside
// ONE `testWidgets` body — deliberately, not as two separate tests. As
// `wallpaper_service_preservation_test.dart`'s file-level comment
// documents, `WallpaperService` is a true singleton whose in-memory
// `_wallpapers`/`_isLoaded` fields (and its lazily-created `Dio`/
// `HttpClient`) persist across tests *within the same file/isolate* —
// splitting this into two separate `testWidgets` blocks here would let
// the second one silently inherit the first's already-loaded state (and
// even its underlying `HttpClient`, since `Dio`'s adapter caches it),
// bypassing this test's own local server and non-deterministically
// hitting the real network instead. Reusing the single local
// server/cached-list/zone for both sequential calls below avoids that
// entirely while still covering both the success and denied-permission
// paths.
//
// _Requirements: 1.5, 2.5_
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spiritual_app/core/services/wallpaper_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');
  const wallpaperChannel = MethodChannel('app.sivakundalini.org/wallpaper');

  testWidgets(
      '1e: setWallpaperByIndex on iOS SHALL NOT let a MissingPluginException '
      'propagate uncaught — it SHALL report a savedToPhotos outcome on '
      'success, and throw PhotosPermissionDeniedException (not a raw '
      'PlatformException) when permission is denied (Property 5)',
      (tester) async {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      pathProviderChannel,
      (call) async => Directory.systemTemp.path,
    );
    addTearDown(() => binding.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, null));

    addTearDown(() => binding.defaultBinaryMessenger
        .setMockMethodCallHandler(wallpaperChannel, null));

    await tester.runAsync(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final fakeImageBytes = <int>[0xFF, 0xD8, 0xFF, 0xD9]; // minimal JPEG-ish bytes
      server.listen((request) {
        request.response.statusCode = 200;
        request.response.headers.contentType = ContentType('image', 'jpeg');
        request.response.add(fakeImageBytes);
        request.response.close();
      });
      addTearDown(() => server.close(force: true));

      final fakeWallpaperUrl =
          'http://127.0.0.1:${server.port}/fake-wallpaper.jpg';

      SharedPreferences.setMockInitialValues({
        // Matches WallpaperService's private `_prefKeyCachedUrls` key —
        // pre-seeding it lets `_ensureLoaded()` resolve from this local
        // server's URL instead of the real CDN.
        'wallpaper_cached_urls': '["$fakeWallpaperUrl"]',
        // Also seed a fresh `_prefKeyListFetchedAt` timestamp: without it,
        // `_ensureLoaded()`'s 1-hour TTL check (see `_listCacheTtl`) treats
        // a cache-only-loaded list as never "fresh" and forces a real CDN
        // refresh on every call after the first (see this file's header
        // comment) — which would make Scenario B below non-deterministically
        // depend on real network access instead of reusing the already
        // loaded, locally-served list from Scenario A.
        'wallpaper_list_fetched_at': DateTime.now().toIso8601String(),
      });

      // Build one real `HttpClient` ahead of time, with flutter_test's
      // global mock override (which fakes every request with a 400 and
      // would otherwise make the real local-server request below
      // impossible) temporarily cleared. The resulting instance is a
      // genuine `dart:io` client, independent of any override installed
      // afterwards — `HttpOverrides.runZoned` below just hands this same
      // instance back on every `createHttpClient` call instead of
      // constructing a new one (constructing one *inside* the zoned
      // callback would recurse back into that same callback via
      // `HttpOverrides.current`).
      final previousGlobalOverride = HttpOverrides.current;
      HttpOverrides.global = null;
      final realHttpClient = HttpClient();
      HttpOverrides.global = previousGlobalOverride;

      await HttpOverrides.runZoned(
        () async {
          // --- Scenario A: native handler reports success ---------------
          // Native registration is complete (tasks 3–5): a real
          // `WallpaperChannel.swift` handler now exists on iOS. This mock
          // stands in for that handler's success path (saved to Photos),
          // replacing the old "leave it unmocked" setup which only
          // simulated the pre-fix "no channel registered" state.
          binding.defaultBinaryMessenger.setMockMethodCallHandler(
            wallpaperChannel,
            (call) async => true,
          );

          try {
            final outcome = await WallpaperService().setWallpaperByIndex(0);
            // The fixed code succeeds outright now that a (mocked) real
            // native handler exists — and reports it via savedToPhotos.
            expect(outcome.savedToPhotos, isTrue);
          } on MissingPluginException catch (e) {
            fail(
              'BUG CONFIRMED (1.5): setWallpaperByIndex let a '
              'MissingPluginException propagate uncaught on the '
              'app.sivakundalini.org/wallpaper channel: $e',
            );
          }

          // --- Scenario B: native handler reports permission denied -----
          // Simulates the real WallpaperChannel.swift handler's
          // denied-permission response
          // (`FlutterError(code: "PHOTOS_PERMISSION_DENIED")`), which
          // Flutter surfaces to Dart as a PlatformException with that
          // code. The wallpaper list is already loaded from the first
          // call above (same local server, same in-memory cache), so this
          // reuses it rather than re-triggering a CDN/cache lookup.
          binding.defaultBinaryMessenger.setMockMethodCallHandler(
            wallpaperChannel,
            (call) async =>
                throw PlatformException(code: 'PHOTOS_PERMISSION_DENIED'),
          );

          try {
            await WallpaperService().setWallpaperByIndex(0);
            fail(
              'Expected PhotosPermissionDeniedException to be thrown when '
              'Photos permission is denied, but setWallpaperByIndex '
              'completed successfully instead.',
            );
          } on MissingPluginException catch (e) {
            fail(
              'BUG CONFIRMED (1.5): setWallpaperByIndex let a '
              'MissingPluginException propagate uncaught on the '
              'app.sivakundalini.org/wallpaper channel: $e',
            );
          } on PhotosPermissionDeniedException {
            // Expected: the typed exception, not a raw PlatformException.
          } on PlatformException catch (e) {
            fail(
              'setWallpaperByIndex let a raw PlatformException('
              'code: ${e.code}) propagate instead of translating it to '
              'PhotosPermissionDeniedException.',
            );
          }
        },
        createHttpClient: (SecurityContext? context) => realHttpClient,
      );
    });
  });
}
