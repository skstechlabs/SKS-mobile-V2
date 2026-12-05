// Widget test for task 30.1 ("Audit and fix clipped/overlapping elements")
// of the ui-modernization-production-readiness spec, Phase 5 task group 30
// ("Fix responsive layout issues").
//
// `LoginScreen` renders without any pre-existing dedicated widget test
// (unlike `MainScaffold`/`HomePage`/`RingtoneSettingsPage`), so this file
// adds the minimal smoke coverage task 30.1 needs: pump the screen at
// every width across the supported phone (360–480lp) and tablet
// (600–1280lp) ranges and confirm no `RenderFlex` overflow/clip exception
// occurs. See `main_scaffold_test.dart` for why the viewport width is set
// via `tester.view.physicalSize`/`devicePixelRatio` rather than a wrapping
// ancestor `MediaQuery`.
//
// _Requirements: 12.1_
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:spiritual_app/features/auth/login_screen.dart';

void main() {
  // `LoginScreen` navigates via `context.go(...)` from a handful of
  // callbacks (Skip, post-OTP-verify routing) that these tests never
  // trigger, but it needs a real `GoRouter` ancestor regardless, since
  // `context.go`/`context.push` assume one exists.
  Widget buildApp() {
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => const LoginScreen(),
        ),
      ],
    );
    return MaterialApp.router(routerConfig: router);
  }

  group(
      'LoginScreen responsive layout: no overflow across the supported '
      'width ranges (Requirement 12.1)', () {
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
            reason: 'LoginScreen overflowed at ${width}lp width');
      });
    }
  });

  group(
      'LoginScreen "Send OTP" critical-path action is not delayed by its '
      'PressScale press animation (Requirement 8.4)', () {
    testWidgets(
        'tapping "Send OTP" runs _sendOtp\'s validation and shows its '
        'result after a single frame, well before the 120ms press '
        'animation finishes', (tester) async {
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      // Phone field is left empty — `_sendOtp` validates and calls
      // `_showSnackBar` synchronously, before making any network request,
      // which keeps this test from depending on network access while
      // still exercising the real `onTap` wired to the real button.
      await tester.tap(find.widgetWithText(ElevatedButton, 'Send OTP'));

      // A single frame (not `pumpAndSettle`) is enough for the resulting
      // SnackBar to appear. `PressScale`'s own press/release animation
      // (120ms default) is still mid-flight at this point, which is the
      // point: the underlying action's feedback is not waiting on it.
      await tester.pump();

      expect(find.text('Please enter your mobile number'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
