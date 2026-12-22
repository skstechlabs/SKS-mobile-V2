import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spiritual_app/core/constants/app_constants.dart';
import 'package:spiritual_app/features/learnings/classes_coming_soon_dialog.dart';

Widget _host({required bool released, required List<bool> results}) {
  return MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: TextButton(
          onPressed: () => results
              .add(showClassesComingSoonDialog(context, released: released)),
          child: const Text('open'),
        ),
      ),
    ),
  );
}

void main() {
  test('Classes ship unreleased by default', () {
    expect(AppConstants.kClassesReleased, isFalse);
  });

  testWidgets('shows the popup when classes are not released', (tester) async {
    final results = <bool>[];
    await tester.pumpWidget(_host(released: false, results: results));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(results, [true]);
    expect(find.byType(AlertDialog), findsOneWidget);

    await tester.tap(find.byType(ElevatedButton));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('shows nothing when classes are released', (tester) async {
    final results = <bool>[];
    await tester.pumpWidget(_host(released: true, results: results));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(results, [false]);
    expect(find.byType(AlertDialog), findsNothing);
  });
}
