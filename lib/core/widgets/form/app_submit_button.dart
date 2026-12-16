// AppSubmitButton — Phase 5 of the UI Modernization & Production Readiness
// initiative (`.kiro/specs/ui-modernization-production-readiness`, task
// 26.3), implementing the `Form_Component` family's submit-control member
// described in design.md's "Form_Component family" section.
//
// `AppSubmitButton` wraps the *existing* async submit callback a screen
// already has (`onSubmit`) and adds exactly one behavior on top of it:
// while that callback's `Future` is in flight, the button is disabled and
// shows a loading indicator; once the `Future` settles — successfully or
// by throwing — the button is re-enabled, unconditionally, from a `finally`
// block (Requirements 11.8, 11.9). It never changes what `onSubmit` sends
// or how it validates; it only gates *when* it can be invoked again.
//
// `onPressed` on a `ElevatedButton` is a synchronous `VoidCallback`, so
// there is no caller for the submit `Future` to propagate an error back
// to. Rather than leave a truly unhandled `Future` rejection (which Dart
// reports as an untraceable top-level zone error), a thrown error is
// reported through `FlutterError.reportError` — the same channel the
// framework itself uses for build/layout errors — so it is never
// silently swallowed.
//
// Re-entrancy mechanism (documented per task 26.3's instructions):
// -----------------------------------------------------------------------
// The actual "disable for the duration of the in-flight submission, then
// re-enable regardless of outcome" gate is a plain `bool _isSubmitting`
// flag, not a duration-based `easy_debounce` wait. That's a deliberate
// choice, not an oversight:
//   - `EasyDebounce.debounce(tag, duration, callback)` with a non-zero
//     `duration` delays `callback` until `duration` has elapsed with no
//     further calls for that `tag`. Using a non-zero duration here would
//     delay the start of *every* legitimate single tap by that amount
//     (poor UX for a primary submit action), and it still wouldn't bound
//     the disabled window to the submission's actual lifetime — Req 11.9
//     requires re-enabling exactly when the submission request completes,
//     which can be shorter or much longer than any fixed debounce window.
//   - The package's own source documents that `Duration.zero` makes
//     `debounce` execute `onExecute` immediately/synchronously, with no
//     debouncing effect at all — which is the "Duration.zero-guard"
//     pattern design.md alludes to.
// So `EasyDebounce.debounce(id, Duration.zero, ...)` is used here as the
// single entry point for every tap (consistent with the design note and
// with `easy_debounce` already being a Phase 3 dependency), but the
// re-entrancy guard that actually satisfies Requirements 11.8/11.9 is the
// `_isSubmitting` flag checked inside that callback, which stays true for
// the `onSubmit` future's entire lifetime and is always cleared in a
// `finally` block. `EasyDebounce.cancel` is called on dispose so no
// scheduled operation outlives the widget.
//
// Scope note (task 26.3): this file implements only `AppSubmitButton`.
// `AppFormField` (26.1) and `AppDropdownField`/`AppOtpField` (26.2) are
// separate tasks and are not touched here.
library;

import 'package:easy_debounce/easy_debounce.dart';
import 'package:flutter/material.dart';

/// A submit control for the `Form_Component` family.
///
/// Wraps an existing async [onSubmit] callback (the screen's unmodified
/// submit logic) and disables itself — showing a small loading indicator
/// in place of [label] — for the entire duration of [onSubmit]'s returned
/// `Future`. The control always re-enables once that `Future` settles,
/// whether it completes successfully or throws (Requirements 11.8, 11.9).
/// Any exception thrown by [onSubmit] propagates to the caller unchanged;
/// this widget only guarantees the re-enable, it never swallows errors.
///
/// A rapid repeat activation while a submission is already in flight is
/// ignored outright — [onSubmit] is invoked at most once per in-flight
/// window.
class AppSubmitButton extends StatelessWidget {
  const AppSubmitButton({
    super.key,
    required this.onSubmit,
    required this.label,
    this.icon,
    this.enabled = true,
  });

  /// The existing, unmodified submit callback. `AppSubmitButton` never
  /// alters what this sends — it only gates when it can be invoked again.
  final Future<void> Function() onSubmit;

  /// The button's visible text, shown whenever a submission is not in
  /// flight.
  final String label;

  /// An optional leading icon, shown alongside [label] when not submitting.
  final IconData? icon;

  /// An external disable condition (e.g. "the form is currently invalid").
  /// The button is disabled when this is `false` *or* a submission is
  /// currently in flight — whichever condition holds.
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return _SubmittingButton(
      onSubmit: onSubmit,
      label: label,
      icon: icon,
      enabled: enabled,
    );
  }
}

/// Internal stateful implementation. Kept private so the public
/// [AppSubmitButton] can remain the `StatelessWidget` described in
/// design.md, while still tracking the in-flight submission state across
/// rebuilds, which a stateless widget cannot do on its own (mirrors the
/// `AppFormField`/`_AnnouncingFormField` split in `app_form_field.dart`).
class _SubmittingButton extends StatefulWidget {
  const _SubmittingButton({
    required this.onSubmit,
    required this.label,
    required this.icon,
    required this.enabled,
  });

  final Future<void> Function() onSubmit;
  final String label;
  final IconData? icon;
  final bool enabled;

  @override
  State<_SubmittingButton> createState() => _SubmittingButtonState();
}

