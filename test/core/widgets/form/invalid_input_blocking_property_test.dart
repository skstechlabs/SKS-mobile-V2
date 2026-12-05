// Property test for Property 20 (task 26.5).
//
// **Property 20: Invalid form input always blocks submission, preserves
// entered values, and surfaces an announced error**
// **Validates: Requirements 11.5, 13.8, 13.9**
//
// `app_form_field_test.dart`, `app_dropdown_field_test.dart`, and
// `app_otp_field_test.dart` (tasks 26.1/26.2) already cover ONE fixed
// invalid-input scenario per Form_Component: a too-short string, an
// unselected dropdown, and an incomplete OTP code. This file generalizes
// each of those fixed scenarios into a property across an arbitrary
// invalid input, composing each Form_Component exactly the way a real
// screen would: inside a `FormBuilder`, alongside an `AppSubmitButton`
// whose `onSubmit` only calls through to a real callback after a
// successful `formKey.currentState!.saveAndValidate()` — matching
// design.md's "Validation rules are additive wrappers around the
// *existing* submit callback" note (see `app_form_field.dart`'s top-of-file
// comment) and `app_submit_button.dart`'s own description of that same
// composition.
//
// Three Form_Component members, three input spaces that genuinely vary
// (rather than one fixed example each):
//   1. `AppFormField`: the entered string itself, generated at every
//      length from 0 to 2 characters (always too short for a fixed
//      "at least 3 characters" validator), mixing letters, digits, and
//      whitespace.
//   2. `AppOtpField`: the entered code's length, from 0 up to one digit
//      short of a fixed 6-digit `length` (always incomplete).
//   3. `AppDropdownField`: "no selection" has no further sub-cases to
//      vary on its own, so the property instead holds across an
//      arbitrary *option set* (3-6 offered options) while no selection
//      is made — the genuinely variable part of that component's input
//      space.
//
// Each generated case is pumped through its own `testWidgets`, following
// `test/core/widgets/text_scaling_property_test.dart`'s established
// pattern for combining `glados` generators with `WidgetTester` (a real
// `Glados(...).test(...)` cannot run inside `testWidgets`, since the two
// APIs are mutually exclusive — see that file's top-of-file note for why).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_form_builder/flutter_form_builder.dart';
import 'package:flutter_test/flutter_test.dart';
// `glados` re-exports the whole of `package:test`, which collides with
// `flutter_test`'s leak-tracking-aware `group`/`expect`/`test`; hidden
// here for the same reason `text_scaling_property_test.dart` hides them.
// `Any`/`Generator`/`any` and the `listWithLengthInRange`/`choose`/
// `intInRange` extension methods used below all come through fine.
import 'package:glados/glados.dart' hide group, expect, setUp, tearDown, test;
import 'package:spiritual_app/core/widgets/form/app_dropdown_field.dart';
import 'package:spiritual_app/core/widgets/form/app_form_field.dart';
import 'package:spiritual_app/core/widgets/form/app_otp_field.dart';
import 'package:spiritual_app/core/widgets/form/app_submit_button.dart';

/// How many arbitrary invalid inputs to try per component. Kept well
/// above the single fixed example the existing widget tests already
/// cover, while staying small enough that a handful of full pumped
/// `FormBuilder` + `AppSubmitButton` trees per component finishes in
/// reasonable time.
const int _iterationsPerComponent = 20;

/// A fixed 6-digit length, matching `AppOtpField.length`'s own default.
const int _otpLength = 6;

/// Captures every message sent on the `flutter/accessibility` channel
/// (used by `SemanticsService.sendAnnouncement`), mirroring
/// `app_form_field_test.dart`'s helper.
List<Map<dynamic, dynamic>> _captureAnnouncements(WidgetTester tester) {
  final captured = <Map<dynamic, dynamic>>[];
  tester.binding.defaultBinaryMessenger
      .setMockDecodedMessageHandler<dynamic>(SystemChannels.accessibility, (
    message,
  ) async {
    captured.add(message as Map<dynamic, dynamic>);
    return null;
  });
  return captured;
}

/// Single-character choices mixed into generated invalid strings: a few
/// lowercase letters, a few digits, and a space — enough variety to cover
/// letters-only, digits-only, mixed, and whitespace-only invalid values
/// without needing the full alphabet.
const List<String> _invalidStringChars = ['a', 'b', 'z', '0', '9', ' '];

const List<String> _digitChars = ['0', '1', '2', '5', '9'];

extension on Any {
  /// Generates a string of length 0, 1, or 2 — always too short for a
  /// fixed "at least 3 characters" validator, regardless of which
  /// characters (including whitespace) it contains.
  Generator<String> get invalidShortString =>
      listWithLengthInRange(0, 3, choose(_invalidStringChars))
          .map((chars) => chars.join());

  /// Generates a digit string strictly shorter than [length] — always
  /// incomplete for a fixed-length OTP field.
  Generator<String> incompleteOtpCode(int length) =>
      listWithLengthInRange(0, length, choose(_digitChars))
          .map((chars) => chars.join());

