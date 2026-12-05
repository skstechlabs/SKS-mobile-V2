import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spiritual_app/core/icons/icon_mapping.dart';
import 'package:spiritual_app/core/icons/icon_registry.dart';
import 'package:spiritual_app/core/theme/design_tokens.dart';

void main() {
  group('resolveIconSize', () {
    test('defaults to kDefaultIconSize when no size is requested and no '
        'exception applies', () {
      expect(resolveIconSize(null, null), kDefaultIconSize);
      expect(kDefaultIconSize, inInclusiveRange(kMinIconSize, kMaxIconSize));
    });

    test('passes a requested size within range through unchanged', () {
      expect(resolveIconSize(22.0, null), 22.0);
      expect(resolveIconSize(kMinIconSize, null), kMinIconSize);
      expect(resolveIconSize(kMaxIconSize, null), kMaxIconSize);
    });

    test('clamps a requested size below the range up to the minimum', () {
      expect(resolveIconSize(10.0, null), kMinIconSize);
    });

    test('clamps a requested size above the range down to the maximum', () {
      expect(resolveIconSize(48.0, null), kMaxIconSize);
    });

    test('a documented size exception wins over no requested size', () {
      const exception = IconSizeException(32.0, reason: 'matches app bar');
      expect(resolveIconSize(null, exception), 32.0);
    });

    test('a documented size exception wins over an in-range requested size',
        () {
      const exception = IconSizeException(32.0);
      expect(resolveIconSize(22.0, exception), 32.0);
    });

    test(
        'a documented size exception wins over an out-of-range requested '
        'size that would otherwise be clamped', () {
      const exception = IconSizeException(8.0);
      expect(resolveIconSize(100.0, exception), 8.0);
    });
  });

  group('IconRegistry.resolve icon size clamping', () {
    testWidgets('uses the default in-range size when no size is requested '
        'and the mapping has no size exception', (tester) async {
      final registry = IconRegistry.withEntries(const <AppIconId, IconMapping>{
        'nav.home': IconMapping(
          id: 'nav.home',
          defaultSemanticLabel: 'Home',
          materialSymbolName: 'home',
        ),
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => registry.resolve('nav.home', context: context),
            ),
          ),
        ),
      );

      final icon = tester.widget<Icon>(find.byType(Icon));
      expect(icon.size, kDefaultIconSize);
    });

    testWidgets('clamps a requested size below the range up to the minimum',
        (tester) async {
      final registry = IconRegistry.withEntries(const <AppIconId, IconMapping>{
        'nav.home': IconMapping(
          id: 'nav.home',
          defaultSemanticLabel: 'Home',
          materialSymbolName: 'home',
        ),
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) =>
                  registry.resolve('nav.home', context: context, size: 10.0),
            ),
          ),
        ),
      );

      final icon = tester.widget<Icon>(find.byType(Icon));
      expect(icon.size, kMinIconSize);
    });

    testWidgets('passes through a requested size within the range unchanged',
        (tester) async {
      final registry = IconRegistry.withEntries(const <AppIconId, IconMapping>{
        'nav.home': IconMapping(
          id: 'nav.home',
          defaultSemanticLabel: 'Home',
          materialSymbolName: 'home',
        ),
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) =>
                  registry.resolve('nav.home', context: context, size: 22.0),
            ),
          ),
        ),
      );

      final icon = tester.widget<Icon>(find.byType(Icon));
      expect(icon.size, 22.0);
    });

    testWidgets('clamps a requested size above the range down to the maximum',
        (tester) async {
      final registry = IconRegistry.withEntries(const <AppIconId, IconMapping>{
        'nav.home': IconMapping(
          id: 'nav.home',
          defaultSemanticLabel: 'Home',
          materialSymbolName: 'home',
        ),
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) =>
                  registry.resolve('nav.home', context: context, size: 48.0),
            ),
          ),
        ),
      );

      final icon = tester.widget<Icon>(find.byType(Icon));
      expect(icon.size, kMaxIconSize);
    });

    testWidgets(
        'a documented size exception always wins, regardless of the '
        'requested size', (tester) async {
      final registry = IconRegistry.withEntries(const <AppIconId, IconMapping>{
        'action.big-bell': IconMapping(
          id: 'action.big-bell',
          defaultSemanticLabel: 'Notifications',
          materialSymbolName: 'notifications',
          sizeException: IconSizeException(
            32.0,
            reason: 'matches the existing 32lp app bar icon it replaces',
          ),
        ),
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Column(
                children: [
                  registry.resolve('action.big-bell', context: context),
                  registry.resolve('action.big-bell', context: context, size: 10.0),
                  registry.resolve('action.big-bell', context: context, size: 100.0),
                ],
              ),
            ),
          ),
        ),
      );

      final icons = tester.widgetList<Icon>(find.byType(Icon)).toList();
      expect(icons, hasLength(3));
      for (final icon in icons) {
        expect(icon.size, 32.0);
      }
    });
  });

  group('IconRegistry.resolve icon color tokens (task 20.1)', () {
    testWidgets(
        'a selected icon in light mode renders with '
        'DesignTokens.light.colors.selectedIconColor', (tester) async {
      final registry = IconRegistry.withEntries(const <AppIconId, IconMapping>{
        'nav.home': IconMapping(
          id: 'nav.home',
          defaultSemanticLabel: 'Home',
          materialSymbolName: 'home',
        ),
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: Brightness.light),
          home: Scaffold(
            body: Builder(
              builder: (context) => registry.resolve(
                'nav.home',
                context: context,
                selected: true,
              ),
            ),
          ),
        ),
      );

      final icon = tester.widget<Icon>(find.byType(Icon));
      expect(icon.color, DesignTokens.light.colors.selectedIconColor);
    });

    testWidgets(
        'an unselected icon in dark mode renders with '
        'DesignTokens.dark.colors.unselectedIconColor', (tester) async {
      final registry = IconRegistry.withEntries(const <AppIconId, IconMapping>{
        'nav.home': IconMapping(
          id: 'nav.home',
          defaultSemanticLabel: 'Home',
          materialSymbolName: 'home',
        ),
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: Brightness.dark),
          home: Scaffold(
            body: Builder(
              builder: (context) => registry.resolve(
                'nav.home',
                context: context,
                selected: false,
              ),
            ),
          ),
        ),
      );

      final icon = tester.widget<Icon>(find.byType(Icon));
      expect(icon.color, DesignTokens.dark.colors.unselectedIconColor);
    });

    testWidgets(
        'a state-independent icon (selected: null) renders with no '
        'explicit color, falling through to the ambient IconThemeData',
        (tester) async {
      final registry = IconRegistry.withEntries(const <AppIconId, IconMapping>{
        'action.notification-bell': IconMapping(
          id: 'action.notification-bell',
          defaultSemanticLabel: 'Notifications',
          materialSymbolName: 'notifications',
        ),
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => registry.resolve(
                'action.notification-bell',
                context: context,
              ),
            ),
          ),
        ),
      );

      final icon = tester.widget<Icon>(find.byType(Icon));
      expect(icon.color, isNull);
    });
  });

  group('IconRegistry.resolve unmatched-id handling', () {
    testWidgets(
        'renders a defined fallback and records the id, without throwing',
        (tester) async {
      final registry = IconRegistry.withEntries(const <AppIconId, IconMapping>{});

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) =>
                  registry.resolve('totally.unknown.id', context: context),
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      expect(find.byType(Icon), findsOneWidget);
      expect(registry.unmatchedIds, {'totally.unknown.id'});
    });

    testWidgets('records a distinct unmatched id exactly once per request',
        (tester) async {
      final registry = IconRegistry.withEntries(const <AppIconId, IconMapping>{});

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => registry.resolve('nav.ghost', context: context),
            ),
          ),
        ),
      );
      // Rebuild/request the same unmatched id again.
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => registry.resolve('nav.ghost', context: context),
            ),
          ),
        ),
      );

      expect(registry.unmatchedIds.length, 1);
      expect(registry.unmatchedIds, {'nav.ghost'});
    });

    testWidgets('does not record an id that has a registry entry',
        (tester) async {
      final registry = IconRegistry.withEntries(const <AppIconId, IconMapping>{
        'nav.home': IconMapping(
          id: 'nav.home',
          defaultSemanticLabel: 'Home',
          materialSymbolName: 'home',
        ),
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => registry.resolve('nav.home', context: context),
            ),
          ),
        ),
      );

      expect(registry.unmatchedIds, isEmpty);
    });

    testWidgets('resetUnmatchedIds clears previously recorded ids',
        (tester) async {
      final registry = IconRegistry.withEntries(const <AppIconId, IconMapping>{});

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) =>
                  registry.resolve('another.unknown.id', context: context),
            ),
          ),
        ),
      );
      expect(registry.unmatchedIds, isNotEmpty);

      registry.resetUnmatchedIds();

      expect(registry.unmatchedIds, isEmpty);
    });

    testWidgets('tracks multiple distinct unmatched ids independently',
        (tester) async {
      final registry = IconRegistry.withEntries(const <AppIconId, IconMapping>{});

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Column(
                children: [
                  registry.resolve('a.unknown', context: context),
                  registry.resolve('b.unknown', context: context),
                  registry.resolve('a.unknown', context: context),
                ],
              ),
            ),
          ),
        ),
      );

      expect(registry.unmatchedIds, {'a.unknown', 'b.unknown'});
    });
  });
}
