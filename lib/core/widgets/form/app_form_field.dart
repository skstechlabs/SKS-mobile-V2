// AppFormField — Phase 5 of the UI Modernization & Production Readiness
// initiative (`.kiro/specs/ui-modernization-production-readiness`, task
// 26.1), implementing the `Form_Component` family's text-field member
// described in design.md's "Form_Component family" section.
//
// `AppFormField` wraps `flutter_form_builder`'s `FormBuilderTextField` and
// adds exactly two things on top of it:
//   1. A visible `Text` label, always rendered above the field
//      (Requirements 11.5, 13.7).
//   2. An explicit `SemanticsService.announce` call — once when the field
//      receives focus (announcing its label and current error, if any —
//      Requirement 13.8), and once whenever validation newly fails
//      (announcing the error message at the moment it becomes visible —
//      Requirement 13.9).
//
// Task 26.7 adds a third thing, from the same focus-gained callback: a
// `Scrollable.ensureVisible` call that scrolls the field above the
// on-screen keyboard once it gains focus (Requirement 11.10).
//
// The field's visible error text and its border/fill colors are left to
// flow from `Theme.of(context).inputDecorationTheme` (wired in
// `theme_manager.dart`) rather than being hardcoded here — only the label's
// text style is explicitly read from `DesignTokens`/`Theme.of(context)`.
//
// Scope note (task 26.1): this file implements only `AppFormField`.
// `AppDropdownField`/`AppOtpField` (task 26.2) and `AppSubmitButton` (task
// 26.3) are separate tasks. `AppFormField` does not know about, or change,
// any screen's submit callback or payload — per design.md's "Validation
// rules are additive wrappers around the *existing* submit callback" note,
// it only gates whether that callback is invoked, which is a later
// migration task's (26.8) concern, not this widget's.
library;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_form_builder/flutter_form_builder.dart';

import '../../theme/design_tokens.dart';

/// A labeled, validating text field for the `Form_Component` family.
///
/// Always renders [label] as a visible `Text` widget above the underlying
/// `FormBuilderTextField` named [name]. When [validator] rejects the
/// current value, the rejection message is shown as the field's visible
/// error (sourced from the ambient `Theme`'s error color via
/// `InputDecorationTheme`) and is announced to assistive technology via
/// `SemanticsService.announce` at the moment it first becomes visible.
///
/// Must be used standalone or inside a `FormBuilder` ancestor, exactly like
/// any other `flutter_form_builder` field — `AppFormField` does not require
/// a `FormBuilder` ancestor by itself, but a submit flow built around it
/// will supply one (see `AppSubmitButton`, task 26.3).
class AppFormField extends StatelessWidget {
  const AppFormField({
    super.key,
    required this.name,
    required this.label,
    this.initialValue,
    this.hintText,
    this.validator,
    this.keyboardType,
    this.textInputAction,
    this.textCapitalization = TextCapitalization.none,
    this.obscureText = false,
    this.maxLines = 1,
    this.maxLength,
    this.enabled = true,
    this.autofocus = false,
    this.autovalidateMode = AutovalidateMode.onUserInteraction,
    this.onChanged,
    this.focusNode,
    this.prefixText,
    this.inputFormatters,
    this.onSubmitted,
    this.suffixIcon,
  });

  /// The field name this value is registered under in the surrounding
  /// `FormBuilder`/`FormBuilderState` (Requirement 11.4 — the payload key
  /// a migrated screen already sends is preserved by reusing its existing
  /// field name here).
  final String name;

  /// The field's visible, always-rendered label (Requirements 11.5, 13.7).
  final String label;

  /// The field's initial text value.
  final String? initialValue;

  /// Placeholder text shown inside the field when empty.
  final String? hintText;

  /// Validates the field's current value, returning an error message or
  /// `null` when valid. Typically `FormBuilderValidators.compose([...])`.
  final FormFieldValidator<String>? validator;

  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final TextCapitalization textCapitalization;
  final bool obscureText;

  /// Defaults to 1. Forced to 1 whenever [obscureText] is `true`, matching
  /// `TextField`'s own obscure-text/multi-line constraint.
  final int? maxLines;
  final int? maxLength;
  final bool enabled;
  final bool autofocus;

