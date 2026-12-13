// Verification test for task 19.6 (Requirement 14.6): "the Icon_System,
// buttons, cards, and dialogs render the new theme's colors within 100ms of
// a theme change with no intermediate mixed-theme frame."
//
// This is a verification task, not new functionality: `ThemeManager` (task
// 19.1/19.2) and its `main.dart` wiring (task 19.5) already drive every
// themed widget from a single `ChangeNotifier`, and Flutter applies a
// `setState`-triggered rebuild to an entire subtree synchronously within one
// frame. That single-frame rebuild is what makes "within 100ms" trivially
// true (a frame pump takes microseconds under `flutter test`, not wall-clock
// milliseconds) and is also what rules out a "mixed-theme frame" — there is
// no frame in which some widgets have rebuilt against the new `ThemeData`
// and others are still showing the old one.
//
// This test exercises that guarantee directly rather than assuming it: it
// pumps a representative widget tree (an `AppIcon` from the Icon_System, an
// `ElevatedButton`, a `Card`, and an open `AlertDialog`) driven by a
// `ThemeManager` wired the same way `main.dart`'s `_SpiritualAppState` wires
// it (`addListener` -> `setState`), switches the preference, advances
// exactly one frame via `tester.pump()` (deliberately not
// `pumpAndSettle()`), and reads each widget's *actual rendered* color
// immediately afterward. If any widget were still showing the old palette's
// color after that single pump, the corresponding assertion below would
// fail.
//
// Colors are compared against values computed from `DesignTokens`/
// `ThemeManager` itself (never hardcoded literals) so the test keeps
// validating the real invariant — "matches the active theme" — rather than
// pinning today's specific palette values.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:spiritual_app/core/icons/icon_system.dart';
import 'package:spiritual_app/core/theme/design_tokens.dart';
import 'package:spiritual_app/core/theme/theme_manager.dart';

import 'fake_secure_storage_channel.dart';

/// Minimal harness mirroring `main.dart`'s `_SpiritualAppState` wiring
/// (task 19.5): a single [ThemeManager] instance feeds `MaterialApp`'s
/// `theme`/`darkTheme`/`themeMode`, and a `ThemeManager.addListener` ->
/// `setState` callback is how a theme-preference change reaches the widget
/// tree — the same mechanism, not a stand-in for it.
class _AtomicThemeHarness extends StatefulWidget {
  const _AtomicThemeHarness({required this.themeManager});

  final ThemeManager themeManager;

  @override
  State<_AtomicThemeHarness> createState() => _AtomicThemeHarnessState();
}

class _AtomicThemeHarnessState extends State<_AtomicThemeHarness> {
  @override
  void initState() {
    super.initState();
    widget.themeManager.addListener(_onThemeChanged);
  }

  @override
  void dispose() {
    widget.themeManager.removeListener(_onThemeChanged);
    super.dispose();
  }

  void _onThemeChanged() {
    if (mounted) setState(() {});
  }

