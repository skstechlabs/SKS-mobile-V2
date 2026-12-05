// Property test for Property 15 (task 29.7).
//
// **Property 15: Reduce-motion suppresses only non-essential animation**
// **Validates: Requirements 8.7**
//
// From design.md's Property 15 definition: for any combination of
// (reduce-motion: on/off) and (animation kind: non-essential
// transition/micro-interaction vs. functional loading indicator), the
// rendered behavior is:
//   reduce-motion ON  + non-essential      -> instant state change
//   reduce-motion ON  + functional loading -> indicator still plays
//   reduce-motion OFF (either kind)        -> animation plays normally
//
// `press_scale_test.dart` (task 29.6) and `main_scaffold_test.dart` (task
// 29.6) already check the "non-essential" half of this at a handful of
// FIXED points: one fixed `PressScale(duration: 120ms /* default */)` and
// one fixed `220ms` tab-switch fade, each checked once at
// `disableAnimations: true` and once at `disableAnimations: false`. Each
// of those fixed checks is really one point in a much larger space of
// (configured animation duration/scale) combinations that all funnel
// through the exact same `MediaQuery.disableAnimationsOf(context) ? ... :
// ...` branch in `press_scale.dart`. This file generalizes that fixed
// coverage into an actual property: for ANY generated `PressScale`
// duration/scale configuration, reduce-motion ON always suppresses the
// scale animation entirely (no `Animate` wrapper is ever built, regardless
// of what duration/scale was configured) and reduce-motion OFF always
// still builds it.
//
// The "functional loading indicator" half has no existing fixed-example
// test in this codebase, so it is covered here directly:
// `DataStateView`'s default `Loading` placeholder (task 24.2) is a
// `shimmer`-driven skeleton that Requirement 8.7 explicitly carves out as
// a "functional loading indicator" that must keep playing even while
// reduce-motion is enabled — `data_state_view.dart` has no
// `disableAnimationsOf` branch at all, so it never suppresses its
// `Shimmer`, in either reduce-motion state.
//
// WHY VARY DURATION/SCALE RATHER THAN SOMETHING ELSE: the meaningful
// dimension Property 15 is actually making a claim about is "whatever the
// non-essential animation's configured parameters are, reduce-motion
// still suppresses it" — the *content* of the wrapped child is irrelevant
// to that claim (as already covered by `press_scale_test.dart`'s "renders
// its child content unchanged" case), so this file generates arbitrary
// `duration`/`scale` configurations instead of arbitrary child content.
//
// NOTE ON COMBINING `glados` WITH `WidgetTester`: as in
// `app_submit_button_property_test.dart`/`text_scaling_property_test.dart`,
// `Glados(...).test()` registers a bare `package:test` `test()`, which
// never has access to a `WidgetTester` — only `flutter_test`'s own
// `testWidgets()` can construct one. So this file follows that same
// established house pattern: a fixed number of generated
// duration/scale configurations are drawn up front from a seeded
// `Random(42)` (reproducible across runs, matching `glados`'s own default
// seed), and each generated configuration becomes its own `testWidgets`.
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_test/flutter_test.dart';
// `glados` re-exports the whole of `package:test`, which collides with
// the leak-tracking-aware `group`/`expect`/`setUp`/`tearDown`/`test` that
// `flutter_test` defines (see `app_submit_button_property_test.dart` for
// the same issue). This file needs `flutter_test`'s versions (plus
// `testWidgets`, which only `flutter_test` defines), so the colliding
// names are hidden here; `Any`/`Generator`/`any`/`Random` and the
// `intInRange`/`doubleInRange`/`combine2` generator APIs used below all
// come through fine.
import 'package:glados/glados.dart' hide group, expect, setUp, tearDown, test;
import 'package:shimmer/shimmer.dart';

import 'package:spiritual_app/core/widgets/press_scale.dart';
import 'package:spiritual_app/core/widgets/state/data_state_view.dart';
import 'package:spiritual_app/core/widgets/state/request_state.dart';

/// One generated arbitrary `PressScale` configuration: an arbitrary
/// duration up to the 600ms cap `PressScale` itself asserts (Requirement
/// 8.2), combined with an arbitrary scale factor.
class _PressScaleCase {
  const _PressScaleCase(this.durationMs, this.scale);

  final int durationMs;
  final double scale;

  @override
  String toString() => 'duration=${durationMs}ms, scale=$scale';
}

