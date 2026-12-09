import 'dart:developer' as developer;

import 'package:flutter/foundation.dart'
    show debugPrint, kDebugMode, kProfileMode;

/// Cold-start instrumentation for `main()`.
///
/// Every initializer `main()` runs before `runApp()` is time the user spends
/// staring at the motionless native splash (`FlutterNativeSplash.preserve()`
/// is called at the top of `main()`, `remove()` only after the first Flutter
/// frame). [StartupTrace] makes that window measurable:
///
///   * [start] is the first statement of `main()` and starts the stopwatch.
///   * [mark] logs one `[startup] <label> took <X>ms (t+<Y>ms)` line per step
///     and records it for [summary]. Logging goes through [debugPrint] rather
///     than `developer.log` on purpose: `developer.log` output is dropped on
///     profile builds (it only reaches the VM service), and profile builds are
///     the only ones whose startup numbers are worth quoting.
///   * [beginSpan]/[mark] emit a `TimelineTask` span per step, so the same
///     steps also show up in DevTools' timeline and in `--trace-startup`
///     output.
///
/// Logging and Timeline spans are gated on `kDebugMode || kProfileMode`: a
/// release build pays only for the [Stopwatch].
class StartupTrace {
  StartupTrace._();

  static const bool _verbose = kDebugMode || kProfileMode;

  static final Stopwatch _watch = Stopwatch();
  static final List<_StartupMark> _marks = <_StartupMark>[];

  /// Starts (or restarts) the trace. Call as the first statement of `main()`.
  static void start() {
    _marks.clear();
    _watch
      ..reset()
      ..start();
    if (_verbose) {
      debugPrint('[startup] trace started');
    }
  }

  /// Milliseconds elapsed since [start].
  static int get elapsedMs => _watch.elapsedMilliseconds;

  /// Opens a timeline span for [label]. Pass the returned task back to [mark]
  /// to close it. Returns null when tracing is disabled (release builds).
  static developer.TimelineTask? beginSpan(String label) {
    if (!_verbose) return null;
    final developer.TimelineTask task = developer.TimelineTask();
    task.start(label);
    return task;
  }

  /// Records that [label] finished, optionally after [tookMs], closing [span].
  static void mark(String label, [int? tookMs, developer.TimelineTask? span]) {
    final int at = _watch.elapsedMilliseconds;
    _marks.add(_StartupMark(label, tookMs, at));
    if (!_verbose) return;
    span?.finish();
    final String took = tookMs == null ? '' : ' took ${tookMs}ms';
    debugPrint('[startup] $label$took (t+${at}ms)');
  }

  /// Logs every recorded step in order, plus the total elapsed time.
  static void summary() {
    if (!_verbose) return;
    debugPrint('[startup] ---- summary ----');
    for (final _StartupMark m in _marks) {
      final String took = m.tookMs == null ? '-' : '${m.tookMs}ms';
      debugPrint('[startup]   ${m.label}: $took (t+${m.atMs}ms)');
    }
    debugPrint('[startup] ---- total ${_watch.elapsedMilliseconds}ms ----');
  }
}

class _StartupMark {
  const _StartupMark(this.label, this.tookMs, this.atMs);

  final String label;
  final int? tookMs;
  final int atMs;
}