  /// Defaults to [AutovalidateMode.onUserInteraction] so a visible/announced
  /// error appears as soon as the user interacts with an invalid field,
  /// without requiring every call site to opt in. A submit flow can still
  /// force validation of every field via `FormBuilderState.validate()`
  /// regardless of this setting.
  final AutovalidateMode autovalidateMode;

  final ValueChanged<String?>? onChanged;
  final FocusNode? focusNode;

  /// Optional text shown inline before the field's editable text (e.g. a
  /// country-code prefix like `'+91  '`). Forwarded as-is to the underlying
  /// `InputDecoration.prefixText`. Defaults to `null` (no prefix), so every
  /// existing call site is unaffected.
  final String? prefixText;

  /// Optional input formatters applied to the field, forwarded as-is to
  /// the underlying `FormBuilderTextField.inputFormatters`. Defaults to
  /// `null`, so every existing call site is unaffected.
  final List<TextInputFormatter>? inputFormatters;

  /// Optional callback fired when the keyboard's submit action (e.g.
  /// "Done") is pressed, forwarded as-is to the underlying
  /// `FormBuilderTextField.onSubmitted`. Defaults to `null`, so every
  /// existing call site is unaffected.
  final ValueChanged<String?>? onSubmitted;

  /// Optional widget shown at the end of the field (e.g. a calendar
  /// button), forwarded to `InputDecoration.suffixIcon`. Defaults to
  /// `null`, so every existing call site is unaffected.
  final Widget? suffixIcon;

  @override
  Widget build(BuildContext context) {
    return _AnnouncingFormField(
      name: name,
      label: label,
      initialValue: initialValue,
      hintText: hintText,
      validator: validator,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      textCapitalization: textCapitalization,
      obscureText: obscureText,
      maxLines: obscureText ? 1 : maxLines,
      maxLength: maxLength,
      enabled: enabled,
      autofocus: autofocus,
      autovalidateMode: autovalidateMode,
      onChanged: onChanged,
      focusNode: focusNode,
      prefixText: prefixText,
      inputFormatters: inputFormatters,
      onSubmitted: onSubmitted,
      suffixIcon: suffixIcon,
    );
  }
}

/// Internal stateful implementation. Kept private so the public
/// [AppFormField] can remain the `StatelessWidget` described in design.md,
/// while still tracking "was this error/focus state already announced?"
/// across rebuilds, which a stateless widget cannot do on its own.
class _AnnouncingFormField extends StatefulWidget {
  const _AnnouncingFormField({
    required this.name,
    required this.label,
    required this.initialValue,
    required this.hintText,
    required this.validator,
    required this.keyboardType,
    required this.textInputAction,
    required this.textCapitalization,
    required this.obscureText,
    required this.maxLines,
    required this.maxLength,
    required this.enabled,
    required this.autofocus,
    required this.autovalidateMode,
    required this.onChanged,
    required this.focusNode,
    required this.prefixText,
    required this.inputFormatters,
    required this.onSubmitted,
    required this.suffixIcon,
  });

  final String name;
  final String label;
  final String? initialValue;
  final String? hintText;
  final FormFieldValidator<String>? validator;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final TextCapitalization textCapitalization;
  final bool obscureText;
  final int? maxLines;
  final int? maxLength;
  final bool enabled;
  final bool autofocus;
  final AutovalidateMode autovalidateMode;
  final ValueChanged<String?>? onChanged;
  final FocusNode? focusNode;
  final String? prefixText;
  final List<TextInputFormatter>? inputFormatters;
  final ValueChanged<String?>? onSubmitted;
  final Widget? suffixIcon;

  @override
  State<_AnnouncingFormField> createState() => _AnnouncingFormFieldState();
}

class _AnnouncingFormFieldState extends State<_AnnouncingFormField> {
  late final FocusNode _focusNode;
  late final bool _ownsFocusNode;

