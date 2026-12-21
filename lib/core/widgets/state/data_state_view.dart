// DataStateView<T> — Phase 5 of the UI Modernization & Production
// Readiness initiative (`.kiro/specs/ui-modernization-production-readiness`,
// tasks 24.1-24.2), implementing the `State_Widget` family's single-state
// render switch described in design.md's "State_Widget family" section.
//
// `build()` switches on `state` and renders exactly one of the four
// `RequestState` branches:
//   Loading -> skeletonBuilder (or the default shimmer skeleton below)
//   Success -> successBuilder(data)
//   Empty   -> emptyBuilder (or the default placeholder below)
//   Failure -> errorBuilder(error, retry) (or the default placeholder below)
//
// Task 24.2 note: `successBuilder` is an arbitrary widget-returning
// function, so the default loading placeholder cannot literally introspect
// its rendered layout. `_DefaultSkeleton` below instead renders a generic
// shimmer-wrapped list-item pattern (Requirement 9.2) that approximates the
// shape of most of this app's list/card success views. Screens whose
// success layout differs meaningfully should pass their own
// `skeletonBuilder`. The request-timeout-to-`Failure` mapping lives in
// `request_runner.dart`'s `runRequest` helper. The `emptyBuilder`/
// `errorBuilder` defaults below are minimal, sensible placeholders rather
// than final visual design.
//
// Task 29.2 note: the default `Empty` placeholder (`_DefaultEmptyState`)
// and the default `Failure` placeholder (`_DefaultErrorState`) each gained
// an icon-based illustration so neither reads as a bare line of text
// (Requirements 9.3, 9.4). The default `Loading` skeleton above was already
// `shimmer`-based from task 24.2, which already satisfies task 29.2's
// loading-state requirement. No Lottie/Rive asset exists in `assets/` for
// any of these three states (see each default widget's own doc comment),
// so none is fabricated here — see the task's final report for this
// explicit limitation.
library;

import 'package:flutter/material.dart';
import 'package:shimmer/shimmer.dart';

import '../../theme/design_tokens.dart';
import 'request_state.dart';
import '../../services/localization_service.dart';

/// Renders the single visible outcome of a [RequestState<T>] — never more
/// than one of loading/success/empty/error at a time (Property 16,
/// Requirements 9.1, 9.3, 9.4, 9.7).
class DataStateView<T> extends StatelessWidget {
  const DataStateView({
    super.key,
    required this.state,
    required this.successBuilder,
    this.skeletonBuilder,
    this.emptyBuilder,
    this.errorBuilder,
  });

  /// The current state of the request being rendered.
  final RequestState<T> state;

  /// Builds the success view from the resolved data.
  final Widget Function(BuildContext context, T data) successBuilder;

  /// Builds the loading placeholder.
  ///
  /// Defaults to [_DefaultSkeleton], a generic shimmer-wrapped skeleton
  /// approximating a typical list/card layout (Requirement 9.2). Pass a
  /// custom builder for screens whose success layout looks meaningfully
  /// different from that generic shape.
  final WidgetBuilder? skeletonBuilder;

  /// Builds the empty-state view.
  ///
  /// Defaults to [_DefaultEmptyState], a centered icon-plus-message
  /// placeholder describing the absence of results (Requirement 9.3).
  final WidgetBuilder? emptyBuilder;

  /// Builds the error-state view from the failure's error and its `retry`
  /// callback.
  ///
  /// Defaults to a centered message with a retry button wired to
  /// `state.retry` (Requirement 9.4).
  final Widget Function(BuildContext context, Object error, VoidCallback retry)?
      errorBuilder;

  @override
  Widget build(BuildContext context) {
    final state = this.state;
    return switch (state) {
      Loading<T>() => _buildLoading(context),
      Success<T>(data: final data) => successBuilder(context, data),
      Empty<T>() => _buildEmpty(context),
      Failure<T>(error: final error, retry: final retry) =>
        _buildError(context, error, retry),
    };
  }

  Widget _buildLoading(BuildContext context) {
    if (skeletonBuilder != null) return skeletonBuilder!(context);
    return const _DefaultSkeleton();
  }

  Widget _buildEmpty(BuildContext context) {
    if (emptyBuilder != null) return emptyBuilder!(context);
    return const _DefaultEmptyState();
  }

  Widget _buildError(
    BuildContext context,
    Object error,
    VoidCallback retry,
  ) {
    if (errorBuilder != null) return errorBuilder!(context, error, retry);
    return _DefaultErrorState(error: error, retry: retry);
  }
}

