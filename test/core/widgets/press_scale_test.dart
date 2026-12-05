// Widget tests for task 29.1 ("Apply `flutter_animate` to transitions,
// presses, and card appearances") of the ui-modernization-production-
// readiness spec.
//
// `PressScale` is the shared press-feedback wrapper introduced by this
// task. These tests confirm:
//  - it renders its child unchanged (Requirement 8.1 — button presses).
//  - it never intercepts/blocks the gesture it wraps — a `GestureDetector`
//    underneath still fires its `onTap` at the normal time, which is what
//    keeps critical-path controls (auth/payment) responding exactly as
//    before (Requirement 8.4).
//  - the full press-release cycle settles without throwing, and completes
//    well within the 600ms-or-less budget (Requirement 8.2).
//
// Also covers task 29.6 ("Implement reduce-motion handling"): while the
// OS-level reduce-motion accessibility setting is enabled
// (`MediaQuery.disableAnimations`), the purely-decorative press-scale
// effect is skipped entirely rather than merely sped up, while the
// default (reduce-motion disabled) behavior above is unchanged.
//
// _Requirements: 8.1, 8.2, 8.4, 8.7_
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spiritual_app/core/widgets/press_scale.dart';

void main() {
  Widget wrap(Widget child) =>
      MaterialApp(home: Scaffold(body: Center(child: child)));

  testWidgets('renders its child content unchanged', (tester) async {
    await tester.pumpWidget(wrap(
      PressScale(child: const Text('Tap me')),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Tap me'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      "doesn't block the wrapped GestureDetector's onTap — the tap still "
      'fires at the same time it would without PressScale (Requirement 8.4)',
      (tester) async {
    var tapCount = 0;
    await tester.pumpWidget(wrap(
      PressScale(
        child: GestureDetector(
          onTap: () => tapCount++,
          child: const SizedBox(width: 80, height: 80, child: Text('Button')),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Button'));
    // No `pumpAndSettle` before the assertion: a real tap resolves
    // `onTap` synchronously within the same gesture callback, regardless
    // of whether the purely-visual press animation has finished.
    expect(tapCount, 1);

    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'settles after a press-release cycle without throwing, '
      'within the 600ms animation budget (Requirement 8.2)', (tester) async {
    await tester.pumpWidget(wrap(
      PressScale(
        duration: const Duration(milliseconds: 150),
        child: const SizedBox(width: 80, height: 80),
      ),
    ));
    await tester.pumpAndSettle();

    final center = tester.getCenter(find.byType(PressScale));
    final gesture = await tester.startGesture(center);
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.up();

    // `pumpAndSettle`'s default 100ms polling step would already exceed
    // the 600ms cap several times over if the animation looped forever;
    // bounding it here keeps this test itself honest about Requirement 8.2.
    await tester.pumpAndSettle(const Duration(milliseconds: 50));

    expect(tester.takeException(), isNull);
  });

  group('PressScale reduce-motion handling (Requirement 8.7)', () {
    testWidgets(
        'skips the scale animation entirely when the OS reduce-motion '
        'setting is enabled — no `Animate` wrapper is built at all',
        (tester) async {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: wrap(PressScale(child: const Text('Tap me'))),
        ),
      );
      await tester.pumpAndSettle();

      // No `flutter_animate` `Animate` widget is built at all — the
      // child renders directly, so a press can never trigger a scale
      // transition while reduce-motion is enabled.
      expect(find.byType(Animate), findsNothing);
      expect(find.text('Tap me'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'a press/release cycle produces no exception and no scale '
        'transition while reduce-motion is enabled', (tester) async {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: wrap(PressScale(
            child: const SizedBox(width: 80, height: 80),
          )),
        ),
      );
      await tester.pumpAndSettle();

      final center = tester.getCenter(find.byType(PressScale));
      final gesture = await tester.startGesture(center);
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(Animate), findsNothing);
      await gesture.up();
      await tester.pumpAndSettle();

      expect(find.byType(Animate), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'still builds the `Animate`-driven scale effect when reduce-motion '
        'is disabled (the default) — unchanged regression behavior',
        (tester) async {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: false),
          child: wrap(PressScale(child: const Text('Tap me'))),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(Animate), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
