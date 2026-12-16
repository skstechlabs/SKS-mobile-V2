// Property test for Property 12 (task 21.5).
//
// **Property 12: Text layout stays clip-free across the full supported
// text-scale range**
// **Validates: Requirements 7.3, 7.5, 13.4**
//
// Task 21.4 fixed 3 overflow bugs found by manually checking
// `MainScaffold`, `HomePage`, and `RingtoneSettingsPage` at 4 fixed sample
// points (0.85x, 1.0x, 1.5x, 2.0x) — see the "text scaling: no overflow
// across the supported range" group added to each of
// `main_scaffold_test.dart`, `home_page_test.dart`, and
// `ringtone_settings_page_test.dart`. Those 4 points are a plausible but
// finite sample of the *continuous* [0.85, 2.0] range Requirement 7.3/7.5
// actually promises, so a scale factor between two sample points (e.g.
// 1.73x) could in principle still overflow without any of those 4 fixed
// checks catching it.
//
// This file generalizes that fixed-sample-point coverage into an actual
// property test: `glados` (a real, resolved dev dependency since Phase 3 /
// task 16 — see `test/core/theme/design_tokens_contrast_property_test.dart`
// for the established house style) generates arbitrary text-scale factors
// across the full supported range, and every one of the same 3 screens is
// pumped at each generated scale and checked for a rendering exception.
//
// NOTE ON COMBINING `glados` WITH `WidgetTester`: `Glados(...).test(...)`
// registers a new `test()` with `package:test` when `main()` runs, which
// means its body never has access to a `WidgetTester` — that type is only
// ever constructed internally by `flutter_test`'s own `testWidgets()`
// (via a private constructor), and `test()` calls cannot be nested inside
// an already-running test. So instead, each screen below is wrapped in a
// single `testWidgets`, and `glados`'s `any.supportedTextScale` generator
// (defined below) is invoked directly, in a seeded loop, to produce the
// arbitrary scale factors pumped against that one `WidgetTester` — the
// same "seeded, repeatable loop" shape already used by
// `test/core/icons/icon_size_clamping_property_test.dart`, except the
// values themselves now come from a real `glados` `Generator` instead of
// a hand-rolled `dart:math` call.
//
// WHAT THE layout-overflow-text-scaling TASK ADDED, AND WHY: the three
// screens above were the only ones this property covered, so every
// content screen the user actually reported — the quote/verse boxes on
// Kalpataru, Kundalini, the chakra screens — was outside the property's
// reach. The `_addedScreens` table below extends the same generated
// [0.85, 2.0] sweep to `KalpataruPage`, `KundaliniSciencePage`,
// `ChakraLandingPage`, `ChakraDetailPage`, `GuruJourneyPage`,
// `EventsPage`, `LearningsPage`, `AllSongsPage` and `LoginScreen`. Those
// screens load `AppImage.network` images, so they need the same
// `path_provider` `MethodChannel` mock + `sqfliteFfiInit` setup
// `test/features/kundalini_science/kundalini_science_page_test.dart`
// installs; they also carry repeating animation controllers, un-cancelled
// `Future.delayed`s and in-flight API calls, so each case pumps a bounded
// amount of fake time instead of `pumpAndSettle`, and unmounts before
// asserting so a failing case still cleans its timers up.
//
// NOTE: these screens are pumped at their FIRST slide only. Driving a
// `PageView` through its later slides needs a drag per slide, which lives
// in each screen's own test file (see
// `test/features/kalpataru/kalpataru_page_test.dart` and siblings).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
// `glados` re-exports the whole of `package:test`, which collides with the
// leak-tracking-aware `group`/`expect`/`setUp`/`tearDown`/`test` that
// `flutter_test` defines (see
// `test/core/theme/theme_preference_persistence_property_test.dart` for the
// same issue). This file needs `flutter_test`'s versions (plus
// `testWidgets`, which only `flutter_test` defines), so the colliding
// names are hidden here — `setUpAll`/`tearDownAll` among them, for the
// `path_provider`/`sqflite` block the added screens need; `Any`/
// `Generator`/`any` and the `doubleInRange`/`choose`/`either` extension
// methods used below all come through fine.
import 'package:glados/glados.dart'
    hide group, expect, setUp, setUpAll, tearDown, tearDownAll, test;
