// Property test for Property 21 (task 26.6).
//
// **Property 21: The validation layer never changes the payload shape for
// valid input**
// **Validates: Requirements 11.4**
//
// design.md's own statement of this property: "For any combination of
// field values that all pass their validators, the payload passed to the
// existing submit callback is identical (same keys and values) to what
// would have been sent before the validation layer was introduced."
//
// `invalid_input_blocking_property_test.dart` (task 26.5) covers the
// INVALID-input side of the same wrapper boundary: an arbitrary rejected
// value blocks submission while being preserved on screen. This file
// covers the complementary VALID-input side: for an arbitrary value each
// Form_Component's own validator *accepts*, the exact value that lands in
// `FormBuilderState.value[name]` — and therefore in whatever payload a
// migrated screen's real `onSubmit` builds from it — must be the generated
// input itself, unchanged in type, content, case, and whitespace, with the
// real `onSubmit` callback actually receiving control (invoked), mirroring
// `app_submit_button.dart`'s "never changes what gets sent ... only gates
// *whether* the existing submit callback is invoked" framing of
// Requirement 11.4/11.11.
//
// Three Form_Component members, three input spaces:
//   1. `AppFormField`: an arbitrary string of length 3-12 drawn from a
//      pool mixing upper/lower-case letters, digits, spaces, and simple
//      punctuation — always valid for a fixed "at least 3 characters"
//      validator, and varied enough that an accidental trim, case-fold,
//      or truncation would be caught.
//   2. `AppOtpField`: an arbitrary complete 6-digit code — always valid
//      for a fixed "must be 6 digits" validator.
//   3. `AppDropdownField`: an arbitrary generated option list (3-6
//      distinct, varied-content entries) with an arbitrary selected
//      index — always valid for a fixed "selection required" validator.
//
// Each generated case is pumped through its own `testWidgets`, following
// `invalid_input_blocking_property_test.dart`'s established pattern for
// combining `glados` generators with `WidgetTester`.
import 'package:flutter/material.dart';
import 'package:flutter_form_builder/flutter_form_builder.dart';
import 'package:flutter_test/flutter_test.dart';
// `glados` re-exports the whole of `package:test`, which collides with
// `flutter_test`'s leak-tracking-aware `group`/`expect`/`setUp`/
// `tearDown`/`test`; hidden here for the same reason
// `invalid_input_blocking_property_test.dart` hides them. `Any`/
// `Generator`/`any`/`Random` and the `listWithLengthInRange`/`choose`/
// `intInRange` generator APIs used below all come through fine.
import 'package:glados/glados.dart' hide group, expect, setUp, tearDown, test;
import 'package:spiritual_app/core/widgets/form/app_dropdown_field.dart';
import 'package:spiritual_app/core/widgets/form/app_form_field.dart';
import 'package:spiritual_app/core/widgets/form/app_otp_field.dart';
import 'package:spiritual_app/core/widgets/form/app_submit_button.dart';

/// How many arbitrary valid inputs to try per component, matching
/// `invalid_input_blocking_property_test.dart`'s own iteration count.
const int _iterationsPerComponent = 20;

/// A fixed 6-digit length, matching `AppOtpField.length`'s own default.
const int _otpLength = 6;

/// Character pool for generated values: upper/lower-case letters, digits,
/// a space, and simple punctuation — deliberately mixes case and
/// whitespace so a test failure would catch any accidental trim,
/// case-fold, or other silent transform on the way into
/// `FormBuilderState.value`.
const List<String> _shapeChars = [
  'a', 'z', 'A', 'Z', 'm', 'Q', '0', '9', ' ', '-', '_', '.',
];

const List<String> _digitChars = ['0', '1', '2', '5', '9'];

/// One generated dropdown case: a list of distinct option labels plus
/// which index is selected.
class _DropdownCase {
  const _DropdownCase(this.items, this.selectedIndex);

  final List<String> items;
  final int selectedIndex;

  String get selected => items[selectedIndex];

