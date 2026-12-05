// Property test for task 24.5, generalizing `retry_wiring_test.dart`'s
// (task 24.4) two FIXED examples — "retry re-invokes the same closure,
// verified via a single fail-then-succeed scenario" and "retry never
// navigates, verified once" — into an actual property.
//
// Property 17: Retry re-issues the original request without navigating
// away.
// **Validates: Requirements 9.5**
//
// `retry_wiring_test.dart` only ever exercises ONE failure before success.
// This file generates an arbitrary NUMBER of consecutive failures (0-5)
// before the same request eventually succeeds, plus arbitrary error
// content for each of those failures, and for every generated scenario
// checks that:
//   1. Every retry tap re-invokes the exact same original request
//      closure — never a different one — confirmed by a call counter that
//      must land on exactly `failureCount + 1` once the request finally
//      succeeds.
//   2. No route is pushed or popped during ANY of the retries, not just a
//      single one.
//   3. The final state is `Success` once the request actually succeeds,
//      and the `Failure` text shown on each intermediate attempt reflects
//      that attempt's generated error (not a stale one left over from an
//      earlier attempt).
//
// NOTE ON COMBINING `glados` WITH `WidgetTester`: as in
// `test/core/widgets/text_scaling_property_test.dart` and
// `test/core/widgets/form/app_submit_button_property_test.dart`,
// `Glados(...).test()` registers a bare `package:test` `test()`, which
// never has access to a `WidgetTester` — only `flutter_test`'s own
// `testWidgets()` can construct one. So this file follows that same
// established house pattern: a fixed number of generated cases are drawn
// up front from a seeded `Random(42)` (reproducible across runs, matching
// `glados`'s own default seed), and each generated case becomes its own
// `testWidgets`.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
// `glados` re-exports the whole of `package:test`, which collides with the
// leak-tracking-aware `group`/`expect`/`setUp`/`tearDown`/`test` that
// `flutter_test` defines (see `design_tokens_contrast_property_test.dart`,
// `text_scaling_property_test.dart`, and
// `app_submit_button_property_test.dart` for the same issue). This file
// needs `flutter_test`'s versions (plus `testWidgets`, which only
// `flutter_test` defines), so the colliding names are hidden here;
// `Any`/`Generator`/`any`/`Random` and the `intInRange`/`listWithLength`/
// `letters`/`combine2` generator APIs used below all come through fine.
import 'package:glados/glados.dart' hide group, expect, setUp, tearDown, test;

import 'package:spiritual_app/core/widgets/state/data_state_view.dart';
import 'package:spiritual_app/core/widgets/state/request_runner.dart';
import 'package:spiritual_app/core/widgets/state/request_state.dart';

/// Records every route push/pop so tests can assert retry never navigates,
/// across however many retries a generated case needs.
class _RecordingNavigatorObserver extends NavigatorObserver {
  int pushCount = 0;
  int popCount = 0;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushCount++;
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    popCount++;
  }
}

/// The same minimal real call site as `retry_wiring_test.dart`: drives
/// `runRequest`'s `onStateChange` into `setState` and renders the result
/// through `DataStateView`.
class _RetryHarness extends StatefulWidget {
  const _RetryHarness({required this.request});

  final Future<int> Function() request;

  @override
  State<_RetryHarness> createState() => _RetryHarnessState();
}

class _RetryHarnessState extends State<_RetryHarness> {
  RequestState<int> _state = const Loading<int>();

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    runRequest<int>(
      widget.request,
      onStateChange: (state) {
        if (mounted) setState(() => _state = state);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return DataStateView<int>(
      state: _state,
      successBuilder: (context, data) => Text('data: $data'),
    );
  }
}

/// One generated retry scenario: the request fails [failureCount] times in
/// a row (each with its own generated error message, from
/// [errorMessages]) and then succeeds on the next attempt.
class _RetryCase {
  const _RetryCase(this.failureCount, this.errorMessages);

  /// How many times, consecutively, the generated request fails before it
  /// succeeds. `0` means the very first attempt already succeeds (no
  /// retry needed at all).
  final int failureCount;

  /// One generated error message per possible failure slot. Only the
  /// first [failureCount] entries are ever thrown; the rest are unused
  /// filler required to keep the generator's output length fixed.
  final List<String> errorMessages;

