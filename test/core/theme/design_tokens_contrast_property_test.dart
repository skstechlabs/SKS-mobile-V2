// Property test for Property 5 (task 20.2): Token color pairs always meet
// their WCAG AA contrast threshold.
//
// **Validates: Requirements 3.9, 13.3, 14.1**
//
// This property has two genuinely different input spaces, so it is tested
// with two different techniques:
//
//   1. "Do our real Design_Tokens color pairs pass WCAG AA?" — the input
//      here is the FIXED, small set of real foreground/background pairs
//      defined by `AppColorTokens.light`/`.dark` (task 18.1): 2 icon roles
//      (selected/unselected) x 2 backgrounds (`background`/`surface`) x 2
//      palettes (light/dark) = 8 pairs total. That set is exhaustively
//      enumerable and already fully known — generating random colors would
//      not tell us anything about whether *these particular* design tokens
//      meet WCAG AA, since the tokens are fixed, real values rather than a
//      space to sample from. This part therefore uses exhaustive
//      enumeration over a table of the real pairs, which checks strictly
//      more than random sampling of the same 8 pairs would.
//
//   2. "Does `contrastRatio()` itself behave correctly for ANY two colors?"
//      — `contrast_ratio.dart`'s doc comments claim two universal
//      mathematical properties: the result is order-independent
//      (`contrastRatio(a, b) == contrastRatio(b, a)`) and always `>= 1.0`.
//      Those hold for the full, effectively infinite space of RGB color
//      pairs, which is exactly the kind of input space `glados` (added as
//      a dev dependency in Phase 3 / task 16.1, see
//      `test/audit/protected_asset_preservation_test.dart`) is for. This
//      part uses `glados` to generate random RGB colors and check both
//      properties.

import 'package:flutter/material.dart' show Color;
import 'package:glados/glados.dart';

import 'package:spiritual_app/core/theme/contrast_ratio.dart';
import 'package:spiritual_app/core/theme/design_tokens.dart';

/// WCAG AA contrast thresholds (Requirement 13.3): 4.5:1 for normal text,
/// 3:1 for large text/icons.
const double _normalTextThreshold = 4.5;
const double _iconOrLargeTextThreshold = 3.0;

/// A single real Design_Tokens foreground/background pair under test,
/// together with which WCAG AA threshold applies to it.
class _TokenPair {
  const _TokenPair(
    this.description,
    this.foreground,
    this.background,
    this.threshold,
  );

  final String description;
  final Color foreground;
  final Color background;
  final double threshold;
}

/// The 4 icon-color-vs-surface pairs for one palette (light or dark).
///
/// Icon colors are checked against the 3:1 icon/large-text threshold per
/// Requirement 3.9. `AppColorTokens` does not model a separate "text"
/// color role, so there is no normal-text (4.5:1) pair to check here; if a
/// text color role is added to Design_Tokens in the future, it should be
/// checked against [_normalTextThreshold].
List<_TokenPair> _iconPairsFor(String paletteName, AppColorTokens colors) => [
      _TokenPair(
        '$paletteName selectedIconColor vs background',
        colors.selectedIconColor,
        colors.background,
        _iconOrLargeTextThreshold,
      ),
      _TokenPair(
        '$paletteName selectedIconColor vs surface',
        colors.selectedIconColor,
        colors.surface,
        _iconOrLargeTextThreshold,
      ),
      _TokenPair(
        '$paletteName unselectedIconColor vs background',
        colors.unselectedIconColor,
        colors.background,
        _iconOrLargeTextThreshold,
      ),
      _TokenPair(
        '$paletteName unselectedIconColor vs surface',
        colors.unselectedIconColor,
        colors.surface,
        _iconOrLargeTextThreshold,
      ),
    ];

/// Generates an arbitrary opaque RGB [Color], for the universal
/// `contrastRatio()` mathematical-property checks below. Channels are
/// generated independently over the full valid 0-255 range.
extension on Any {
  Generator<Color> get rgbColor => combine3(
        intInRange(0, 256),
        intInRange(0, 256),
        intInRange(0, 256),
        (int r, int g, int b) => Color.fromARGB(255, r, g, b),
      );
}

void main() {
  group(
    'Property 5 (Requirements 3.9, 13.3, 14.1): real Design_Tokens color '
    'pairs meet WCAG AA — exhaustive enumeration over the fixed token set',
    () {
      final allPairs = [
        ..._iconPairsFor('light', DesignTokens.light.colors),
        ..._iconPairsFor('dark', DesignTokens.dark.colors),
      ];

      for (final pair in allPairs) {
        test(
          '${pair.description} meets its ${pair.threshold}:1 threshold',
          () {
            final ratio = contrastRatio(pair.foreground, pair.background);

            expect(
              ratio,
              greaterThanOrEqualTo(pair.threshold),
              reason: '${pair.description}: foreground ${pair.foreground} '
                  'against background ${pair.background} has contrast '
                  'ratio $ratio, below the required ${pair.threshold}:1 '
                  '(Requirement 3.9/13.3/14.1)',
            );
          },
        );
      }
    },
  );

  group(
    'Property 5 support (Requirements 3.9, 13.3, 14.1): contrastRatio() '
    'mathematical properties hold for any two colors — glados',
    () {
      Glados2(any.rgbColor, any.rgbColor).test(
        'contrastRatio(a, b) == contrastRatio(b, a) for any two colors',
        (a, b) {
          expect(contrastRatio(a, b), equals(contrastRatio(b, a)));
        },
      );

      Glados2(any.rgbColor, any.rgbColor).test(
        'contrastRatio(a, b) is always >= 1.0 for any two colors',
        (a, b) {
          expect(contrastRatio(a, b), greaterThanOrEqualTo(1.0));
        },
      );
    },
  );
}
