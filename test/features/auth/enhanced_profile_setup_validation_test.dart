// Widget tests for the Create Profile form's validation:
//   - tapping Continue with missing data shows each error on its own field
//     (not in a SnackBar), and does not move to the next step
//   - an error clears as soon as its field is edited
//   - step 2 needs a valid date of birth, and holds Address & Profession
//   - step 3 has the searchable Referred Relation dropdown
//
// Translations are not loaded in tests, so `context.tr(key)` returns the key
// itself; the assertions therefore look for translation keys.
import 'package:dropdown_button2/dropdown_button2.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:spiritual_app/features/auth/enhanced_profile_setup_screen.dart';

void main() {
  Widget buildApp() {
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => const EnhancedProfileSetupScreen(),
        ),
      ],
    );
    return MaterialApp.router(routerConfig: router);
  }

  Future<void> pumpScreen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
  }

  Finder fieldInput(String id) => find.descendant(
        of: find.byWidgetPredicate((w) =>
            w.key is ValueKey<String> &&
            (w.key as ValueKey<String>).value.startsWith('profile_field_${id}_')),
        matching: find.byType(EditableText),
      );

  Future<void> tapContinue(WidgetTester tester) async {
    await tester.tap(find.text('continue'));
    await tester.pumpAndSettle();
  }

  Future<void> completeStep1(WidgetTester tester) async {
    await tester.enterText(fieldInput('full_name'), 'Ravi Kumar');
    await tester.tap(find.text('male'));
    await tester.pumpAndSettle();
    await tapContinue(tester);
  }

  testWidgets('step 1: errors show on the fields and block Continue',
      (tester) async {
    await pumpScreen(tester);

    await tapContinue(tester);

    expect(find.text('pf_err_name'), findsOneWidget);
    expect(find.byKey(const ValueKey('profile_error_gender')), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('Step 1 of 3'), findsOneWidget);

    // Editing a field clears only that field's error.
    await tester.enterText(fieldInput('full_name'), 'Ravi Kumar');
    await tester.pumpAndSettle();
    expect(find.text('pf_err_name'), findsNothing);
    expect(find.byKey(const ValueKey('profile_error_gender')), findsOneWidget);

    await tester.tap(find.text('male'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('profile_error_gender')), findsNothing);

    await tapContinue(tester);
    expect(find.text('Step 2 of 3'), findsOneWidget);
  });

  testWidgets('step 2: Address & Profession needs a valid date of birth',
      (tester) async {
    await pumpScreen(tester);
    await completeStep1(tester);

    // Renamed step, date of birth instead of age, native language, and
    // the address field now on this step.
    expect(find.text('step_address_profession'), findsWidgets);
    expect(find.text('date_of_birth *'), findsOneWidget);
    expect(find.text('native_language *'), findsOneWidget);
    expect(find.text('pf_full_address'), findsOneWidget);
    expect(find.text('country *'), findsOneWidget);
    expect(find.textContaining('Age'), findsNothing);
    expect(find.textContaining('Preferred'), findsNothing);

    await tapContinue(tester);
    expect(find.text('pf_err_dob_required'), findsOneWidget);
    expect(find.text('pf_err_city'), findsOneWidget);
    expect(find.text('Step 2 of 3'), findsOneWidget);

    // Impossible date.
    await tester.enterText(fieldInput('date_of_birth'), '31022000');
    await tester.pumpAndSettle();
    expect(find.text('31/02/2000'), findsOneWidget, reason: 'slashes inserted');
    await tapContinue(tester);
    expect(find.text('pf_err_dob_invalid'), findsOneWidget);

    // Too young.
    final y = DateTime.now().year - 1;
    await tester.enterText(fieldInput('date_of_birth'), '0101$y');
    await tapContinue(tester);
    expect(find.text('pf_err_dob_age'), findsOneWidget);

    await tester.enterText(fieldInput('date_of_birth'), '14051990');
    await tester.enterText(fieldInput('city'), 'Hyderabad');
    await tapContinue(tester);
    expect(find.text('pf_err_dob_age'), findsNothing);
    expect(find.text('Step 3 of 3'), findsOneWidget);
  });

  testWidgets('step 3: referred relation is a searchable dropdown',
      (tester) async {
    await pumpScreen(tester);
    await completeStep1(tester);
    await tester.enterText(fieldInput('date_of_birth'), '14051990');
    await tester.enterText(fieldInput('city'), 'Hyderabad');
    await tapContinue(tester);

    expect(find.text('pf_few_more_details'), findsOneWidget);
    expect(find.text('referred_relation'), findsOneWidget);

    // Open the relation dropdown and search.
    final relation = find.byKey(const ValueKey('profile_dropdown_referrer_relation_0'));
    await tester.ensureVisible(relation);
    await tester.tap(
        find.descendant(of: relation, matching: find.byType(DropdownButton2<String>)));
    await tester.pumpAndSettle();
    expect(find.text('pf_search'), findsOneWidget);

    await tester.enterText(
        find.descendant(
            of: find.ancestor(
                of: find.text('pf_search'), matching: find.byType(TextField)),
            matching: find.byType(EditableText)),
        'grandmother');
    await tester.pumpAndSettle();
    expect(find.text('Maternal Grandmother'), findsOneWidget);
    expect(find.text('Paternal Grandmother'), findsOneWidget);
    expect(find.text('Friend'), findsNothing);

    await tester.tap(find.text('Maternal Grandmother'));
    await tester.pumpAndSettle();
    expect(find.text('Maternal Grandmother'), findsOneWidget);

    // Invalid optional mobile is flagged on its own field.
    await tester.enterText(fieldInput('referrer_mobile'), '12ab');
    await tester.tap(find.text('save_profile'));
    await tester.pumpAndSettle();
    expect(find.text('pf_err_mobile_invalid'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('country dropdown filters by typed text', (tester) async {
    await pumpScreen(tester);
    await completeStep1(tester);

    final country = find.byKey(const ValueKey('profile_dropdown_country_0'));
    await tester.ensureVisible(country);
    await tester.tap(
        find.descendant(of: country, matching: find.byType(DropdownButton2<String>)));
    await tester.pumpAndSettle();

    await tester.enterText(
        find.descendant(
            of: find.ancestor(
                of: find.text('pf_search'), matching: find.byType(TextField)),
            matching: find.byType(EditableText)),
        'usa');
    await tester.pumpAndSettle();
    expect(find.text('United States'), findsOneWidget);
    expect(find.text('Germany'), findsNothing);

    await tester.tap(find.text('United States'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: country, matching: find.text('United States')),
        findsOneWidget);
  });
}
