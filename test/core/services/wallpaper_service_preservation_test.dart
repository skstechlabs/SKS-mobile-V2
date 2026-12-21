// Preservation property tests (ios-ringtone-wallpaper-fixes spec,
// task 2 — "Write preservation property tests (BEFORE implementing
// fix)"). Sub-cases 2b and 2d, encoding design.md's Properties 9/10
// (Requirements 3.4, 3.7).
//
// This is a SEPARATE file (rather than additions inside
// `wallpaper_service_test.dart`, alongside its existing task-1 sub-case
// 1e test) for a concrete, observed reason: `WallpaperService` is a true
// singleton (`factory WallpaperService() => _instance`), so its in-memory
// `_wallpapers`/`_isLoaded` fields persist across every test *within one
// file* (tests in the same file share a single isolate). When this
// group's tests were first drafted directly inside `wallpaper_service
// _test.dart`, running them ahead of sub-case 1e's test left `_wallpapers`
// non-empty, which changed `_ensureLoaded()`'s branching for the
// following 1e test enough that it silently started hitting the REAL
// production CDN over the real network instead of 1e's own local mock
// server (observed directly: the test log showed "✅ Loaded 12 wallpapers
// from CDN" — real production data) before the `MissingPluginException`
// assertion was reached. 1e still happened to catch the bug it's meant to
// confirm, but only by accident, and only because this sandbox turned out
// to have real internet access — a regression to that test's own
// determinism/reliability that this spec must not introduce. Putting this
// group in a separate file (its own isolate, so a pristine
// `WallpaperService` singleton) avoids the cross-test contamination
// entirely while leaving `wallpaper_service_test.dart` itself untouched.
//
// _Requirements: 3.4, 3.7_
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
// See `app_icon_button_property_test.dart` for why `glados`'s generator is
// invoked directly in a seeded loop below (via `glados.any`) rather than
// through `Glados(...).test()` — this test already needs its own single
// `tester.runAsync`/`HttpOverrides.runZoned` scope, which a separate
// `Glados(...).test()` wrapper can't share.
import 'package:glados/glados.dart' as glados;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spiritual_app/core/services/wallpaper_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const pathProviderChannel =
      MethodChannel('plugins.flutter.io/path_provider');
  const wallpaperChannel = MethodChannel('app.sivakundalini.org/wallpaper');

  group('Preservation (Task 2, Property 9 — sub-case 2b): default-target '
      'Android wallpaper call unchanged', () {
    testWidgets(
        '2b: setWallpaperByIndex(index) with no target override still '
        'defaults to home-screen-only targeting on Android, matching '
        "today's implicit default, for any valid index", (tester) async {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        pathProviderChannel,
        (call) async => Directory.systemTemp.path,
      );
      addTearDown(() => binding.defaultBinaryMessenger
          .setMockMethodCallHandler(pathProviderChannel, null));

      final capturedArgs = <Map<Object?, Object?>>[];
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        wallpaperChannel,
        (call) async {
          capturedArgs
              .add(Map<Object?, Object?>.from(call.arguments as Map));
          return true;
        },
      );
      addTearDown(() => binding.defaultBinaryMessenger
          .setMockMethodCallHandler(wallpaperChannel, null));

      const urlCount = 5;
      final fakeImageBytes = <int>[0xFF, 0xD8, 0xFF, 0xD9];

      await tester.runAsync(() async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((request) {
          request.response.statusCode = 200;
          request.response.headers.contentType = ContentType('image', 'jpeg');
          request.response.add(fakeImageBytes);
          request.response.close();
        });
        addTearDown(() => server.close(force: true));

        final urls = List.generate(
            urlCount, (i) => 'http://127.0.0.1:${server.port}/fake-$i.jpg');
        SharedPreferences.setMockInitialValues({
          'wallpaper_cached_urls': '[${urls.map((u) => '"$u"').join(',')}]',
          // Seeded fresh so every call after the first one short-circuits
          // via the TTL check (see `_ensureLoaded`) instead of attempting
          // a real network refresh — this test is only about the
          // argument-map shape, not the CDN/cache logic itself (covered
          // separately below).
          'wallpaper_list_fetched_at': DateTime.now().toIso8601String(),
        });

        final previousGlobalOverride = HttpOverrides.current;
        HttpOverrides.global = null;
        final realHttpClient = HttpClient();
        HttpOverrides.global = previousGlobalOverride;

        await HttpOverrides.runZoned(
          () async {
            // Generate random valid indices — there is no `target`
            // parameter to vary yet (unfixed code), so the only varying
            // input today is the index itself.
            final random = Random(42);
            final indexGenerator = glados.any.intInRange(0, urlCount);
            final indices = [
              for (var i = 0; i < 10; i++) indexGenerator(random, 10).value,
            ];

            for (final index in indices) {
              await WallpaperService().setWallpaperByIndex(index);
            }
          },
          createHttpClient: (SecurityContext? context) => realHttpClient,
        );
      });

      expect(capturedArgs, isNotEmpty);
      // NOTE: task 7.4 intentionally evolved the native channel contract
      // to always pass an explicit `target` argument (added to support the
      // new Lock/Home/Both choice from Requirement 2.6), so the arg-map
      // shape is no longer `{'path'}` alone — that was only ever a proxy
      // for the real preservation guarantee. What Property 9 / Requirement
      // 3.4 actually protects is the SEMANTIC default: calling
      // setWallpaperByIndex(index) with no explicit `target` must still
      // resolve to home-screen-only targeting on Android. We assert that
      // directly here instead.
      for (final args in capturedArgs) {
        expect(
          args.keys.toSet(),
          {'path', 'target'},
          reason: 'setWallpaperByIndex should send {path, target} — '
              'observed args were: $args',
        );
        expect(args['path'], isA<String>());
        expect(
          args['target'],
          'home',
          reason: 'REGRESSION: the default target (no explicit override) '
              "should still resolve to 'home', matching today's implicit "
              'home-screen-only default — observed args were: $args',
        );
      }
    });

    testWidgets(
        '2d (partial): a fresh (<1hr) list-fetch timestamp returns the '
        'same already-loaded wallpaper list on repeat calls, without '
        'needing the network, on either platform (Property 10 / '
        'Requirement 3.7)', (tester) async {
      // Builds on the wallpaper list the previous test in this group
      // already loaded into the singleton (this file's own isolate, so no
      // other test file's state can leak in here). Only
      // `wallpaper_list_fetched_at` is reseeded — exactly what
      // `_ensureLoaded()`'s TTL check reads on every call. This test does
      // not depend on which specific URLs are already loaded, only that a
      // fresh timestamp keeps returning them unchanged without a network
      // attempt.
      SharedPreferences.setMockInitialValues({
        'wallpaper_list_fetched_at': DateTime.now().toIso8601String(),
      });
      final firstCall = await WallpaperService().getAvailableWallpapers();
      expect(firstCall, isNotEmpty);

      // Re-seed again with a fresh timestamp and no `wallpaper_cached_urls`
      // key at all — if this call attempted to re-read the cache or hit
      // the network, it would behave differently (there is no reachable
      // network for the real CDN host in this sandbox); instead it must
      // return the identical list already held in memory, untouched.
      SharedPreferences.setMockInitialValues({
        'wallpaper_list_fetched_at': DateTime.now().toIso8601String(),
      });
      final secondCall = await WallpaperService()
          .getAvailableWallpapers()
          .timeout(const Duration(seconds: 3));

      expect(secondCall, firstCall);
    });
  });

  // Static preservation check (Task 2, sub-case 2d, remainder): the
  // dynamic "fresh TTL short-circuits" behavior is covered above; the
  // 1-hour TTL constant itself and the stale-cache-fallback structure
  // (never throwing when a cached list is available) are pinned here by
  // reading the service's own source text, mirroring the same
  // "unreachable from a widget test, so pin the exact source" approach
  // used in `ringtone_settings_page_test.dart`'s sub-case 2a group — a
  // real CDN network attempt in this sandbox is not deterministic/fast
  // enough to exercise dynamically.
  group('Preservation (Task 2, Property 10 — sub-case 2d): CDN cache/TTL '
      'constant and fallback structure unchanged', () {
    late String serviceSource;
    setUpAll(() {
      serviceSource = File(
        'lib/core/services/wallpaper_service.dart',
      ).readAsStringSync();
    });

    test('the 1-hour wallpaper-list cache TTL constant is unchanged', () {
      expect(
          serviceSource, contains('_listCacheTtl = Duration(hours: 1);'));
    });

    test(
        '_ensureLoaded still falls back to the cached list instead of '
        'throwing when a CDN refresh fails (as long as the cache is '
        'non-empty)', () {
      expect(
          serviceSource,
          contains(
              "debugPrint('⚠️ CDN refresh failed, using cached list"));
      expect(serviceSource,
          contains('if (_wallpapers.isEmpty) {\n          rethrow;\n        }'));
    });
  });
}
