import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sks/features/auth/all_permissions_screen.dart';

/// The notification-permission page is a Column with Spacers. When the page
/// got less height than its content (it is pushed under the shell header and
/// footer, and small phones / large font scales do the same) the Column
/// overflowed ("BOTTOM OVERFLOWED BY 22 PIXELS") and the Skip button was
/// painted under the overflow stripes.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    // permission_handler: PermissionStatus.denied == 0.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('flutter.baseflow.com/permissions/methods'),
      (call) async => call.method == 'checkPermissionStatus' ? 0 : null,
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('flutter.baseflow.com/permissions/methods'),
      null,
    );
  });

  Future<void> pumpAt(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      const MaterialApp(home: AllPermissionsScreen()),
    );
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('does not overflow when given a short height', (tester) async {
    await pumpAt(tester, const Size(390, 520));
    expect(tester.takeException(), isNull);
    expect(find.byType(SingleChildScrollView), findsOneWidget);
  });

  testWidgets('does not overflow on a normal phone', (tester) async {
    await pumpAt(tester, const Size(390, 844));
    expect(tester.takeException(), isNull);
  });
}
