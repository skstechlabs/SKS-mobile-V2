import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spiritual_app/features/splash/splash_screen.dart';
import 'package:spiritual_app/features/auth/login_screen.dart';
import 'package:spiritual_app/core/widgets/otp_input_widget.dart';
import 'package:spiritual_app/core/services/localization_service.dart';

void main() {
  group('Authentication Screens', () {
    testWidgets('SplashScreen should build without errors', (WidgetTester tester) async {
      // `SplashScreen._performInitialization` polls
      // `LocalizationService().isInitialized` every 50ms (via
      // `Future.delayed`) until it becomes true, bounded by a 3s timeout.
      // Pre-initializing the (singleton) service here — mirroring what
      // `main.dart` does before `runApp` in the real app — makes the
      // condition true immediately, so that polling loop never schedules
      // its delay, which is what left a pending Timer behind when this test
      // ended without advancing time. `setMockInitialValues` avoids a slow
      // platform-channel round trip for the `SharedPreferences` read inside
      // `initialize()`.
      //
      // `initialize()` reads a translation asset via `rootBundle.loadString`,
      // which is real file IO. `testWidgets` runs its body inside a
      // `FakeAsync` zone, which can drive fake `Timer`s/microtasks but
      // cannot resolve real OS-level IO — so this has to run inside
      // `tester.runAsync` to actually complete instead of hanging.
      SharedPreferences.setMockInitialValues({});
      await tester.runAsync(() => LocalizationService().initialize());

      await tester.pumpWidget(
        const MaterialApp(
          home: SplashScreen(),
        ),
      );
      // Lets the screen's ~200ms fade-in of the below-logo block and its own
      // initialization/navigation decision run to completion, the same way
      // the `LoginScreen` test below does for `flutter_animate`'s timers.
      // This settles even though `SivohamLoadingIndicator` repeats forever,
      // because resolving the navigation decision sets `_isLoading = false`,
      // which swaps the animated dots for the static check mark.
      await tester.pumpAndSettle();

      expect(find.byType(SplashScreen), findsOneWidget);
    });

    testWidgets('LoginScreen should build without errors', (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: LoginScreen(),
        ),
      );
      // `PressScale` (wrapping the Send OTP / Verify OTP buttons) uses
      // `flutter_animate`'s `Animate` widget, which schedules a zero-duration
      // timer in `initState` to kick off its internal animation. Without a
      // further pump, that timer is still pending when the test ends, which
      // fake_async flags as "A Timer is still pending even after the widget
      // tree was disposed". `pumpAndSettle()` lets it (and the screen's own
      // slide/fade-in `AnimationController`s) run to completion, matching the
      // pattern already used in `test/features/auth/login_screen_test.dart`.
      await tester.pumpAndSettle();

      expect(find.byType(LoginScreen), findsOneWidget);
    });

    testWidgets('OtpInputWidget should build without errors', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OtpInputWidget(
              onCompleted: (otp) {},
            ),
          ),
        ),
      );
      
      expect(find.byType(OtpInputWidget), findsOneWidget);
    });
  });
}