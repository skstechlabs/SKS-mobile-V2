// Widget tests for task 13.3 ("Migrate remaining approved call sites"):
// confirm `RingtoneSettingsPage` renders its two sound-type cards' icons
// through the Icon_System (`AppIcon`) with the correct `AppIconId`, instead
// of a raw `Image.asset` raster icon, while leaving the rest of each
// card's layout (including the non-icon fallback branch) untouched.
//
// _Requirements: 4.1, 4.5_
//
// Also covers task 13.5 ("Implement per-screen migration verification and
// revert"): the 56x56 box-dimension check below already verifies (a)
// layout dimensions are unchanged. Tap-target/navigation verification
// ((b) in the checklist) does not apply to these two call sites: unlike
// `main_scaffold.dart`'s nav/app-bar icons or `home_page.dart`'s
// quick-actions, the migrated `AppIcon` here is purely decorative — the
// card's actual tap target is its separate SET/ON `GestureDetector`,
// which is untouched by this migration. This file instead verifies (c)
// each migrated icon still carries a non-empty semantic label. See
// `docs/modernization/phase-2-icons/migration-verification-pattern.md`
// for the full checklist.
// _Requirements: 4.3, 4.4, 19.6, 19.8_
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:spiritual_app/core/icons/app_icon_registry_init.dart';
import 'package:spiritual_app/core/icons/icon_system.dart';
import 'package:spiritual_app/features/settings/ringtone_settings_page.dart';

void main() {
  // The real `IconMapping` entries (and therefore `defaultSemanticLabel`)
  // only exist on `IconRegistry.instance` once `initializeAppIconRegistry`
  // has run (normally done once in `main()`); widget tests don't go
  // through `main()`, so the semantic-label assertions below need it set
  // up explicitly. Restored after each test so this file's registry state
  // never leaks into another test file run in the same process.
  final originalRegistry = IconRegistry.instance;
  setUp(() => IconRegistry.instance = IconRegistry.withEntries(appIconRegistryEntries));
  tearDown(() => IconRegistry.instance = originalRegistry);

  Widget buildApp() {
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => const RingtoneSettingsPage(),
        ),
      ],
    );
    return MaterialApp.router(routerConfig: router);
  }

  group('RingtoneSettingsPage migrated icon call sites (Requirements 4.1, 4.5)',
      () {
    testWidgets(
        'renders the phone-ringtone card icon as AppIcon("settings.phone-ringtone")',
        (tester) async {
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      expect(
        find.byWidgetPredicate((widget) =>
            widget is AppIcon && widget.id == 'settings.phone-ringtone'),
        findsOneWidget,
      );
    });

    testWidgets(
        'renders the app-notification card icon reusing the existing '
        'action.notification-bell AppIconId', (tester) async {
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      expect(
        find.byWidgetPredicate((widget) =>
            widget is AppIcon && widget.id == 'action.notification-bell'),
        findsOneWidget,
      );
    });

    testWidgets(
        'both migrated card icons render inside a 56x56 layout box, '
        'matching the pre-migration Image.asset dimensions', (tester) async {
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      for (final id in [
        'settings.phone-ringtone',
        'action.notification-bell',
      ]) {
        final box = tester.widget<SizedBox>(
          find.ancestor(
            of: find.byWidgetPredicate((widget) => widget is AppIcon && widget.id == id),
            matching: find.byType(SizedBox),
          ).first,
        );
        expect(box.width, 56);
        expect(box.height, 56);
      }
    });

    testWidgets(
        'both migrated card icons carry a non-empty semantic label',
        (tester) async {
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      for (final id in [
        'settings.phone-ringtone',
        'action.notification-bell',
      ]) {
        // `AppIcon` resolves straight to a `Semantics(label: ..., child:
        // Icon(...))` (see `IconRegistry.resolve`); reading that `Semantics`
        // widget's own `properties.label` directly avoids relying on how
        // the live semantics tree merges this (non-`container`) node into
        // an ancestor, which `tester.getSemantics` is sensitive to.
        final semanticsWidget = tester.widget<Semantics>(
          find
              .descendant(
                of: find.byWidgetPredicate((widget) => widget is AppIcon && widget.id == id),
                matching: find.byType(Semantics),
              )
              .first,
        );
        expect(semanticsWidget.properties.label, isNotNull, reason: '$id has no semantic label');
        expect(semanticsWidget.properties.label, isNotEmpty, reason: '$id has no semantic label');
      }
    });
  });

  group(
      'RingtoneSettingsPage touch targets: SET button meets the 48x48lp '
      'minimum (Requirement 12.3)', () {
    // Task 30.4: the SET/ON pill badges previously rendered a GestureDetector
    // sized to their compact visual content (~52x28lp) — fixed by wrapping
    // the visible pill in a `ConstrainedBox(minWidth: 48, minHeight: 48)`
    // plus `HitTestBehavior.opaque` so the enlarged area actually responds
    // to taps, without growing the pill's own visible size.
    //
    // Only the SET button is checked here: `_checkAllStates` only flips a
    // card to its "ON" badge when `Platform.isAndroid` is true, which does
    // not hold for widget tests run on this host platform — the ON badge
    // uses the identical `ConstrainedBox`/`opaque` fix (see
    // `ringtone_settings_page.dart`) and is not independently reachable
    // from a plain widget test.
    testWidgets('the SET button GestureDetector is at least 48x48lp',
        (tester) async {
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      final setButtons = find.ancestor(
        of: find.text('SET'),
        matching: find.byType(GestureDetector),
      );
      expect(setButtons, findsWidgets);

      for (var i = 0; i < tester.widgetList(setButtons).length; i++) {
        final size = tester.getSize(setButtons.at(i));
        expect(size.width, greaterThanOrEqualTo(48),
            reason: 'SET button tap-target width was ${size.width}lp');
        expect(size.height, greaterThanOrEqualTo(48),
            reason: 'SET button tap-target height was ${size.height}lp');
      }
    });
  });

  group(
      'RingtoneSettingsPage text scaling: no overflow across the supported '
      'range (Requirements 7.3, 7.5, 13.4)', () {
    // Covers task 21.4: at every supported device text-scale factor (0.85x
    // to 2.0x), the page (header card, sound-type cards, info note) must
    // re-layout without a `RenderFlex` overflow/clip error.
    for (final scale in <double>[0.85, 1.0, 1.5, 2.0]) {
      testWidgets('renders with no overflow at ${scale}x text scale',
          (tester) async {
        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: buildApp(),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull,
            reason: 'RingtoneSettingsPage overflowed at ${scale}x text scale');
      });
    }
  });

  group(
      'RingtoneSettingsPage responsive layout: no overflow across the '
      'supported width ranges (Requirement 12.1)', () {
    // Task 30.1: 360/390/480lp cover the supported phone range, 600/900/
    // 1280lp cover the supported tablet range. See `main_scaffold_test
    // .dart` for why the viewport width is set via `tester.view
    // .physicalSize`/`devicePixelRatio` rather than a wrapping ancestor
    // `MediaQuery`.
    for (final width in <double>[360, 390, 480, 600, 900, 1280]) {
      testWidgets('renders with no overflow at ${width}lp width',
          (tester) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(buildApp());
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull,
            reason: 'RingtoneSettingsPage overflowed at ${width}lp width');
      });
    }
  });
}