  @override
  String toString() => 'items=$items, selectedIndex=$selectedIndex';
}

extension on Any {
  /// Generates a string of length 3-12 from [_shapeChars] — always valid
  /// for a fixed "at least 3 characters" validator, regardless of which
  /// characters (including mixed case and whitespace) it contains.
  Generator<String> get validShapeString =>
      listWithLengthInRange(3, 13, choose(_shapeChars))
          .map((chars) => chars.join());

  /// Generates a digit string of exactly [length] characters — always
  /// valid (complete) for a fixed-length OTP field.
  Generator<String> completeOtpCode(int length) =>
      listWithLengthInRange(length, length + 1, choose(_digitChars))
          .map((chars) => chars.join());
}

/// Draws [_iterationsPerComponent] values from [generator], using the same
/// fixed seed as `invalid_input_blocking_property_test.dart` so a failure
/// is reproducible across runs.
List<T> _generate<T>(Generator<T> generator) {
  final random = Random(42);
  return [
    for (var i = 0; i < _iterationsPerComponent; i++)
      generator(random, 10).value,
  ];
}

/// Draws [_iterationsPerComponent] [_DropdownCase]s: an option count in
/// 3-6 (inclusive), each option built from [_shapeChars] with a unique
/// `#index` suffix (so every option is distinct and tappable regardless
/// of its randomly generated prefix), plus a selected index within that
/// list.
List<_DropdownCase> _generateDropdownCases() {
  final random = Random(42);
  final countGenerator = any.intInRange(3, 7);
  final labelGenerator = any.listWithLengthInRange(1, 6, any.choose(_shapeChars));
  final cases = <_DropdownCase>[];
  for (var i = 0; i < _iterationsPerComponent; i++) {
    final count = countGenerator(random, 10).value;
    final items = <String>[
      for (var j = 0; j < count; j++)
        '${labelGenerator(random, 10).value.join()}#$j',
    ];
    final selectedIndex = any.intInRange(0, count)(random, 10).value;
    cases.add(_DropdownCase(items, selectedIndex));
  }
  return cases;
}

