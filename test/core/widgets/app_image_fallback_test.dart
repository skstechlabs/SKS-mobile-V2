// Widget tests for task 25.2 ("Implement fallback handling") of the
// ui-modernization-production-readiness spec, Image_Component.
//
// Covers `AppImageFallback` (`app_image_fallback.dart`) in isolation:
//  - renders a centered icon by default, and an optional caption below it.
//  - fills whatever box its parent gives it (it does not impose its own
//    size — layout reservation is `AppImage`'s job, see
//    `app_image_test.dart`'s Requirement 10.3 coverage).
//  - sources its background/icon colors from the ambient `Theme`/
//    `DesignTokens` rather than a fixed color, so it renders differently
//    under the light vs. dark palette.
//
// _Requirements: 10.4_
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spiritual_app/core/theme/design_tokens.dart';
import 'package:spiritual_app/core/theme/theme_manager.dart';
import 'package:spiritual_app/core/widgets/app_image_fallback.dart';

Widget _wrap(Widget child, {ThemeData? theme}) => MaterialApp(
      theme: theme,
      home: Scaffold(body: Center(child: child)),
    );

void main() {
  testWidgets('renders the default "image not supported" icon and no text',
      (tester) async {
    await tester.pumpWidget(_wrap(const SizedBox(
      width: 80,
      height: 80,
      child: AppImageFallback(),
    )));

    expect(find.byIcon(Icons.image_not_supported_rounded), findsOneWidget);
    expect(find.byType(Text), findsNothing);
  });

  testWidgets('renders a custom icon and message when supplied',
      (tester) async {
    await tester.pumpWidget(_wrap(const SizedBox(
      width: 80,
      height: 80,
      child: AppImageFallback(
        icon: Icons.broken_image,
        message: "Couldn't load image",
      ),
    )));

    expect(find.byIcon(Icons.broken_image), findsOneWidget);
    expect(find.text("Couldn't load image"), findsOneWidget);
  });

  testWidgets('fills the box its parent reserves, imposing no size of its own',
      (tester) async {
    await tester.pumpWidget(_wrap(const SizedBox(
      width: 140,
      height: 65,
      child: AppImageFallback(),
    )));

    expect(tester.getSize(find.byType(AppImageFallback)), const Size(140, 65));
  });

  testWidgets(
      'sources its colors from the active DesignTokens/Theme, differing '
      'between the light and dark palettes', (tester) async {
    final themeManager = ThemeManager();

    await tester.pumpWidget(_wrap(
      const SizedBox(width: 80, height: 80, child: AppImageFallback()),
      theme: themeManager.light,
    ));
    await tester.pumpAndSettle();
    final lightIcon =
        tester.widget<Icon>(find.byIcon(Icons.image_not_supported_rounded));
    final lightContainer = tester.widget<Container>(
      find.descendant(
        of: find.byType(AppImageFallback),
        matching: find.byType(Container),
      ),
    );

    await tester.pumpWidget(_wrap(
      const SizedBox(width: 80, height: 80, child: AppImageFallback()),
      theme: themeManager.dark,
    ));
    // MaterialApp animates a ThemeData change (`AnimatedTheme`) — without
    // settling that animation, `Theme.of(context)` immediately after the
    // pump above would still read the *previous* (light) theme at
    // animation progress 0, not the new dark one.
    await tester.pumpAndSettle();
    final darkIcon =
        tester.widget<Icon>(find.byIcon(Icons.image_not_supported_rounded));
    final darkContainer = tester.widget<Container>(
      find.descendant(
        of: find.byType(AppImageFallback),
        matching: find.byType(Container),
      ),
    );

    expect(lightIcon.color, DesignTokens.light.colors.unselectedIconColor);
    expect(darkIcon.color, DesignTokens.dark.colors.unselectedIconColor);
    expect(lightIcon.color, isNot(equals(darkIcon.color)));
    expect(
      (lightContainer.color),
      isNot(equals(darkContainer.color)),
    );
  });
}
