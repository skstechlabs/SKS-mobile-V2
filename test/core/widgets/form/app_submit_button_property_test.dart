// Property test for Property 22 (task 26.4).
//
// **Property 22: The submit control is disabled exactly while a
// submission is in flight**
// **Validates: Requirements 11.8, 11.9**
//
// `app_submit_button_test.dart` (task 26.3) already checks this behavior
// at a handful of FIXED scenarios: a short pending submission that
// succeeds, one that throws, and a rapid double-tap while in flight. Each
// of those is really one point in a much larger space of
// (how long the submission stays pending) x (whether it ultimately
// succeeds or throws) combinations. This file generalizes that fixed
// coverage into an actual property: for ANY generated pending length and
// ANY generated outcome, `AppSubmitButton` is disabled for exactly the
// in-flight window — enabled before the tap, disabled on every pump while
// still pending (with repeat taps during that window never re-invoking
// `onSubmit`), and enabled again immediately once the submission settles,
// regardless of how long it was pending or how it settled.
//
// GENERATING THE "DURATION": Requirements 11.8/11.9 are about the
// in-flight `Future`'s lifetime, not any real-world clock duration, so
// "how long the submission is pending" is generated as an arbitrary
// *pump-cycle count* (`any.intInRange(1, 7)`, i.e. 1-6 inclusive) — the
// number of `tester.pump()` calls the test holds a `Completer` unresolved
// for — rather than an actual `Duration` to wait on. This keeps the
// generated case entirely test-clock-driven: `tester.pump()` only
// advances the fake clock `flutter_test` already controls, so a larger
// generated pump-cycle count can never make this test slower or flakier
// the way generating real `Duration`s to await on would.
//
// GENERATING THE OUTCOME: `any.bool` (a real `glados` generator, re-used
// from `anys.dart`) decides whether the generated submission ultimately
// succeeds or throws, mirroring the two separate fixed
// "re-enables after ... successfully"/"... throws" tests in
// `app_submit_button_test.dart` as the two arms of one generated boolean
// instead of two hand-written cases.
//
// NOTE ON COMBINING `glados` WITH `WidgetTester`: as in
// `test/core/widgets/text_scaling_property_test.dart`, `Glados(...).test()`
// registers a bare `package:test` `test()`, which never has access to a
// `WidgetTester` — only `flutter_test`'s own `testWidgets()` can construct
// one. So this file follows that same established house pattern: a fixed
// number of generated cases are drawn up front from a seeded `Random(42)`
// (reproducible across runs, matching `glados`'s own default seed), and
// each generated case becomes its own `testWidgets`.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
// `glados` re-exports the whole of `package:test`, which collides with the
// leak-tracking-aware `group`/`expect`/`setUp`/`tearDown`/`test` that
// `flutter_test` defines (see `design_tokens_contrast_property_test.dart`
// and `text_scaling_property_test.dart` for the same issue). This file
// needs `flutter_test`'s versions (plus `testWidgets`, which only
// `flutter_test` defines), so the colliding names are hidden here;
// `Any`/`Generator`/`any`/`Random` and the `intInRange`/`bool`/`combine2`
// generator APIs used below all come through fine.
import 'package:glados/glados.dart' hide group, expect, setUp, tearDown, test;

import 'package:spiritual_app/core/widgets/form/app_submit_button.dart';

/// One generated (pending-pump-cycle-count, outcome) combination.
class _GeneratedCase {
  const _GeneratedCase(this.pendingPumpCycles, this.succeeds);

  /// How many `tester.pump()` calls the generated submission's `Future`
  /// is held pending for before it settles.
  final int pendingPumpCycles;

  /// Whether the generated submission ultimately succeeds (`true`) or
  /// throws (`false`) once it settles.
  final bool succeeds;

  @override
  String toString() =>
      'pendingPumpCycles=$pendingPumpCycles, succeeds=$succeeds';
}

extension on Any {
  /// Generates an arbitrary [_GeneratedCase]: a pending-pump-cycle count
  /// in `1..6` combined with an arbitrary success/throw outcome.
  Generator<_GeneratedCase> get submitCase => combine2(
        intInRange(1, 7),
        this.bool,
        (int pendingPumpCycles, bool succeeds) =>
            _GeneratedCase(pendingPumpCycles, succeeds),
      );
}

/// How many arbitrary (duration, outcome) cases to try. Kept well above
/// the 2 fixed pending-submission scenarios
/// `app_submit_button_test.dart` hand-wrote, while staying small enough
/// that pumping a full widget tree per case finishes quickly.
const int _iterationsCount = 20;

/// Draws [_iterationsCount] arbitrary [_GeneratedCase]s from
/// `any.submitCase`, using a fixed seed so a failure is reproducible
/// across runs (mirrors `glados`'s own default seeded `Random(42)` in
/// `ExploreConfig`, and the same approach as
/// `text_scaling_property_test.dart`'s `_generateScaleFactors`).
List<_GeneratedCase> _generateCases() {
  final random = Random(42);
  final generator = any.submitCase;
  return [
    for (var i = 0; i < _iterationsCount; i++) generator(random, 10).value,
  ];
}

void main() {
  group(
    'Property 22 (Requirements 11.8, 11.9): AppSubmitButton is disabled '
    'exactly while a submission is in flight, for any pending length or '
    'outcome',
    () {
      for (final generatedCase in _generateCases()) {
        testWidgets('case: $generatedCase', (tester) async {
          var callCount = 0;
          final completer = Completer<void>();

          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: AppSubmitButton(
                  onSubmit: () async {
                    callCount++;
                    await completer.future;
                    if (!generatedCase.succeeds) {
                      throw Exception('submit failed');
                    }
                  },
                  label: 'Submit',
                ),
              ),
            ),
          );

          ElevatedButton findButton() =>
              tester.widget<ElevatedButton>(find.byType(ElevatedButton));

          // Before any tap, no submission is in flight: the control must
          // be enabled.
          expect(findButton().onPressed, isNotNull,
              reason: 'button should start enabled, before any submission '
                  'is in flight');

          await tester.tap(find.byType(ElevatedButton));
          await tester.pump();

          // For every intermediate pump while the generated submission is
          // still pending, the control must stay disabled, and a repeat
          // tap during that window must never invoke `onSubmit` again —
          // regardless of how many cycles this generated case holds the
          // submission pending for.
          for (var cycle = 0; cycle < generatedCase.pendingPumpCycles; cycle++) {
            expect(findButton().onPressed, isNull,
                reason: 'button should stay disabled while the generated '
                    'submission is still pending (cycle $cycle of '
                    '${generatedCase.pendingPumpCycles})');

            await tester.tap(
              find.byType(ElevatedButton),
              warnIfMissed: false,
            );
            await tester.pump();

            expect(callCount, 1,
                reason: 'a repeat tap while disabled must never re-invoke '
                    'onSubmit (cycle $cycle)');
          }

          completer.complete();
          await tester.pumpAndSettle();

          if (!generatedCase.succeeds) {
            // The generated throw must still surface (not be silently
            // swallowed) — see app_submit_button.dart's `FlutterError
            // .reportError` channel — without separately failing this
            // test.
            final reported = tester.takeException();
            expect(reported, isA<Exception>());
            expect(reported.toString(), contains('submit failed'));
          }

          // Immediately after settling — success or throw — the control
          // must be enabled again, regardless of the generated pending
          // length or outcome.
          expect(findButton().onPressed, isNotNull,
              reason: 'button should re-enable immediately once the '
                  'generated submission settles, regardless of pending '
                  'length or outcome');
          expect(callCount, 1);
        });
      }
    },
  );
}
