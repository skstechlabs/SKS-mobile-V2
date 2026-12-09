// The regression test for the reported bug (FEAT-002 step 12): tapping Daily
// Reminders showed the backend's own 401 body — "Invalid token format" — in a
// red SnackBar and left the list empty.
//
// GET /api/reminders rejects every token this app can produce and that cannot
// be fixed from this repository, so the screen must survive it: reminders come
// from on-device storage, the backend wording never reaches the tree, and the
// session problem is reported as a localized, dismissible notice.
//
// No mockito/mocktail exists in this project — the failing response is
// injected through ReminderRepository's @visibleForTesting fetch/push seams
// and the screen's injectable `repository`.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spiritual_app/core/repositories/reminder_repository.dart';
import 'package:spiritual_app/core/services/localization_service.dart';
import 'package:spiritual_app/core/services/reminder_storage_service.dart';
import 'package:spiritual_app/features/auth/auth_state.dart';
import 'package:spiritual_app/features/reminders/reminders_screen.dart';

/// Exactly what production returns for every reminders call today.
const invalidTokenResponse = <String, dynamic>{
  'success': false,
  'message': 'Invalid token format',
  'error_code': 'INVALID_TOKEN',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // A widget test has no loaded asset bundle, so `translate` returns the key
  // itself; resolving the expected copy the same way the screen does keeps
  // these assertions correct in the test environment and in the running app.
  String tr(String key) => LocalizationService().translate(key);

  final storage = ReminderStorageService();
  late ReminderRepository repository;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});

    // flutter_local_notifications has no implementation under the test
    // binding, and an un-answered platform channel call never completes —
    // answer it with null so the repository's scheduling await resolves.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('dexterous.com/flutter/local_notifications'),
      (call) async => null,
    );

    // Same for the device-timezone channel the notification service resolves
    // `tz.local` from — un-answered, its 3-second fallback timeout would be
    // left pending when the tree is disposed.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('flutter_timezone'),
      (call) async => 'Asia/Kolkata',
    );
    await storage.clearAll();
    await storage.initialize();
    await storage.add(
      title: 'Evening chanting',
      message: null,
      reminderTime: '19:30',
      daysOfWeek: const [1, 3, 5],
      isActive: true,
    );

    repository = ReminderRepository();
    repository.fetchRemindersOverride = () async => invalidTokenResponse;
    repository.pushReminderOverride = (_) async => invalidTokenResponse;

    // RemindersScreen is wrapped in AuthGuard; without a user it renders the
    // login gate instead of the list. `refreshBlockStatus` is fired here (not
    // awaited) so AuthGuard's own call is throttled out of the test's zone.
    AuthState().loginWithMobile('9999999999');
    AuthState().refreshBlockStatus();
  });

  Future<void> pumpScreen(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(home: RemindersScreen(repository: repository)),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the backend 401 body is never rendered', (tester) async {
    await pumpScreen(tester);

    expect(find.text('Invalid token format'), findsNothing,
        reason: 'the reminders service\'s raw 401 message must never reach '
            'the UI — see lib/core/utils/api_error_message.dart');
  });

  testWidgets('the localized session notice is shown instead', (tester) async {
    await pumpScreen(tester);

    expect(find.text(tr('reminders_saved_on_device')), findsOneWidget);
    expect(find.text(tr('login')), findsOneWidget);
  });

  testWidgets('the locally stored reminder is still listed', (tester) async {
    await pumpScreen(tester);

    expect(find.text('Evening chanting'), findsOneWidget);
    expect(find.text(tr('no_reminders_yet')), findsNothing);
  });

  testWidgets('both preset reminders are reachable from the list',
      (tester) async {
    await pumpScreen(tester);

    expect(find.text(tr('morning_meditation')), findsOneWidget);
    expect(find.text(tr('evening_meditation')), findsOneWidget);
  });

  testWidgets('the session notice is dismissible', (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    expect(find.text(tr('reminders_saved_on_device')), findsNothing);
    expect(find.text('Evening chanting'), findsOneWidget);
  });

  testWidgets('toggling a reminder while the API rejects the token keeps the '
      'change on the device', (tester) async {
    await pumpScreen(tester);

    final storedId = storage.reminders
        .firstWhere((r) => r['title'] == 'Evening chanting')['id'] as int;

    await tester.tap(find.byType(Switch).last);
    await tester.pumpAndSettle();

    expect(storage.byId(storedId)!['isActive'], isFalse);
    expect(find.text('Invalid token format'), findsNothing);
    expect(find.text(tr('reminder_disabled')), findsOneWidget);
  });
}