/// The default `Empty` placeholder used by [DataStateView] when no
/// [DataStateView.emptyBuilder] is supplied (Requirement 9.3, task 29.2).
///
/// Requirement 8.1 asks for a `lottie`/`rive` illustration on modernized
/// empty states, but no Lottie/Rive asset exists in `assets/` for a
/// generic, `T`-agnostic empty state (see task 29.2's notes for why one
/// isn't fabricated here). Instead this follows the icon-plus-text empty
/// state convention already used throughout this codebase (e.g.
/// `notifications_page.dart`'s `_buildEmptyState`,
/// `meditation_journey_page.dart`'s `_emptyState`): a large, muted icon
/// above the message, sourced from [DesignTokens] rather than a literal
/// color, so this generic default still reads as "no results" instead of
/// a bare line of text — without inventing a new binary asset.
class _DefaultEmptyState extends StatelessWidget {
  const _DefaultEmptyState();

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.of(context);
    return Center(
      child: Padding(
        padding: EdgeInsets.all(tokens.spacing[2]), // 16lp
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.inbox_outlined,
              size: 64,
              color: tokens.colors.unselectedIconColor,
            ),
            SizedBox(height: tokens.spacing[1]), // 8lp
            Text(
              context.tr('nothing_here_yet'),
              style: tokens.typography.body.copyWith(
                color: tokens.colors.unselectedIconColor,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

/// The default `Failure` placeholder used by [DataStateView] when no
/// [DataStateView.errorBuilder] is supplied (Requirement 9.4, task 29.2).
///
/// Like [_DefaultEmptyState], Requirement 8.1 asks for a `lottie`/`rive`
/// illustration on modernized failure states, but no such asset exists in
/// `assets/` (see task 29.2's notes). This follows the same icon-plus-text
/// convention already used by every failure/error view in this codebase
/// (e.g. `events_page.dart`, `class_days_list_screen.dart`,
/// `learnings_page.dart`'s `Icons.error_outline` treatment), sourcing the
/// icon color from [DesignTokens] rather than a literal, since no
/// error-specific color token exists yet — adding one is task 28.2's
/// "add missing token values before use" scope, not this task's.
class _DefaultErrorState extends StatelessWidget {
  const _DefaultErrorState({required this.error, required this.retry});

  final Object error;
  final VoidCallback retry;

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.of(context);
    return Center(
      child: Padding(
        padding: EdgeInsets.all(tokens.spacing[2]), // 16lp
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.error_outline,
              size: 64,
              color: tokens.colors.unselectedIconColor,
            ),
            SizedBox(height: tokens.spacing[1]), // 8lp
            Text(
              'Something went wrong: $error',
              style: tokens.typography.body.copyWith(
                color: tokens.colors.unselectedIconColor,
              ),
              textAlign: TextAlign.center,
            ),
            SizedBox(height: tokens.spacing[2]), // 16lp
            ElevatedButton(
              onPressed: retry,
              child: Text(context.tr('retry')),
            ),
          ],
        ),
      ),
    );
  }
}

/// The default `Loading` placeholder used by [DataStateView] when no
/// [DataStateView.skeletonBuilder] is supplied (Requirement 9.2).
///
/// `successBuilder` is an arbitrary widget-returning function, so this
/// cannot literally mirror whatever it renders. Instead it renders a
/// single [Shimmer]-wrapped block/line pattern — three rows shaped like a
/// typical list item (a leading avatar-sized circle plus two text lines of
/// different widths) — which approximates the shape of most of this app's
/// list/card success views closely enough to avoid a jarring swap once the
/// real content arrives, while staying a reasonable default for any `T`.
///
/// Follows this codebase's existing shimmer convention (see
/// `lib/core/widgets/shimmer_loading.dart`): `colors.surfaceElevated` base
/// / `colors.parchment` highlight — the one step of the surface ladder
/// that goes lighter in BOTH palettes, so the sweep does not invert into a
/// dark pulse on the dark canvas. A single [Shimmer] wraps every
/// placeholder box, per the `shimmer` package's own guidance, rather than
/// one [Shimmer] per box.
class _DefaultSkeleton extends StatelessWidget {
  const _DefaultSkeleton();

  static const int _rowCount = 3;

  @override
  Widget build(BuildContext context) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Shimmer.fromColors(
      baseColor: colors.surfaceElevated,
      highlightColor: colors.parchment,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            for (var i = 0; i < _rowCount; i++)
              Padding(
                padding: EdgeInsets.only(bottom: i == _rowCount - 1 ? 0 : 20),
                child: _SkeletonRow(fill: colors.surfaceElevated),
              ),
          ],
        ),
      ),
    );
  }
}

/// A single list-item-shaped row of the [_DefaultSkeleton]: a leading
/// avatar-sized circle plus two lines of text of differing widths.
class _SkeletonRow extends StatelessWidget {
  const _SkeletonRow({required this.fill});

  /// The placeholder block color, passed down from [_DefaultSkeleton] so
  /// the whole skeleton resolves the token once.
  final Color fill;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _skeletonBox(width: 48, height: 48, shape: BoxShape.circle),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _skeletonBox(width: double.infinity, height: 14),
              const SizedBox(height: 8),
              _skeletonBox(width: 120, height: 14),
            ],
          ),
        ),
      ],
    );
  }

  Widget _skeletonBox({
    required double width,
    required double height,
    BoxShape shape = BoxShape.rectangle,
  }) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: fill,
        shape: shape,
        borderRadius: shape == BoxShape.circle ? null : BorderRadius.circular(4),
      ),
    );
  }
}
