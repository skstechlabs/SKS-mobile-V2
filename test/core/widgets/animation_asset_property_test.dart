// Property test for Property 14 (task 29.4).
//
// **Property 14: A failing animation asset always falls back to its
// static final state without blocking input**
// **Validates: Requirements 8.6**
//
// `animation_asset_test.dart` (task 29.3) already checks this behavior at
// a handful of FIXED scenarios: for both `.lottie` and `.rive`, one fixed
// invalid asset path falling back to one fixed `Text('final frame')`
// fallback, plus one fixed `GestureDetector`-wrapped fallback receiving a
// tap. Each of those fixed fallbacks is really one point in a much larger
// space of (fallback content) x (which asset format failed) combinations.
// This file generalizes that fixed coverage into an actual property: for
// ANY generated fallback payload (arbitrary text content and an arbitrary
// tap-target size), on EITHER a failing `AnimationAsset.lottie` or a
// failing `AnimationAsset.rive`, the generated fallback always renders,
// is never wrapped in a pointer-blocking widget, and still receives a
// tap — regardless of what the fallback actually contains.
//
// GENERATING THE ASSET PATH: each generated case's arbitrary text is also
// folded into the (already-nonexistent) asset path itself
// (`assets/does_not_exist_<text>.json`/`.riv`), so every generated case
// exercises a distinct simulated "failure mode" (a distinct missing
// asset) rather than reusing one single fixed invalid path across every
// case.
//
// GENERATING THE RIVE FAILURE: as in `animation_asset_test.dart`, the
// `.rive` cases inject a `riveFactory` that throws directly rather than
// relying on the real `rive.Factory.rive`/`.flutter` (this repo's
// `rive_native` platform binaries are not set up — see
// `animation_asset.dart`'s header comment). This exercises the same
// `_RiveAssetView` catch branch deterministically for every generated
// case, independent of whatever machine runs the test.
//
// NOTE ON COMBINING `glados` WITH `WidgetTester`: as in
// `app_submit_button_property_test.dart`/`text_scaling_property_test.dart`,
// `Glados(...).test()` registers a bare `package:test` `test()`, which
// never has access to a `WidgetTester` — only `flutter_test`'s own
// `testWidgets()` can construct one. So this file follows that same
// established house pattern: a fixed number of generated fallback
// payloads are drawn up front from a seeded `Random(42)` (reproducible
// across runs, matching `glados`'s own default seed), and each generated
// payload becomes its own `testWidgets`, run once against the failing
// `.lottie` path and once against the failing `.rive` path.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rive/rive.dart' as rive;
// `glados` re-exports the whole of `package:test`, which collides with
// the leak-tracking-aware `group`/`expect`/`setUp`/`tearDown`/`test` that
// `flutter_test` defines (see `app_submit_button_property_test.dart` for
// the same issue). This file needs `flutter_test`'s versions (plus
// `testWidgets`, which only `flutter_test` defines), so the colliding
// names are hidden here; `Any`/`Generator`/`any`/`Random` and the
// `intInRange`/`combine2` generator APIs used below all come through
// fine.
import 'package:glados/glados.dart' hide group, expect, setUp, tearDown, test;

import 'package:spiritual_app/core/widgets/animation_asset.dart';

/// One generated arbitrary fallback payload: arbitrary visible text plus
/// an arbitrary (but always >= the 48x48lp minimum touch-target size from
/// Requirement 12.3) tap-target size for the `GestureDetector` wrapping
/// it.
class _GeneratedFallback {
  const _GeneratedFallback(this.text, this.tapSize);

  /// Arbitrary non-empty letters-only content rendered via `Text`, and
  /// folded into the simulated failing asset's path so each generated
  /// case exercises a distinct (still-nonexistent) asset.
  final String text;

  /// Arbitrary square tap-target side length, in logical pixels.
  final int tapSize;

  @override
  String toString() => 'text="$text", tapSize=$tapSize';
}

extension on Any {
  /// Generates an arbitrary [_GeneratedFallback]: non-empty letters-only
  /// text combined with an arbitrary tap-target size in `48..128`.
  Generator<_GeneratedFallback> get animationFallback => combine2(
        nonEmptyLetters,
        intInRange(48, 129),
        (String text, int tapSize) => _GeneratedFallback(text, tapSize),
      );
}

