// Widget tests for task 26.2 ("Implement `AppDropdownField` and
// `AppOtpField`"): confirm the label is always visible, a failing
// validator produces a visible error message that is announced to
// assistive technology via `SemanticsService.sendAnnouncement`, and that
// selecting an option updates the value registered in the surrounding
// `FormBuilder`.
//
// _Requirements: 11.6_
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_form_builder/flutter_form_builder.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spiritual_app/core/widgets/form/app_dropdown_field.dart';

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
    String name = 'country',
    String label = 'Country',
    List<String> items = const ['India', 'USA', 'UK'],
    FormFieldValidator<String>? validator,
    ValueChanged<String?>? onChanged,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: FormBuilder(
          key: formKey,
          child: AppDropdownField<String>(
            name: name,
            label: label,
            items: items,
            validator: validator,
            onChanged: onChanged,
          ),
        ),
      ),
    );
  }

  testWidgets('always renders the visible label', (tester) async {
    final formKey = GlobalKey<FormBuilderState>();
    await tester.pumpWidget(buildField(formKey: formKey, label: 'Country'));

    expect(find.text('Country'), findsOneWidget);
  });

  testWidgets(
    'shows a visible error message when validation fails',
    (tester) async {
      final formKey = GlobalKey<FormBuilderState>();
      await tester.pumpWidget(
        buildField(
          formKey: formKey,
          validator: (value) =>
              (value == null || value.isEmpty) ? 'Country is required' : null,
        ),
      );

      expect(find.text('Country is required'), findsNothing);

      formKey.currentState!.validate();
      await tester.pump();

      expect(find.text('Country is required'), findsOneWidget);
    },
  );

  testWidgets(
    'announces the error message to screen readers when validation fails',
    (tester) async {
      final formKey = GlobalKey<FormBuilderState>();
      final announcements = captureAnnouncements(tester);

      await tester.pumpWidget(
        buildField(
          formKey: formKey,
          validator: (value) =>
              (value == null || value.isEmpty) ? 'Country is required' : null,
        ),
      );

      formKey.currentState!.validate();
      await tester.pump();

      final fieldAnnouncements = announcements.where(
        (event) => event['data']?['message'] == 'Country is required',
      );
      expect(fieldAnnouncements, isNotEmpty);
    },
  );

  testWidgets(
    'selecting an option registers its value in the surrounding FormBuilder',
    (tester) async {
      final formKey = GlobalKey<FormBuilderState>();
      String? changedValue;
      await tester.pumpWidget(
        buildField(
          formKey: formKey,
          items: const ['India', 'USA', 'UK'],
          onChanged: (value) => changedValue = value,
        ),
      );

      // Open the dropdown menu.
      await tester.tap(find.byType(DropdownButtonHideUnderline));
      await tester.pumpAndSettle();

      // Select "USA" from the opened menu.
      await tester.tap(find.text('USA').last);
      await tester.pumpAndSettle();

      expect(changedValue, 'USA');
      formKey.currentState!.save();
      expect(formKey.currentState!.value['country'], 'USA');
    },
  );
}
