// AppDropdownField — Phase 5 of the UI Modernization & Production
// Readiness initiative (`.kiro/specs/ui-modernization-production-readiness`,
// task 26.2), implementing the `Form_Component` family's dropdown member
// described in design.md's "Form_Component family" section:
//
//   class AppDropdownField<T> extends StatelessWidget { /* wraps DropdownButton2 */ }
//
// Package API note: `dropdown_button2` ships two public widgets —
// `DropdownButton2<T>` (a plain, unregistered widget) and
// `DropdownButtonFormField2<T>` (a `FormField<T>` that registers with the
// nearest plain Flutter `Form`, *not* with `flutter_form_builder`'s
// `FormBuilder`/`FormBuilderState`). Neither integrates with `FormBuilder`'s
// `name`-keyed field registry on its own — that registry is populated by
// `FormBuilderField`/`FormBuilderFieldDecoration` subclasses specifically
// (see `flutter_form_builder`'s own `FormBuilderDropdown`, which wraps the
// *plain* Material `DropdownButton` inside a `FormBuilderFieldDecoration`
// builder for exactly this reason). `AppDropdownField` follows that same
// pattern, wrapping the plain `DropdownButton2<T>` inside a private
// `FormBuilderFieldDecoration<T>` (`_DropdownButton2Field`) rather than
// `DropdownButtonFormField2`, so this field composes inside the same
// `FormBuilder` ancestor `AppFormField` does and participates in
// `FormBuilderState.value`/`.saveAndValidate()` under [name], preserving
// Requirement 11.4's "existing payload key" the same way `AppFormField`
// does.
//
// Mirrors `AppFormField` (task 26.1) in exactly two respects:
//   1. A visible `Text` label, always rendered above the field
//      (Requirement 11.6 — rendering a selectable list of options via
//      `dropdown_button2`).
//   2. An explicit `SemanticsService.sendAnnouncement` call whenever
//      validation newly fails, announcing the error message at the moment
//      it becomes visible (Requirements 13.8, 13.9, applied here the same
//      way `AppFormField` applies them).
//
// Task 26.7 adds a third thing, from the same focus-gained signal (here,
// `_DropdownButton2FieldState.effectiveFocusNode`): a
// `Scrollable.ensureVisible` call that scrolls the dropdown above the
// on-screen keyboard once it gains focus (Requirement 11.10).
//
// The field's visible error text is rendered through an `InputDecorator`
// whose `InputDecoration` is resolved via
// `Theme.of(context).inputDecorationTheme` (`applyDefaults`), matching
// `AppFormField`'s border/fill/error styling; only the separate label's
// text style is read explicitly from `DesignTokens`.
//
// Scope note (task 26.2): this file implements only `AppDropdownField<T>`.
// See `app_otp_field.dart` for `AppOtpField`. `AppSubmitButton` (task 26.3)
// and migrating existing screens' dropdowns (task 26.8, e.g.
// `enhanced_profile_setup_screen.dart`'s `_dropdown()` helper) are separate
// tasks — this widget does not change any existing screen.
library;

import 'package:dropdown_button2/dropdown_button2.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_form_builder/flutter_form_builder.dart';

import '../../theme/design_tokens.dart';

/// A labeled, validating dropdown field for the `Form_Component` family.
///
/// Always renders [label] as a visible `Text` widget above the underlying
/// `DropdownButton2<T>`, registered under [name] in the surrounding
/// `FormBuilder`. When [validator] rejects the current value, the
/// rejection message is shown as the field's visible error and is
/// announced to assistive technology via `SemanticsService.sendAnnouncement`
/// at the moment it first becomes visible, matching `AppFormField`'s
/// Requirement 13.8/13.9 behavior.
///
/// Must be used standalone or inside a `FormBuilder` ancestor, exactly like
/// `AppFormField`.
class AppDropdownField<T> extends StatelessWidget {
  const AppDropdownField({
    super.key,
    required this.name,
    required this.label,
    required this.items,
    this.initialValue,
    this.hintText,
    this.itemLabelBuilder,
    this.validator,
    this.enabled = true,
    this.autovalidateMode = AutovalidateMode.onUserInteraction,
    this.onChanged,
    this.searchTermsBuilder,
    this.searchHintText,
    this.noResultsText,
  });

  /// The field name this value is registered under in the surrounding
  /// `FormBuilder`/`FormBuilderState` (Requirement 11.4 — the payload key
  /// an existing screen's dropdown already sends is preserved by reusing
  /// its existing field name here).
  final String name;

  /// The field's visible, always-rendered label (Requirement 11.6).
  final String label;

  /// The selectable options.
  final List<T> items;

  /// The field's initial selected value. A value not found in [items] is
  /// treated the same as `null` (no selection).
  final T? initialValue;

  /// Placeholder text shown inside the field when no value is selected.
  final String? hintText;

