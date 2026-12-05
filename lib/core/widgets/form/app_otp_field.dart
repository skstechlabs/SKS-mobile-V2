// AppOtpField — Phase 5 of the UI Modernization & Production Readiness
// initiative (`.kiro/specs/ui-modernization-production-readiness`, task
// 26.2), implementing the `Form_Component` family's one-time-passcode
// member described in design.md's "Form_Component family" section:
//
//   class AppOtpField extends StatelessWidget { /* wraps Pinput */ }
//
// Package API note: `pinput`'s `Pinput` widget already has its own
// `validator`/`errorText`/`pinputAutovalidateMode`, but that validation
// path is entirely private to `Pinput`'s own `State` (there is no public
// `GlobalKey<PinputState>` or similar hook) and therefore cannot be driven
// by an ambient `FormBuilderState.validate()`/`.saveAndValidate()` call the
// way `AppFormField`'s `FormBuilderTextField` and `AppDropdownField`'s
// `DropdownButton2` both are. To let `AppOtpField` register under [name]
// and participate in `FormBuilderState.value`/`.validate()` like every
// other `Form_Component`, this file wraps the plain `Pinput` widget inside
// a private `FormBuilderField<String>` (`_PinputField`) and drives the
// visible/announced error entirely from *that* field's own
// `FormFieldState.errorText` — `Pinput.validator`/`errorText` are
// deliberately left unset so there is exactly one source of truth for
// validation, matching `AppFormField`/`AppDropdownField`.
//
// Mirrors `AppFormField` (task 26.1) and `AppDropdownField` (task 26.2) in
// exactly two respects:
//   1. A visible `Text` label, always rendered above the field
//      (Requirement 11.7 — rendering OTP entry via `pinput`).
//   2. An explicit `SemanticsService.sendAnnouncement` call whenever
//      validation newly fails (e.g. an incomplete or rejected code),
//      announcing the error message at the moment it becomes visible
//      (Requirements 13.8, 13.9, applied here the same way `AppFormField`
//      applies them).
//
// Task 26.7 adds a third thing, from the same focus-gained signal (here,
// `_PinputFieldState.effectiveFocusNode`, the same `FocusNode` passed to
// the rendered `Pinput`): a `Scrollable.ensureVisible` call that scrolls
// the pin boxes above the on-screen keyboard once they gain focus
// (Requirement 11.10).
//
// The pin boxes' border/fill colors come from `Theme.of(context)`/
// `DesignTokens.of(context)` (`colorScheme.outline`/`primary`/`error`,
// `DesignTokens.radius`) rather than `pinput`'s own hardcoded example
// defaults, matching `AppFormField`'s "no hardcoded literal" styling norm.
//
// Scope note (task 26.2): this file implements only `AppOtpField`. See
// `app_dropdown_field.dart` for `AppDropdownField<T>`. `AppSubmitButton`
// (task 26.3) and migrating the existing `auth` OTP step (task 26.8, see
// `lib/core/widgets/otp_input_widget.dart` and
// `lib/features/auth/login_screen.dart`'s `_buildOtpInputStep`) are
// separate tasks — this widget does not change any existing screen.
library;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_form_builder/flutter_form_builder.dart';
import 'package:pinput/pinput.dart';

import '../../theme/design_tokens.dart';

/// A labeled, validating one-time-passcode field for the `Form_Component`
/// family.
///
/// Always renders [label] as a visible `Text` widget above the underlying
/// `Pinput`, registered under [name] in the surrounding `FormBuilder` with
/// [length] boxes (Requirement 11.7). When [validator] rejects the
/// current code — including an incomplete one, since `Pinput` reports its
/// in-progress value on every keystroke via `onChanged` — the rejection
/// message is shown as a visible error below the pin boxes and is
/// announced to assistive technology via `SemanticsService.sendAnnouncement`
/// at the moment it first becomes visible, matching `AppFormField`'s
/// Requirement 13.8/13.9 behavior.
///
/// Must be used standalone or inside a `FormBuilder` ancestor, exactly like
/// `AppFormField`/`AppDropdownField`.
class AppOtpField extends StatelessWidget {
  const AppOtpField({
    super.key,
    required this.name,
    required this.label,
    this.length = 6,
    this.validator,
    this.enabled = true,
    this.autovalidateMode = AutovalidateMode.onUserInteraction,
    this.onChanged,
    this.onCompleted,
    this.focusNode,
    this.smsRetriever,
  });

