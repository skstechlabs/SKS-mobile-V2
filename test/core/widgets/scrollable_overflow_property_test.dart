// Property test for Property 25 (task 30.7).
//
// **Property 25: Content taller than the viewport always becomes
// scrollable**
// **Validates: Requirements 12.5**
//
// Task 30.1's responsive-layout audit (Property 23, see
// `responsive_layout_property_test.dart`) already fixed overflow bugs on
// several screens by introducing/confirming `Expanded(child:
// SingleChildScrollView(...))` wrapping so long content doesn't clip when
// the viewport is narrow. Requirement 12.5 makes a stronger, independent
// promise specifically about *height*: whenever a screen's content is
// taller than the viewport, that content must be wrapped in a scrollable
// container rather than clipped — for any positive amount by which the
// content exceeds the viewport, not just at a couple of fixed sample
// heights.
//
// This file generalizes that promise into an actual property test:
// `glados` generates arbitrary viewport heights across a range chosen to
// be shorter than these screens' real content height (forcing their
// content to overflow the viewport) while still tall enough to fit each
// screen's own fixed (non-scrolling) chrome — app bars, header rows, and
// bottom action bars — so the test strictly exercises Requirement 12.5's
// "scrollable, not clipped" promise rather than tripping over an unrelated
// fixed-chrome overflow. A representative subset of the screens
// `responsive_layout_property_test.dart` already covers is pumped at each
// generated height and checked for (a) no rendering exception and (b) a
// `Scrollable` ancestor actually present in the tree.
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

import 'package:spiritual_app/features/auth/enhanced_profile_setup_screen.dart';
import 'package:spiritual_app/features/auth/login_screen.dart';
import 'package:spiritual_app/features/home/home_page.dart';

/// Fixed viewport width used for every generated height below. Height is
/// the dimension under test here (mirrors
/// `responsive_layout_property_test.dart` fixing height while varying
/// width); 390lp sits inside Requirement 12.1's 360–480lp phone range,
/// where these screens' fixed chrome (app bars, header rows, bottom
/// action bars) is narrowest/tallest, so it's the width least likely to
/// mask a scrolling gap.
const double _viewportWidth = 390;

/// Lower bound of the generated viewport-height range: short enough that
/// every one of this file's screens has substantially more content than
/// fits, but tall enough to fit each screen's own fixed (non-scrolling)
/// chrome (the tallest of which — `EnhancedProfileSetupScreen`'s app bar +
/// step-progress row + bottom action bar — is comfortably under 260lp) so
/// a failure here is attributable to a missing/broken scrollable wrapper
/// rather than that unrelated fixed-chrome overflow.
const double _minViewportHeight = 300;

/// Upper bound of the generated viewport-height range: still well short
/// of any of these screens' real content height (each one stacks a logo
/// image, several form fields/sections, and action buttons, comfortably
/// exceeding 650lp), so content overflowing the viewport — and therefore
/// needing to scroll per Requirement 12.5 — holds across the whole range.
const double _maxViewportHeight = 650;

/// How many arbitrary heights to try per screen. Kept well above a
/// couple of fixed sample points while staying small enough that pumping
/// 3 full-screen widget trees per iteration finishes in reasonable time.
const int _iterationsPerScreen = 18;

extension on Any {
  /// Generates an arbitrary viewport height across the range above.
  /// Combines `glados`'s built-in `doubleInRange` (continuous coverage of
  /// the interior of the range) with an explicit `choose` of the two
  /// boundary values — `doubleInRange` treats its `max` as exclusive, so
  /// without this, [_maxViewportHeight] itself would never be generated
  /// on its own.
  Generator<double> get shortViewportHeight => either(
        choose(<double>[_minViewportHeight, _maxViewportHeight]),
        doubleInRange(_minViewportHeight, _maxViewportHeight + 1),
      );
}

/// Draws [_iterationsPerScreen] arbitrary heights from
/// `any.shortViewportHeight`, using a fixed seed so a failure is
/// reproducible across runs (mirrors `glados`'s own default seeded
/// `Random(42)` in `ExploreConfig`).
List<double> _generateHeights() {
  final random = Random(42);
  final generator = any.shortViewportHeight;
  return [
    for (var i = 0; i < _iterationsPerScreen; i++) generator(random, 10).value,
  ];
}

/// Shared assertion for every screen below: at a viewport shorter than
/// the screen's content, rendering must not throw (no clipped/overflowed
/// `RenderFlex`), and the content must actually be reachable through a
/// `Scrollable` ancestor rather than merely not-crashing while still
/// being inaccessible.
void _expectScrollableAndNoOverflow(WidgetTester tester, String screenName,
    double height) {
  expect(tester.takeException(), isNull,
      reason: '$screenName overflowed at ${height}lp viewport height');
  expect(find.byType(Scrollable), findsWidgets,
      reason: '$screenName had no Scrollable ancestor at ${height}lp '
          'viewport height, so its content taller than the viewport '
          'could not be reached (Requirement 12.5)');
}

void main() {
  group(
      'Property 25 (Requirement 12.5): HomePage content stays scrollable '
      'and clip-free at arbitrary short viewport heights', () {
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

    for (final height in _generateHeights()) {
      testWidgets('stays scrollable and clip-free at ${height}lp height',
          (tester) async {
        tester.view.physicalSize = Size(_viewportWidth, height);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(buildApp());
        // HomePage drives a repeating glow AnimationController and a
        // quote-rotation Timer.periodic, so pumpAndSettle would never
        // settle — matches home_page_test.dart's own pumpHomePage helper.
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }

        _expectScrollableAndNoOverflow(tester, 'HomePage', height);

        // Unmount so HomePage's dispose() (and its AnimationController/
        // Timer cleanup) runs before the next iteration's pumpWidget.
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  });

  group(
      'Property 25 (Requirement 12.5): LoginScreen content stays '
      'scrollable and clip-free at arbitrary short viewport heights', () {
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

    for (final height in _generateHeights()) {
      testWidgets('stays scrollable and clip-free at ${height}lp height',
          (tester) async {
        tester.view.physicalSize = Size(_viewportWidth, height);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(buildApp());
        await tester.pumpAndSettle();

        _expectScrollableAndNoOverflow(tester, 'LoginScreen', height);
      });
    }
  });

  group(
      'Property 25 (Requirement 12.5): EnhancedProfileSetupScreen content '
      'stays scrollable and clip-free at arbitrary short viewport heights',
      () {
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

    for (final height in _generateHeights()) {
      testWidgets('stays scrollable and clip-free at ${height}lp height',
          (tester) async {
        tester.view.physicalSize = Size(_viewportWidth, height);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(buildApp());
        await tester.pumpAndSettle();

        _expectScrollableAndNoOverflow(
            tester, 'EnhancedProfileSetupScreen', height);
      });
    }
  });
}