  ThemeMode get _themeMode {
    switch (widget.themeManager.preference) {
      case ThemePreference.light:
        return ThemeMode.light;
      case ThemePreference.dark:
        return ThemeMode.dark;
      case ThemePreference.system:
        return ThemeMode.system;
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      theme: widget.themeManager.light,
      darkTheme: widget.themeManager.dark,
      themeMode: _themeMode,
      // Mirrors `main.dart`'s `MaterialApp.router` wiring (task 19.6,
      // Requirement 14.6): without this, `MaterialApp`'s default
      // `themeAnimationDuration` (200ms) wraps descendants in an
      // `AnimatedTheme` that lerps between the old and new `ThemeData`,
      // so a zero-duration `tester.pump()` right after the preference
      // change would still observe the *old* (animation-start) color
      // instead of the new one.
      themeAnimationDuration: Duration.zero,
      home: Scaffold(
        body: Column(
          children: [
            // Icon_System: a selected icon, whose color comes from
            // `resolveIconColor` (icon_registry.dart), sourced from
            // Design_Tokens.
            const AppIcon(
              'nav.home',
              key: Key('atomic_icon'),
              selected: true,
            ),
            // A representative button, themed via
            // `ThemeData.elevatedButtonTheme`.
            ElevatedButton(
              key: const Key('atomic_button'),
              onPressed: () {},
              child: const Text('Button'),
            ),
            // A representative card, themed via `ThemeData.cardTheme`.
            const Card(
              key: Key('atomic_card'),
              child: SizedBox(width: 40, height: 40),
            ),
            // Opens a representative dialog, themed via the Material 3
            // dialog defaults (no explicit `backgroundColor`, so it reads
            // the active `ColorScheme` on every rebuild).
            Builder(
              builder: (dialogLauncherContext) => ElevatedButton(
                key: const Key('atomic_open_dialog'),
                onPressed: () => showDialog<void>(
                  context: dialogLauncherContext,
                  builder: (_) => const AlertDialog(
                    key: Key('atomic_dialog'),
                    title: Text('Dialog'),
                  ),
                ),
                child: const Text('Open dialog'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    // `setPreference` persists to `SharedPreferences`, and inside
    // `testWidgets`' fake-async zone an unmocked store would send a real
    // platform message that never completes — so the in-memory store has to
    // be installed before the first `setPreference` below.
    SharedPreferences.setMockInitialValues(<String, Object>{});
    installFakeSecureStorage();
  });
  tearDown(uninstallFakeSecureStorage);

  testWidgets(
    'Icon_System, button, card, and dialog colors switch to the new theme '
    'atomically within a single frame, with no intermediate mixed-theme '
    'frame (Requirement 14.6)',
    (tester) async {
      final themeManager = ThemeManager();
      await themeManager.setPreference(ThemePreference.light);

      await tester.pumpWidget(_AtomicThemeHarness(themeManager: themeManager));

      // Open the dialog and let its entrance transition finish — this is
      // test setup (getting the dialog on screen), not the theme-change
      // measurement itself, so settling it with `pumpAndSettle` here is
      // fine.
      await tester.tap(find.byKey(const Key('atomic_open_dialog')));
      await tester.pumpAndSettle();

      Color iconColorNow() => tester
          .widget<Icon>(find.descendant(
            of: find.byKey(const Key('atomic_icon')),
            matching: find.byType(Icon),
          ))
          .color!;

      Color materialColorOf(Finder ancestor) => tester
          .widgetList<Material>(
            find.descendant(of: ancestor, matching: find.byType(Material)),
          )
          .firstWhere((Material m) => m.color != null)
          .color!;

      Brightness themeBrightnessAt(Key key) =>
          Theme.of(tester.element(find.byKey(key))).brightness;

      const List<String> watchedKeys = <String>[
        'atomic_icon',
        'atomic_button',
        'atomic_card',
        'atomic_dialog',
      ];

      // ---- Before: every watched element matches the LIGHT palette. ----
      expect(iconColorNow(), DesignTokens.light.colors.selectedIconColor);
      expect(
        materialColorOf(find.byKey(const Key('atomic_button'))),
        DesignTokens.light.colors.accentFill,
      );
      expect(
        materialColorOf(find.byKey(const Key('atomic_card'))),
        DesignTokens.light.colors.surface,
      );
      expect(
        materialColorOf(find.byType(Dialog)),
        themeManager.light.colorScheme.surfaceContainerHigh,
      );
      for (final String key in watchedKeys) {
        expect(themeBrightnessAt(Key(key)), Brightness.light, reason: key);
      }

      // ---- Trigger the theme change, then advance EXACTLY one frame. ----
      // `tester.pump()` with no duration — not `pumpAndSettle()` — is the
      // whole point: Requirement 14.6 is verified by confirming every
      // watched element already matches the new theme after this single
      // frame, not by waiting for things to "settle".
      await themeManager.setPreference(ThemePreference.dark);
      await tester.pump();

      // ---- After that one frame: every watched element matches DARK, ----
      // ---- together — none is left behind showing the light palette. ----
      expect(iconColorNow(), DesignTokens.dark.colors.selectedIconColor);
      expect(
        materialColorOf(find.byKey(const Key('atomic_button'))),
        DesignTokens.dark.colors.accentFill,
      );
      expect(
        materialColorOf(find.byKey(const Key('atomic_card'))),
        DesignTokens.dark.colors.surface,
      );
      expect(
        materialColorOf(find.byType(Dialog)),
        themeManager.dark.colorScheme.surfaceContainerHigh,
      );
      for (final String key in watchedKeys) {
        expect(themeBrightnessAt(Key(key)), Brightness.dark, reason: key);
      }

      // Sanity check: the icon and card assertions above are meaningful
      // (not vacuously true) because the light and dark palettes actually
      // use different colors for these roles.
      expect(
        DesignTokens.light.colors.selectedIconColor,
        isNot(DesignTokens.dark.colors.selectedIconColor),
      );
      expect(
        DesignTokens.light.colors.surface,
        isNot(DesignTokens.dark.colors.surface),
      );
    },
  );
}