  /// Renders an option's display text. Defaults to `value.toString()`.
  final String Function(T value)? itemLabelBuilder;

  /// Validates the field's current value, returning an error message or
  /// `null` when valid.
  final FormFieldValidator<T>? validator;

  final bool enabled;

  /// Defaults to [AutovalidateMode.onUserInteraction], matching
  /// `AppFormField`.
  final AutovalidateMode autovalidateMode;

  final ValueChanged<T?>? onChanged;

  /// Makes the dropdown searchable. When set, the open menu shows a search
  /// box at the top and only lists options where one of the returned terms
  /// contains the typed text (case-insensitive). Return every name a user
  /// might type for the option, e.g. its English and Telugu names. Defaults
  /// to `null` (plain dropdown), so every existing call site is unaffected.
  final List<String> Function(T value)? searchTermsBuilder;

  /// Placeholder inside the search box.
  final String? searchHintText;

  /// Shown in the menu when no option matches the search.
  final String? noResultsText;

  @override
  Widget build(BuildContext context) {
    return _AnnouncingDropdownField<T>(
      name: name,
      label: label,
      items: items,
      initialValue: items.contains(initialValue) ? initialValue : null,
      hintText: hintText,
      itemLabelBuilder: itemLabelBuilder,
      validator: validator,
      enabled: enabled,
      autovalidateMode: autovalidateMode,
      onChanged: onChanged,
      searchTermsBuilder: searchTermsBuilder,
      searchHintText: searchHintText,
      noResultsText: noResultsText,
    );
  }
}

/// Internal stateful implementation. Kept private so the public
/// [AppDropdownField] can remain the `StatelessWidget` described in
/// design.md, while still tracking "was this error already announced?"
/// across rebuilds — see `app_form_field.dart`'s matching
/// `_AnnouncingFormField` for the identical rationale.
class _AnnouncingDropdownField<T> extends StatefulWidget {
  const _AnnouncingDropdownField({
    required this.name,
    required this.label,
    required this.items,
    required this.initialValue,
    required this.hintText,
    required this.itemLabelBuilder,
    required this.validator,
    required this.enabled,
    required this.autovalidateMode,
    required this.onChanged,
    required this.searchTermsBuilder,
    required this.searchHintText,
    required this.noResultsText,
  });

  final String name;
  final String label;
  final List<T> items;
  final T? initialValue;
  final String? hintText;
  final String Function(T value)? itemLabelBuilder;
  final FormFieldValidator<T>? validator;
  final bool enabled;
  final AutovalidateMode autovalidateMode;
  final ValueChanged<T?>? onChanged;
  final List<String> Function(T value)? searchTermsBuilder;
  final String? searchHintText;
  final String? noResultsText;

  @override
  State<_AnnouncingDropdownField<T>> createState() =>
      _AnnouncingDropdownFieldState<T>();
}

class _AnnouncingDropdownFieldState<T>
    extends State<_AnnouncingDropdownField<T>> {
  /// The most recently announced/validated error message, or `null` when
  /// the field is currently valid.
  String? _lastError;

  void _announce(String message) {
    // `SemanticsService.announce` is deprecated in favor of
    // `sendAnnouncement`; see `app_form_field.dart` for the matching
    // rationale.
    SemanticsService.sendAnnouncement(
      View.of(context),
      message,
      Directionality.of(context),
    );
  }

  String? _validate(T? value) {
    final error = widget.validator?.call(value);
    if (error != _lastError) {
      _lastError = error;
      if (error != null && error.isNotEmpty) {
        // Requirement 13.9: announce the validation failure at the moment
        // it becomes visible, mirroring `AppFormField._validate`.
        _announce(error);
      }
    }
    return error;
  }

  String _labelFor(T value) =>
      widget.itemLabelBuilder?.call(value) ?? value.toString();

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
        _DropdownButton2Field<T>(
          name: widget.name,
          initialValue: widget.initialValue,
          items: widget.items,
          itemLabel: _labelFor,
          hintText: widget.hintText,
          validator: _validate,
          enabled: widget.enabled,
          autovalidateMode: widget.autovalidateMode,
          onChanged: widget.onChanged,
          searchTermsBuilder: widget.searchTermsBuilder,
          searchHintText: widget.searchHintText,
          noResultsText: widget.noResultsText,
        ),
      ],
    );
  }
}

