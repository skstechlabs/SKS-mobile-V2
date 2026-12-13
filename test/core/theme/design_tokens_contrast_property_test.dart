// Property test for Property 5 (task 20.2): Token color pairs always meet
// their WCAG AA contrast threshold.
//
// **Validates: Requirements 3.9, 13.3, 14.1**
//
// This property has two genuinely different input spaces, so it is tested
// with two different techniques:
//
//   1. "Do our real Design_Tokens color pairs pass WCAG AA?" — the input
//      here is the FIXED set of real foreground/background pairs the token
//      contract defines, in both palettes. That set is exhaustively
//      enumerable and already fully known — generating random colors would
//      not tell us anything about whether *these particular* design tokens
//      meet WCAG AA, since the tokens are fixed, real values rather than a
//      space to sample from. This part therefore uses exhaustive
//      enumeration over a table of the real pairs, which checks strictly
//      more than random sampling of the same pairs would.
//
//      The table is GENERATED from the token list (`token_contrast_roles
//      .dart`) rather than hand-listed, and this file asserts that the
//      registration covers `AppColorTokens.tokenMap` exactly — so adding a
//      token to the contract without a contrast row (or a stated reason it
//      needs none) fails here.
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

import 'token_contrast_roles.dart';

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
      final allPairs = <TokenPair>[
        ...pairsFor('light', DesignTokens.light.colors),
        ...pairsFor('dark', DesignTokens.dark.colors),
      ];

      test('every token in the contract is registered as a foreground or '
          'exempted', () {
        expect(
          registeredTokens,
          DesignTokens.light.colors.tokenMap.keys.toSet(),
          reason: 'token_contrast_roles.dart must cover AppColorTokens '
              'exactly — a new token needs either the backgrounds it '
              'renders on or a documented exemption',
        );
      });

      test('every exemption states a reason', () {
        foregroundExemptions.forEach((String token, String reason) {
          expect(reason, isNotEmpty, reason: token);
        });
      });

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
