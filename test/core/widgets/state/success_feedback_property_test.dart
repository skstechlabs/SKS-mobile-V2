// Property test for task 24.7, generalizing `success_feedback_test.dart`'s
// (task 24.6) FIXED coverage — a single hand-picked message, announced
// once, and auto-dismissed after the fixed 3-second default `duration` —
// into an actual property.
//
// Property 18: Status feedback is time-bound and always announced to
// assistive technology.
// **Validates: Requirements 9.6, 13.10**
//
// `success_feedback_test.dart` only ever exercises ONE message
// ("Saved successfully") and ONE duration (the 3-second default). This
// file generates an arbitrary non-empty message and an arbitrary
// `duration` (1-10 seconds) and, for every generated case, checks that:
//   1. The generated message is announced via
//      `SemanticsService.sendAnnouncement` (captured on the
//      `SystemChannels.accessibility` channel, the same mock-handler
//      pattern `success_feedback_test.dart` uses) at display time, and
//      the announced text matches the generated message exactly — not a
//      transformed or truncated version of it.
//   2. `onDismiss` has NOT fired yet with any time still remaining before
//      the generated `duration` fully elapses — i.e. feedback stays
//      visible for the whole generated duration, not less.
//   3. `onDismiss` DOES fire, exactly once, the instant the generated
//      `duration` fully elapses — i.e. feedback is bounded to exactly
//      that duration, not indefinite.
//
// GENERATING THE DURATION: generated as `any.intInRange(1, 11)` seconds
// (1-10 inclusive) rather than an arbitrary `Duration` of arbitrary unit,
// to keep every generated case meaningfully distinct while staying small
// enough that pumping through the full generated duration (via
// `tester.pump`, which only advances `flutter_test`'s own fake clock, not
// real wall-clock time) finishes quickly regardless of which case is
// generated.
//
// GENERATING THE MESSAGE: `any.nonEmptyLetters` (non-empty so the
// announcement/rendered-text assertions below can't vacuously pass
// against an empty string).
//
// NOTE ON COMBINING `glados` WITH `WidgetTester`: as in
// `test/core/widgets/state/retry_behavior_property_test.dart` and
// `test/core/widgets/form/app_submit_button_property_test.dart`,
// `Glados(...).test()` registers a bare `package:test` `test()`, which
// never has access to a `WidgetTester` — only `flutter_test`'s own
// `testWidgets()` can construct one. So this file follows that same
// established house pattern: a fixed number of generated cases are drawn
// up front from a seeded `Random(42)` (reproducible across runs, matching
// `glados`'s own default seed), and each generated case becomes its own
// `testWidgets`.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
// `glados` re-exports the whole of `package:test`, which collides with the
// leak-tracking-aware `group`/`expect`/`setUp`/`tearDown`/`test` that
// `flutter_test` defines (see `retry_behavior_property_test.dart` and
// `app_submit_button_property_test.dart` for the same issue). This file
// needs `flutter_test`'s versions (plus `testWidgets`, which only
// `flutter_test` defines), so the colliding names are hidden here;
// `Any`/`Generator`/`any`/`Random` and the `intInRange`/`nonEmptyLetters`/
// `combine2` generator APIs used below all come through fine.
import 'package:glados/glados.dart' hide group, expect, setUp, tearDown, test;

import 'package:spiritual_app/core/widgets/state/success_feedback.dart';

/// One generated (duration, message) combination.
class _GeneratedCase {
  const _GeneratedCase(this.durationSeconds, this.message);

  /// How many seconds the generated `SuccessFeedback.duration` is set to.
  final int durationSeconds;

  /// The generated, non-empty confirmation message.
  final String message;

  Duration get duration => Duration(seconds: durationSeconds);

  @override
  String toString() => 'durationSeconds=$durationSeconds, message=$message';
}

extension on Any {
  /// Generates an arbitrary [_GeneratedCase]: a duration of 1-10 seconds
  /// combined with an arbitrary non-empty message.
  Generator<_GeneratedCase> get feedbackCase => combine2(
        intInRange(1, 11),
        nonEmptyLetters,
        (int durationSeconds, String message) =>
            _GeneratedCase(durationSeconds, message),
      );
}

/// How many arbitrary (duration, message) cases to try. Kept well above
/// the single fixed-duration, fixed-message scenario
/// `success_feedback_test.dart` hand-wrote, while staying small enough
/// that pumping a full widget tree through its entire generated duration
/// per case finishes quickly.
const int _iterationsCount = 15;

/// Draws [_iterationsCount] arbitrary [_GeneratedCase]s from
/// `any.feedbackCase`, using a fixed seed so a failure is reproducible
/// across runs (mirrors `glados`'s own default seeded `Random(42)` in
/// `ExploreConfig`, and the same approach as
/// `retry_behavior_property_test.dart`'s `_generateCases`).
List<_GeneratedCase> _generateCases() {
  final random = Random(42);
  final generator = any.feedbackCase;
  return [
    for (var i = 0; i < _iterationsCount; i++) generator(random, 10).value,
  ];
}

/// Captures every message sent on the `flutter/accessibility` channel
/// (used by both `SemanticsService.announce` and
/// `SemanticsService.sendAnnouncement`) for the duration of the test, the
/// same pattern `success_feedback_test.dart` uses.
List<Map<dynamic, dynamic>> _captureAnnouncements(WidgetTester tester) {
  final captured = <Map<dynamic, dynamic>>[];
  tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<dynamic>(
    SystemChannels.accessibility,
    (message) async {
      captured.add(message as Map<dynamic, dynamic>);
      return null;
    },
  );
  return captured;
}

void main() {
  group(
    'Property 18 (Requirements 9.6, 13.10): SuccessFeedback is time-bound '
    'and always announced to assistive technology, for any generated '
    'duration or message',
    () {
      for (final generatedCase in _generateCases()) {
        testWidgets('case: $generatedCase', (tester) async {
          final announcements = _captureAnnouncements(tester);
          var dismissCount = 0;

          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SuccessFeedback(
                  message: generatedCase.message,
                  duration: generatedCase.duration,
                  onDismiss: () => dismissCount++,
                ),
              ),
            ),
          );

          // Requirement 13.10: the generated message must be announced
          // to assistive technology at display time, and the announced
          // text must match the generated message exactly — not a
          // transformed or truncated version of it.
          final matching = announcements.where(
            (event) => event['data']?['message'] == generatedCase.message,
          );
          expect(
            matching,
            isNotEmpty,
            reason: '$generatedCase: expected the generated message to be '
                'announced verbatim at display time',
          );
          expect(
            find.text(generatedCase.message),
            findsOneWidget,
            reason: '$generatedCase: expected the generated message to be '
                'rendered visibly',
          );

          // Requirement 9.6: feedback must stay visible (onDismiss not
          // yet called) for the WHOLE generated duration, not less — the
          // generated duration is always at least 1 second (1000ms), so
          // pumping to one millisecond short of it is always a valid
          // "not yet elapsed" checkpoint.
          await tester.pump(
            generatedCase.duration - const Duration(milliseconds: 1),
          );
          expect(
            dismissCount,
            0,
            reason: '$generatedCase: onDismiss must not fire before the '
                'generated duration fully elapses',
          );

          // Requirement 9.6: once the generated duration FULLY elapses,
          // onDismiss must fire, exactly once, regardless of how long
          // that generated duration was.
          await tester.pump(const Duration(milliseconds: 1));
          expect(
            dismissCount,
            1,
            reason: '$generatedCase: onDismiss must fire exactly once as '
                'soon as the generated duration fully elapses',
          );
        });
      }
    },
  );
}
