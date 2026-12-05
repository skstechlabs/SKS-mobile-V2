// runRequest<T> — Phase 5 of the UI Modernization & Production Readiness
// initiative (`.kiro/specs/ui-modernization-production-readiness`, task
// 24.2), implementing the request-timeout-to-`Failure` mapping described in
// design.md's "State_Widget family" section:
//
//   "Any repository/service call that currently resolves with a try/catch
//   into local widget state ... is wrapped so its result is mapped into a
//   `RequestState<T>` before reaching the widget: a timeout (Requirement
//   9.8) maps to `Failure` the same as a network error."
//
// `runRequest` is the reusable helper screens call to produce a
// `RequestState<T>` from an arbitrary async request. Wiring the resulting
// `RequestState` into a `StatefulWidget`'s `setState`/notifier (via
// `onStateChange`) and actually migrating screens to use it happens as
// screens are migrated in later Phase 5 tasks and task 24.4 ("Implement
// retry wiring") — this file only provides the helper itself.
library;

import 'dart:async';

import 'request_state.dart';

/// Runs [request], mapping its outcome to a [RequestState]:
///
/// * A result is [Success] unless it is an empty [Iterable] or [Map], in
///   which case it is [Empty] (Requirement 9.3) — e.g. a search returning
///   zero results.
/// * Any thrown error, **or** [request] not resolving within [timeout],
///   maps to the same [Failure] (Requirements 9.4, 9.8); [Failure.retry]
///   re-invokes [request] through `runRequest` again with the same
///   [timeout] and [onStateChange] (Requirement 9.5).
///
/// If [onStateChange] is supplied, it is called synchronously with a
/// [Loading] state before [request] starts, and again with the resolved
/// terminal state (whether this call resolves it or a later `retry()`
/// does) — letting a caller drive a `DataStateView`'s `state` from a
/// single call site, e.g.:
///
/// ```dart
/// RequestState<List<Song>> _state = const Loading();
///
/// void _load() {
///   runRequest(_repository.fetchSongs, onStateChange: (s) {
///     if (mounted) setState(() => _state = s);
///   });
/// }
/// ```
///
/// The returned [Future] always completes with the state produced by
/// *this* call — not by any later `retry()` — so direct `await` callers
/// that don't pass [onStateChange] still get a usable result.
Future<RequestState<T>> runRequest<T>(
  Future<T> Function() request, {
  Duration timeout = const Duration(seconds: 10),
  void Function(RequestState<T> state)? onStateChange,
}) async {
  onStateChange?.call(Loading<T>());

  try {
    final data = await request().timeout(timeout);
    final RequestState<T> state =
        _isEmptyResult(data) ? Empty<T>() : Success<T>(data);
    onStateChange?.call(state);
    return state;
  } catch (error) {
    final failure = Failure<T>(error, () {
      // Fire-and-forget: the retried attempt reports itself through
      // `onStateChange` exactly like the original call did. Callers that
      // need to await a retry's outcome should drive their own request
      // call rather than rely on this VoidCallback's return value — the
      // `RequestState.retry` contract (request_state.dart) is a
      // `VoidCallback`, not a `Future`-returning function.
      unawaited(runRequest<T>(
        request,
        timeout: timeout,
        onStateChange: onStateChange,
      ));
    });
    onStateChange?.call(failure);
    return failure;
  }
}

/// Whether [data] represents a successful-but-empty result (Requirement
/// 9.3): an empty [Iterable] (including [List]/[Set]) or an empty [Map].
/// Any other value — including `null` for a nullable `T` — is treated as a
/// non-empty [Success].
bool _isEmptyResult<T>(T data) {
  if (data is Iterable) return data.isEmpty;
  if (data is Map) return data.isEmpty;
  return false;
}
