// Widget tests for task 26.1 ("Implement `AppFormField`"): confirm the
// label is always visible, a failing validator produces a visible error
// message, and that error is announced to assistive technology via
// `SemanticsService.sendAnnouncement` (the non-deprecated form of
// `SemanticsService.announce`) at the moment it becomes visible.
//
// _Requirements: 11.5, 13.7, 13.8, 13.9_
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_form_builder/flutter_form_builder.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spiritual_app/core/widgets/form/app_form_field.dart';

void main() {
  /// Captures every message sent on the `flutter/accessibility` channel
  /// (used by both `SemanticsService.announce` and
  /// `SemanticsService.sendAnnouncement`) for the duration of [test].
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
    String name = 'field',
    String label = 'Title',
    FormFieldValidator<String>? validator,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: FormBuilder(
          key: formKey,
          child: AppFormField(
            name: name,
            label: label,
            validator: validator,
          ),
        ),
      ),
    );
  }

  testWidgets('always renders the visible label', (tester) async {
    final formKey = GlobalKey<FormBuilderState>();
    await tester.pumpWidget(
      buildField(formKey: formKey, label: 'Title'),
    );

    expect(find.text('Title'), findsOneWidget);
  });

  testWidgets(
    'shows a visible error message when validation fails',
    (tester) async {
      final formKey = GlobalKey<FormBuilderState>();
      await tester.pumpWidget(
        buildField(
          formKey: formKey,
          validator: (value) =>
              (value == null || value.isEmpty) ? 'Title is required' : null,
        ),
      );

      expect(find.text('Title is required'), findsNothing);

      formKey.currentState!.validate();
      await tester.pump();

      expect(find.text('Title is required'), findsOneWidget);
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
              (value == null || value.isEmpty) ? 'Title is required' : null,
        ),
      );

      formKey.currentState!.validate();
      await tester.pump();

      // `AppFormField`'s own announcement is sent at the default (polite)
      // assertiveness and therefore has no `assertiveness` key in its data
      // map; this is distinct from the ambient `Form` widget's own
      // assertive announcement of the first invalid field's error (a
      // separate, built-in Flutter behavior triggered by the same
      // `validate()` call), which this assertion intentionally excludes.
      final appFormFieldAnnouncements = announcements.where(
        (event) =>
            event['data']?['message'] == 'Title is required' &&
            !(event['data'] as Map).containsKey('assertiveness'),
      );
      expect(appFormFieldAnnouncements, isNotEmpty);
    },
  );

  testWidgets(
    'does not re-announce an unchanged error on every rebuild',
    (tester) async {
      final formKey = GlobalKey<FormBuilderState>();
      final announcements = captureAnnouncements(tester);

      await tester.pumpWidget(
        buildField(
          formKey: formKey,
          validator: (value) =>
              (value == null || value.isEmpty) ? 'Title is required' : null,
        ),
      );

      formKey.currentState!.validate();
      await tester.pump();
      formKey.currentState!.validate();
      await tester.pump();

      final appFormFieldAnnouncements = announcements.where(
        (event) =>
            event['data']?['message'] == 'Title is required' &&
            !(event['data'] as Map).containsKey('assertiveness'),
      );
      expect(appFormFieldAnnouncements.length, 1);
    },
  );

  testWidgets(
    'preserves the entered value when validation fails',
    (tester) async {
      final formKey = GlobalKey<FormBuilderState>();
      await tester.pumpWidget(
        buildField(
          formKey: formKey,
          validator: (value) =>
              (value == null || value.length < 3) ? 'Too short' : null,
        ),
      );

      await tester.enterText(find.byType(TextField), 'ab');
      formKey.currentState!.saveAndValidate();
      await tester.pump();

      expect(find.text('ab'), findsOneWidget);
      expect(formKey.currentState!.value['field'], 'ab');
    },
  );
}