  /// The field name this value is registered under in the surrounding
  /// `FormBuilder`/`FormBuilderState` (Requirement 11.4 — the payload key
  /// the existing `auth` OTP step already sends is preserved by reusing
  /// its existing field name here).
  final String name;

  /// The field's visible, always-rendered label (Requirement 11.7).
  final String label;

  /// The number of pin boxes/digits. Defaults to 6, matching
  /// `OtpInputWidget.length`'s existing default.
  final int length;

  /// Validates the field's current code, returning an error message or
  /// `null` when valid. Called on every keystroke (so it is also called
  /// with a shorter-than-[length] in-progress value) and once more on
  /// completion/explicit form validation — a typical validator rejects
  /// any value whose length is less than [length].
  final FormFieldValidator<String>? validator;

  final bool enabled;

  /// Defaults to [AutovalidateMode.onUserInteraction], matching
  /// `AppFormField`/`AppDropdownField`.
  final AutovalidateMode autovalidateMode;

  final ValueChanged<String?>? onChanged;

  /// Called once the user has entered all [length] digits.
  final ValueChanged<String>? onCompleted;

  final FocusNode? focusNode;

  /// Optional SMS-autofill hook (Android only — see
  /// `lib/core/services/otp_sms_retriever.dart`). When provided, `Pinput`
  /// listens for an incoming SMS via Android's SMS User Consent API and
  /// fills in the code automatically once the user grants consent. `null`
  /// (the default) disables this — the field still gets iOS's native
  /// one-time-code QuickType-bar suggestion for free via `Pinput`'s own
  /// default `autofillHints`, independent of this parameter.
  final SmsRetriever? smsRetriever;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = DesignTokens.of(context);
    final labelStyle = tokens.typography.caption.copyWith(
      fontWeight: FontWeight.w600,
      color: theme.colorScheme.onSurface,
    );
    final labelGap = tokens.spacing[1]; // 8lp

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: labelStyle),
        SizedBox(height: labelGap),
        _PinputField(
          name: name,
          length: length,
          validator: validator,
          enabled: enabled,
          autovalidateMode: autovalidateMode,
          onChanged: onChanged,
          onCompleted: onCompleted,
          focusNode: focusNode,
          smsRetriever: smsRetriever,
        ),
      ],
    );
  }
}

