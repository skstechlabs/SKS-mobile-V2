import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

/// Wraps [child] with a brief `flutter_animate`-driven scale-down while the
/// pointer is held down on it, giving primary buttons/cards tactile press
/// feedback (Requirement 8.1 — button presses).
///
/// Purely presentational: it listens for pointer down/up/cancel via a
/// [Listener], which never participates in the gesture arena, so it never
/// intercepts, delays, or blocks the taps handled by whatever
/// `GestureDetector`/`InkWell`/`ElevatedButton` sits underneath [child].
/// This keeps the wrapped control's existing navigation/business logic and
/// response time unchanged (Requirement 8.4), including on auth/payment
/// critical-path controls.
///
/// Task 29.6 (Requirement 8.7): this press-scale effect is purely
/// decorative micro-interaction, not a functional loading indicator, so
/// while the OS-level reduce-motion accessibility setting is enabled
/// (`MediaQuery.disableAnimationsOf(context)`) it is skipped entirely —
/// [child] renders with no scale transform at all, pressed or not, instead
/// of animating over [duration].
class PressScale extends StatefulWidget {
  final Widget child;

  /// Scale factor applied while pressed. Defaults to a subtle 0.96.
  final double scale;

  /// Duration of the press/release transition. Kept at 600ms or less
  /// (Requirement 8.2); defaults to a snappy 120ms.
  final Duration duration;

  PressScale({
    super.key,
    required this.child,
    this.scale = 0.96,
    this.duration = const Duration(milliseconds: 120),
  }) : assert(duration.inMilliseconds <= 600,
            'PressScale animations must stay at 600ms or less (Requirement 8.2)');

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    // Requirement 8.7: reduce-motion suppresses this non-essential
    // micro-interaction entirely rather than merely speeding it up — the
    // child never gets a scale transform, pressed or not.
    if (MediaQuery.disableAnimationsOf(context)) {
      return Listener(
        onPointerDown: (_) => _setPressed(true),
        onPointerUp: (_) => _setPressed(false),
        onPointerCancel: (_) => _setPressed(false),
        child: widget.child,
      );
    }
    return Listener(
      onPointerDown: (_) => _setPressed(true),
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: widget.child.animate(target: _pressed ? 1 : 0).scaleXY(
          end: widget.scale, duration: widget.duration, curve: Curves.easeOut),
    );
  }
}
