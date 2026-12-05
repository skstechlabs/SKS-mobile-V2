// Property-based test for icon selection-state color resolution.
//
// Property 3: Icon color/stroke always matches the active selection state's
// tokens.
// **Validates: Requirements 3.6, 3.7**
//
// HISTORY: task 10.2 first wrote this property test against the temporary
// Phase 2 `AppColorTokensStub` (`lib/core/theme/design_tokens_stub.dart`),
// noting that `IconRegistry.resolve()` did not yet actually consult it when
// rendering an `AppIcon`. Task 20.1 wired `IconRegistry.resolve()` to the
// full `Design_Tokens` model (via `resolveIconColor` in
// `lib/core/icons/icon_registry.dart`) and deleted the stub, so this test
// now exercises the real end-to-end path: [resolveIconColor] is the
// function `IconRegistry.resolve()` calls directly.
//
// NOTE on generator choice: the project's chosen property-based testing
// library is `glados` (see design.md and tasks.md task 16.1), but it is not
// yet a declared dependency — adding it to `pubspec.yaml` is gated on
// Approver/Dependency_Report approval in Phase 3 (task 16). Confirmed absent
// from `pubspec.yaml` as of this test's authoring. Until that approval
// lands, this test substitutes exhaustive enumeration over
// `package:flutter_test` for `glados`-driven generation: the input space is
// the full Cartesian product of `Brightness` (2 values) x selection state
// (`true`/`false`/`null`, 3 values) — only 6 cases — so exhaustive
// enumeration checks strictly more than random sampling would and is a
// faithful (indeed stronger) substitute for the property test, following
// the same reasoning as `test/audit/asset_classifier_property_test.dart`.
// Once task 16 adds `glados`, this test may be rewritten to use its
// generators without changing what it validates.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spiritual_app/core/icons/icon_registry.dart';
import 'package:spiritual_app/core/theme/design_tokens.dart';

/// Every `selected` value [resolveIconColor] accepts: `true`/`false` for a
/// stateful icon, and `null` for a state-independent one.
const _selectedValues = <bool?>[true, false, null];

void main() {
  group(
    'Property 3: icon color always matches the active selection state\'s '
    'tokens',
    () {
      test(
        'exhaustive enumeration over Brightness x selected (2 x 3 = 6 '
        'cases): a stateful icon always resolves its brightness\'s token '
        'color, and a state-independent icon always resolves null',
        () {
          var casesChecked = 0;

          for (final brightness in Brightness.values) {
            final tokens = brightness == Brightness.dark
                ? DesignTokens.dark.colors
                : DesignTokens.light.colors;

            for (final selected in _selectedValues) {
              final color = resolveIconColor(brightness, selected);

              if (selected == null) {
                expect(
                  color,
                  isNull,
                  reason: 'brightness=$brightness, selected=null should '
                      'fall through to the ambient IconThemeData',
                );
              } else {
                final expected = selected
                    ? tokens.selectedIconColor
                    : tokens.unselectedIconColor;
                expect(
                  color,
                  expected,
                  reason: 'brightness=$brightness, selected=$selected',
                );
              }

              casesChecked++;
            }
          }

          expect(casesChecked, Brightness.values.length * _selectedValues.length);
        },
      );

      test(
        'for every Brightness, the selected color always differs from the '
        'unselected color',
        () {
          for (final brightness in Brightness.values) {
            final selected = resolveIconColor(brightness, true);
            final unselected = resolveIconColor(brightness, false);

            expect(
              selected,
              isNot(equals(unselected)),
              reason: 'brightness=$brightness',
            );
          }
        },
      );

      test(
        'each selection-state role is a pure function of (brightness, '
        'selected): calling it twice with the same inputs returns the '
        'identical color',
        () {
          for (final brightness in Brightness.values) {
            for (final selected in _selectedValues) {
              final first = resolveIconColor(brightness, selected);
              final second = resolveIconColor(brightness, selected);

              expect(
                first,
                second,
                reason: 'brightness=$brightness, selected=$selected',
              );
            }
          }
        },
      );
    },
  );
}
