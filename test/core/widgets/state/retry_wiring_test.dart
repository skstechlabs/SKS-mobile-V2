// Tests for task 24.4 ("Implement retry wiring"): confirm that activating
// the retry action exposed by `DataStateView`'s default error UI (wired to
// `Failure.retry`) re-issues the EXACT original request again — the same
// closure that originally failed, not a different/default one — and that
// doing so never triggers navigation (no route push/pop, no route change)
// away from the screen that is retrying.
//
// `Failure.retry` itself is implemented in `request_state.dart` (task
// 24.1) and `runRequest`'s retry re-invocation is implemented in
// `request_runner.dart` (task 24.2); this file verifies that wiring holds
// end-to-end through a live `DataStateView`, which is task 24.4's job.
//
// _Requirements: 9.5_
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spiritual_app/core/widgets/state/data_state_view.dart';
import 'package:spiritual_app/core/widgets/state/request_runner.dart';
import 'package:spiritual_app/core/widgets/state/request_state.dart';

/// Records every route push/pop so tests can assert retry never navigates.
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

/// A minimal real call site: drives `runRequest`'s `onStateChange` into
/// `setState`, exactly like the pattern documented in
/// `request_runner.dart`, and renders the result through `DataStateView`.
/// This is what later Phase 5 screen migrations are expected to do.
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

void main() {
  group('Retry wiring (task 24.4, Requirement 9.5)', () {
    testWidgets(
        'tapping the default retry button re-issues the original request '
        'closure again, not a stale or different one', (tester) async {
      var callCount = 0;
      final observedCallNumbers = <int>[];

      Future<int> request() async {
        callCount++;
        observedCallNumbers.add(callCount);
        if (callCount == 1) throw Exception('first attempt fails');
        return 7;
      }

      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: _RetryHarness(request: request))),
      );
      await tester.pumpAndSettle();

      expect(callCount, 1);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.textContaining('data:'), findsNothing);

      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(
        callCount,
        2,
        reason: 'retry must re-invoke the same request closure, producing '
            'a second call rather than reusing a cached result',
      );
      expect(observedCallNumbers, [1, 2]);
      expect(find.text('data: 7'), findsOneWidget);
    });

    testWidgets('activating retry never navigates away from the current '
        'route', (tester) async {
      var callCount = 0;
      Future<int> request() async {
        callCount++;
        if (callCount == 1) throw Exception('first attempt fails');
        return 1;
      }

      final observer = _RecordingNavigatorObserver();
      String? routeNameSeenDuringBuild;

      await tester.pumpWidget(
        MaterialApp(
          navigatorObservers: [observer],
          routes: {
            '/': (context) {
              routeNameSeenDuringBuild = ModalRoute.of(context)?.settings.name;
              return Scaffold(body: _RetryHarness(request: request));
            },
          },
        ),
      );
      await tester.pumpAndSettle();

      final pushCountBeforeRetry = observer.pushCount;
      final popCountBeforeRetry = observer.popCount;
      final routeNameBeforeRetry = routeNameSeenDuringBuild;

      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(
        observer.pushCount,
        pushCountBeforeRetry,
        reason: 'retry must not push a new route',
      );
      expect(
        observer.popCount,
        popCountBeforeRetry,
        reason: 'retry must not pop the current route',
      );
      expect(
        routeNameSeenDuringBuild,
        routeNameBeforeRetry,
        reason: 'the current route must be unchanged after retry',
      );
      expect(callCount, 2, reason: 'retry should still have re-run the request');
      expect(find.text('data: 1'), findsOneWidget);
    });
  });
}