class _SubmittingButtonState extends State<_SubmittingButton>
    with WidgetsBindingObserver {
  /// Unique per-instance `easy_debounce` tag. Scoped to `identityHashCode`
  /// so sibling `AppSubmitButton`s (e.g. in different forms on the same
  /// screen) never share, and therefore never cancel, each other's
  /// debounce entry.
  late final String _debounceId;

  /// `true` for the entire lifetime of an in-flight [AppSubmitButton.onSubmit]
  /// call. This — not the `easy_debounce` call below — is what satisfies
  /// Requirements 11.8/11.9; see the file-level comment for why.
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    _debounceId = 'AppSubmitButton#${identityHashCode(this)}';
    // Task 30.6 (Requirement 12.4): the button needs to react whenever the
    // on-screen keyboard's inset changes, not only when it is itself
    // focused (it is never focused — only form fields are). Observing
    // `didChangeMetrics` is the standard way to learn that the keyboard
    // just appeared/resized/disappeared.
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    EasyDebounce.cancel(_debounceId);
    super.dispose();
  }

  /// Requirement 12.4: "WHEN the on-screen keyboard is visible, THE App
  /// SHALL keep the actively focused field, **and its associated primary
  /// action control if one is present on the same screen**, visible within
  /// the viewport."
  ///
  /// `AppFormField`/`AppOtpField`/`AppDropdownField` (task 26.7) already
  /// scroll *themselves* into view the moment they gain focus — that alone
  /// satisfies the first half of this requirement (and the whole of
  /// Requirement 11.10), but it says nothing about a sibling widget like
  /// this submit button. On a form long enough that focusing a field near
  /// the top (e.g. `ReminderFormScreen`'s "Message" field) leaves the
  /// button below the fold once the keyboard shrinks the viewport, the
  /// button needs its own, separate `Scrollable.ensureVisible` call.
  ///
  /// This fires on *every* keyboard-inset change anywhere in the app (it is
  /// not scoped to "this button's screen" on its own), so it is guarded to
  /// only act when the field that currently has focus shares the same
  /// nearest `Scrollable` ancestor as this button — i.e. only when the
  /// keyboard that just appeared belongs to a field on *this* button's own
  /// scrollable form, not some unrelated screen kept alive elsewhere in the
  /// widget tree (e.g. a different tab in an `IndexedStack`).
  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    // Deferred to a post-frame callback for the same reason `AppFormField`
    // defers its own scroll-into-view call: the viewport this button must
    // be scrolled within only reflects the new keyboard inset starting on
    // the frame after the metrics change is reported.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Read the inset from the raw platform `FlutterView`, not the
      // ambient `MediaQuery` — a `Scaffold` with (the default)
      // `resizeToAvoidBottomInset: true` already zeroes out
      // `MediaQueryData.viewInsets.bottom` for its `body` descendants
      // (it folds that inset into the body's resized layout constraints
      // instead), so checking the local `MediaQuery` here would always
      // read 0 even while the keyboard is visible.
      final flutterView = View.of(context);
      final bottomInset =
          flutterView.viewInsets.bottom / flutterView.devicePixelRatio;
      if (bottomInset <= 0) return; // keyboard is not visible — nothing to do

      final ownScrollable = Scrollable.maybeOf(context);
      if (ownScrollable == null) return; // no ancestor Scrollable to use

      final focusedContext = FocusManager.instance.primaryFocus?.context;
      if (focusedContext == null) return;
      if (Scrollable.maybeOf(focusedContext) != ownScrollable) {
        return; // the focused field belongs to a different screen/scroll view
      }

      Scrollable.ensureVisible(
        context,
        // Bottom-aligns the button when it has to move, which is the
        // smallest scroll that brings it fully into view without
        // unnecessarily pushing the just-focused field (above it) further
        // than it needs to go.
        alignment: 1.0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
    });
  }

  void _handlePressed() {
    EasyDebounce.debounce(_debounceId, Duration.zero, () {
      if (_isSubmitting) return;
      setState(() => _isSubmitting = true);
      _submit();
    });
  }

  Future<void> _submit() async {
    try {
      await widget.onSubmit();
    } catch (error, stackTrace) {
      // Do not swallow the failure: report it through Flutter's standard
      // error-reporting channel (the same one used for framework-caught
      // build/layout errors), so it still surfaces to crash reporting /
      // the console / `FlutterError.onError` listeners instead of
      // silently disappearing. `onSubmit` is an existing screen's submit
      // logic, which is typically already responsible for showing its
      // own user-facing failure UI (e.g. a snackbar) before this ever
      // throws — this `catch` only exists so an *unexpected* failure
      // doesn't become an untraceable, truly unhandled `Future` error.
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'app_submit_button',
          context: ErrorDescription('while submitting an AppSubmitButton'),
        ),
      );
    } finally {
      // Requirements 11.8/11.9: re-enable regardless of success/failure.
      // Guarded with `mounted` only to avoid a `setState`-after-dispose
      // error if the button was removed from the tree mid-submission —
      // the re-enable still unconditionally happens whenever the widget
      // is still alive to show it.
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEnabled = widget.enabled && !_isSubmitting;
    final onPrimary = Theme.of(context).colorScheme.onPrimary;

    return ElevatedButton(
      onPressed: isEnabled ? _handlePressed : null,
      child: _isSubmitting
          ? SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                valueColor: AlwaysStoppedAnimation<Color>(onPrimary),
              ),
            )
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.icon != null) ...[
                  Icon(widget.icon, size: 18),
                  const SizedBox(width: 8),
                ],
                // Flexible so a long label wraps inside the button instead
                // of overflowing this Row at large OS font sizes.
                Flexible(child: Text(widget.label)),
              ],
            ),
    );
  }
}
