// Verifies the full Design_Tokens model's dark-mode icon colors meet the
// Requirement 3.9 contrast floor against their rendering background.
//
// Requirement 3.9: icon colors must maintain a contrast ratio of at least
// 3:1 against their background.
//
// BACKGROUND CHOICE: `app_theme.dart` does not currently define a full dark
// `ThemeData` (see the Phase 1 audit-report's Discrepancy notes) or any
// dark-surface-adjacent color — every existing color in its palette
// (`cream`, `cardSurface`, `textPrimary`, etc.) is tuned for the light
// theme. In the absence of a real dark surface color to test against, this
// test uses the conventional Material dark-theme surface color
// `Color(0xFF121212)` as the most plausible dark background these icons
// would realistically render on. Once Phase 4 (task 19) introduces a real
// dark `ColorScheme.surface`, this test should be updated to use it.
//
// This test uses `lib/core/theme/contrast_ratio.dart`'s pure WCAG
// contrast-ratio calculation, shared with Property 5 (task 20.2) and the
// Requirement 13.3 contrast fixes (task 31.2).
//
// NOTE (task 20.1): this test previously exercised the temporary Phase 2
// `AppColorTokensStub` (`lib/core/theme/design_tokens_stub.dart`), which has
// been deleted now that the full `DesignTokens` model is wired into
// `IconRegistry`. `DesignTokens.dark.colors` sources the identical
// `AppTheme.gold`/`AppTheme.textHint` values the stub used, so these
// contrast-ratio assertions are unchanged.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spiritual_app/core/theme/contrast_ratio.dart';
import 'package:spiritual_app/core/theme/design_tokens.dart';

/// The most plausible dark background/surface color for icons rendered in
/// dark mode, given that `app_theme.dart` has no dark `ThemeData` yet. See
/// the file-level comment above for why this specific, conventional value
/// was chosen.
const _darkBackground = Color(0xFF121212);

/// Requirement 3.9's minimum acceptable contrast ratio for icons.
const _minimumIconContrastRatio = 3.0;

void main() {
  group('Dark-mode icon contrast (Requirement 3.9)', () {
    test(
      'selectedIconColor(dark) meets the 3:1 contrast floor against the '
      'dark background',
      () {
        final selected = DesignTokens.dark.colors.selectedIconColor;

        final ratio = contrastRatio(selected, _darkBackground);

        expect(
          ratio,
          greaterThanOrEqualTo(_minimumIconContrastRatio),
          reason: 'selectedIconColor(dark) = $selected against '
              '$_darkBackground has contrast ratio $ratio, below the '
              'required $_minimumIconContrastRatio:1',
        );
      },
    );

    test(
      'unselectedIconColor(dark) meets the 3:1 contrast floor against the '
      'dark background',
      () {
        final unselected = DesignTokens.dark.colors.unselectedIconColor;

        final ratio = contrastRatio(unselected, _darkBackground);

        expect(
          ratio,
          greaterThanOrEqualTo(_minimumIconContrastRatio),
          reason: 'unselectedIconColor(dark) = $unselected against '
              '$_darkBackground has contrast ratio $ratio, below the '
              'required $_minimumIconContrastRatio:1',
        );
      },
    );
  });
}
