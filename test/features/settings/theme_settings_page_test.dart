// Widget tests for the in-app theme setting
// (`.agents/tasks/dark-theme-overhaul/design.md`, "Settings: System / Light
// / Dark"): the page renders the three options with the current one marked,
// titles its app bar from the `theme_mode` key, and applies a tapped option
// to the very page it is rendered on — the design's stated substitute for a
// preview pane.
//
// `LocalizationService` is not initialized here, so `context.tr(key)`
// returns the key itself (`localization_service.dart:150`); asserting on the
// keys is therefore also the assertion that each string goes through `tr`
// rather than a hardcoded label.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spiritual_app/core/theme/design_tokens.dart';
import 'package:spiritual_app/core/theme/theme_manager.dart';
import 'package:spiritual_app/features/settings/theme_settings_page.dart';
import 'package:spiritual_app/main.dart' show themeManager;

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    // `themeManager` is a process-wide singleton, so each test starts from
    // the app's default rather than from whatever the previous one selected.
    await themeManager.setPreference(ThemePreference.system);
    themeManager.onSystemBrightnessChanged(Brightness.light);
  });

  /// The page under the same theme wiring `main.dart` gives it: both
  /// `ThemeData`s come from `themeManager`, the mode follows its preference,
  /// and the theme switch is instantaneous (no `AnimatedTheme` lerp), so one
  /// `pump` after a tap already shows the final colors.
  Widget buildApp() {
    return ListenableBuilder(
      listenable: themeManager,
      builder: (BuildContext context, Widget? child) {
        return MaterialApp(
          theme: themeManager.light,
          darkTheme: themeManager.dark,
          themeMode: switch (themeManager.preference) {
            ThemePreference.light => ThemeMode.light,
            ThemePreference.dark => ThemeMode.dark,
            ThemePreference.system => ThemeMode.system,
          },
          themeAnimationDuration: Duration.zero,
          home: const ThemeSettingsPage(),
        );
      },
    );
  }

  Color scaffoldBackgroundOf(WidgetTester tester) =>
      tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor!;

  /// Whether the row carrying [title] reports itself as selected — `Text`
  /// has `Semantics` wrappers of its own, so this looks for the one that
  /// actually declares a selection state.
  bool rowIsSelected(WidgetTester tester, String title) {
    return tester
        .widgetList<Semantics>(
          find.ancestor(
            of: find.text(title),
            matching: find.byType(Semantics),
          ),
        )
        .any((Semantics s) => s.properties.selected ?? false);
  }

  testWidgets('renders the three options with the current one marked',
      (WidgetTester tester) async {
    await tester.pumpWidget(buildApp());

    expect(find.text('theme_system'), findsOneWidget);
    expect(find.text('theme_light'), findsOneWidget);
    expect(find.text('theme_dark'), findsOneWidget);
    expect(find.text('theme_light_desc'), findsOneWidget);
    expect(find.text('theme_dark_desc'), findsOneWidget);

    // Exactly one row carries the checkmark, and the rows report their
    // selection to assistive technology.
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    expect(rowIsSelected(tester, 'theme_system'), isTrue);
    expect(rowIsSelected(tester, 'theme_light'), isFalse);
    expect(rowIsSelected(tester, 'theme_dark'), isFalse);
  });

  testWidgets('titles the app bar from the theme_mode key',
      (WidgetTester tester) async {
    await tester.pumpWidget(buildApp());

    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text('theme_mode'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('tapping an option applies it to this very page',
      (WidgetTester tester) async {
    await tester.pumpWidget(buildApp());
    expect(scaffoldBackgroundOf(tester), DesignTokens.light.colors.background);

    await tester.tap(find.text('theme_dark'));
    await tester.pump();

    expect(themeManager.preference, ThemePreference.dark);
    expect(scaffoldBackgroundOf(tester), DesignTokens.dark.colors.background);
    // The checkmark moved with the palette, on the same frame.
    expect(
      find.descendant(
        of: find.ancestor(
          of: find.text('theme_dark'),
          matching: find.byType(Row),
        ),
        matching: find.byIcon(Icons.check_circle),
      ),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
  });

  testWidgets('tapping Light switches back off the dark palette',
      (WidgetTester tester) async {
    await themeManager.setPreference(ThemePreference.dark);
    await tester.pumpWidget(buildApp());
    expect(scaffoldBackgroundOf(tester), DesignTokens.dark.colors.background);

    await tester.tap(find.text('theme_light'));
    await tester.pump();

    expect(themeManager.preference, ThemePreference.light);
    expect(scaffoldBackgroundOf(tester), DesignTokens.light.colors.background);
  });
}
