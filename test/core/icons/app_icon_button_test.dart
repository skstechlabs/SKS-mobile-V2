import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spiritual_app/core/icons/icon_system.dart';

void main() {
  final originalRegistry = IconRegistry.instance;

  tearDown(() {
    IconRegistry.instance = originalRegistry;
  });

  testWidgets(
    'AppIconButton exposes the IconMapping defaultSemanticLabel to screen '
    'readers when no explicit semanticLabel is supplied',
    (tester) async {
      IconRegistry.instance = IconRegistry.withEntries(const {
        'action.notification-bell': IconMapping(
          id: 'action.notification-bell',
          materialSymbolName: 'notifications',
          defaultSemanticLabel: 'Notifications',
        ),
      });

      var tapped = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AppIconButton(
              id: 'action.notification-bell',
              onPressed: () => tapped = true,
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      expect(find.bySemanticsLabel('Notifications'), findsOneWidget);

      await tester.tap(find.byType(AppIconButton));
      expect(tapped, isTrue);
    },
  );

  testWidgets(
    'An explicit semanticLabel overrides the IconMapping defaultSemanticLabel',
    (tester) async {
      IconRegistry.instance = IconRegistry.withEntries(const {
        'action.notification-bell': IconMapping(
          id: 'action.notification-bell',
          materialSymbolName: 'notifications',
          defaultSemanticLabel: 'Notifications',
        ),
      });

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AppIconButton(
              id: 'action.notification-bell',
              onPressed: null,
              semanticLabel: 'View 3 new notifications',
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      expect(
        find.bySemanticsLabel('View 3 new notifications'),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('Notifications'), findsNothing);
    },
  );

  testWidgets(
    'AppIconButton fails fast in debug mode when neither an explicit '
    'semanticLabel nor a registered IconMapping default label is available',
    (tester) async {
      IconRegistry.instance = IconRegistry.withEntries(const {});

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AppIconButton(
              id: 'totally.unregistered.id',
              onPressed: null,
            ),
          ),
        ),
      );

      expect(tester.takeException(), isAssertionError);
    },
  );

  // Task 30.4 (Requirement 12.3): `AppIconButton` wraps the standard
  // Material `IconButton`, which defaults to a `BoxConstraints(minWidth:
  // 48, minHeight: 48)` tap target regardless of the smaller `iconSize`
  // glyph drawn inside it. This confirms that default actually holds for
  // `AppIconButton`'s own rendered size, rather than just assuming it.
  testWidgets(
    'AppIconButton exposes a tap target of at least 48x48lp even with a '
    'small requested icon size',
    (tester) async {
      IconRegistry.instance = IconRegistry.withEntries(const {
        'action.notification-bell': IconMapping(
          id: 'action.notification-bell',
          materialSymbolName: 'notifications',
          defaultSemanticLabel: 'Notifications',
        ),
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AppIconButton(
              id: 'action.notification-bell',
              onPressed: () {},
              size: 20,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final size = tester.getSize(find.byType(AppIconButton));
      expect(size.width, greaterThanOrEqualTo(48),
          reason: 'AppIconButton tap-target width was ${size.width}lp');
      expect(size.height, greaterThanOrEqualTo(48),
          reason: 'AppIconButton tap-target height was ${size.height}lp');
    },
  );
}
