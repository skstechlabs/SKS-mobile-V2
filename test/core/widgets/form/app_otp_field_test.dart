// Widget tests for task 26.2 ("Implement `AppDropdownField` and
// `AppOtpField`"): confirm the label is always visible, an incomplete/
// invalid code produces a visible error message that is announced to
// assistive technology via `SemanticsService.sendAnnouncement`, and that
// entering a full code updates the value registered in the surrounding
// `FormBuilder` and invokes `onCompleted`.
//
// _Requirements: 11.7_
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_form_builder/flutter_form_builder.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spiritual_app/core/widgets/form/app_otp_field.dart';

void main() {
  /// Captures every message sent on the `flutter/accessibility` channel,
  /// mirroring `app_form_field_test.dart`'s helper.
  List<Map<dynamic, dynamic>> captureAnnouncements(WidgetTester tester) {
    final captured = <Map<dynamic, dynamic>>[];
    tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<dynamic>(
      SystemChannels.accessibility,
      (message) async {
        captured.add(message as Map<dynamic, dynamic>);
        return null;
      },
    );
    return captured;
  }

  Widget buildField({
    required GlobalKey<FormBuilderState> formKey,
    String name = 'otp',
    String label = 'Verification code',
    int length = 6,
    FormFieldValidator<String>? validator,
    ValueChanged<String>? onCompleted,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: FormBuilder(
          key: formKey,
          child: AppOtpField(
            name: name,
            label: label,
            length: length,
            validator: validator,
            onCompleted: onCompleted,
          ),
        ),
      ),
    );
  }

  String? requireFullLength(String? value, int length) =>
      (value == null || value.length < length) ? 'Enter the full code' : null;

  testWidgets('always renders the visible label', (tester) async {
    final formKey = GlobalKey<FormBuilderState>();
    await tester.pumpWidget(
      buildField(formKey: formKey, label: 'Verification code'),
    );

    expect(find.text('Verification code'), findsOneWidget);
  });

  testWidgets('registers the field under its name', (tester) async {
    final formKey = GlobalKey<FormBuilderState>();
    await tester.pumpWidget(buildField(formKey: formKey, length: 6));

    expect(find.byType(EditableText), findsOneWidget);
    expect(formKey.currentState!.fields['otp'], isNotNull);
  });

  testWidgets(
    'shows a visible error message for an incomplete code',
    (tester) async {
      final formKey = GlobalKey<FormBuilderState>();
      await tester.pumpWidget(
        buildField(
          formKey: formKey,
          length: 6,
          validator: (value) => requireFullLength(value, 6),
        ),
      );

      expect(find.text('Enter the full code'), findsNothing);

      formKey.currentState!.validate();
      await tester.pump();

      expect(find.text('Enter the full code'), findsOneWidget);
    },
  );

  testWidgets(
    'announces the error message to screen readers for an incomplete code',
    (tester) async {
      final formKey = GlobalKey<FormBuilderState>();
      final announcements = captureAnnouncements(tester);

      await tester.pumpWidget(
        buildField(
          formKey: formKey,
          length: 6,
          validator: (value) => requireFullLength(value, 6),
        ),
      );

      formKey.currentState!.validate();
      await tester.pump();

      final fieldAnnouncements = announcements.where(
        (event) => event['data']?['message'] == 'Enter the full code',
      );
      expect(fieldAnnouncements, isNotEmpty);
    },
  );

  testWidgets(
    'entering a full code registers its value and calls onCompleted',
    (tester) async {
      final formKey = GlobalKey<FormBuilderState>();
      String? completedValue;
      await tester.pumpWidget(
        buildField(
          formKey: formKey,
          length: 6,
          onCompleted: (value) => completedValue = value,
        ),
      );

      await tester.enterText(find.byType(EditableText), '123456');
      await tester.pump();

      expect(completedValue, '123456');
      formKey.currentState!.save();
      expect(formKey.currentState!.value['otp'], '123456');
    },
  );
}
