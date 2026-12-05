// Property-based test for `runRequest()` (task 24.2), generalizing the
// example-based coverage in `request_runner_test.dart` (task 24.2) into an
// actual property over arbitrary request outcomes.
//
// Property 16: A data request always resolves to exactly one terminal
// state matching its real outcome.
// **Validates: Requirements 9.1, 9.3, 9.4, 9.7, 9.8**
//
// Uses `glados` (declared as a dev dependency in task 16.1) to generate an
// arbitrary request outcome — succeeds with N items (N from 0 to 20, with
// N=0 standing in for "zero results" and N>0 for "has data"), throws an
// arbitrary error, or never resolves within the configured timeout — plus
// an arbitrary data payload for the success case, per the pattern in
// `test/core/theme/design_tokens_contrast_property_test.dart` (task 20.2).
//
// For every generated outcome, this checks:
//   1. `runRequest` reports exactly one terminal state (`Success`/`Empty`/
//      `Failure`) via `onStateChange` — never zero, never more than one —
//      and that terminal state matches the outcome that actually happened
//      (empty collection -> `Empty`; non-empty -> `Success` with that exact
//      data; a thrown error or a timeout -> `Failure` carrying that error).
//   2. `Loading` is always reported first, before the terminal state, so a
//      request never "skips" `Loading` and never gets stuck there.
import 'dart:async';

import 'package:glados/glados.dart';
import 'package:spiritual_app/core/widgets/state/request_runner.dart';
import 'package:spiritual_app/core/widgets/state/request_state.dart';

/// The three ways a wrapped request can really resolve, per Requirements
/// 9.1 (has data), 9.3 (zero results), 9.4 (error), and 9.8 (timeout).
enum _OutcomeKind { success, error, timeout }

/// One arbitrary, generated request outcome.
class _Outcome {
  _Outcome.success(this.data)
      : kind = _OutcomeKind.success,
        errorMessage = null;

  _Outcome.error(this.errorMessage)
      : kind = _OutcomeKind.error,
        data = null;

  const _Outcome.timeout()
      : kind = _OutcomeKind.timeout,
        data = null,
        errorMessage = null;

  final _OutcomeKind kind;

  /// The arbitrary payload for a [_OutcomeKind.success] outcome. `null` for
  /// the other two kinds.
  final List<int>? data;

  /// The arbitrary message for a [_OutcomeKind.error] outcome. `null` for
  /// the other two kinds.
  final String? errorMessage;

  @override
  String toString() {
    switch (kind) {
      case _OutcomeKind.success:
        return 'success(data: $data)';
      case _OutcomeKind.error:
        return 'error("$errorMessage")';
      case _OutcomeKind.timeout:
        return 'timeout';
    }
  }
}

/// Generates an arbitrary [_Outcome]: a success carrying an arbitrary
/// (possibly empty) list of up to 20 ints, an error carrying an arbitrary
/// message, or a timeout. The list length is capped so the "has data" case
/// stays fast and the generated data stays easy to read on failure.
Generator<_Outcome> _outcomeGenerator() => any.oneOf<_Outcome>([
      any.listWithLengthInRange(0, 20, any.int).map(_Outcome.success),
      any.letters.map(_Outcome.error),
      any.always(const _Outcome.timeout()),
    ]);

void main() {
  Glados<_Outcome>(_outcomeGenerator()).test(
    'Property 16 (Requirements 9.1, 9.3, 9.4, 9.7, 9.8): runRequest() '
    'always reports Loading first and then exactly one terminal state '
    'matching the real outcome',
    (outcome) async {
      final reportedStates = <RequestState<List<int>>>[];
      Object? thrownError;

      Future<List<int>> request() async {
        switch (outcome.kind) {
          case _OutcomeKind.success:
            return outcome.data!;
          case _OutcomeKind.error:
            thrownError = Exception(outcome.errorMessage);
            throw thrownError!;
          case _OutcomeKind.timeout:
            // Never resolves, so runRequest's timeout always fires.
            return Completer<List<int>>().future;
        }
      }

      final result = await runRequest<List<int>>(
        request,
        timeout: const Duration(milliseconds: 20),
        onStateChange: reportedStates.add,
      );

      // Exactly one terminal state is ever reported, and only after
      // Loading — never zero terminal states, never more than one, and
      // Loading is never skipped.
      expect(
        reportedStates.length,
        2,
        reason: 'outcome=$outcome reportedStates=$reportedStates',
      );
      expect(
        reportedStates.first,
        isA<Loading<List<int>>>(),
        reason: 'outcome=$outcome reportedStates=$reportedStates',
      );

      final terminal = reportedStates[1];
      expect(terminal, isNot(isA<Loading<List<int>>>()));
      // The Future `runRequest` returns resolves with the same terminal
      // state that was reported through onStateChange.
      expect(terminal, same(result));

      switch (outcome.kind) {
        case _OutcomeKind.success:
          if (outcome.data!.isEmpty) {
            expect(terminal, isA<Empty<List<int>>>(), reason: '$outcome');
          } else {
            expect(terminal, isA<Success<List<int>>>(), reason: '$outcome');
            expect(
              (terminal as Success<List<int>>).data,
              outcome.data,
              reason: '$outcome',
            );
          }
        case _OutcomeKind.error:
          expect(terminal, isA<Failure<List<int>>>(), reason: '$outcome');
          expect(
            (terminal as Failure<List<int>>).error,
            same(thrownError),
            reason: '$outcome',
          );
        case _OutcomeKind.timeout:
          expect(terminal, isA<Failure<List<int>>>(), reason: '$outcome');
          expect(
            (terminal as Failure<List<int>>).error,
            isA<TimeoutException>(),
            reason: '$outcome',
          );
      }
    },
  );
}