  /// Generates an option count between 3 and 6 (inclusive), used to vary
  /// the set of dropdown options offered while no selection is made.
  Generator<int> get dropdownOptionCount => intInRange(3, 7);
}

/// Draws [_iterationsPerComponent] values from [generator], using a fixed
/// seed so a failure is reproducible across runs — mirrors
/// `text_scaling_property_test.dart`'s `_generateScaleFactors`.
List<T> _generate<T>(Generator<T> generator) {
  final random = Random(42);
  return [
    for (var i = 0; i < _iterationsPerComponent; i++)
      generator(random, 10).value,
  ];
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
    'Property 20 (Requirements 11.5, 13.8, 13.9): AppFormField — arbitrary '
    'invalid input always blocks submission, preserves the entered value, '
    'and surfaces an announced error',
    () {
      for (final invalidValue in _generate(any.invalidShortString)) {
        testWidgets(
          'blocks submission for "$invalidValue" '
          '(length ${invalidValue.length})',
          (tester) async {
            final formKey = GlobalKey<FormBuilderState>();
            final announcements = _captureAnnouncements(tester);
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

            await tester.enterText(find.byType(TextField), invalidValue);
            await tester.pump();
            await tester.tap(find.text('Submit'));
            await tester.pump();
            await tester.pump();

            // (a) submission is blocked — the real onSubmit never runs.
            expect(
              submitInvoked,
              isFalse,
              reason: 'onSubmit must never run for invalid input '
                  '"$invalidValue"',
            );

            // (b) the entered (invalid) value is preserved, not cleared.
            final fieldText = tester
                .widget<EditableText>(find.byType(EditableText))
                .controller
                .text;
            expect(fieldText, invalidValue);

            // (c) a validation error becomes visible.
            expect(find.text(fieldErrorMessage), findsOneWidget);

            // (d) the error is announced to assistive technology.
            final fieldAnnouncements = announcements.where(
              (event) => event['data']?['message'] == fieldErrorMessage,
            );
            expect(fieldAnnouncements, isNotEmpty);
          },
        );
      }
    },
  );

  group(
    'Property 20 (Requirements 11.5, 13.8, 13.9): AppOtpField — an '
    'arbitrary incomplete code always blocks submission, preserves the '
    'entered digits, and surfaces an announced error',
    () {
      for (final incompleteCode
          in _generate(any.incompleteOtpCode(_otpLength))) {
        testWidgets(
          'blocks submission for incomplete code "$incompleteCode" '
          '(length ${incompleteCode.length})',
          (tester) async {
            final formKey = GlobalKey<FormBuilderState>();
            final announcements = _captureAnnouncements(tester);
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

            if (incompleteCode.isNotEmpty) {
              await tester.enterText(
                find.byType(EditableText),
                incompleteCode,
              );
              await tester.pump();
            }
            await tester.tap(find.text('Submit'));
            await tester.pump();
            await tester.pump();

            // (a) submission is blocked — the real onSubmit never runs.
            expect(
              submitInvoked,
              isFalse,
              reason: 'onSubmit must never run for incomplete code '
                  '"$incompleteCode"',
            );

            // (b) the entered digits are preserved, not cleared.
            final fieldText = tester
                .widget<EditableText>(find.byType(EditableText))
                .controller
                .text;
            expect(fieldText, incompleteCode);

            // (c) a validation error becomes visible.
            expect(find.text(otpErrorMessage), findsOneWidget);

            // (d) the error is announced to assistive technology.
            final fieldAnnouncements = announcements.where(
              (event) => event['data']?['message'] == otpErrorMessage,
            );
            expect(fieldAnnouncements, isNotEmpty);
          },
        );
      }
    },
  );

  group(
    'Property 20 (Requirements 11.5, 13.8, 13.9): AppDropdownField — no '
    'selection always blocks submission, leaves the value unset, and '
    'surfaces an announced error, regardless of the options offered',
    () {
      for (final optionCount in _generate(any.dropdownOptionCount)) {
        final items = List.generate(
          optionCount,
          (i) => String.fromCharCode('A'.codeUnitAt(0) + i),
        );

        testWidgets(
          'blocks submission with no selection among $optionCount options',
          (tester) async {
            final formKey = GlobalKey<FormBuilderState>();
            final announcements = _captureAnnouncements(tester);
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
                          items: items,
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

            await tester.tap(find.text('Submit'));
            await tester.pump();
            await tester.pump();

            // (a) submission is blocked — the real onSubmit never runs.
            expect(
              submitInvoked,
              isFalse,
              reason: 'onSubmit must never run with no selection made '
                  '(options: $items)',
            );

            // (b) the "entered" (unset) value is preserved — still no
            // selection, and the hint stays visible rather than being
            // cleared to something else.
            expect(formKey.currentState!.value['choice'], isNull);
            expect(find.text('Select one'), findsOneWidget);

            // (c) a validation error becomes visible.
            expect(find.text(dropdownErrorMessage), findsOneWidget);

            // (d) the error is announced to assistive technology.
            final fieldAnnouncements = announcements.where(
              (event) => event['data']?['message'] == dropdownErrorMessage,
            );
            expect(fieldAnnouncements, isNotEmpty);
          },
        );
      }
    },
  );
}
