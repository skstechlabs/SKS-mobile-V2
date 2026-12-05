// Widget test for task 30.1 ("Audit and fix clipped/overlapping elements")
// of the ui-modernization-production-readiness spec, Phase 5 task group 30
// ("Fix responsive layout issues").
//
// `EnhancedProfileSetupScreen` has no pre-existing dedicated widget test, so
// this file adds the minimal smoke coverage task 30.1 needs: pump the
// screen (in its default, create-mode, step-1 state) at every width across
// the supported phone (360–480lp) and tablet (600–1280lp) ranges and
// confirm no `RenderFlex` overflow/clip exception occurs. See
// `main_scaffold_test.dart` for why the viewport width is set via
// `tester.view.physicalSize`/`devicePixelRatio` rather than a wrapping
// ancestor `MediaQuery`.
//
// _Requirements: 12.1_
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

  group(
      'EnhancedProfileSetupScreen responsive layout: no overflow across '
      'the supported width ranges (Requirement 12.1)', () {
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
            reason:
                'EnhancedProfileSetupScreen overflowed at ${width}lp width');
      });
    }
  });
}