  /// The most recently announced/validated error message, or `null` when
  /// the field is currently valid. Used to avoid re-announcing the exact
  /// same error on every rebuild (e.g. on every keystroke once
  /// `AutovalidateMode.onUserInteraction` has kicked in) — the error is
  /// only announced again once it actually changes.
  String? _lastError;

  @override
  void initState() {
    super.initState();
    _ownsFocusNode = widget.focusNode == null;
    _focusNode = widget.focusNode ?? FocusNode();
    _focusNode.addListener(_handleFocusChange);
  }

  @override
  void dispose() {
    _focusNode.removeListener(_handleFocusChange);
    if (_ownsFocusNode) {
      _focusNode.dispose();
    }
    super.dispose();
  }

  void _handleFocusChange() {
    if (!_focusNode.hasFocus) return;
    _announce(
      _lastError == null || _lastError!.isEmpty
          ? widget.label
          : '${widget.label}. $_lastError',
    );
    _scrollIntoView();
  }

  /// Scrolls this field into view above the on-screen keyboard once it
  /// gains focus (Requirement 11.10).
  ///
  /// Deferred to a post-frame callback because the keyboard's inset (and
  /// therefore the viewport the field must be scrolled within) typically
  /// only settles on the frame *after* focus changes — scrolling
  /// immediately would compute against the pre-keyboard viewport. Requires
  /// an ancestor `Scrollable` (e.g. `SingleChildScrollView`, `ListView`) to
  /// have any effect; `Scrollable.ensureVisible` is a graceful no-op
  /// (`Scrollable.maybeOf` returns `null`) when used outside one, which is
  /// correct for a field used standalone.
  void _scrollIntoView() {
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

  void _announce(String message) {
    // `SemanticsService.announce` is deprecated in favor of
    // `sendAnnouncement` (which supports multi-window apps); using the
    // current API here avoids introducing a fresh deprecation warning
    // while still satisfying Requirements 13.8/13.9's "announce to screen
    // readers" behavior.
    SemanticsService.sendAnnouncement(
      View.of(context),
      message,
      Directionality.of(context),
    );
  }

  String? _validate(String? value) {
    final error = widget.validator?.call(value);
    if (error != _lastError) {
      _lastError = error;
      if (error != null && error.isNotEmpty) {
        // Requirement 13.9: announce the validation failure at the moment
        // it becomes visible. This is intentionally independent of the
        // ambient `Form`'s own built-in assertive announcement of the
        // *first* invalid field on an explicit `validate()` call (see
        // `package:flutter/src/widgets/form.dart`'s `FormState._validate`)
        // — that mechanism only fires on an explicit form-level validate
        // and only for the first invalid field, whereas this fires for
        // *this* field whenever its own error newly appears, including
        // under `AutovalidateMode.onUserInteraction` with no form-level
        // validate() call at all.
        _announce(error);
      }
    }
    return error;
  }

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
        Text(widget.label, style: labelStyle),
        SizedBox(height: labelGap),
        FormBuilderTextField(
          name: widget.name,
          focusNode: _focusNode,
          initialValue: widget.initialValue,
          validator: _validate,
          keyboardType: widget.keyboardType,
          textInputAction: widget.textInputAction,
          textCapitalization: widget.textCapitalization,
          obscureText: widget.obscureText,
          maxLines: widget.maxLines,
          maxLength: widget.maxLength,
          enabled: widget.enabled,
          autofocus: widget.autofocus,
          autovalidateMode: widget.autovalidateMode,
          onChanged: widget.onChanged,
          inputFormatters: widget.inputFormatters,
          onSubmitted: widget.onSubmitted,
          decoration: InputDecoration(
            hintText: widget.hintText,
            prefixText: widget.prefixText,
            // Flutter only paints `prefixText` once the field is focused or
            // has text. `always` keeps a country-code prefix (e.g. '+91')
            // visible while the field is empty and unfocused. There is no
            // `labelText` here, so nothing else changes visually. Fields
            // without a prefix keep the theme's default behavior.
            floatingLabelBehavior: widget.prefixText != null
                ? FloatingLabelBehavior.always
                : null,
            suffixIcon: widget.suffixIcon,
          ),
        ),
      ],
    );
  }
}