void main() {
  const fieldErrorMessage = 'Must be at least 3 characters';
  String? requireAtLeastThreeChars(String? value) =>
      (value == null || value.length < 3) ? fieldErrorMessage : null;

  const otpErrorMessage = 'Enter the full code';
  String? requireFullOtpLength(String? value) =>
      (value == null || value.length < _otpLength) ? otpErrorMessage : null;

  const dropdownErrorMessage = 'Selection is required';
  String? requireSelection(String? value) =>
      (value == null || value.isEmpty) ? dropdownErrorMessage : null;

  group(
    'Property 21 (Requirements 11.4): AppFormField — an arbitrary valid '
    'value reaches FormBuilderState.value and the real onSubmit unchanged',
    () {
      for (final validValue in _generate(any.validShapeString)) {
        testWidgets(
          'preserves "$validValue" (length ${validValue.length}) and lets '
          'onSubmit run',
          (tester) async {
            final formKey = GlobalKey<FormBuilderState>();
            var submitInvoked = false;

            await tester.pumpWidget(
              MaterialApp(
                home: Scaffold(
                  body: FormBuilder(
                    key: formKey,
                    child: Column(
                      children: [
                        AppFormField(
                          name: 'field',
                          label: 'Title',
                          validator: requireAtLeastThreeChars,
                        ),
                        AppSubmitButton(
                          label: 'Submit',
                          onSubmit: () async {
                            final isValid =
                                formKey.currentState!.saveAndValidate();
                            if (isValid) submitInvoked = true;
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );

            await tester.enterText(find.byType(TextField), validValue);
            await tester.pump();
            await tester.tap(find.text('Submit'));
            await tester.pump();
            await tester.pump();

            // No visible error for valid input.
            expect(find.text(fieldErrorMessage), findsNothing);

            // The real onSubmit callback receives control.
            expect(
              submitInvoked,
              isTrue,
              reason: 'onSubmit must run for valid input "$validValue"',
            );

            // The payload shape is exactly the generated input: same
            // type, same content, no added/removed whitespace, no case
            // change, no truncation.
            final value = formKey.currentState!.value['field'];
            expect(value, isA<String>());
            expect(value, validValue);
            expect((value as String).length, validValue.length);
          },
        );
      }
    },
  );

  group(
    'Property 21 (Requirements 11.4): AppOtpField — an arbitrary complete '
    'code reaches FormBuilderState.value and the real onSubmit unchanged',
    () {
      for (final completeCode in _generate(any.completeOtpCode(_otpLength))) {
        testWidgets(
          'preserves complete code "$completeCode" and lets onSubmit run',
          (tester) async {
            final formKey = GlobalKey<FormBuilderState>();
            var submitInvoked = false;

            await tester.pumpWidget(
              MaterialApp(
                home: Scaffold(
                  body: FormBuilder(
                    key: formKey,
                    child: Column(
                      children: [
                        AppOtpField(
                          name: 'otp',
                          label: 'Verification code',
                          length: _otpLength,
                          validator: requireFullOtpLength,
                        ),
                        AppSubmitButton(
                          label: 'Submit',
                          onSubmit: () async {
                            final isValid =
                                formKey.currentState!.saveAndValidate();
                            if (isValid) submitInvoked = true;
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );

            await tester.enterText(find.byType(EditableText), completeCode);
            await tester.pump();
            await tester.tap(find.text('Submit'));
            await tester.pump();
            await tester.pump();

            // No visible error for a complete code.
            expect(find.text(otpErrorMessage), findsNothing);

            // The real onSubmit callback receives control.
            expect(
              submitInvoked,
              isTrue,
              reason: 'onSubmit must run for the complete code '
                  '"$completeCode"',
            );

            // The payload shape is exactly the generated code.
            final value = formKey.currentState!.value['otp'];
            expect(value, isA<String>());
            expect(value, completeCode);
            expect((value as String).length, _otpLength);
          },
        );
      }
    },
  );

  group(
    'Property 21 (Requirements 11.4): AppDropdownField — selecting an '
    'arbitrary option reaches FormBuilderState.value and the real '
    'onSubmit unchanged',
    () {
      for (final dropdownCase in _generateDropdownCases()) {
        testWidgets(
          'preserves the selected option among ${dropdownCase.items} '
          '(index ${dropdownCase.selectedIndex}) and lets onSubmit run',
          (tester) async {
            final formKey = GlobalKey<FormBuilderState>();
            var submitInvoked = false;

            await tester.pumpWidget(
              MaterialApp(
                home: Scaffold(
                  body: FormBuilder(
                    key: formKey,
                    child: Column(
                      children: [
                        AppDropdownField<String>(
                          name: 'choice',
                          label: 'Choice',
                          items: dropdownCase.items,
                          hintText: 'Select one',
                          validator: requireSelection,
                        ),
                        AppSubmitButton(
                          label: 'Submit',
                          onSubmit: () async {
                            final isValid =
                                formKey.currentState!.saveAndValidate();
                            if (isValid) submitInvoked = true;
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );

            // Open the dropdown and select the generated option.
            await tester.tap(find.byType(DropdownButtonHideUnderline));
            await tester.pumpAndSettle();
            await tester.tap(find.text(dropdownCase.selected).last);
            await tester.pumpAndSettle();

            await tester.tap(find.text('Submit'));
            await tester.pump();
            await tester.pump();

            // No visible error once a selection has been made.
            expect(find.text(dropdownErrorMessage), findsNothing);

            // The real onSubmit callback receives control.
            expect(
              submitInvoked,
              isTrue,
              reason: 'onSubmit must run once "${dropdownCase.selected}" is '
                  'selected',
            );

            // The payload shape is exactly the selected generated option.
            final value = formKey.currentState!.value['choice'];
            expect(value, isA<String>());
            expect(value, dropdownCase.selected);
          },
        );
      }
    },
  );
}