import 'package:go_router/go_router.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:spiritual_app/core/icons/app_icon_registry_init.dart';
import 'package:spiritual_app/core/icons/icon_registry.dart';
import 'package:spiritual_app/core/widgets/main_scaffold.dart';
import 'package:spiritual_app/features/auth/login_screen.dart';
import 'package:spiritual_app/features/chakras/chakra_detail_page.dart';
import 'package:spiritual_app/features/chakras/chakra_landing_page.dart';
import 'package:spiritual_app/features/events/events_page.dart';
import 'package:spiritual_app/features/guru_journey/guru_journey_page.dart';
import 'package:spiritual_app/features/home/home_page.dart';
import 'package:spiritual_app/features/kalpataru/kalpataru_page.dart';
import 'package:spiritual_app/features/kundalini_science/kundalini_science_page.dart';
import 'package:spiritual_app/features/learnings/learnings_page.dart';
import 'package:spiritual_app/features/settings/ringtone_settings_page.dart';
import 'package:spiritual_app/features/songs/all_songs_page.dart';

/// Requirement 7.3's supported device text-scale range.
const double _minSupportedTextScale = 0.85;
const double _maxSupportedTextScale = 2.0;

/// How many arbitrary scale factors to try per screen. Kept well above the
/// 4 fixed sample points task 21.4 checked, while staying small enough
/// that pumping 3 full-screen widget trees per iteration (some of which,
/// like `HomePage`, carry real animation controllers/timers) finishes in
/// reasonable time.
const int _iterationsPerScreen = 25;

extension on Any {
  /// Generates an arbitrary device text-scale factor across Requirement
  /// 7.3's full supported range. Combines `glados`'s built-in
  /// `doubleInRange` (continuous coverage of the interior of the range)
  /// with an explicit `choose` of the two boundary values — `doubleInRange`
  /// treats its `max` as exclusive, so without this, 2.0x itself (an
  /// explicitly named boundary in Requirement 7.3/7.5) would never be
  /// generated on its own.
  Generator<double> get supportedTextScale => either(
        choose(<double>[_minSupportedTextScale, _maxSupportedTextScale]),
        doubleInRange(_minSupportedTextScale, _maxSupportedTextScale),
      );
}

/// The screens the layout-overflow-text-scaling task added to this
/// property, keyed by the name the generated test descriptions use. Each
/// is pumped at its first slide across the same generated scale range as
/// the three screens above.
final Map<String, Widget Function()> _addedScreens =
    <String, Widget Function()>{
  'KalpataruPage': () => const KalpataruPage(),
  'KundaliniSciencePage': () => const KundaliniSciencePage(),
  'ChakraLandingPage': () => const ChakraLandingPage(),
  'ChakraDetailPage': () => const ChakraDetailPage(),
  'GuruJourneyPage': () => const GuruJourneyPage(),
  'EventsPage': () => const EventsPage(),
  'LearningsPage': () => const LearningsPage(),
  'AllSongsPage': () => const AllSongsPage(),
  'LoginScreen': () => const LoginScreen(),
};

/// Draws [_iterationsPerScreen] arbitrary text-scale factors from
/// `any.supportedTextScale`, using a fixed seed so a failure is
/// reproducible across runs (mirrors `glados`'s own default seeded
/// `Random(42)` in `ExploreConfig`).
List<double> _generateScaleFactors() {
  final random = Random(42);
  final generator = any.supportedTextScale;
  return [
    for (var i = 0; i < _iterationsPerScreen; i++) generator(random, 10).value,
  ];
}

