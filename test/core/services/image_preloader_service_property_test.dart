// Property test for task 33.7 ("Write property test for request
// consolidation"), covering task 33.6's fix to
// `lib/core/services/image_preloader_service.dart`'s
// `ImagePreloaderService.preloadCriticalImages`.
//
// Property 31: Duplicate same-data requests within one screen lifecycle
// always consolidate to exactly one, returning unchanged data.
// **Validates: Requirements 15.10, 15.11**
//
// Task 33.6 closed a race between `HomePage.initState()`'s
// `addPostFrameCallback` and its `didChangeDependencies()` fallback, both of
// which can call `preloadCriticalImages` for the same images within one
// screen lifecycle. `_isPreloaded` alone only guards calls made AFTER a
// previous call finished; it does nothing for two calls that overlap in
// time. The fix adds an in-flight guard (`_preloadInProgress`) so an
// overlapping call awaits the SAME `Future` rather than starting a second
// round of preload requests.
//
// `home_page_test.dart` and the rest of the suite only verify this
// indirectly (no crash/duplicate-call regression from the two real call
// sites). This file isolates the property directly against
// `ImagePreloaderService`, generalizing beyond "exactly 2 overlapping
// calls" to an arbitrary number.
//
// HOW CONSOLIDATION IS OBSERVED: `_preloadCriticalImagesOnce` (the method
// that actually issues the per-image preload requests) is private, and the
// requests themselves go through `precacheImage`/`CachedNetworkImageProvider`
// — there is no production seam to count real network calls without
// standing up a fake `HttpOverrides`/HTTP-client double for
// `flutter_cache_manager`'s internals, which would test an implementation
// detail several layers removed from this property. Instead, a minimal,
// test-only counter (`debugPreloadRoundsStarted`, `@visibleForTesting`) was
// added to `ImagePreloaderService`, incremented exactly once per actual
// preload round (i.e. every time `preloadCriticalImages` decides to start
// new work rather than return early or consolidate onto an in-flight
// `Future`). This is the least invasive hook: it changes no production
// behavior, only adds an observation point. "Exactly one round started"
// is a strictly stronger, more direct statement of consolidation than
// counting underlying network calls would be, since it is immune to
// per-image request-count changes unrelated to this property.
//
// NOTE ON COMBINING `glados` WITH `WidgetTester`: as in
// `test/core/widgets/state/retry_behavior_property_test.dart` and
// `test/core/widgets/text_scaling_property_test.dart`, `Glados(...).test()`
// registers a bare `package:test` `test()`, which never has access to a
// `WidgetTester` — only `flutter_test`'s own `testWidgets()` can construct
// one (a live `BuildContext` is needed here to call
// `preloadCriticalImages`). So this file follows that same established
// house pattern: a fixed number of generated call-counts are drawn up
// front from a seeded `Random(42)` (reproducible across runs, matching
// `glados`'s own default seed), and each generated count becomes its own
// `testWidgets`.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
// `glados` re-exports the whole of `package:test`, which collides with the
// leak-tracking-aware `group`/`expect`/`setUp`/`tearDown`/`test` that
// `flutter_test` defines (see `retry_behavior_property_test.dart` and
// others for the same issue). This file needs `flutter_test`'s versions
// (plus `testWidgets`, which only `flutter_test` defines), so the
// colliding names are hidden here; `Any`/`Generator`/`any`/`Random` and
// the `intInRange` generator API used below all come through fine.
import 'package:glados/glados.dart'
    hide
        group,
        expect,
        expectLater,
        setUp,
        setUpAll,
        tearDown,
        tearDownAll,
        test;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:spiritual_app/core/services/image_preloader_service.dart';

/// The smallest and largest number of overlapping
/// `preloadCriticalImages` calls this property explores. The lower bound
/// is 2 — a single call trivially "consolidates to one" with nothing to
/// prove — mirroring the real-world race between `HomePage.initState()`'s
/// post-frame callback and `didChangeDependencies()`, generalized to more
/// call sites/re-entrant triggers than just those two.
const int _minConcurrentCalls = 2;
const int _maxConcurrentCalls = 6;