  @override
  String toString() =>
      'failureCount=$failureCount, errorMessages=$errorMessages';
}

/// The largest [_RetryCase.failureCount] this property explores.
const int _maxFailureCount = 5;

extension on Any {
  /// Generates an arbitrary [_RetryCase]: a failure count in `0..5`
  /// (inclusive) combined with [_maxFailureCount] arbitrary, non-empty
  /// error messages (non-empty so each one can be matched unambiguously
  /// via `find.textContaining` below — an empty string is a substring of
  /// every widget's text), one per possible failure slot.
  Generator<_RetryCase> get retryCase => combine2(
        intInRange(0, _maxFailureCount + 1),
        listWithLength(_maxFailureCount, nonEmptyLetters),
        (int failureCount, List<String> errorMessages) =>
            _RetryCase(failureCount, errorMessages),
      );
}

/// How many arbitrary cases to try. Kept well above the single
/// fail-once-then-succeed scenario `retry_wiring_test.dart` hand-wrote,
/// while staying small enough that pumping a full widget tree (plus up to
/// [_maxFailureCount] retries) per case finishes quickly.
const int _iterationsCount = 15;

/// Draws [_iterationsCount] arbitrary [_RetryCase]s from `any.retryCase`,
/// using a fixed seed so a failure is reproducible across runs (mirrors
/// `glados`'s own default seeded `Random(42)` in `ExploreConfig`, and the
/// same approach as `app_submit_button_property_test.dart`'s
/// `_generateCases`).
List<_RetryCase> _generateCases() {
  final random = Random(42);
  final generator = any.retryCase;
  return [
    for (var i = 0; i < _iterationsCount; i++) generator(random, 10).value,
  ];
}

void main() {
  group(
    'Property 17 (Requirement 9.5): retry re-issues the original request '
    'without navigating away, for any number of consecutive failures '
    'before success',
    () {
      for (final generatedCase in _generateCases()) {
        testWidgets('case: $generatedCase', (tester) async {
          var callCount = 0;
          final observedCallNumbers = <int>[];

          Future<int> request() async {
            callCount++;
            observedCallNumbers.add(callCount);
            if (callCount <= generatedCase.failureCount) {
              throw Exception(
                generatedCase.errorMessages[callCount - 1],
              );
            }
            return 7;
          }

          final observer = _RecordingNavigatorObserver();
          String? routeNameSeenDuringBuild;

          await tester.pumpWidget(
            MaterialApp(
              navigatorObservers: [observer],
              routes: {
                '/': (context) {
                  routeNameSeenDuringBuild =
                      ModalRoute.of(context)?.settings.name;
                  return Scaffold(body: _RetryHarness(request: request));
                },
              },
            ),
          );
          await tester.pumpAndSettle();

          final pushCountBeforeRetries = observer.pushCount;
          final popCountBeforeRetries = observer.popCount;
          final routeNameBeforeRetries = routeNameSeenDuringBuild;

          // Tap Retry once per generated failure. Attempt 1 already
          // happened during the initial load above, so exactly
          // `failureCount` retries are needed to reach the eventual
          // success on attempt `failureCount + 1`.
          for (var attempt = 1; attempt <= generatedCase.failureCount; attempt++) {
            expect(
              find.text('Retry'),
              findsOneWidget,
              reason: '$generatedCase: expected a Retry button after '
                  'attempt $attempt failed',
            );
            // The error text currently shown must reflect THIS attempt's
            // generated error, not a stale one from an earlier attempt.
            // Matched via the exact text `DataStateView`'s default error
            // builder renders (rather than `find.textContaining`), since
            // a short generated message could otherwise coincidentally be
            // a substring of the unrelated "Retry" button label.
            final expectedErrorText = 'Something went wrong: '
                'Exception: ${generatedCase.errorMessages[attempt - 1]}';
            expect(
              find.text(expectedErrorText),
              findsOneWidget,
              reason: '$generatedCase: expected attempt $attempt\'s own '
                  'generated error ("$expectedErrorText") to be visible',
            );

            await tester.tap(find.text('Retry'));
            await tester.pumpAndSettle();

            expect(
              observer.pushCount,
              pushCountBeforeRetries,
              reason: '$generatedCase: retry attempt $attempt must not '
                  'push a new route',
            );
            expect(
              observer.popCount,
              popCountBeforeRetries,
              reason: '$generatedCase: retry attempt $attempt must not '
                  'pop the current route',
            );
            expect(
              routeNameSeenDuringBuild,
              routeNameBeforeRetries,
              reason: '$generatedCase: the current route must stay '
                  'unchanged after retry attempt $attempt',
            );
          }

          // Exactly `failureCount + 1` calls to the ORIGINAL request
          // closure happened — never a different closure substituted
          // in, and never a cached/stale result reused.
          expect(callCount, generatedCase.failureCount + 1, reason: '$generatedCase');
          expect(
            observedCallNumbers,
            List.generate(generatedCase.failureCount + 1, (i) => i + 1),
            reason: '$generatedCase',
          );
          expect(find.text('data: 7'), findsOneWidget, reason: '$generatedCase');
          expect(find.text('Retry'), findsNothing, reason: '$generatedCase');
        });
      }
    },
  );
}
