// Property test for Property 19 (task 25.3).
//
// **Property 19: Image_Component always resolves to a state matching the
// real outcome, with a layout size held constant throughout**
// **Validates: Requirements 10.1, 10.3, 10.4**
//
// `app_image_test.dart` (tasks 25.1/25.2) already checks "layout size
// stays constant across loading -> loaded/fallback" for a handful of FIXED
// samples (120x90 `.network`, a 200-wide/2.0-aspect-ratio `.asset`, a
// 50x50 `.asset`). This file generalizes that fixed-sample coverage into a
// property across arbitrary width/height/aspectRatio combinations,
// following the `glados`-generator-in-a-seeded-`testWidgets`-loop house
// style established by `text_scaling_property_test.dart` (see its
// file-level comment for why `Glados(...).test()` itself can't be nested
// inside a `WidgetTester`-bearing test — the short version: `Glados.test`
// registers its own `package:test` `test()`, which never gets access to a
// `WidgetTester`, so instead each generated input drives its own
// `testWidgets` and the `glados` `Generator`s are invoked directly in a
// seeded loop to produce those inputs upfront).
//
// SCOPE DECISION — `.asset`, not `.network`: `AppImage.network`'s
// loading/fallback states depend on a real (`runAsync`-driven) HTTP
// round-trip plus the ported `CachedImage` retry backoff (800/1600/2400ms
// delays — see `app_image.dart`), which `app_image_test.dart`'s single
// `.network` example already pays the cost of waiting out once. Doing that
// for 20+ generated width/height pairs would make this suite slow and,
// because the backoff delays race real wall-clock `Future.delayed` calls
// against the test binding's faked HTTP response, less reliable than the
// deterministic `.asset` path. `AppImage.asset` exercises the exact same
// `_reserveLayout` code path (`app_image.dart`) that `.network` and `.svg`
// also go through — the box is reserved from [width]/[height]/
// [aspectRatio] *before* the `switch` that builds the
// network/asset/svg-specific content — so a present-vs-missing asset path
// is enough to deterministically force both the "loaded" and "fallback"
// terminal states covered below. It can't force a durable "still loading"
// frame on its own (`Image.asset` resolves from the synchronous asset
// bundle by the next frame), so "the box right after the first `pump()`"
// stands in for the loading frame here — that's still the same
// reservation computed before resolution, just resolved a frame sooner
// than `.network`'s real roundtrip would allow.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
// `glados` re-exports the whole of `package:test`, which collides with the
// leak-tracking-aware `group`/`expect`/`setUp`/`tearDown`/`test` that
// `flutter_test` defines (same issue as
// `test/core/widgets/text_scaling_property_test.dart`). This file needs
// `flutter_test`'s versions (plus `testWidgets`, which only `flutter_test`
// defines), so the colliding names are hidden here; `Any`/`Generator`/
// `any`/`Random` and the `doubleInRange` extension method used below all
// come through fine.
import 'package:glados/glados.dart' hide group, expect, setUp, tearDown, test;

import 'package:spiritual_app/core/widgets/app_image.dart';
import 'package:spiritual_app/core/widgets/app_image_fallback.dart';

/// A bundled asset that resolves successfully, reused from
/// `app_image_test.dart`.
const String _validAssetPath = 'assets/images/Guruji_logo.JPG';

/// A path with no corresponding bundled asset, forcing `AppImage.asset`'s
/// `errorBuilder` (Requirement 10.4) deterministically.
const String _missingAssetPath =
    'assets/images/does_not_exist_sks_app_test.png';

/// Width/height bound for the direct (width, height) cases: wide enough to
/// exercise genuinely different box sizes, while staying comfortably under
/// the default `flutter_test` surface's 800x600 logical viewport so a
/// generated size is never itself clamped by the ambient `Scaffold`.
const double _minDimension = 20.0;
const double _maxDimension = 300.0;

/// Width bound for the aspect-ratio-only cases. Kept narrower than
/// [_maxDimension] so that `width / aspectRatio` (down to
/// [_minAspectRatio]) still can't exceed the 800x600 viewport — see the
/// derivation in `_generateAspectRatioCases`'s call site below.
const double _minAspectRatioWidth = 20.0;
const double _maxAspectRatioWidth = 150.0;

const double _minAspectRatio = 0.5;
const double _maxAspectRatio = 3.0;

/// How many arbitrary combinations to try per group. Each iteration pumps
/// two full `AppImage.asset` widget trees (valid + missing path) through
/// `pumpAndSettle`, so this is kept well below
/// `text_scaling_property_test.dart`'s 25-per-screen to keep the suite's
/// total runtime reasonable across the two groups below.
const int _iterations = 20;

extension on Any {
  Generator<double> get imageDimension =>
      doubleInRange(_minDimension, _maxDimension);

