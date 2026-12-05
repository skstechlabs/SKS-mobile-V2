// UI Modernization — fail-soft Lottie/Rive asset fallback (Phase 5, task
// 29.3, `.kiro/specs/ui-modernization-production-readiness`).
//
// Task 29.2 (`lib/core/widgets/state/data_state_view.dart`) already found
// and documented that **no `.json` (Lottie) or `.riv` (Rive) binary asset
// exists anywhere under `assets/` in this codebase**, and deliberately did
// not fabricate one. A `grep` for `Lottie.asset(`/`Lottie.network(`/
// `RiveAnimation.asset(`/`RiveAnimation.network(` across `lib/` for this
// task confirms the same: there is still no call site that renders a
// Lottie or Rive animation anywhere in this app. `flutter_animate` (task
// 29.1 — `press_scale.dart` and the card-entrance animations) is unrelated:
// it only animates existing widgets and never loads a Lottie/Rive asset.
//
// Requirement 8.6 ("IF a Lottie or Rive animation asset fails to load,
// THEN ... display the underlying screen or component in its static,
// non-animated final state without blocking user interaction") therefore
// has no existing call site to retrofit. What this task adds instead is
// the reusable wrapper — [AnimationAsset] — that the *next* Lottie/Rive
// asset added to this app (once a designer supplies the actual `.json`/
// `.riv` file; see task 29.2's notes) is expected to be built with, so the
// fail-soft behavior is correct by construction from that asset's first
// call site rather than retrofitted later.
//
// [AnimationAsset.lottie] and [AnimationAsset.rive] both take a required
// [fallback] widget rather than an optional one: there is no safe,
// generic default for "the static final frame" of an animation whose
// pixels this wrapper has never seen — an empty box would not satisfy
// Requirement 8.6's "display ... its static ... final state", so the
// caller that actually knows what the finished screen/component looks
// like must supply it. Neither path ever wraps [fallback] (or the
// in-progress animation) in an `AbsorbPointer`/`IgnorePointer`/modal
// barrier, so whatever interactive content the caller puts in [fallback]
// (e.g. a `GestureDetector`/button) keeps receiving taps exactly as if no
// animation wrapper were present — that is what keeps the fallback "without
// blocking interaction".
//
// Rive-specific note: the installed `rive: ^0.14.11` is the new Rive
// Renderer API — it has no `RiveAnimation.asset`/`.network` convenience
// widget; loading goes through `FileLoader.fromAsset`/`RiveWidgetBuilder`
// instead (see `rive_builder.dart`). Constructing a `rive.Factory` (e.g.
// `Factory.rive`/`Factory.flutter`) is also where this app's current
// environment actually fails today: `rive_native`'s platform binaries
// have not been set up here (`dart run rive_native:setup`), so merely
// evaluating `Factory.rive` throws a synchronous `ArgumentError` — before
// any asset is even read. [AnimationAsset.rive] evaluates the caller's
// [riveFactory] lazily inside its own `initState`, inside a `try`/`catch`,
// specifically so that failure (just as much a "Rive asset fails to load"
// case, from the caller's perspective, as a missing/corrupt `.riv` file)
// also falls back to the static [fallback] instead of crashing the widget
// tree — the file-not-found/decode-failure path (via
// `RiveWidgetBuilder`'s own `RiveFailed` state) is handled the same way.
library;

import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart' as lottie;
import 'package:rive/rive.dart' as rive;

/// Renders a Lottie or Rive animation asset, falling back to a static
/// [Widget] — without ever blocking interaction on it — the moment that
/// asset fails to load (Requirement 8.6).
///
/// There is deliberately no plain default constructor: build one through
/// [AnimationAsset.lottie] or [AnimationAsset.rive] depending on which
/// asset format the (future) call site uses.
class AnimationAsset extends StatelessWidget {
  const AnimationAsset._(this._builder, {super.key});

  final WidgetBuilder _builder;

  /// Renders the Lottie composition at [asset] (a `.json`/`.zip` entry in
  /// `assets/`, registered in `pubspec.yaml` like any other asset).
  ///
  /// On any load/decode error — caught via `Lottie.asset`'s own
  /// `errorBuilder` — renders [fallback] in its place, unwrapped by any
  /// pointer-blocking widget (Requirement 8.6).
  factory AnimationAsset.lottie({
    Key? key,
    required String asset,
    required Widget fallback,
    BoxFit fit = BoxFit.contain,
    bool repeat = true,
    double? width,
    double? height,
  }) {
    return AnimationAsset._(
      (context) => lottie.Lottie.asset(
        asset,
        fit: fit,
        repeat: repeat,
        width: width,
        height: height,
        errorBuilder: (context, error, stackTrace) => fallback,
      ),
      key: key,
    );
  }

