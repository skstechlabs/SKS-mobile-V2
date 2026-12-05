// Tests for task 24.2 ("Implement the default skeleton builder and timeout
// mapping")'s `runRequest` helper: confirm a non-empty success maps to
// `Success`, an empty collection success maps to `Empty`, a thrown error
// and a request timeout both map to the same `Failure`, and that
// `Failure.retry` re-invokes the original request.
//
// _Requirements: 9.2, 9.3, 9.4, 9.8_
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:spiritual_app/core/widgets/state/request_runner.dart';
import 'package:spiritual_app/core/widgets/state/request_state.dart';

void main() {
  group('runRequest', () {
    test('a non-empty result maps to Success', () async {
      final result = await runRequest<int>(() async => 42);

      expect(result, isA<Success<int>>());
      expect((result as Success<int>).data, 42);
    });

    test('an empty list result maps to Empty', () async {
      final result = await runRequest<List<int>>(() async => <int>[]);

      expect(result, isA<Empty<List<int>>>());
    });

    test('a non-empty list result maps to Success', () async {
      final result = await runRequest<List<int>>(() async => [1, 2, 3]);

      expect(result, isA<Success<List<int>>>());
      expect((result as Success<List<int>>).data, [1, 2, 3]);
    });

    test('a thrown error maps to Failure', () async {
      final error = Exception('network error');
      final result = await runRequest<int>(() async => throw error);

      expect(result, isA<Failure<int>>());
      expect((result as Failure<int>).error, error);
    });

    test('a request that does not resolve within timeout maps to the same '
        'Failure as a thrown error', () async {
      final result = await runRequest<int>(
        () => Completer<int>().future, // never resolves
        timeout: const Duration(milliseconds: 20),
      );

      expect(result, isA<Failure<int>>());
      expect((result as Failure<int>).error, isA<TimeoutException>());
    });

    test('Failure.retry re-invokes the original request', () async {
      var callCount = 0;
      final retrySettled = Completer<RequestState<int>>();

      Future<int> request() async {
        callCount++;
        if (callCount == 1) throw Exception('first attempt fails');
        return 99;
      }

      final first = await runRequest<int>(
        request,
        onStateChange: (state) {
          if (callCount >= 2 &&
              (state is Success<int> || state is Failure<int>) &&
              !retrySettled.isCompleted) {
            retrySettled.complete(state);
          }
        },
      );

      expect(first, isA<Failure<int>>());
      expect(callCount, 1);

      (first as Failure<int>).retry();
      final retryResult = await retrySettled.future;

      expect(callCount, 2);
      expect(retryResult, isA<Success<int>>());
      expect((retryResult as Success<int>).data, 99);
    });
  });
}
