// SuccessFeedback — Phase 5 of the UI Modernization & Production Readiness
// initiative (`.kiro/specs/ui-modernization-production-readiness`, task
// 24.6), implementing the `State_Widget` family's success-feedback member
// described in design.md's "State_Widget family" section:
//
//   "`SuccessFeedback` (used for save/payment-confirmation flows) is a
//   separate, small timer-driven widget ... Shows `message`, calls
//   onDismiss after `duration` unless the user dismisses or navigates away
//   first; always wraps the message in a SemanticsService.announce call at
//   display time (Requirement 9.6, 13.10)."
//
// Unlike `DataStateView` (which renders one of four *mutually exclusive*
// request outcomes), `SuccessFeedback` is a transient confirmation banner a
// screen shows *on top of* its already-resolved content after an operation
// like a form save or payment step succeeds (Requirement 9.6) — it does not
// replace the screen's content and does not know about `RequestState`.
//
// API note: this file keeps the public `SuccessFeedback` the `StatelessWidget`
// described in design.md, delegating to a private `StatefulWidget` that owns
// the dismiss timer — the same split `AppFormField` uses in
// `lib/core/widgets/form/app_form_field.dart` to keep its own public API a
// `StatelessWidget` while still needing mutable state internally.
//
// Announcement API note: like `AppFormField`, this uses
// `SemanticsService.sendAnnouncement` rather than the deprecated
// `SemanticsService.announce` — design.md's prose describes the *intent*
// ("announce to screen readers"), not a mandate to use the deprecated API.
//
// Visual-treatment note: the banner background sources from
// `DesignTokens`' `AppColorTokens.success` (added by task 28.2, Requirement
// 6.7 — a missing token value added to Design_Tokens before use rather than
// hardcoded in this widget). `success` matches `AppTheme.success`
// (`Colors.green[700]`), the same convention already used by every
// save/payment-confirmation `SnackBar` in this codebase (e.g.
// `profile_edit_screen.dart`, `reminders_screen.dart`, `events_page.dart`),
// so adopting the token does not change this widget's rendered color.
// Status is conveyed by a checkmark icon *and* text in addition to color,
// not color alone (Requirement 13.6).
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../../theme/design_tokens.dart';

/// A transient, auto-dismissing confirmation banner for save/payment-
/// confirmation flows (Requirement 9.6).
///
/// Renders [message] as a visible banner. [onDismiss] fires automatically
/// once [duration] elapses, unless the user dismisses the banner first (via
/// its close button) or the widget is removed from the tree first (e.g. the
/// screen is navigated away from) — in either of those cases the pending
/// auto-dismiss is cancelled rather than firing afterward, and [onDismiss]
/// is called at most once.
///
/// The message is also announced to assistive technology via
/// `SemanticsService.sendAnnouncement` the moment it is first displayed
/// (Requirement 13.10), independent of whether [onDismiss] is ever called.
///
/// This widget does not remove itself from the tree — it only calls
/// [onDismiss]; the caller is expected to stop rendering it (e.g. via
/// `setState`, or by popping the route it was shown on) in response.
class SuccessFeedback extends StatelessWidget {
  const SuccessFeedback({
    super.key,
    required this.message,
    this.duration = const Duration(seconds: 3),
    this.onDismiss,
  });

  /// The confirmation message shown and announced.
  final String message;

  /// How long the banner stays visible before auto-dismissing. Defaults to
  /// 3 seconds (Requirement 9.6).
  final Duration duration;

  /// Called at most once: either when [duration] elapses, or when the user
  /// dismisses the banner first via its close button. Not called if the
  /// widget is removed from the tree before either of those happens.
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    return _SuccessFeedbackBody(
      message: message,
      duration: duration,
      onDismiss: onDismiss,
    );
  }
}

/// Internal stateful implementation. Kept private so the public
/// [SuccessFeedback] can remain the `StatelessWidget` described in
/// design.md, while still owning the dismiss [Timer] and the "already
/// dismissed" flag across rebuilds, which a stateless widget cannot do on
/// its own.
class _SuccessFeedbackBody extends StatefulWidget {
  const _SuccessFeedbackBody({
    required this.message,
    required this.duration,
    required this.onDismiss,
  });

  final String message;
  final Duration duration;
  final VoidCallback? onDismiss;

  @override
  State<_SuccessFeedbackBody> createState() => _SuccessFeedbackBodyState();
}

class _SuccessFeedbackBodyState extends State<_SuccessFeedbackBody> {
  Timer? _timer;

  /// Guards against calling [SuccessFeedback.onDismiss] more than once —
  /// whichever of the auto-dismiss timer or a manual dismiss happens first
  /// sets this, and the other path becomes a no-op.
  bool _dismissed = false;

  /// Guards against re-announcing [SuccessFeedback.message] on every
  /// subsequent `didChangeDependencies` call (e.g. a theme/locale change)
  /// — it is only announced once, the first time this widget is displayed.
  bool _announced = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(widget.duration, _handleAutoDismiss);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_announced) return;
    _announced = true;

    // Requirement 13.10: announce the status change the moment it is
    // displayed, independent of whether/how it is later dismissed.
    //
    // This lives in `didChangeDependencies` rather than `initState`:
    // `View.of`/`Directionality.of` establish an `InheritedWidget`
    // dependency, which `initState` runs too early to do safely (Flutter
    // asserts against establishing such a dependency before `initState`
    // has completed) — `didChangeDependencies` is the earliest lifecycle
    // method where that lookup is safe, and it still runs as part of this
    // widget's first build, i.e. still "at display time".
    SemanticsService.sendAnnouncement(
      View.of(context),
      widget.message,
      Directionality.of(context),
    );
  }

  @override
  void dispose() {
    // Cancels any pending auto-dismiss so it never fires after this widget
    // (e.g. removed because the screen was navigated away from) is gone —
    // `Timer.cancel()` is safe to call even if the timer already fired.
    _timer?.cancel();
    super.dispose();
  }

  void _handleAutoDismiss() {
    // Defensive: `dispose()` already cancels `_timer`, so this should never
    // run after unmount, but guard with `mounted` anyway rather than risk
    // calling back with a disposed widget's state.
    if (_dismissed || !mounted) return;
    _dismissed = true;
    widget.onDismiss?.call();
  }

  void _handleManualDismiss() {
    if (_dismissed) return;
    _dismissed = true;
    _timer?.cancel();
    widget.onDismiss?.call();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.of(context);

    return Material(
      type: MaterialType.transparency,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: tokens.spacing[2], // 16lp
          vertical: tokens.spacing[1], // 8lp
        ),
        decoration: BoxDecoration(
          color: tokens.colors.success,
          borderRadius: BorderRadius.circular(tokens.radius[1]), // 12lp
        ),
        child: Row(
          children: [
            Icon(Icons.check_circle, color: tokens.colors.onAccent),
            SizedBox(width: tokens.spacing[1]),
            Expanded(
              child: Text(
                widget.message,
                style: tokens.typography.body
                    .copyWith(color: tokens.colors.onAccent),
              ),
            ),
            IconButton(
              icon: Icon(Icons.close, color: tokens.colors.onAccent),
              tooltip: MaterialLocalizations.of(context).closeButtonLabel,
              onPressed: _handleManualDismiss,
            ),
          ],
        ),
      ),
    );
  }
}
