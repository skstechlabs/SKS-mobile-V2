// Widget tests for tasks 24.1-24.2 ("Implement `RequestState<T>` and
// `DataStateView`"; "Implement the default skeleton builder and timeout
// mapping"): confirm each of the four `RequestState` branches renders
// exactly its expected content, that `successBuilder` receives the
// resolved data, that the `Failure` branch's default renders the retry
// action wired to `state.retry`, that the default `Loading` placeholder is
// a shimmer skeleton (Requirement 9.2), and that only one branch's content
// is present at a time.
//
// Property-based coverage of "a request always resolves to exactly one
// terminal state matching its real outcome" is task 24.3's responsibility
// (Property 16); these are example-based checks only.
//
// _Requirements: 9.1, 9.2, 9.3, 9.4, 9.7_
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shimmer/shimmer.dart';
import 'package:spiritual_app/core/widgets/state/data_state_view.dart';
import 'package:spiritual_app/core/widgets/state/request_state.dart';

void main() {
  Widget wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

  group('DataStateView', () {
    testWidgets(
        'Loading renders the default shimmer skeleton, not success',
        (tester) async {
      await tester.pumpWidget(
        wrap(
          DataStateView<int>(
            state: const Loading<int>(),
            successBuilder: (context, data) => Text('data: $data'),
          ),
        ),
      );

      expect(find.byType(Shimmer), findsOneWidget);
      expect(find.textContaining('data:'), findsNothing);
    });

    testWidgets('Success renders successBuilder with the resolved data',
        (tester) async {
      await tester.pumpWidget(
        wrap(
          DataStateView<int>(
            state: const Success<int>(42),
            successBuilder: (context, data) => Text('data: $data'),
          ),
        ),
      );

      expect(find.text('data: 42'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('Empty renders the empty placeholder, not success',
        (tester) async {
      await tester.pumpWidget(
        wrap(
          DataStateView<int>(
            state: const Empty<int>(),
            successBuilder: (context, data) => Text('data: $data'),
          ),
        ),
      );

      expect(find.textContaining('data:'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets(
        'Failure renders the default error view with a retry action wired '
        'to state.retry', (tester) async {
      var retried = false;
      await tester.pumpWidget(
        wrap(
          DataStateView<int>(
            state: Failure<int>(Exception('boom'), () => retried = true),
            successBuilder: (context, data) => Text('data: $data'),
          ),
        ),
      );

      expect(find.textContaining('boom'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.textContaining('data:'), findsNothing);

      await tester.tap(find.text('Retry'));
      expect(retried, isTrue);
    });

    testWidgets('custom emptyBuilder/errorBuilder/skeletonBuilder are used '
        'when provided', (tester) async {
      await tester.pumpWidget(
        wrap(
          DataStateView<int>(
            state: const Empty<int>(),
            successBuilder: (context, data) => Text('data: $data'),
            skeletonBuilder: (context) => const Text('custom loading'),
            emptyBuilder: (context) => const Text('custom empty'),
            errorBuilder: (context, error, retry) =>
                const Text('custom error'),
          ),
        ),
      );

      expect(find.text('custom empty'), findsOneWidget);
      expect(find.text('custom loading'), findsNothing);
      expect(find.text('custom error'), findsNothing);
    });

    testWidgets('exactly one state is rendered at a time across all four',
        (tester) async {
      Future<void> expectOnlyOneVisible(RequestState<int> state) async {
        await tester.pumpWidget(
          wrap(
            DataStateView<int>(
              state: state,
              successBuilder: (context, data) => const Text('SUCCESS'),
              emptyBuilder: (context) => const Text('EMPTY'),
              errorBuilder: (context, error, retry) =>
                  const Text('ERROR'),
            ),
          ),
        );

        final markers = <String, Finder>{
          'SUCCESS': find.text('SUCCESS'),
          'EMPTY': find.text('EMPTY'),
          'ERROR': find.text('ERROR'),
          'LOADING': find.byType(Shimmer),
        };
        final visibleCount =
            markers.values.where((finder) => finder.evaluate().isNotEmpty).length;
        expect(visibleCount, 1, reason: 'state=$state');
      }

      await expectOnlyOneVisible(const Loading<int>());
      await expectOnlyOneVisible(const Success<int>(1));
      await expectOnlyOneVisible(const Empty<int>());
      await expectOnlyOneVisible(Failure<int>(Exception('x'), () {}));
    });
  });
}
