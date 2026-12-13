// Verifies the dark palette's content colors meet their WCAG floor against
// the surfaces they actually render on.
//
// Requirement 3.9: icon colors must maintain a contrast ratio of at least
// 3:1 against their background. Requirement 13.3 adds the 4.5:1 floor for
// normal text.
//
// BACKGROUND CHOICE (updated): this test used to measure against a
// conventional `Color(0xFF121212)`, because `AppColorTokens` had no real
// dark surface worth testing against. It now measures against the dark
// palette's own `background`/`surface`/`surfaceElevated`/`parchment`/
// `inputFillColor` — the actual pixels a dark-mode screen paints.
//
// The pair table is GENERATED from the token list (`token_contrast_roles
// .dart`), and this file asserts that the registration covers
// `AppColorTokens.tokenMap` exactly, so a token cannot join the contract
// without either a contrast row or a stated reason for not needing one.
//
// Uses `lib/core/theme/contrast_ratio.dart`'s pure WCAG calculation, shared
// with the contrast matrix (`token_contrast_matrix_test.dart`) and the
// Property 5 pair test (`design_tokens_contrast_property_test.dart`).

import 'package:flutter_test/flutter_test.dart';

import 'package:spiritual_app/core/theme/contrast_ratio.dart';
import 'package:spiritual_app/core/theme/design_tokens.dart';

import 'token_contrast_roles.dart';

void main() {
  group('Dark-palette content contrast (Requirements 3.9, 13.3)', () {
    final List<TokenPair> pairs =
        pairsFor('dark', AppColorTokens.dark);

    test('the token list is fully registered', () {
      expect(
        registeredTokens,
        AppColorTokens.dark.tokenMap.keys.toSet(),
        reason: 'a token was added to AppColorTokens without being '
            'registered in token_contrast_roles.dart — give it either the '
            'backgrounds it renders on or a documented exemption',
      );
    });

    for (final TokenPair pair in pairs) {
      test('${pair.description} meets its ${pair.threshold}:1 floor', () {
        final double ratio = contrastRatio(pair.foreground, pair.background);

        expect(
          ratio,
          greaterThanOrEqualTo(pair.threshold),
          reason: '${pair.description}: ${pair.foreground} on '
              '${pair.background} has contrast ratio $ratio, below the '
              'required ${pair.threshold}:1',
        );
      });
    }

    // The regression this file was originally written for: a dark-mode icon
    // whose color was tuned for the light canvas.
    test('the dark icon colors are not the light ones', () {
      expect(
        AppColorTokens.dark.selectedIconColor,
        isNot(AppColorTokens.light.selectedIconColor),
      );
      expect(
        AppColorTokens.dark.unselectedIconColor,
        isNot(AppColorTokens.light.unselectedIconColor),
      );
    });
  });
}
