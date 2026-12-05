// RequestState<T> — Phase 5 of the UI Modernization & Production Readiness
// initiative (`.kiro/specs/ui-modernization-production-readiness`, task
// 24.1), implementing the `State_Widget` family's state machine described
// in design.md's "State_Widget family" section.
//
// A single sealed hierarchy shared by every screen that fetches data,
// instead of each screen hand-rolling `isLoading`/`error` booleans. A
// request is always in exactly one of these four states, which is what lets
// `DataStateView` (in `data_state_view.dart`) render exactly one visible
// outcome at a time (Property 16, Requirements 9.1, 9.3, 9.4, 9.7).
library;

import 'package:flutter/foundation.dart';

/// The state of a single data request, parameterized by the type [T] of the
/// data it resolves to on success.
///
/// This is a Dart 3 `sealed` class: the only subtypes are [Loading],
/// [Success], [Empty], and [Failure], declared in this file. That closure
/// lets callers exhaustively `switch` on a [RequestState] (as
/// `DataStateView.build()` does) without a `default`/`else` branch, so the
/// compiler — not a runtime check — guarantees every state is handled.
sealed class RequestState<T> {
  const RequestState();
}

/// The request has not yet resolved. Rendered as a skeleton-loading
/// placeholder (Requirement 9.2), never as a blank view, and never shown
/// indefinitely (Requirement 9.7) — every [Loading] is expected to be
/// followed by a [Success], [Empty], or [Failure] once the underlying
/// request settles or times out.
final class Loading<T> extends RequestState<T> {
  const Loading();
}

/// The request resolved with at least one result.
final class Success<T> extends RequestState<T> {
  const Success(this.data);

  /// The resolved data.
  final T data;
}

/// The request resolved successfully but returned zero results
/// (Requirement 9.3).
final class Empty<T> extends RequestState<T> {
  const Empty();
}

/// The request failed — a network/server error (Requirement 9.4) or a
/// request that did not resolve within its configured timeout
/// (Requirement 9.8), both of which map to this same state.
final class Failure<T> extends RequestState<T> {
  const Failure(this.error, this.retry);

  /// The underlying error/exception that caused the failure.
  final Object error;

  /// Re-issues the original request. Wired to the retry action offered by
  /// the error-state widget (Requirement 9.4) so activating it re-runs the
  /// request without navigating away from the current screen
  /// (Requirement 9.5).
  final VoidCallback retry;
}
