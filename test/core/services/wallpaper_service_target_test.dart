// Unit and property-based tests for `WallpaperTarget` channel-argument
// mapping and `WallpaperSetOutcome` flags (ios-ringtone-wallpaper-fixes
// spec, task 7.8 — "Add/extend unit and property-based tests in
// `test/core/services/`"), covering the `WallpaperTarget` enum,
// `_targetArg` mapping, and the platform-branching added in task 7.4.
//
// This is a SEPARATE file from `wallpaper_service_test.dart` and
// `wallpaper_service_preservation_test.dart` for the same reason those two
// files are themselves separate from each other (see both files' header
// comments): `WallpaperService` is a true singleton
// (`factory WallpaperService() => _instance`), so its in-memory
// `_wallpapers`/`_isLoaded` fields persist across every test *within one
// file* (tests in the same file share a single isolate). Giving this
// coverage its own file/isolate avoids any risk of this group's repeated
// `setWallpaperByIndex` calls leaving stale in-memory state that a sibling
// file's tests would otherwise have to account for (or vice versa).
//
// Within THIS file, all the dynamic (network/channel-mocking) coverage
// below is kept inside a SINGLE `testWidgets` body for the same reason
// `wallpaper_service_test.dart`'s sub-case 1e keeps its two scenarios in
// one body: splitting it into multiple `testWidgets` blocks would let a
// later block silently inherit the singleton's already-loaded wallpaper
// list/HttpClient from an earlier block, which — given each block would
// otherwise spin up its OWN local server on its OWN ephemeral port and
// then close it via `addTearDown` — would make the later block's
// `_downloadImageFromCDN` call try to hit a server that has already been
// shut down. Reusing one local server/cached-list/zone for every call
// below avoids that non-determinism entirely.
//
// Platform note: this test host's `dart:io` `Platform.isAndroid` is always
// `false` (these are desktop/CI-hosted Dart VM test runs, not an Android
// device), exactly as documented in `ringtone_settings_page_test.dart` and
// the other specs in this codebase that hit the same limitation. That
// means the dynamic calls below can only directly exercise the iOS-shaped
// (`!Platform.isAndroid`) branch of `setWallpaperByIndex` — they cannot
// make the Dart VM itself report `Platform.isAndroid == true` to pick the
// other branch. Two things let this file still cover the Android branch's
// behavior honestly, without fabricating an untested claim:
//
//   1. The native channel ARGUMENT MAP (`args = {'path': ..., 'target':
//      _targetArg(target)}`) is constructed exactly ONCE in the source,
//      before the `if (!Platform.isAndroid)` branch — both branches then
//      invoke `platform.invokeMethod('setWallpaper', args)` with that same
//      `args` value. So the `target` argument mapping exercised dynamically
//      below for the iOS-shaped branch is, by construction, identical to
//      what the Android branch would send for the same `target` — there is
//      no platform-conditional code path that could make the argument
//      mapping differ between them. The source-pinning group below
//      confirms this structural guarantee directly (mirroring the
//      `pageSource`/source-pinning technique already used in
//      `wallpaper_service_preservation_test.dart`'s sub-case 2d group and
//      `ringtone_settings_page_test.dart`'s preservation groups).
//   2. The Android branch's `appliedDirectly: true` outcome is likewise
//      pinned via source text: the `else` (Android) branch unconditionally
//      sets `savedToPhotos = false;`, and the final
//      `WallpaperSetOutcome(appliedDirectly: !savedToPhotos, savedToPhotos:
//      savedToPhotos)` construction means `savedToPhotos == false` always
//      implies `appliedDirectly == true`. Both facts are confirmed by
//      reading the fixed source text below rather than by executing the
//      Android branch directly (which this host cannot do).
//
// Sub-case 1e in `wallpaper_service_test.dart` (task 7.6) already covers
// `PhotosPermissionDeniedException` being thrown on a
// `PHOTOS_PERMISSION_DENIED` `PlatformException` end-to-end — that
// scenario is deliberately NOT duplicated here.
//
// _Requirements: 2.5, 2.6, 3.4, 3.6, 3.7_
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
// See `wallpaper_service_preservation_test.dart` / `app_icon_button_
// property_test.dart` for why `glados`'s generator is invoked directly in
// a seeded loop below (via `glados.any`) rather than through
// `Glados(...).test()` — this test already needs its own single
// `tester.runAsync`/`HttpOverrides.runZoned` scope, which a separate
// `Glados(...).test()` wrapper can't share.
import 'package:glados/glados.dart' as glados;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spiritual_app/core/services/wallpaper_service.dart';

