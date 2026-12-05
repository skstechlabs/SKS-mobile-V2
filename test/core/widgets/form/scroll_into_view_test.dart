// Widget tests for task 26.7 ("Implement keyboard-aware scroll-into-view"):
// confirm that `AppFormField`, `AppOtpField`, and `AppDropdownField` each
// scroll themselves into view (via `Scrollable.ensureVisible`) once they
// gain focus when used inside a `Scrollable` ancestor (e.g.
// `SingleChildScrollView`), and that focusing any of them outside a
// `Scrollable` ancestor is a graceful no-op rather than a thrown error.
//
// _Requirements: 11.10_
import 'package:flutter/material.dart';
import 'package:flutter_form_builder/flutter_form_builder.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spiritual_app/core/widgets/form/app_dropdown_field.dart';
import 'package:spiritual_app/core/widgets/form/app_form_field.dart';
import 'package:spiritual_app/core/widgets/form/app_otp_field.dart';

void main() {
  group('AppFormField', () {
    testWidgets(
      'scrolls into view above the fold when it gains focus',
      (tester) async {
        final focusNode = FocusNode();
        final scrollController = ScrollController();
        addTearDown(focusNode.dispose);
        addTearDown(scrollController.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                controller: scrollController,
                child: FormBuilder(
                  child: Column(
                    children: [
                      // Enough preceding content that the field below is
                      // scrolled out of the viewport initially.
                      const SizedBox(height: 2000),
                      AppFormField(
                        name: 'field',
                        label: 'Title',
                        focusNode: focusNode,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

        expect(scrollController.offset, 0);

        focusNode.requestFocus();
        // The scroll is scheduled from a post-frame callback and animates
        // over 300ms; `pumpAndSettle` pumps frames until both have
        // resolved.
        await tester.pump();
        await tester.pumpAndSettle();

        expect(scrollController.offset, greaterThan(0));
      },
    );

    testWidgets(
      'gaining focus outside a Scrollable ancestor does not throw',
      (tester) async {
        final focusNode = FocusNode();
        addTearDown(focusNode.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: FormBuilder(
                child: AppFormField(
                  name: 'field',
                  label: 'Title',
                  focusNode: focusNode,
                ),
              ),
            ),
          ),
        );

        focusNode.requestFocus();
        await tester.pump();
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
      },
    );
  });

  group('AppOtpField', () {
    testWidgets(
      'scrolls into view above the fold when it gains focus',
      (tester) async {
        final scrollController = ScrollController();
        addTearDown(scrollController.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                controller: scrollController,
                child: const FormBuilder(
                  child: Column(
                    children: [
                      SizedBox(height: 2000),
                      AppOtpField(name: 'otp', label: 'Code'),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

        expect(scrollController.offset, 0);

        // `showKeyboard` requests focus on the Pinput's underlying
        // `EditableText`, which is the same `FocusNode` our scroll-into-
        // view listener is attached to.
        //
        // `pumpAndSettle` can't be used here: a focused `EditableText`
        // schedules a perpetual cursor-blink animation, which would make
        // `pumpAndSettle` time out waiting for frames to stop being
        // scheduled. Pumping fixed-size frames for longer than the
        // scroll's 300ms duration settles the scroll animation without
        // waiting on the cursor's.
        await tester.showKeyboard(find.byType(EditableText));
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }

        expect(scrollController.offset, greaterThan(0));
      },
    );

    testWidgets(
      'gaining focus outside a Scrollable ancestor does not throw',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: FormBuilder(
                child: AppOtpField(name: 'otp', label: 'Code'),
              ),
            ),
          ),
        );

        await tester.showKeyboard(find.byType(EditableText));
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }

        expect(tester.takeException(), isNull);
      },
    );
  });

  group('AppDropdownField', () {
    testWidgets(
      'scrolls into view above the fold when it gains focus',
      (tester) async {
        final formKey = GlobalKey<FormBuilderState>();
        final scrollController = ScrollController();
        addTearDown(scrollController.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                controller: scrollController,
                child: FormBuilder(
                  key: formKey,
                  child: const Column(
                    children: [
                      SizedBox(height: 2000),
                      AppDropdownField<String>(
                        name: 'country',
                        label: 'Country',
                        items: ['India', 'USA', 'UK'],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

        expect(scrollController.offset, 0);

        // `DropdownButton2` has no public `focusNode` of its own; focusing
        // the field the same way the surrounding `FormBuilder` does when
        // it focuses an invalid field (`FormBuilderFieldState.focus()`)
        // exercises the same `effectiveFocusNode` our listener is attached
        // to.
        formKey.currentState!.fields['country']!.focus();
        await tester.pump();
        await tester.pumpAndSettle();

        expect(scrollController.offset, greaterThan(0));
      },
    );

    testWidgets(
      'gaining focus outside a Scrollable ancestor does not throw',
      (tester) async {
        final formKey = GlobalKey<FormBuilderState>();

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: FormBuilder(
                key: formKey,
                child: const AppDropdownField<String>(
                  name: 'country',
                  label: 'Country',
                  items: ['India', 'USA', 'UK'],
                ),
              ),
            ),
          ),
        );

        formKey.currentState!.fields['country']!.focus();
        await tester.pump();
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
      },
    );
  });
}
