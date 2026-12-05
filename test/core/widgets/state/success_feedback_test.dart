// Widget tests for task 24.6 ("Implement `SuccessFeedback`"): confirm the
// message renders visibly, is announced to assistive technology at display
// time, auto-dismisses after `duration` via `onDismiss`, does not
// double-call `onDismiss` whichever of the timer or a manual dismiss wins,
// and does not throw if removed from the tree before `duration` elapses.
//
// _Requirements: 9.6, 13.10_
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spiritual_app/core/widgets/state/success_feedback.dart';

void main() {
  /// Captures every message sent on the `flutter/accessibility` channel
  /// (used by both `SemanticsService.announce` and
  /// `SemanticsService.sendAnnouncement`) for the duration of the test.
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

  Widget buildFeedback({
    String message = 'Saved successfully',
    Duration duration = const Duration(seconds: 3),
    VoidCallback? onDismiss,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: SuccessFeedback(
          message: message,
          duration: duration,
          onDismiss: onDismiss,
        ),
      ),
    );
  }

  testWidgets('renders the message visibly', (tester) async {
    await tester.pumpWidget(buildFeedback(message: 'Saved successfully'));

    expect(find.text('Saved successfully'), findsOneWidget);
  });

  testWidgets(
    'announces the message to screen readers at display time',
    (tester) async {
      final announcements = captureAnnouncements(tester);

      await tester.pumpWidget(buildFeedback(message: 'Saved successfully'));

      final matching = announcements.where(
        (event) => event['data']?['message'] == 'Saved successfully',
      );
      expect(matching, isNotEmpty);

      // Avoid leaving a pending timer dangling past the test.
      await tester.pump(const Duration(seconds: 3));
    },
  );

  testWidgets(
    'calls onDismiss automatically after duration elapses',
    (tester) async {
      var dismissCount = 0;
      await tester.pumpWidget(
        buildFeedback(
          duration: const Duration(seconds: 3),
          onDismiss: () => dismissCount++,
        ),
      );

      expect(dismissCount, 0);

      await tester.pump(const Duration(seconds: 3));

      expect(dismissCount, 1);
    },
  );

  testWidgets(
    'manually dismissing before the timer elapses prevents a later automatic call',
    (tester) async {
      var dismissCount = 0;
      await tester.pumpWidget(
        buildFeedback(
          duration: const Duration(seconds: 3),
          onDismiss: () => dismissCount++,
        ),
      );

      await tester.tap(find.byIcon(Icons.close));
      await tester.pump();
      expect(dismissCount, 1);

      // Let the original timer's duration fully elapse; it must not fire a
      // second time now that it has been cancelled by the manual dismiss.
      await tester.pump(const Duration(seconds: 3));
      expect(dismissCount, 1);
    },
  );

  testWidgets(
    'a manual dismiss after the timer already fired does not double-call onDismiss',
    (tester) async {
      var dismissCount = 0;
      await tester.pumpWidget(
        buildFeedback(
          duration: const Duration(seconds: 3),
          onDismiss: () => dismissCount++,
        ),
      );

      await tester.pump(const Duration(seconds: 3));
      expect(dismissCount, 1);

      await tester.tap(find.byIcon(Icons.close));
      await tester.pump();
      expect(dismissCount, 1);
    },
  );

  testWidgets(
    'removing the widget before duration elapses cancels the timer without error',
    (tester) async {
      var dismissCount = 0;
      await tester.pumpWidget(
        buildFeedback(
          duration: const Duration(seconds: 3),
          onDismiss: () => dismissCount++,
        ),
      );

      // Replace the tree (unmounting SuccessFeedback) before the timer
      // would have fired.
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));

      // If the cancelled timer were still pending, letting time advance
      // here (or `tester.pump()`'s own leak-detection in `tearDown`) would
      // throw a pending-timer error; reaching this point without one
      // passing confirms the timer was cancelled on dispose.
      await tester.pump(const Duration(seconds: 3));
      expect(dismissCount, 0);
    },
  );
}