extension on Any {
  /// Generates an arbitrary [_PressScaleCase]: a duration in `1..600`ms
  /// combined with an arbitrary scale factor in `0.50..0.99`.
  Generator<_PressScaleCase> get pressScaleCase => combine2(
        intInRange(1, 601),
        doubleInRange(0.5, 0.99),
        (int durationMs, double scale) => _PressScaleCase(durationMs, scale),
      );
}

/// How many arbitrary `PressScale` configurations to try. Kept well above
/// the 1 fixed duration (`120ms`/default `0.96` scale) `press_scale_test
/// .dart` hand-wrote, while staying small enough that pumping a full
/// widget tree per case (x2 reduce-motion states) finishes quickly.
const int _iterationsCount = 12;

/// Draws [_iterationsCount] arbitrary [_PressScaleCase]s from
/// `any.pressScaleCase`, using a fixed seed so a failure is reproducible
/// across runs (mirrors `glados`'s own default seeded `Random(42)` in
/// `ExploreConfig`, and the same approach as
/// `app_submit_button_property_test.dart`'s `_generateCases`).
List<_PressScaleCase> _generatePressScaleCases() {
  final random = Random(42);
  final generator = any.pressScaleCase;
  return [
    for (var i = 0; i < _iterationsCount; i++) generator(random, 10).value,
  ];
}

void main() {
  Widget wrap(Widget child, {required bool reduceMotion}) => MediaQuery(
        data: MediaQueryData(disableAnimations: reduceMotion),
        child: MaterialApp(home: Scaffold(body: Center(child: child))),
      );

  group(
      'Property 15 (Requirement 8.7), non-essential half: reduce-motion ON '
      'always suppresses PressScale, regardless of its configured '
      'duration/scale', () {
    for (final generated in _generatePressScaleCases()) {
      testWidgets('case: $generated', (tester) async {
        await tester.pumpWidget(wrap(
          PressScale(
            duration: Duration(milliseconds: generated.durationMs),
            scale: generated.scale,
            child: const SizedBox(width: 80, height: 80),
          ),
          reduceMotion: true,
        ));
        await tester.pumpAndSettle();

        // No `flutter_animate` `Animate` widget is built at all,
        // regardless of the generated duration/scale — the child renders
        // directly, instead of animating over the configured duration.
        expect(find.byType(Animate), findsNothing,
            reason: 'reduce-motion must suppress the PressScale animation '
                'entirely for case: $generated');
        expect(tester.takeException(), isNull);
      });
    }
  });

  group(
      'Property 15 (Requirement 8.7), non-essential half: reduce-motion '
      'OFF still builds the Animate-driven PressScale effect, for the same '
      'generated duration/scale configurations', () {
    for (final generated in _generatePressScaleCases()) {
      testWidgets('case: $generated', (tester) async {
        await tester.pumpWidget(wrap(
          PressScale(
            duration: Duration(milliseconds: generated.durationMs),
            scale: generated.scale,
            child: const SizedBox(width: 80, height: 80),
          ),
          reduceMotion: false,
        ));
        await tester.pumpAndSettle();

        expect(find.byType(Animate), findsOneWidget,
            reason: 'reduce-motion disabled must leave the PressScale '
                'animation in place for case: $generated');
        expect(tester.takeException(), isNull);
      });
    }
  });

  group(
      'Property 15 (Requirement 8.7), functional-loading half: '
      "DataStateView's Loading shimmer keeps playing in both reduce-motion "
      'states', () {
    for (final reduceMotion in [true, false]) {
      testWidgets('reduce-motion=$reduceMotion', (tester) async {
        await tester.pumpWidget(wrap(
          DataStateView<int>(
            state: const Loading<int>(),
            successBuilder: (context, data) => Text('$data'),
          ),
          reduceMotion: reduceMotion,
        ));
        // Shimmer drives its own repeating `AnimationController`, so
        // `pumpAndSettle` would never settle; a handful of pumps is
        // enough to confirm it rendered and scheduled without throwing,
        // matching this codebase's existing convention for perpetually-
        // animating widgets (see `text_scaling_property_test.dart`'s
        // `HomePage` case).
        for (var i = 0; i < 3; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }

        expect(find.byType(Shimmer), findsWidgets,
            reason: 'the functional loading indicator must still render '
                'and play while reduce-motion=$reduceMotion, since it is '
                'not decorative (Requirement 8.7)');
        expect(tester.takeException(), isNull);
      });
    }
  });
}