void main() {
  group(
      'Property 12 (Requirements 7.3, 7.5, 13.4): MainScaffold renders '
      'without overflow at arbitrary supported text-scale factors', () {
    Widget buildApp() {
      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => const MainScaffold(
              currentIndex: 0,
              child: SizedBox.shrink(),
            ),
          ),
        ],
      );
      return MaterialApp.router(routerConfig: router);
    }

    for (final scale in _generateScaleFactors()) {
      testWidgets('renders with no overflow at ${scale}x text scale',
          (tester) async {
        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: buildApp(),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull,
            reason: 'MainScaffold overflowed at ${scale}x text scale');
      });
    }
  });

  group(
      'Property 12 (Requirements 7.3, 7.5, 13.4): HomePage renders without '
      'overflow at arbitrary supported text-scale factors', () {
    Widget buildApp() {
      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => const HomePage(),
          ),
        ],
      );
      return MaterialApp.router(routerConfig: router);
    }

    for (final scale in _generateScaleFactors()) {
      testWidgets('renders with no overflow at ${scale}x text scale',
          (tester) async {
        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: buildApp(),
          ),
        );
        // HomePage drives a repeating glow AnimationController and a
        // quote-rotation Timer.periodic, so pumpAndSettle would never
        // settle — matches home_page_test.dart's own pumpHomePage helper.
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }

        expect(tester.takeException(), isNull,
            reason: 'HomePage overflowed at ${scale}x text scale');

        // Unmount so HomePage's dispose() (and its AnimationController/
        // Timer cleanup) runs before the next iteration's pumpWidget.
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  });

  group(
      'Property 12 (Requirements 7.3, 7.5, 13.4): RingtoneSettingsPage '
      'renders without overflow at arbitrary supported text-scale factors',
      () {
    // `AppIcon` resolves through `IconRegistry.instance`, which only has
    // real entries once `initializeAppIconRegistry` has run (normally done
    // once in `main()`); widget tests don't go through `main()`, so this
    // needs setting up explicitly, same as ringtone_settings_page_test.dart.
    final originalRegistry = IconRegistry.instance;
    setUp(() => IconRegistry.instance = IconRegistry.withEntries(appIconRegistryEntries));
    tearDown(() => IconRegistry.instance = originalRegistry);

    Widget buildApp() {
      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => const RingtoneSettingsPage(),
          ),
        ],
      );
      return MaterialApp.router(routerConfig: router);
    }

    for (final scale in _generateScaleFactors()) {
      testWidgets('renders with no overflow at ${scale}x text scale',
          (tester) async {
        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: buildApp(),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull,
            reason: 'RingtoneSettingsPage overflowed at ${scale}x text scale');
      });
    }
  });

  // ── The content screens the user reported ──────────────────────────────
  //
  // `AppImage.network` goes through `flutter_cache_manager`, which opens a
  // sqflite cache in a `path_provider` directory; without these two mocks
  // every one of the screens below throws on its first image instead of
  // laying its text out. Same block as
  // `test/features/kundalini_science/kundalini_science_page_test.dart`.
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

  for (final MapEntry<String, Widget Function()> screen
      in _addedScreens.entries) {
    group(
        'Property 12 (Requirements 7.3, 7.5, 13.4): ${screen.key} renders '
        'without overflow at arbitrary supported text-scale factors', () {
      Widget buildApp() {
        final router = GoRouter(
          initialLocation: '/',
          routes: [
            GoRoute(
              path: '/',
              builder: (context, state) => screen.value(),
            ),
          ],
        );
        return MaterialApp.router(routerConfig: router);
      }

      for (final scale in _generateScaleFactors()) {
        testWidgets('renders with no overflow at ${scale}x text scale',
            (tester) async {
          // A 390x844lp viewport — an iPhone-14-Pro-class phone, the
          // narrowest shape these screens have to hold their quote boxes
          // in. The default 800x600 test window is wider than any phone
          // and hides exactly the horizontal overflow this property is
          // looking for.
          tester.view.physicalSize = const Size(390, 844);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          await tester.pumpWidget(
            MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(scale)),
              child: buildApp(),
            ),
          );
          // Bounded, not `pumpAndSettle`: these screens drive repeating
          // animation controllers that never settle. 6 seconds of fake
          // time also clears the slide pages' un-cancelled 5-second
          // swipe-hint `Future.delayed`.
          await tester.pump(const Duration(seconds: 6));

          // Read the exception BEFORE unmounting, then always unmount, so
          // a failing case still disposes its controllers and timers and
          // cannot cascade into the next one.
          final dynamic exception = tester.takeException();
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(seconds: 6));

          expect(exception, isNull,
              reason: '${screen.key} overflowed at ${scale}x text scale');
        });
      }
    });
  }
}
