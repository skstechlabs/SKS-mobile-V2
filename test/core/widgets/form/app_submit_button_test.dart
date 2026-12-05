// Widget tests for task 26.3 ("Implement `AppSubmitButton`"): confirm a
// single tap invokes `onSubmit`, the button disables and shows a loading
// indicator while that `Future` is pending, it re-enables once the
// `Future` settles — whether it succeeds or throws — and a rapid
// double-tap while already in flight only triggers `onSubmit` once.
//
// _Requirements: 11.8, 11.9_
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spiritual_app/core/widgets/form/app_submit_button.dart';

void main() {
  Widget buildButton({
    required Future<void> Function() onSubmit,
    String label = 'Submit',
    bool enabled = true,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: AppSubmitButton(
          onSubmit: onSubmit,
          label: label,
          enabled: enabled,
        ),
      ),
    );
  }

  ElevatedButton findButton(WidgetTester tester) =>
      tester.widget<ElevatedButton>(find.byType(ElevatedButton));

  testWidgets('tapping once triggers onSubmit', (tester) async {
    var callCount = 0;
    await tester.pumpWidget(
      buildButton(
        onSubmit: () async {
          callCount++;
        },
      ),
    );

    await tester.tap(find.byType(ElevatedButton));
    await tester.pumpAndSettle();

    expect(callCount, 1);
  });

  testWidgets(
    'disables and shows a loading indicator while onSubmit is pending',
    (tester) async {
      final completer = Completer<void>();
      await tester.pumpWidget(
        buildButton(onSubmit: () => completer.future),
      );

      expect(find.text('Submit'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      await tester.tap(find.byType(ElevatedButton));
      await tester.pump();

      expect(findButton(tester).onPressed, isNull);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Submit'), findsNothing);

      completer.complete();
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    're-enables after onSubmit completes successfully',
    (tester) async {
      final completer = Completer<void>();
      await tester.pumpWidget(
        buildButton(onSubmit: () => completer.future),
      );

      await tester.tap(find.byType(ElevatedButton));
      await tester.pump();
      expect(findButton(tester).onPressed, isNull);

      completer.complete();
      await tester.pumpAndSettle();

      expect(findButton(tester).onPressed, isNotNull);
      expect(find.text('Submit'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    },
  );

  testWidgets('re-enables after onSubmit throws', (tester) async {
    final completer = Completer<void>();
    await tester.pumpWidget(
      buildButton(
        onSubmit: () async {
          await completer.future;
          throw Exception('submit failed');
        },
      ),
    );

    await tester.tap(find.byType(ElevatedButton));
    await tester.pump();
    expect(findButton(tester).onPressed, isNull);

    completer.complete();
    await tester.pumpAndSettle();

    // The widget does not swallow the failure — it reports it through
    // Flutter's standard `FlutterError.reportError` channel (see
    // app_submit_button.dart) rather than a silently unhandled `Future`
    // rejection. `tester.takeException()` retrieves and clears that
    // reported error so it doesn't separately fail this test, while
    // letting us assert it really was surfaced, not discarded.
    final reported = tester.takeException();
    expect(reported, isA<Exception>());
    expect(reported.toString(), contains('submit failed'));

    expect(findButton(tester).onPressed, isNotNull);
    expect(find.text('Submit'), findsOneWidget);
  });

  testWidgets(
    'a rapid double-tap while in flight only triggers onSubmit once',
    (tester) async {
      var callCount = 0;
      final completer = Completer<void>();
      await tester.pumpWidget(
        buildButton(
          onSubmit: () async {
            callCount++;
            await completer.future;
          },
        ),
      );

      await tester.tap(find.byType(ElevatedButton));
      await tester.tap(find.byType(ElevatedButton), warnIfMissed: false);
      await tester.pump();
      await tester.tap(find.byType(ElevatedButton), warnIfMissed: false);
      await tester.pump();

      expect(callCount, 1);

      completer.complete();
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'external enabled: false disables the button even when idle',
    (tester) async {
      await tester.pumpWidget(
        buildButton(onSubmit: () async {}, enabled: false),
      );

      expect(findButton(tester).onPressed, isNull);
    },
  );
}
