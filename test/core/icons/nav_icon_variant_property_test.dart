// Property-based test for bottom-navigation icon variants.
//
// Property 8: Bottom-navigation items never share a selected/unselected
// icon variant.
// **Validates: Requirements 4.6**
//
// NOTE ON PBT LIBRARY: the project's chosen property-based testing library
// is `glados` (see design.md and tasks.md task 16.1), but it is not yet a
// declared dependency — adding it to `pubspec.yaml` is gated on
// Approver/Dependency_Report approval in Phase 3 (task 16). Until that
// approval lands, this test follows the same convention as
// `test/core/icons/icon_resolution_property_test.dart` (task 9.2) and
// `test/audit/asset_classifier_property_test.dart` (task 2.2): the input
// space here is only the 5 bottom-navigation `AppIconId`s migrated by task
// 13.1 crossed with the 2 selection states (`selected: true`/`false`) — 10
// cases total — small enough to enumerate exhaustively rather than sample
// randomly, so exhaustive enumeration is a faithful (indeed stronger)
// substitute for the property test. Once task 16 adds `glados`, this file
// can be rewritten to use its generators instead.
//
// `IconRegistry.resolve()` requires a `BuildContext` (it wraps the rendered
// icon in a `Semantics` node), so this property is checked via a widget
// test rather than a plain unit test: every (id, selected) combination's
// rendered `Icon` is built once, and the resulting `IconData` values are
// compared.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spiritual_app/core/icons/icon_mapping.dart';
import 'package:spiritual_app/core/icons/icon_registry.dart';

/// The 5 bottom-navigation `AppIconId`s migrated by task 13.1
/// (Requirement 4.6). Declared independently of
/// `icon_registry.dart`'s internal (and private)
/// `_temporaryNavPlaceholders` map so this test enumerates the input space
/// itself, rather than importing the implementation's own list of ids.
const _navIconIds = <AppIconId>[
  'nav.home',
  'nav.classes',
  'nav.songs',
  'nav.events',
  'nav.meditation',
];

void main() {
  group(
      'Property 8: bottom-navigation items never share a selected/'
      'unselected icon variant', () {
    testWidgets(
        'over all 5 migrated nav AppIconIds, the selected-state icon always '
        'differs from the unselected-state icon for that same item',
        (tester) async {
      final registry = IconRegistry.instance;

      // Build every (id, selected) combination's rendered Icon in a single
      // widget tree, in a fixed, known order, so the resulting Icon list can
      // be mapped back to its (id, selected) pair by index below.
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Column(
                children: [
                  for (final id in _navIconIds) ...[
                    registry.resolve(id, context: context, selected: true),
                    registry.resolve(id, context: context, selected: false),
                  ],
                ],
              ),
            ),
          ),
        ),
      );

      final icons = tester.widgetList<Icon>(find.byType(Icon)).toList();
      expect(icons, hasLength(_navIconIds.length * 2));

      final selectedIconOf = <AppIconId, IconData>{};
      final unselectedIconOf = <AppIconId, IconData>{};

      for (var i = 0; i < _navIconIds.length; i++) {
        final id = _navIconIds[i];
        final selectedIcon = icons[i * 2].icon;
        final unselectedIcon = icons[i * 2 + 1].icon;

        expect(selectedIcon, isNotNull, reason: '"$id" selected icon');
        expect(unselectedIcon, isNotNull, reason: '"$id" unselected icon');

        selectedIconOf[id] = selectedIcon!;
        unselectedIconOf[id] = unselectedIcon!;

        expect(
          selectedIcon,
          isNot(equals(unselectedIcon)),
          reason: '"$id" resolved the same icon ($selectedIcon) for both '
              'the selected and unselected states',
        );
      }

      // Extra coverage (optional nice-to-have): no two *different* nav
      // items should accidentally collide on the exact same
      // (icon, selection-state) pair either.
      expect(
        selectedIconOf.values.toSet(),
        hasLength(selectedIconOf.length),
        reason: 'two different nav items resolved the same selected icon: '
            '$selectedIconOf',
      );
      expect(
        unselectedIconOf.values.toSet(),
        hasLength(unselectedIconOf.length),
        reason: 'two different nav items resolved the same unselected icon: '
            '$unselectedIconOf',
      );
    });
  });
}
