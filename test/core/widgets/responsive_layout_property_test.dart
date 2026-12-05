// Property test for Property 23 (task 30.2).
//
// **Property 23: No clipped or overlapping elements across the supported
// width ranges**
// **Validates: Requirements 12.1**
//
// Task 30.1 fixed overflow bugs found by manually checking 12 screens at 6
// fixed sample widths (360/390/480/600/900/1280lp) — see the "responsive
// layout: no overflow ... across the supported width ranges (Requirement
// 12.1)" group added to each of `main_scaffold_test.dart`,
// `home_page_test.dart`, `login_screen_test.dart`, and
// `enhanced_profile_setup_screen_test.dart` (among others). Those 6 points
// are a plausible but finite sample of the *continuous* 360–480lp phone /
// 600–1280lp tablet ranges Requirement 12.1 actually promises, so a width
// between two sample points (e.g. 742lp) could in principle still overflow
// without any of those 6 fixed checks catching it.
//
// This file generalizes that fixed-sample-point coverage into an actual
// property test: `glados` generates arbitrary widths continuously across
// both the phone and tablet ranges, and a representative subset of the 12
// screens task 30.1 covered is pumped at each generated width and checked
// for a rendering exception.
//
// NOTE ON COMBINING `glados` WITH `WidgetTester`: see
// `test/core/widgets/text_scaling_property_test.dart` for why each screen
// below is wrapped in a single `testWidgets`, with `glados`'s generator
// invoked directly in a seeded loop rather than through `Glados(...).test()`.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
// See `text_scaling_property_test.dart` for why the colliding
// `group`/`expect`/`setUp`/`tearDown`/`test` names are hidden here in favor
// of `flutter_test`'s versions (plus `testWidgets`, which only
// `flutter_test` defines); `Any`/`Generator`/`any` and the
// `doubleInRange`/`choose`/`either` extension methods used below all come
// through fine.
import 'package:glados/glados.dart' hide group, expect, setUp, tearDown, test;
import 'package:go_router/go_router.dart';

import 'package:spiritual_app/core/widgets/main_scaffold.dart';
import 'package:spiritual_app/features/auth/enhanced_profile_setup_screen.dart';
import 'package:spiritual_app/features/auth/login_screen.dart';
import 'package:spiritual_app/features/home/home_page.dart';

/// Requirement 12.1's supported device-width ranges: 360–480lp for phones,
/// 600–1280lp for tablets.
const double _minPhoneWidth = 360;
const double _maxPhoneWidth = 480;
const double _minTabletWidth = 600;
const double _maxTabletWidth = 1280;

/// How many arbitrary widths to try per screen. Kept well above task
/// 30.1's 6 fixed sample points, while staying small enough that pumping
/// 4 full-screen widget trees per iteration finishes in reasonable time.
const int _iterationsPerScreen = 18;

extension on Any {
  /// Generates an arbitrary device width across Requirement 12.1's full
  /// supported range, covering both the phone and tablet sub-ranges.
  /// Combines `glados`'s built-in `doubleInRange` (continuous coverage of
  /// the interior of each sub-range) with an explicit `choose` of all 4
  /// boundary values — `doubleInRange` treats its `max` as exclusive, so
  /// without this, 480lp and 1280lp themselves (explicitly named
  /// boundaries in Requirement 12.1) would never be generated on their
  /// own, and the gap between the two ranges (480–600lp) would never be
  /// sampled near either edge without it either.
  Generator<double> get supportedWidth => either(
        choose(<double>[
          _minPhoneWidth,
          _maxPhoneWidth,
          _minTabletWidth,
          _maxTabletWidth,
        ]),
        either(
          doubleInRange(_minPhoneWidth, _maxPhoneWidth + 1),
          doubleInRange(_minTabletWidth, _maxTabletWidth + 1),
        ),
      );
}

/// Draws [_iterationsPerScreen] arbitrary widths from `any.supportedWidth`,
/// using a fixed seed so a failure is reproducible across runs (mirrors
/// `glados`'s own default seeded `Random(42)` in `ExploreConfig`).
List<double> _generateWidths() {
  final random = Random(42);
  final generator = any.supportedWidth;
  return [
    for (var i = 0; i < _iterationsPerScreen; i++) generator(random, 10).value,
  ];
}

void main() {
  group(
      'Property 23 (Requirement 12.1): MainScaffold renders without '
      'overflow at arbitrary supported widths', () {
    // Mirrors text_scaling_property_test.dart's minimal MainScaffold
    // harness: only the '/' route is needed since these tests never
    // trigger navigation.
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

    for (final width in _generateWidths()) {
      testWidgets('renders with no overflow at ${width}lp width',
          (tester) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(buildApp());
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull,
            reason: 'MainScaffold overflowed at ${width}lp width');
      });
    }
  });

  group(
      'Property 23 (Requirement 12.1): HomePage renders without overflow '
      'at arbitrary supported widths', () {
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

    for (final width in _generateWidths()) {
      testWidgets('renders with no overflow at ${width}lp width',
          (tester) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(buildApp());
        // HomePage drives a repeating glow AnimationController and a
        // quote-rotation Timer.periodic, so pumpAndSettle would never
        // settle — matches home_page_test.dart's own pumpHomePage helper.
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }

        expect(tester.takeException(), isNull,
            reason: 'HomePage overflowed at ${width}lp width');

        // Unmount so HomePage's dispose() (and its AnimationController/
        // Timer cleanup) runs before the next iteration's pumpWidget.
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  });

  group(
      'Property 23 (Requirement 12.1): LoginScreen renders without '
      'overflow at arbitrary supported widths', () {
    Widget buildApp() {
      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => const LoginScreen(),
          ),
        ],
      );
      return MaterialApp.router(routerConfig: router);
    }

    for (final width in _generateWidths()) {
      testWidgets('renders with no overflow at ${width}lp width',
          (tester) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(buildApp());
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull,
            reason: 'LoginScreen overflowed at ${width}lp width');
      });
    }
  });

  group(
      'Property 23 (Requirement 12.1): EnhancedProfileSetupScreen renders '
      'without overflow at arbitrary supported widths', () {
    Widget buildApp() {
      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => const EnhancedProfileSetupScreen(),
          ),
        ],
      );
      return MaterialApp.router(routerConfig: router);
    }

    for (final width in _generateWidths()) {
      testWidgets('renders with no overflow at ${width}lp width',
          (tester) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(buildApp());
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull,
            reason:
                'EnhancedProfileSetupScreen overflowed at ${width}lp width');
      });
    }
  });
}
