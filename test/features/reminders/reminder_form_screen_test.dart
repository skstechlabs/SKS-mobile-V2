// Widget test for task 30.1 ("Audit and fix clipped/overlapping elements")
// of the ui-modernization-production-readiness spec, Phase 5 task group 30
// ("Fix responsive layout issues").
//
// `ReminderFormScreen` has no pre-existing dedicated widget test, so this
// file adds the minimal smoke coverage task 30.1 needs: pump the screen
// (in its default, create-mode state) at every width across the supported
// phone (360–480lp) and tablet (600–1280lp) ranges and confirm no
// `RenderFlex` overflow/clip exception occurs. See `main_scaffold_test
// .dart` for why the viewport width is set via `tester.view
// .physicalSize`/`devicePixelRatio` rather than a wrapping ancestor
// `MediaQuery`.
//
// _Requirements: 12.1_
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:spiritual_app/core/services/localization_service.dart';
import 'package:spiritual_app/features/reminders/reminder_form_screen.dart';

void main() {
  // The screen's labels now go through `context.tr(...)`. A widget test has no
  // loaded asset bundle, so `LocalizationService.translate` returns the key
  // itself — resolving the expected label the same way keeps this assertion
  // correct in both the test environment and the running app.
  final createLabel = LocalizationService().translate('create_reminder');
  final createHintKey = LocalizationService().translate('message_hint');

  Widget buildApp() {
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => const ReminderFormScreen(),
        ),
      ],
    );
    return MaterialApp.router(routerConfig: router);
  }

  group(
      'ReminderFormScreen responsive layout: no overflow across the '
      'supported width ranges (Requirement 12.1)', () {
    // 360/390/480lp cover the supported phone range, 600/900/1280lp cover
    // the supported tablet range.
    for (final width in <double>[360, 390, 480, 600, 900, 1280]) {
      testWidgets('renders with no overflow at ${width}lp width',
          (tester) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(buildApp());
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull,
            reason: 'ReminderFormScreen overflowed at ${width}lp width');
      });
    }
  });

  group(
      'ReminderFormScreen keeps the "Create Reminder" primary action '
      'visible above the keyboard when the "Message" field above it is '
      'focused (Requirement 12.4)', () {
    testWidgets(
        'the submit button rect stays above the simulated keyboard '
        'inset after the Message field gains focus', (tester) async {
      // A small-phone-class viewport (360x640lp) — short enough that the
      // Title field, the Message field, the Time picker, the day chips,
      // and the submit button together exceed a keyboard-reduced
      // viewport, which is exactly the scenario Requirement 12.4 is
      // concerned with.
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      // Focus the "Message" field — the second `AppFormField`, above the
      // Time picker, day chips, and the submit button in the form's
      // `Column`.
      final messageField = find.byWidgetPredicate((w) =>
          w is TextField &&
          w.decoration?.hintText == createHintKey);
      await tester.enterText(messageField, 'x');

      // The on-screen keyboard appears: simulate a ~280lp bottom inset,
      // then pump frames long enough for the field's post-frame
      // `Scrollable.ensureVisible` (300ms) to settle.
      tester.view.viewInsets = const FakeViewPadding(bottom: 280);
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      final visibleBottom =
          tester.view.physicalSize.height / tester.view.devicePixelRatio -
              280;
      final buttonRect = tester
          .getRect(find.widgetWithText(ElevatedButton, createLabel));

      expect(buttonRect.bottom, lessThanOrEqualTo(visibleBottom),
          reason: 'the "Create Reminder" button is hidden behind the '
              'simulated keyboard after the Message field above it gained '
              'focus');

      tester.view.reset();
    });
  });
}