/// How many arbitrary call-counts to try. Kept small since each case pumps
/// a full widget tree and waits out real (fake) HTTP/file I/O via
/// `tester.runAsync`.
const int _iterationsCount = 5;

/// Draws [_iterationsCount] arbitrary call-counts in
/// `[_minConcurrentCalls, _maxConcurrentCalls]` from `any.intInRange`,
/// using a fixed seed so a failure is reproducible across runs (mirrors
/// `glados`'s own default seeded `Random(42)` in `ExploreConfig`, and the
/// same approach as `retry_behavior_property_test.dart`'s
/// `_generateCases`).
List<int> _generateCallCounts() {
  final random = Random(42);
  final generator = any.intInRange(_minConcurrentCalls, _maxConcurrentCalls + 1);
  return [
    for (var i = 0; i < _iterationsCount; i++) generator(random, 10).value,
  ];
}

void main() {
  // `ImagePreloaderService`'s preload path resolves images through
  // `cached_network_image`/`SksCacheManager`, which asks `path_provider`
  // for a storage directory and persists cache metadata via `sqflite` —
  // neither has a real platform plugin in a widget test. Mocked the same
  // way as `test/core/widgets/app_image_test.dart` (which exercises the
  // same cache manager via `AppImage.network`).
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

  group(
    'Property 31 (Requirements 15.10, 15.11): duplicate same-data '
    'preload requests within one screen lifecycle consolidate to exactly '
    'one, returning unchanged data',
    () {
      for (final callCount in _generateCallCounts()) {
        testWidgets(
            'case: $callCount overlapping preloadCriticalImages() calls '
            'consolidate to exactly one preload round',
            (tester) async {
          final service = ImagePreloaderService();
          service.reset();
          addTearDown(service.reset);

          // There is no real network in this test, so every per-image
          // `precacheImage` call inside `_preloadImage` fails (the fake
          // HTTP response the test binding returns is a non-200 status —
          // see `app_image_test.dart`'s comment on the same mechanism).
          // `precacheImage`'s own doc comment guarantees its returned
          // Future "will not complete with error, even if precaching
          // failed" — it instead reports the failure once via
          // `FlutterError.reportError` (library: 'image resource
          // service', `silent: true`). That silent flag is honored by
          // the real `FlutterError.presentError` in production, but the
          // test binding's own `FlutterError.onError` treats any reported
          // error as an unexpected test failure regardless of `silent`.
          // Since this property is about request CONSOLIDATION, not
          // about per-image network success, those expected failures are
          // filtered out here and restored after — unrelated errors still
          // fail the test as normal.
          final previousOnError = FlutterError.onError;
          FlutterError.onError = (details) {
            if (details.library == 'image resource service') return;
            previousOnError?.call(details);
          };
          addTearDown(() => FlutterError.onError = previousOnError);

          await tester.runAsync(() async {
            await tester.pumpWidget(
              const MaterialApp(home: Scaffold(body: SizedBox())),
            );
            final context = tester.element(find.byType(SizedBox));

            // Fire `callCount` calls in a tight loop, without awaiting in
            // between, to simulate near-simultaneous invocation from
            // multiple call sites within the same screen lifecycle.
            final futures = <Future<void>>[
              for (var i = 0; i < callCount; i++)
                service.preloadCriticalImages(context),
            ];

            await Future.wait(futures);

            // Exactly one actual preload round ran, no matter how many
            // overlapping calls were made (Requirement 15.10/15.11's
            // "consolidate ... to a single request per lifecycle").
            expect(
              service.debugPreloadRoundsStarted,
              1,
              reason: 'case: $callCount calls',
            );

            // The outcome is unchanged regardless of how many calls were
            // made: the same end state ($isPreloaded == true) is reached
            // as a single call would reach on its own (Requirement
            // 15.11's "without changing the data returned").
            expect(service.isPreloaded, isTrue, reason: 'case: $callCount calls');

            // Every one of the N returned Futures resolved to the same
            // outcome — from each caller's perspective, consolidation is
            // transparent: nobody's call fails or hangs because another
            // caller "won" the race.
            for (final future in futures) {
              await expectLater(future, completes);
            }
          });
        });
      }
    },
  );
}