/// How many arbitrary fallback payloads to try per animation format.
/// Kept well above the 1 fixed fallback-content case
/// `animation_asset_test.dart` hand-wrote per format, while staying small
/// enough that pumping a full widget tree per case (x2 formats) finishes
/// quickly.
const int _iterationsCount = 12;

/// Draws [_iterationsCount] arbitrary [_GeneratedFallback]s from
/// `any.animationFallback`, using a fixed seed so a failure is
/// reproducible across runs (mirrors `glados`'s own default seeded
/// `Random(42)` in `ExploreConfig`, and the same approach as
/// `app_submit_button_property_test.dart`'s `_generateCases`).
List<_GeneratedFallback> _generateFallbacks() {
  final random = Random(42);
  final generator = any.animationFallback;
  return [
    for (var i = 0; i < _iterationsCount; i++) generator(random, 10).value,
  ];
}

// Always throws, simulating the exact Rive-runtime failure this
// environment hits today for the real `Factory.rive`/`.flutter` (native
// binaries not set up — see `animation_asset.dart`'s header comment).
rive.Factory _throwingRiveFactory() =>
    throw Exception('simulated Rive runtime failure');

void main() {
  Widget wrap(Widget child) =>
      MaterialApp(home: Scaffold(body: Center(child: child)));

  Finder pointerBlockersUnder(Finder ancestor) => find.descendant(
        of: ancestor,
        matching: find.byWidgetPredicate(
          (widget) => widget is AbsorbPointer || widget is IgnorePointer,
        ),
      );

  /// Builds the fallback widget for a generated case: the generated text
  /// inside a `GestureDetector`-wrapped square tap target that increments
  /// [onTap] when tapped — mirroring
  /// `animation_asset_test.dart`'s hand-written tappable fallback, but
  /// with arbitrary content/size instead of one fixed `80x80`/`'Tap'`
  /// case.
  Widget buildFallback(_GeneratedFallback generated, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: generated.tapSize.toDouble(),
        height: generated.tapSize.toDouble(),
        child: Text(generated.text),
      ),
    );
  }

  group(
    'Property 14 (Requirement 8.6): a failing AnimationAsset.lottie always '
    'falls back to the generated fallback content, without blocking input',
    () {
      for (final generated in _generateFallbacks()) {
        testWidgets('case: $generated', (tester) async {
          var tapCount = 0;
          await tester.pumpWidget(wrap(
            AnimationAsset.lottie(
              asset: 'assets/does_not_exist_${generated.text}.json',
              fallback: buildFallback(generated, () => tapCount++),
            ),
          ));
          await tester.pumpAndSettle();

          expect(find.text(generated.text), findsOneWidget,
              reason: 'the generated fallback content must render once '
                  'the Lottie asset fails to load');
          expect(
            pointerBlockersUnder(find.byType(AnimationAsset)),
            findsNothing,
            reason: 'the generated fallback must never be wrapped in a '
                'pointer-blocking widget',
          );
          expect(tester.takeException(), isNull);

          await tester.tap(find.text(generated.text));
          expect(tapCount, 1,
              reason: 'a tap on the generated fallback must still be '
                  'received (interaction is not blocked)');
        });
      }
    },
  );

  group(
    'Property 14 (Requirement 8.6): a failing AnimationAsset.rive always '
    'falls back to the generated fallback content, without blocking input',
    () {
      for (final generated in _generateFallbacks()) {
        testWidgets('case: $generated', (tester) async {
          var tapCount = 0;
          await tester.pumpWidget(wrap(
            AnimationAsset.rive(
              asset: 'assets/does_not_exist_${generated.text}.riv',
              fallback: buildFallback(generated, () => tapCount++),
              riveFactory: _throwingRiveFactory,
            ),
          ));
          await tester.pump();

          expect(find.text(generated.text), findsOneWidget,
              reason: 'the generated fallback content must render once '
                  'the Rive runtime fails to set up');
          expect(
            pointerBlockersUnder(find.byType(AnimationAsset)),
            findsNothing,
            reason: 'the generated fallback must never be wrapped in a '
                'pointer-blocking widget',
          );
          expect(tester.takeException(), isNull);

          await tester.tap(find.text(generated.text));
          expect(tapCount, 1,
              reason: 'a tap on the generated fallback must still be '
                  'received (interaction is not blocked)');
        });
      }
    },
  );
}
