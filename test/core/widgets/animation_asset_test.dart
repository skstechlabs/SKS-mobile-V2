// Widget tests for task 29.3 ("Implement fail-soft animation-asset
// fallback") of the ui-modernization-production-readiness spec.
//
// `AnimationAsset` is the reusable wrapper introduced by this task for the
// *next* Lottie/Rive asset added to this app (see `animation_asset.dart`'s
// header comment — no Lottie/Rive call site exists yet to retrofit).
// These tests confirm, for both the `.lottie` and `.rive` constructors:
//  - a load failure renders the supplied static `fallback` instead of
//    crashing or leaving a blank/broken widget.
//  - that fallback is never wrapped in a pointer-blocking widget
//    (`AbsorbPointer`/`IgnorePointer`), and a tappable widget placed inside
//    it still receives taps — i.e. the fallback never "blocks interaction".
//
// `AnimationAsset.rive`'s failure-path test injects a `riveFactory` that
// throws directly, rather than relying on the real `rive.Factory.rive`/
// `.flutter`: whether the real native backend happens to be usable is a
// property of the machine running the test (this repo's `rive_native`
// platform binaries are not currently set up — see the header comment in
// `animation_asset.dart`), not something this test should depend on to
// pass or fail. A directly-throwing factory exercises the exact same
// `_RiveAssetView` catch branch deterministically.
//
// The pointer-blocking check is scoped to descendants of the
// `AnimationAsset`/fallback subtree rather than the whole widget tree: a
// bare `MaterialApp`/`Scaffold` already contains its own unrelated
// `AbsorbPointer` (part of `Scaffold`'s FAB-transition machinery), so
// asserting its total absence tree-wide would be a false positive unrelated
// to this wrapper.
//
// _Requirements: 8.6_
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rive/rive.dart' as rive;
import 'package:spiritual_app/core/widgets/animation_asset.dart';

void main() {
  Widget wrap(Widget child) =>
      MaterialApp(home: Scaffold(body: Center(child: child)));

  Finder pointerBlockersUnder(Finder ancestor) => find.descendant(
        of: ancestor,
        matching: find.byWidgetPredicate(
          (widget) => widget is AbsorbPointer || widget is IgnorePointer,
        ),
      );

  group('AnimationAsset.lottie', () {
    testWidgets(
        'falls back to the static fallback widget when the asset fails to '
        'load, without a pointer-blocking wrapper (Requirement 8.6)',
        (tester) async {
      await tester.pumpWidget(wrap(
        AnimationAsset.lottie(
          asset: 'assets/does_not_exist.json',
          fallback: const Text('final frame'),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('final frame'), findsOneWidget);
      expect(pointerBlockersUnder(find.byType(AnimationAsset)), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'a tappable widget inside the fallback still receives taps '
        '(interaction is not blocked)', (tester) async {
      var tapCount = 0;
      await tester.pumpWidget(wrap(
        AnimationAsset.lottie(
          asset: 'assets/does_not_exist.json',
          fallback: GestureDetector(
            onTap: () => tapCount++,
            child: const SizedBox(width: 80, height: 80, child: Text('Tap')),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Tap'));
      expect(tapCount, 1);
    });
  });

  group('AnimationAsset.rive', () {
    // A `riveFactory` that always throws, simulating the exact failure
    // this environment hits today for the real `Factory.rive`/`.flutter`
    // (native binaries not set up — see this file's header comment).
    rive.Factory throwingRiveFactory() =>
        throw Exception('simulated Rive runtime failure');

    testWidgets(
        'falls back to the static fallback widget when the Rive runtime '
        'fails to set up, without a pointer-blocking wrapper '
        '(Requirement 8.6)', (tester) async {
      await tester.pumpWidget(wrap(
        AnimationAsset.rive(
          asset: 'assets/does_not_exist.riv',
          fallback: const Text('final frame'),
          riveFactory: throwingRiveFactory,
        ),
      ));
      await tester.pump();

      expect(find.text('final frame'), findsOneWidget);
      expect(pointerBlockersUnder(find.byType(AnimationAsset)), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'a tappable widget inside the fallback still receives taps '
        '(interaction is not blocked)', (tester) async {
      var tapCount = 0;
      await tester.pumpWidget(wrap(
        AnimationAsset.rive(
          asset: 'assets/does_not_exist.riv',
          fallback: GestureDetector(
            onTap: () => tapCount++,
            child: const SizedBox(width: 80, height: 80, child: Text('Tap')),
          ),
          riveFactory: throwingRiveFactory,
        ),
      ));
      await tester.pump();

      await tester.tap(find.text('Tap'));
      expect(tapCount, 1);
    });
  });
}