/// Registers under [name] in the surrounding `FormBuilder`, rendering the
/// plain `Pinput` widget plus a visible error `Text` driven by this
/// field's own `FormFieldState.errorText` (see this file's top-of-file
/// note for why `Pinput`'s own `validator`/`errorText` are not used).
class _PinputField extends FormBuilderField<String> {
  _PinputField({
    required super.name,
    required int length,
    required super.validator,
    required super.enabled,
    required AutovalidateMode autovalidateMode,
    required super.onChanged,
    required ValueChanged<String>? onCompleted,
    required super.focusNode,
    required SmsRetriever? smsRetriever,
  }) : super(
         autovalidateMode: autovalidateMode,
         builder: (field) {
           final state = field as _PinputFieldState;
           final hasError = field.errorText != null && field.errorText!.isNotEmpty;
           state.announceErrorIfChanged(field.errorText);

           final theme = Theme.of(state.context);
           final tokens = DesignTokens.of(state.context);
           final boxRadius = BorderRadius.circular(tokens.radius[0]);

           final defaultPinTheme = PinTheme(
             width: 44,
             height: 52,
             textStyle: tokens.typography.h4.copyWith(
               color: theme.colorScheme.onSurface,
             ),
             decoration: BoxDecoration(
               borderRadius: boxRadius,
               border: Border.all(color: theme.colorScheme.outline),
               color: theme.colorScheme.surface,
             ),
           );
           final focusedPinTheme = defaultPinTheme.copyWith(
             decoration: BoxDecoration(
               borderRadius: boxRadius,
               border: Border.all(color: theme.colorScheme.primary, width: 2),
               color: theme.colorScheme.surface,
             ),
           );
           final submittedPinTheme = defaultPinTheme.copyWith(
             decoration: BoxDecoration(
               borderRadius: boxRadius,
               border: Border.all(color: theme.colorScheme.primary),
               color: theme.colorScheme.surface,
             ),
           );
           final errorPinTheme = defaultPinTheme.copyWith(
             decoration: BoxDecoration(
               borderRadius: boxRadius,
               border: Border.all(color: theme.colorScheme.error, width: 2),
               color: theme.colorScheme.surface,
             ),
           );

           return Column(
             crossAxisAlignment: CrossAxisAlignment.start,
             mainAxisSize: MainAxisSize.min,
             children: [
               Pinput(
                 length: length,
                 focusNode: state.effectiveFocusNode,
                 enabled: state.enabled,
                 defaultPinTheme: defaultPinTheme,
                 focusedPinTheme: focusedPinTheme,
                 submittedPinTheme: submittedPinTheme,
                 errorPinTheme: errorPinTheme,
                 forceErrorState: hasError,
                 smsRetriever: smsRetriever,
                 onChanged: field.didChange,
                 onCompleted: (value) {
                   field.didChange(value);
                   onCompleted?.call(value);
                 },
               ),
               if (hasError) ...[
                 SizedBox(height: tokens.spacing[0]), // 4lp
                 Text(
                   field.errorText!,
                   style: tokens.typography.caption.copyWith(
                     color: theme.colorScheme.error,
                   ),
                 ),
               ],
             ],
           );
         },
       );

  @override
  FormBuilderFieldState<FormBuilderField<String>, String> createState() =>
      _PinputFieldState();
}

class _PinputFieldState extends FormBuilderFieldState<_PinputField, String> {
  /// The most recently announced error message, or `null` when the field
  /// is currently valid. Avoids re-announcing an unchanged error on every
  /// rebuild, matching `AppFormField`'s `_lastError` guard.
  String? _lastAnnouncedError;

  @override
  void initState() {
    super.initState();
    // `effectiveFocusNode` (inherited from `FormBuilderFieldState`) is the
    // same `FocusNode` passed to the underlying `Pinput` as
    // `focusNode: state.effectiveFocusNode` in `_PinputField`'s builder,
    // so this listener fires whenever the rendered pin boxes actually gain
    // focus (Requirement 11.10 — scroll the focused field above the
    // on-screen keyboard; see `AppFormField._scrollIntoView` for the
    // matching rationale/no-op-outside-a-Scrollable behavior).
    effectiveFocusNode.addListener(_handleFocusChange);
  }

  @override
  void didUpdateWidget(covariant _PinputField oldWidget) {
    final previousFocusNode = effectiveFocusNode;
    super.didUpdateWidget(oldWidget);
    if (effectiveFocusNode != previousFocusNode) {
      previousFocusNode.removeListener(_handleFocusChange);
      effectiveFocusNode.addListener(_handleFocusChange);
    }
  }

  @override
  void dispose() {
    effectiveFocusNode.removeListener(_handleFocusChange);
    super.dispose();
  }

  void _handleFocusChange() {
    if (!effectiveFocusNode.hasFocus) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Scrollable.ensureVisible(
        context,
        alignment: 0.1,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
    });
  }

  void announceErrorIfChanged(String? error) {
    if (error == _lastAnnouncedError) return;
    _lastAnnouncedError = error;
    if (error != null && error.isNotEmpty) {
      // Requirement 13.9: announce the validation failure at the moment
      // it becomes visible, mirroring `AppFormField._validate`.
      //
      // `SemanticsService.announce` is deprecated in favor of
      // `sendAnnouncement`; see `app_form_field.dart` for the matching
      // rationale.
      SemanticsService.sendAnnouncement(
        View.of(context),
        error,
        Directionality.of(context),
      );
    }
  }
}