/// Registers under [name] in the surrounding `FormBuilder`, rendering the
/// plain `DropdownButton2<T>` inside an `InputDecorator` for its visible
/// error/border styling — the same composition
/// `flutter_form_builder`'s own `FormBuilderDropdown` uses for the plain
/// Material `DropdownButton` (see this file's top-of-file note).
///
/// `DropdownButton2` (unlike Flutter's own `DropdownButton`) takes its
/// current selection through a `ValueListenable<T?>` rather than a plain
/// `value` parameter, so this field keeps one `ValueNotifier<T?>` alive in
/// its `State` (`_DropdownButton2FieldState._valueListenable`) and
/// resyncs it from `field.value` on every build.
class _DropdownButton2Field<T> extends FormBuilderFieldDecoration<T> {
  _DropdownButton2Field({
    required super.name,
    required super.initialValue,
    required List<T> items,
    required String Function(T value) itemLabel,
    required String? hintText,
    required super.validator,
    required super.enabled,
    required AutovalidateMode autovalidateMode,
    required super.onChanged,
    List<String> Function(T value)? searchTermsBuilder,
    String? searchHintText,
    String? noResultsText,
  }) : super(
         autovalidateMode: autovalidateMode,
         builder: (field) {
           final state = field as _DropdownButton2FieldState<T>;
           final hasValue = items.contains(field.value);
           state._valueListenable.value = hasValue ? field.value : null;
           final decoration = state.decoration.applyDefaults(
             Theme.of(state.context).inputDecorationTheme,
           );
           final searchable = searchTermsBuilder != null;
           return InputDecorator(
             decoration: decoration,
             isEmpty: !hasValue,
             child: DropdownButtonHideUnderline(
               child: DropdownButton2<T>(
                 isExpanded: true,
                 items: items
                     .map(
                       (value) => DropdownItem<T>(
                         value: value,
                         child: Text(itemLabel(value)),
                       ),
                     )
                     .toList(),
                 valueListenable: state._valueListenable,
                 hint: hintText == null ? null : Text(hintText),
                 onChanged: state.enabled ? field.didChange : null,
                 // Long searchable lists (e.g. every country) get a fixed
                 // menu height so the search box stays on screen.
                 dropdownStyleData: searchable
                     ? const DropdownStyleData(maxHeight: 360)
                     : const DropdownStyleData(),
                 dropdownSearchData: searchable
                     ? DropdownSearchData<T>(
                         searchController: state._searchController,
                         searchBarWidgetHeight: 64,
                         searchBarWidget: Padding(
                           padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
                           child: TextField(
                             controller: state._searchController,
                             autofocus: true,
                             textInputAction: TextInputAction.search,
                             decoration: InputDecoration(
                               isDense: true,
                               prefixIcon: const Icon(Icons.search, size: 20),
                               hintText: searchHintText,
                               contentPadding: const EdgeInsets.symmetric(
                                   horizontal: 10, vertical: 10),
                             ),
                           ),
                         ),
                         noResultsWidget: noResultsText == null
                             ? null
                             : Padding(
                                 padding: const EdgeInsets.all(16),
                                 child: Text(noResultsText),
                               ),
                         searchMatchFn: (item, search) {
                           final q = search.trim().toLowerCase();
                           if (q.isEmpty) return true;
                           final v = item.value;
                           if (v == null) return false;
                           return searchTermsBuilder(v)
                               .any((t) => t.toLowerCase().contains(q));
                         },
                       )
                     : null,
                 // Start every search from an empty box.
                 onMenuStateChange: searchable
                     ? (isOpen) {
                         if (!isOpen) state._searchController.clear();
                       }
                     : null,
               ),
             ),
           );
         },
       );

  @override
  FormBuilderFieldDecorationState<FormBuilderFieldDecoration<T>, T>
  createState() => _DropdownButton2FieldState<T>();
}

class _DropdownButton2FieldState<T>
    extends FormBuilderFieldDecorationState<_DropdownButton2Field<T>, T> {
  late final ValueNotifier<T?> _valueListenable;

  /// Search box text; only used when the field is searchable.
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _valueListenable = ValueNotifier<T?>(value);
    // `effectiveFocusNode` (inherited from `FormBuilderFieldState`) gains
    // focus whenever the surrounding `FormBuilder` focuses this field —
    // e.g. `FormBuilderFieldState.validate()`'s built-in "focus the first
    // invalid field" behavior — so this listener keeps the dropdown
    // consistent with `AppFormField`/`AppOtpField`'s scroll-into-view
    // behavior (Requirement 11.10) even though `DropdownButton2` itself
    // has no `focusNode` parameter of its own to wire up (see this file's
    // top-of-file note on `DropdownButton2`'s focus limitations).
    effectiveFocusNode.addListener(_handleFocusChange);
  }

  @override
  void didUpdateWidget(covariant _DropdownButton2Field<T> oldWidget) {
    final previousFocusNode = effectiveFocusNode;
    super.didUpdateWidget(oldWidget);
    if (effectiveFocusNode != previousFocusNode) {
      previousFocusNode.removeListener(_handleFocusChange);
      effectiveFocusNode.addListener(_handleFocusChange);
    }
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

  @override
  void dispose() {
    effectiveFocusNode.removeListener(_handleFocusChange);
    _valueListenable.dispose();
    _searchController.dispose();
    super.dispose();
  }
}