/// Reference model of `WallpaperService`'s private `_targetArg` mapping,
/// kept in sync with the source text by the source-pinning group below.
String _expectedTargetArg(WallpaperTarget target) {
  switch (target) {
    case WallpaperTarget.lockScreen:
      return 'lock';
    case WallpaperTarget.homeScreen:
      return 'home';
    case WallpaperTarget.both:
      return 'both';
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const pathProviderChannel =
      MethodChannel('plugins.flutter.io/path_provider');
  const wallpaperChannel = MethodChannel('app.sivakundalini.org/wallpaper');

  testWidgets(
      '7.8: setWallpaperByIndex maps every WallpaperTarget to the correct '
      "channel 'target' argument and reports the iOS-shaped outcome "
      '(savedToPhotos: true, appliedDirectly: false) on success, for a '
      'fixed index/image — exhaustively over all 3 target values, '
      'including randomly generated ones (Properties 5, 6)',
      (tester) async {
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
        capturedArgs.add(Map<Object?, Object?>.from(call.arguments as Map));
        return true;
      },
    );
    addTearDown(() => binding.defaultBinaryMessenger
        .setMockMethodCallHandler(wallpaperChannel, null));

    await tester.runAsync(() async {
      final fakeImageBytes = <int>[0xFF, 0xD8, 0xFF, 0xD9];
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) {
        request.response.statusCode = 200;
        request.response.headers.contentType = ContentType('image', 'jpeg');
        request.response.add(fakeImageBytes);
        request.response.close();
      });
      addTearDown(() => server.close(force: true));

      // A single wallpaper at index 0 is all this group needs — every call
      // below uses the same index, so the downloaded-image/CDN-cache path
      // (same server, same cached URL, same resulting temp-file path) stays
      // constant throughout, isolating `target` as the only varying input.
      final fakeWallpaperUrl =
          'http://127.0.0.1:${server.port}/fake-wallpaper.jpg';
      SharedPreferences.setMockInitialValues({
        'wallpaper_cached_urls': '["$fakeWallpaperUrl"]',
        'wallpaper_list_fetched_at': DateTime.now().toIso8601String(),
      });

      final previousGlobalOverride = HttpOverrides.current;
      HttpOverrides.global = null;
      final realHttpClient = HttpClient();
      HttpOverrides.global = previousGlobalOverride;

      await HttpOverrides.runZoned(
        () async {
          // --- Unit test: each WallpaperTarget maps to the right arg ----
          final seenPaths = <String>{};
          for (final target in WallpaperTarget.values) {
            capturedArgs.clear();
            final outcome =
                await WallpaperService().setWallpaperByIndex(0, target: target);

            expect(capturedArgs, hasLength(1));
            final args = capturedArgs.single;
            expect(args.keys.toSet(), {'path', 'target'});
            expect(
              args['target'],
              _expectedTargetArg(target),
              reason: 'WallpaperTarget.$target should map to the native '
                  "channel argument '${_expectedTargetArg(target)}' — "
                  'observed args were: $args',
            );
            seenPaths.add(args['path'] as String);

            // --- Unit test: outcome flags on success (iOS-shaped branch) -
            // This host's Platform.isAndroid is always false (see file
            // header) — see the source-pinning group below for how the
            // Android branch's appliedDirectly:true is confirmed instead.
            expect(outcome.savedToPhotos, isTrue,
                reason: 'On the iOS-shaped branch, a successful '
                    'setWallpaperByIndex should report savedToPhotos: true');
            expect(outcome.appliedDirectly, isFalse,
                reason: 'On the iOS-shaped branch, a successful '
                    'setWallpaperByIndex should report appliedDirectly: '
                    'false (savedToPhotos and appliedDirectly are always '
                    'opposite outcomes)');
          }
          // Same index/image every time -> the downloaded file path never
          // changes, regardless of which target was requested.
          expect(seenPaths, hasLength(1),
              reason: 'The downloaded-image/CDN-cache path should stay '
                  'constant across different WallpaperTarget values for '
                  'the same index — observed distinct paths: $seenPaths');

          // --- Property-based test: random WallpaperTarget values -------
          // Covers all 3 enum values (and repeats/order) via a seeded
          // random choice, exactly mirroring the generator-invoked-
          // directly-in-a-loop pattern already used for sub-case 2b in
          // `wallpaper_service_preservation_test.dart`.
          final random = Random(42);
          final targetGenerator = glados.any.choose(WallpaperTarget.values);
          final generatedTargets = [
            for (var i = 0; i < 24; i++)
              targetGenerator(random, 10).value,
          ];
          // Sanity check the generator actually exercises all 3 values
          // across this run, rather than degenerating to a single one.
          expect(generatedTargets.toSet(), WallpaperTarget.values.toSet());

          for (final target in generatedTargets) {
            capturedArgs.clear();
            final outcome =
                await WallpaperService().setWallpaperByIndex(0, target: target);

            final args = capturedArgs.single;
            expect(
              args['target'],
              _expectedTargetArg(target),
              reason: 'Generated WallpaperTarget.$target should map to '
                  "'${_expectedTargetArg(target)}' — observed args were: "
                  '$args',
            );
            // The path must still match the single constant path recorded
            // above — the CDN/cache path is unaffected by which target is
            // requested.
            expect(args['path'], seenPaths.single);
            // The outcome flags stay constant across every generated
            // target, varying only with the (fixed, on this host) platform
            // branch — never with `target`.
            expect(outcome.savedToPhotos, isTrue);
            expect(outcome.appliedDirectly, isFalse);
          }
        },
        createHttpClient: (SecurityContext? context) => realHttpClient,
      );
    });
  });

  // Static source-pinning (see this file's header for why): confirms the
  // structural guarantees that let the dynamic coverage above stand in for
  // the Android branch too, without this host ever being able to set
  // Platform.isAndroid to true.
  group('Source-pinning: Android-branch argument/outcome guarantees '
      '(Properties 5, 6)', () {
    late String serviceSource;
    setUpAll(() {
      serviceSource = File(
        'lib/core/services/wallpaper_service.dart',
      ).readAsStringSync();
    });

    test(
        'the channel argument map (including the target mapping) is built '
        'once and reused by BOTH the Android and iOS-shaped branches — '
        "the 'target' argument can never differ by platform for the same "
        'WallpaperTarget', () {
      final occurrences = RegExp(
        r"platform\.invokeMethod\('setWallpaper', args\)",
      ).allMatches(serviceSource).length;
      expect(occurrences, 2,
          reason: 'Expected exactly one invocation in the Android branch '
              'and one in the iOS-shaded branch, both passing the same '
              "single 'args' map built earlier in setWallpaperByIndex — "
              'found $occurrences occurrence(s) instead');
      expect(
        serviceSource,
        contains(
          "final args = {\n        'path': file.path,\n        'target': _targetArg(target),\n      };",
        ),
      );
    });

    test(
        'the Android (else) branch unconditionally sets savedToPhotos = '
        'false, which — via the WallpaperSetOutcome(appliedDirectly: '
        '!savedToPhotos, ...) construction — guarantees appliedDirectly: '
        'true on the Android branch', () {
      expect(
        serviceSource,
        contains(
          'result = await platform.invokeMethod(\'setWallpaper\', args) == true;\n        savedToPhotos = false;',
        ),
        reason: 'The Android (else) branch should set savedToPhotos = '
            'false unconditionally on a successful native call',
      );
      expect(
        serviceSource,
        contains(
          'return WallpaperSetOutcome(\n          appliedDirectly: !savedToPhotos,\n          savedToPhotos: savedToPhotos,\n        );',
        ),
        reason: 'appliedDirectly should be derived as the logical negation '
            'of savedToPhotos, so savedToPhotos: false (Android) always '
            'implies appliedDirectly: true',
      );
    });

    test('the WallpaperTarget -> channel-argument mapping is unchanged', () {
      expect(serviceSource, contains('enum WallpaperTarget { lockScreen, homeScreen, both }'));
      expect(serviceSource, contains("case WallpaperTarget.lockScreen:\n        return 'lock';"));
      expect(serviceSource, contains("case WallpaperTarget.homeScreen:\n        return 'home';"));
      expect(serviceSource, contains("case WallpaperTarget.both:\n        return 'both';"));
    });
  });
}