  Generator<double> get aspectRatioWidth =>
      doubleInRange(_minAspectRatioWidth, _maxAspectRatioWidth);

  Generator<double> get imageAspectRatio =>
      doubleInRange(_minAspectRatio, _maxAspectRatio);
}

/// Draws [_iterations] arbitrary (width, height) pairs, using a fixed seed
/// so a failure is reproducible across runs (mirrors `glados`'s own
/// default seeded `Random(42)` in `ExploreConfig`, and
/// `text_scaling_property_test.dart`'s `_generateScaleFactors`).
List<(double, double)> _generateDimensionPairs() {
  final random = Random(42);
  final dimension = any.imageDimension;
  return [
    for (var i = 0; i < _iterations; i++)
      (dimension(random, 10).value, dimension(random, 10).value),
  ];
}

/// Draws [_iterations] arbitrary (width, aspectRatio) pairs for the
/// aspect-ratio-only cases.
List<(double, double)> _generateAspectRatioCases() {
  final random = Random(43);
  final width = any.aspectRatioWidth;
  final ratio = any.imageAspectRatio;
  return [
    for (var i = 0; i < _iterations; i++)
      (width(random, 10).value, ratio(random, 10).value),
  ];
}

Widget _wrap(Widget child) => MaterialApp(
      home: Scaffold(body: Center(child: child)),
    );

void main() {
  group(
      'Property 19 (Requirements 10.1, 10.3, 10.4): AppImage.asset holds '
      'its reserved box size constant across the loading -> loaded/'
      'fallback states, for arbitrary (width, height)', () {
    for (final pair in _generateDimensionPairs()) {
      final width = pair.$1;
      final height = pair.$2;
      final expectedSize = Size(width, height);

      testWidgets(
          'width=$width height=$height: a resolving asset keeps '
          '$expectedSize from the first frame through settlement, and '
          'renders the image (loaded state matches the real outcome)',
          (tester) async {
        await tester.pumpWidget(_wrap(AppImage.asset(
          _validAssetPath,
          width: width,
          height: height,
        )));

        // First frame: layout is reserved before the asset resolves.
        expect(tester.getSize(find.byType(AppImage)), expectedSize);

        await tester.pumpAndSettle();

        expect(tester.getSize(find.byType(AppImage)), expectedSize);
        expect(find.byType(AppImageFallback), findsNothing,
            reason: 'a valid asset path should resolve to the loaded '
                'image, not the fallback');
      });

      testWidgets(
          'width=$width height=$height: a missing asset keeps '
          '$expectedSize from the first frame through settlement, and '
          'renders the fallback (fallback state matches the real outcome)',
          (tester) async {
        await tester.pumpWidget(_wrap(AppImage.asset(
          _missingAssetPath,
          width: width,
          height: height,
        )));

        expect(tester.getSize(find.byType(AppImage)), expectedSize);

        await tester.pumpAndSettle();

        expect(tester.getSize(find.byType(AppImage)), expectedSize);
        expect(find.byType(AppImageFallback), findsOneWidget,
            reason: 'a missing asset path should resolve to the fallback, '
                'matching the real (failed) outcome, without ever leaving '
                'a blank or broken area');
      });
    }
  });

  group(
      'Property 19 (Requirement 10.3): AppImage.asset derives its reserved '
      'box from an arbitrary aspect ratio consistently, regardless of '
      'outcome', () {
    for (final pair in _generateAspectRatioCases()) {
      final width = pair.$1;
      final aspectRatio = pair.$2;
      final expectedSize = Size(width, width / aspectRatio);

      testWidgets(
          'width=$width aspectRatio=$aspectRatio: a resolving asset '
          'reserves $expectedSize and keeps it through settlement',
          (tester) async {
        await tester.pumpWidget(_wrap(AppImage.asset(
          _validAssetPath,
          width: width,
          aspectRatio: aspectRatio,
        )));

        expect(tester.getSize(find.byType(AppImage)), expectedSize);

        await tester.pumpAndSettle();

        expect(tester.getSize(find.byType(AppImage)), expectedSize);
        expect(find.byType(AppImageFallback), findsNothing);
      });

      testWidgets(
          'width=$width aspectRatio=$aspectRatio: a missing asset reserves '
          'the same $expectedSize and falls back without changing it',
          (tester) async {
        await tester.pumpWidget(_wrap(AppImage.asset(
          _missingAssetPath,
          width: width,
          aspectRatio: aspectRatio,
        )));

        expect(tester.getSize(find.byType(AppImage)), expectedSize);

        await tester.pumpAndSettle();

        expect(tester.getSize(find.byType(AppImage)), expectedSize);
        expect(find.byType(AppImageFallback), findsOneWidget);
      });
    }
  });
}
