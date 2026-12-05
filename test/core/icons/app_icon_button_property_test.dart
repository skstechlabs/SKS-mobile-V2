// Property test for Property 24 (task 30.5).
//
// **Property 24: Interactive controls always meet the minimum touch-target
// size**
// **Validates: Requirements 12.3**
//
// Task 30.4 added a single fixed example to `app_icon_button_test.dart`
// confirming that `AppIconButton` renders a tap target of at least
// 48x48lp even when a small `size: 20` is requested — because
// `AppIconButton` wraps the standard Material `IconButton`, which enforces
// a `BoxConstraints(minWidth: 48, minHeight: 48)` tap target regardless of
// the smaller icon glyph drawn inside it. That one fixed value (20) is a
// plausible but finite sample of the space of "small requested icon size"
// values Requirement 12.3 actually needs to hold for, so some other small
// size (e.g. 8.37) could in principle behave differently without that one
// fixed check catching it.
//
// This file generalizes that fixed-example coverage into an actual
// property test: `glados` generates arbitrary small icon sizes, and
// `AppIconButton`'s own rendered size is checked against the 48x48lp floor
// at each one.
//
// The `ringtone_settings_page.dart` SET/ON pill badges task 30.4 also
// covers are intentionally left out of this property test: those badges'
// only data (the ringtone title/type strings) doesn't change their
// touch-target size at all — that size is a fixed layout computed from
// fixed padding/typography, not from the string's content — so varying
// those strings wouldn't exercise any dimension Requirement 12.3 actually
// cares about. `AppIconButton`'s requested icon `size` is the one place
// among task 30.4's fixed examples where a varying input genuinely could
// (in principle) affect the resulting tap-target size, which is why this
// property test focuses on it exclusively.
//
// NOTE ON COMBINING `glados` WITH `WidgetTester`: see
// `test/core/widgets/text_scaling_property_test.dart` for why
// `AppIconButton` below is pumped inside a single `testWidgets`, with
// `glados`'s generator invoked directly in a seeded loop rather than
// through `Glados(...).test()`.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
// See `text_scaling_property_test.dart` for why the colliding
// `group`/`expect`/`setUp`/`tearDown`/`test` names are hidden here in favor
// of `flutter_test`'s versions (plus `testWidgets`, which only
// `flutter_test` defines); `Any`/`Generator`/`any` and the
// `doubleInRange` extension method used below all come through fine.
import 'package:glados/glados.dart' hide group, expect, setUp, tearDown, test;

import 'package:spiritual_app/core/icons/icon_system.dart';

/// Requirement 12.3's minimum touch-target size, in logical pixels.
const double _minTouchTarget = 48;

/// Lower/upper bounds of the arbitrary requested icon `size` generated
/// below. Deliberately small — well under [_minTouchTarget] on every
/// side — since the whole point of Requirement 12.3 is that even a small
/// requested icon glyph size must still produce a tap target that meets
/// the 48x48lp floor; a large requested size would trivially satisfy the
/// property without testing anything interesting.
const double _minGeneratedIconSize = 8;
const double _maxGeneratedIconSize = 40;

/// How many arbitrary icon sizes to try. Kept well above task 30.4's
/// single fixed sample (20), while staying small enough that pumping one
/// `AppIconButton` widget tree per iteration finishes in reasonable time.
const int _iterations = 25;

/// Draws [_iterations] arbitrary icon sizes from
/// `any.doubleInRange(_minGeneratedIconSize, _maxGeneratedIconSize)`, using
/// a fixed seed so a failure is reproducible across runs (mirrors
/// `glados`'s own default seeded `Random(42)` in `ExploreConfig`).
List<double> _generateIconSizes() {
  final random = Random(42);
  final generator = any.doubleInRange(
    _minGeneratedIconSize,
    // `doubleInRange` treats `max` as exclusive, so add a small epsilon to
    // keep `_maxGeneratedIconSize` itself reachable.
    _maxGeneratedIconSize + 1,
  );
  return [
    for (var i = 0; i < _iterations; i++) generator(random, 10).value,
  ];
}

void main() {
  final originalRegistry = IconRegistry.instance;

  setUp(() {
    IconRegistry.instance = IconRegistry.withEntries(const {
      'action.notification-bell': IconMapping(
        id: 'action.notification-bell',
        materialSymbolName: 'notifications',
        defaultSemanticLabel: 'Notifications',
      ),
    });
  });

  tearDown(() {
    IconRegistry.instance = originalRegistry;
  });

  group(
      'Property 24 (Requirement 12.3): AppIconButton always exposes a tap '
      'target of at least 48x48lp, regardless of the requested icon size',
      () {
    for (final iconSize in _generateIconSizes()) {
      testWidgets(
          'AppIconButton tap target is >= 48x48lp at requested size '
          '$iconSize', (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AppIconButton(
                id: 'action.notification-bell',
                onPressed: () {},
                size: iconSize,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull,
            reason:
                'AppIconButton threw at requested icon size $iconSize');

        final size = tester.getSize(find.byType(AppIconButton));
        expect(size.width, greaterThanOrEqualTo(_minTouchTarget),
            reason: 'AppIconButton tap-target width was ${size.width}lp '
                'at requested icon size $iconSize');
        expect(size.height, greaterThanOrEqualTo(_minTouchTarget),
            reason: 'AppIconButton tap-target height was ${size.height}lp '
                'at requested icon size $iconSize');
      });
    }
  });
}