  /// Renders the Rive artboard/state machine loaded from [asset] (a
  /// `.riv` entry in `assets/`, registered in `pubspec.yaml`).
  ///
  /// Falls back to [fallback], without blocking interaction, when:
  ///  - the asset is missing/fails to decode (surfaced by
  ///    `RiveWidgetBuilder` as its `RiveFailed` state), or
  ///  - constructing [riveFactory] itself throws — which is exactly what
  ///    happens today in an environment where `rive_native`'s platform
  ///    binaries have not been set up (see this file's header comment).
  ///
  /// [loading] is shown only while the asset is still being read; it
  /// defaults to an empty box since the loading *state* itself (a
  /// shimmer/spinner) is this app's existing, separate convention (task
  /// 29.2) and is deliberately not duplicated here.
  factory AnimationAsset.rive({
    Key? key,
    required String asset,
    required Widget fallback,
    Widget loading = const SizedBox.shrink(),
    rive.Factory Function() riveFactory = _defaultRiveFactory,
    rive.ArtboardSelector artboardSelector = const rive.ArtboardDefault(),
    rive.StateMachineSelector stateMachineSelector =
        const rive.StateMachineDefault(),
  }) {
    return AnimationAsset._(
      (context) => _RiveAssetView(
        asset: asset,
        fallback: fallback,
        loading: loading,
        riveFactory: riveFactory,
        artboardSelector: artboardSelector,
        stateMachineSelector: stateMachineSelector,
      ),
      key: key,
    );
  }

  @override
  Widget build(BuildContext context) => _builder(context);
}

rive.Factory _defaultRiveFactory() => rive.Factory.rive;

class _RiveAssetView extends StatefulWidget {
  const _RiveAssetView({
    required this.asset,
    required this.fallback,
    required this.loading,
    required this.riveFactory,
    required this.artboardSelector,
    required this.stateMachineSelector,
  });

  final String asset;
  final Widget fallback;
  final Widget loading;
  final rive.Factory Function() riveFactory;
  final rive.ArtboardSelector artboardSelector;
  final rive.StateMachineSelector stateMachineSelector;

  @override
  State<_RiveAssetView> createState() => _RiveAssetViewState();
}

class _RiveAssetViewState extends State<_RiveAssetView> {
  rive.FileLoader? _loader;
  bool _setupFailed = false;

  @override
  void initState() {
    super.initState();
    _setUpLoader();
  }

  @override
  void didUpdateWidget(_RiveAssetView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.asset != oldWidget.asset) {
      _loader?.dispose();
      _setUpLoader();
    }
  }

  void _setUpLoader() {
    // Evaluated here, synchronously, inside this `try`/`catch` — not at a
    // call site's argument position — so that a `riveFactory()` failure
    // (e.g. `rive_native`'s platform binaries not being set up; see this
    // file's header comment) is caught exactly like an asset load failure
    // instead of crashing the widget tree.
    try {
      _loader = rive.FileLoader.fromAsset(
        widget.asset,
        riveFactory: widget.riveFactory(),
      );
      _setupFailed = false;
    } catch (_) {
      _loader = null;
      _setupFailed = true;
    }
  }

  @override
  void dispose() {
    // `RiveWidgetBuilder` only disposes the controller/view-model it
    // creates from this loader's file — the loader (and the file it owns)
    // is this widget's own resource to release (see `RiveWidgetBuilder`'s
    // `dispose()` comment, "Don't dispose the file because it's owned by
    // the parent widget").
    _loader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final loader = _loader;
    if (_setupFailed || loader == null) {
      return widget.fallback;
    }

    return rive.RiveWidgetBuilder(
      fileLoader: loader,
      artboardSelector: widget.artboardSelector,
      stateMachineSelector: widget.stateMachineSelector,
      builder: (context, state) => switch (state) {
        rive.RiveLoading() => widget.loading,
        rive.RiveLoaded(controller: final controller) =>
          rive.RiveWidget(controller: controller),
        rive.RiveFailed() => widget.fallback,
      },
    );
  }
}
