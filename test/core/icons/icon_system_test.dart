import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spiritual_app/core/icons/icon_registry.dart';
import 'package:spiritual_app/core/icons/icon_system.dart';

void main() {
  testWidgets('AppIcon renders an Icon and exposes the given semantic label',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: AppIcon('nav.home', semanticLabel: 'Home'),
        ),
      ),
    );

    expect(find.byType(Icon), findsOneWidget);
    expect(find.bySemanticsLabel('Home'), findsOneWidget);
  });

  testWidgets('AppIcon renders without throwing for an unmatched id',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: AppIcon('totally.unknown.id'),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.byType(Icon), findsOneWidget);
  });

  testWidgets(
      'AppIcon forwards a requested size within the default clamp range',
      (tester) async {
    // 'nav.home' has no registry entry (empty default registry), so there
    // is no IconSizeException to override the default 20-24lp clamp
    // (Requirement 3.5, see resolveIconSize in icon_registry.dart). 22 sits
    // inside that range, so it passes through unchanged and this test keeps
    // verifying AppIcon forwards the requested size to the rendered Icon.
    // The out-of-range clamping behavior itself is covered separately by
    // icon_registry_test.dart.
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: AppIcon('nav.home', size: 22, semanticLabel: 'Home'),
        ),
      ),
    );

    final icon = tester.widget<Icon>(find.byType(Icon));
    expect(icon.size, 22);
  });

  testWidgets(
      'AppIcon clamps an out-of-range requested size to the default max',
      (tester) async {
    // A requested size above kMaxIconSize is clamped down to kMaxIconSize
    // by resolveIconSize when no IconSizeException applies (Requirement
    // 3.5). This documents that clamped-but-forwarded behavior at the
    // AppIcon level, complementing the unclamped-passthrough case above.
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppIcon('nav.home', size: 32, semanticLabel: 'Home'),
        ),
      ),
    );

    final icon = tester.widget<Icon>(find.byType(Icon));
    expect(icon.size, kMaxIconSize);
  });
}
