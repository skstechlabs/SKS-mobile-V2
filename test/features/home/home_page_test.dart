// Widget tests for task 13.3 ("Migrate remaining approved call sites"):
// confirm `HomePage` renders its migrated icon call sites through the
// Icon_System (`AppIcon`) with the correct `AppIconId`, instead of a raw
// `Image.asset` raster icon.
//
// _Requirements: 4.1, 4.5_
//
// Also covers task 13.6 ("Leave unmatched approved entries unchanged",
// Requirement 4.2): `Guruji_Thratakam-icon.png` has no `assignedId` in the
// approved Icon_Mapping_Report (see
// `docs/modernization/phase-2-icons/unmatched-entries-report.md`), so it
// must keep rendering via a raw `Image.asset` call rather than `AppIcon`.
//
// Also covers task 13.5 ("Implement per-screen migration verification and
// revert"): for the quick-action row, assert (a) its outer circular tap
// target keeps its exact pre-migration 80x80 dimension, and (b) tapping it
// still triggers the same pre-migration navigation. See
// `docs/modernization/phase-2-icons/migration-verification-pattern.md` for
// the full checklist this follows.
// _Requirements: 4.3, 4.4, 19.6, 19.8_
//
// Splash/icons follow-up task: the "About Gurudev"/Kundalini/Chakras/
// Kalpataru quick-action circles now render the `guruji-icon.png`/
// `kundalini-icon.png`/`chakras-icon.png`/`kalpatharu-icon.png` raster
// assets (via `_QuickAction.imageAssetPath`) in place of their `AppIcon`
// vector glyph — their `iconId`/`IconMapping` registry entries are kept
// (not deleted) as documented fallback identities for the slot, but are no
// longer what's on screen for these 4 ids, so the quick-action-specific
// tests below locate the raster `Image.asset` instead of an `AppIcon`.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:spiritual_app/core/icons/app_icon_registry_init.dart';
import 'package:spiritual_app/core/icons/icon_system.dart';
import 'package:spiritual_app/core/theme/contrast_ratio.dart';
import 'package:spiritual_app/core/theme/design_tokens.dart';
import 'package:spiritual_app/core/theme/theme_manager.dart';
import 'package:spiritual_app/features/home/home_page.dart';

import '../../core/theme/rendered_contrast.dart';

void main() {
  /// Builds a minimal real `GoRouter` because every quick-action /
  /// settings-card tap target navigates via `context.push`/`context.go`.
  /// Destinations the migration-verification tests below actually tap
  /// into are given a real (if blank) placeholder screen keyed by their
  /// own path, so navigating there can be confirmed by presence of that
  /// key; every other route the other tests don't tap keeps the original
  /// `SizedBox.shrink()` stand-in with no key.
  Widget buildApp() {
    Widget destination(String path) => SizedBox.shrink(key: ValueKey(path));
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => const HomePage(),
        ),
        GoRoute(
          path: '/guru-journey',
          builder: (context, state) => destination('/guru-journey'),
        ),
        GoRoute(
          path: '/kundalini-science',
          builder: (context, state) => destination('/kundalini-science'),
        ),
        GoRoute(
          path: '/chakras',
          builder: (context, state) => destination('/chakras'),
        ),
        GoRoute(
          path: '/kalpataru',
          builder: (context, state) => destination('/kalpataru'),
        ),
      ],
    );
    return MaterialApp.router(routerConfig: router);
  }

  /// The same app, pinned to one of `ThemeManager`'s two real
  /// `ThemeData`s — which is what carries the `DesignTokens` extension, so
  /// every widget below resolves exactly the tokens the running app would.
  Widget buildThemedApp({required bool dark}) {
    final ThemeManager manager = ThemeManager();
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(path: '/', builder: (context, state) => const HomePage()),
      ],
    );
    return MaterialApp.router(
      theme: manager.light,
      darkTheme: manager.dark,
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      routerConfig: router,
    );
  }

  /// `HomePage` drives a repeating (`repeat(reverse: true)`) glow
  /// `AnimationController` and a quote-rotation `Timer.periodic`, so
  /// `pumpAndSettle` would never settle. A small fixed number of frame
  /// pumps is enough for the widget tree (including async-loaded state
  /// that resolves to its initial/failure branch synchronously within a
  /// microtask) to build.
  Future<void> pumpHomePage(WidgetTester tester) async {
    await tester.pumpWidget(buildApp());
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// Unmounts the widget tree so `HomePage`'s `dispose()` (and therefore
  /// its `AnimationController`/`Timer` cleanup) runs before the test ends,
  /// regardless of which test built it.
  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
  }

  AppIcon findAppIcon(WidgetTester tester, String id) => tester.widget<AppIcon>(
        find.byWidgetPredicate((widget) => widget is AppIcon && widget.id == id),
      );

  // Quick-action `iconId` -> the PNG asset path it now renders via
  // `Image.asset` (see the file-level comment above). Locating by this
  // asset path is the quick-action equivalent of `findAppIcon`/the
  // `AppIcon`-id predicate the still-vector call sites below use.
  const quickActionImagePaths = <String, String>{
    'home.guruji': 'assets/images/icons/guruji-icon.png',
    'home.kundalini': 'assets/images/icons/kundalini-icon.png',
    'home.chakras': 'assets/images/icons/chakras-icon.png',
    'home.kalpatharu': 'assets/images/icons/kalpatharu-icon.png',
  };

  Finder findQuickActionIcon(String imagePath) => find.byWidgetPredicate(
        (widget) =>
            widget is Image &&
            widget.image is AssetImage &&
            (widget.image as AssetImage).assetName == imagePath,
      );

  group('HomePage migrated icon call sites (Requirements 4.1, 4.5)', () {
    testWidgets('renders the quick-action icons via their replacement PNG '
        'assets, not AppIcon', (tester) async {
      await pumpHomePage(tester);

      for (final entry in quickActionImagePaths.entries) {
        expect(
          findQuickActionIcon(entry.value),
          findsOneWidget,
          reason: 'expected exactly one Image.asset("${entry.value}") for '
              '"${entry.key}"',
        );
        expect(
          find.byWidgetPredicate(
              (widget) => widget is AppIcon && widget.id == entry.key),
          findsNothing,
          reason:
              '"${entry.key}" should no longer render via AppIcon now that '
              'its PNG replacement is in place',
        );
      }

      await unmount(tester);
    });

    testWidgets('renders the upcoming-events card icon reusing the '
        'existing nav.events AppIconId', (tester) async {
      await pumpHomePage(tester);

      expect(findAppIcon(tester, 'nav.events').id, 'nav.events');

      await unmount(tester);
    });

    testWidgets('renders the ringtone/wallpaper/reminders settings-card '
        'icons as AppIcon with their approved AppIconIds', (tester) async {
      await pumpHomePage(tester);

      const settingsCardIds = <String>[
        'home.ringtone',
        'home.wallpaper',
        'home.reminders',
      ];
      for (final id in settingsCardIds) {
        expect(
          find.byWidgetPredicate((widget) => widget is AppIcon && widget.id == id),
          findsOneWidget,
          reason: 'expected exactly one AppIcon("$id")',
        );
      }

      await unmount(tester);
    });

    testWidgets('renders the Vision/Mission/Values info-card icons as '
        'AppIcon with their approved AppIconIds', (tester) async {
      await pumpHomePage(tester);

      const infoCardIds = <String>[
        'home.our-vision',
        'home.our-mission',
        'home.our-values',
      ];
      for (final id in infoCardIds) {
        expect(
          find.byWidgetPredicate((widget) => widget is AppIcon && widget.id == id),
          findsOneWidget,
          reason: 'expected exactly one AppIcon("$id")',
        );
      }

      await unmount(tester);
    });
  });

  group(
      'HomePage migration verification: quick-action layout & navigation '
      'preserved (Requirements 4.3, 4.4, 19.6, 19.8)', () {
    testWidgets(
        'each quick-action icon keeps its pre-migration 80x80 circular tap '
        'target', (tester) async {
      await pumpHomePage(tester);

      for (final entry in quickActionImagePaths.entries) {
        final circle = tester.widget<Container>(
          find
              .ancestor(
                of: findQuickActionIcon(entry.value),
                matching: find.byType(Container),
              )
              .first,
        );
        expect(circle.constraints, const BoxConstraints.tightFor(width: 80, height: 80),
            reason: '${entry.key} quick-action box dimensions changed');
        final decoration = circle.decoration as BoxDecoration;
        expect(decoration.shape, BoxShape.circle);
      }

      await unmount(tester);
    });

    testWidgets(
        'tapping each migrated quick-action icon still navigates to its '
        'pre-migration route', (tester) async {
      const navigationByIconId = <String, String>{
        'home.guruji': '/guru-journey',
        'home.kundalini': '/kundalini-science',
        'home.chakras': '/chakras',
        'home.kalpatharu': '/kalpataru',
      };

      for (final entry in navigationByIconId.entries) {
        // Rebuilt fresh on every iteration: navigating away unmounts
        // HomePage (the destination routes above don't re-wrap it).
        await pumpHomePage(tester);

        // Invoke the enclosing `GestureDetector.onTap` callback directly
        // rather than simulating a tap gesture at a screen offset: the
        // `GestureDetector` is the actual pre-migration tap target whose
        // wiring this check cares about, unchanged from before the PNG
        // swap.
        final gestureDetector = tester.widget<GestureDetector>(
          find
              .ancestor(
                of: findQuickActionIcon(quickActionImagePaths[entry.key]!),
                matching: find.byType(GestureDetector),
              )
              .first,
        );
        gestureDetector.onTap!();
        await tester.pumpAndSettle();

        expect(
          find.byKey(ValueKey(entry.value)),
          findsOneWidget,
          reason: 'expected tapping "${entry.key}"\'s icon to navigate to '
              '"${entry.value}"',
        );

        await unmount(tester);
      }
    });
  });

  group('Unmatched approved entry left unchanged (Requirement 4.2)', () {
    const unmatchedAssetPath = 'assets/images/icons/Guruji_Thratakam-icon.png';

    test('appIconRegistryEntries defines no AppIconId for this concept', () {
      // The approved Icon_Mapping_Report flags this entry with no
      // `assignedId` (no plausible vector equivalent), so task 13.1/13.3
      // must not have registered an id for it.
      for (final mapping in appIconRegistryEntries.values) {
        final names = <String?>[
          mapping.lucideName,
          mapping.phosphorName,
          mapping.fontAwesomeName,
          mapping.materialSymbolName,
        ].whereType<String>().join(' ').toLowerCase();
        expect(
          mapping.id.toLowerCase().contains('thratakam'),
          isFalse,
          reason: 'no AppIconId should resolve the "guruji thratakam" concept',
        );
        expect(
          names.contains('thratakam'),
          isFalse,
          reason: 'no registered icon name should resolve the "guruji '
              'thratakam" concept',
        );
      }
    });

    test('home_page.dart source still references the raster asset literal',
        () {
      final source =
          File('lib/features/home/home_page.dart').readAsStringSync();
      expect(
        source.contains("'$unmatchedAssetPath'"),
        isTrue,
        reason: 'the original raster reference must remain unchanged '
            'because this entry has no Icon_System match',
      );
    });

    testWidgets(
        'renders the unmatched entry via raw Image.asset, not AppIcon',
        (tester) async {
      await pumpHomePage(tester);

      // Still a raw raster image at its approved-but-unmatched asset path.
      expect(
        find.byWidgetPredicate((widget) =>
            widget is Image &&
            widget.image is AssetImage &&
            (widget.image as AssetImage).assetName == unmatchedAssetPath),
        findsOneWidget,
        reason: 'the unmatched entry must still render via Image.asset',
      );

      // Never resolved through the Icon_System for this concept.
      expect(
        find.byWidgetPredicate((widget) =>
            widget is AppIcon && widget.id.toLowerCase().contains('thratakam')),
        findsNothing,
        reason: 'no AppIcon should exist for the "guruji thratakam" concept',
      );

      await unmount(tester);
    });
  });

  group(
      'HomePage text scaling: no overflow across the supported range '
      '(Requirements 7.3, 7.5, 13.4)', () {
    // Covers task 21.4: at every supported device text-scale factor (0.85x
    // to 2.0x), HomePage's many card sections must re-layout without a
    // `RenderFlex` overflow/clip error. Uses `pumpHomePage`'s bounded-pump
    // helper rather than `pumpAndSettle` for the same reason as every
    // other test in this file: HomePage's glow `AnimationController` and
    // quote-rotation `Timer.periodic` never settle.
    for (final scale in <double>[0.85, 1.0, 1.5, 2.0]) {
      testWidgets('renders with no overflow at ${scale}x text scale',
          (tester) async {
        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: buildApp(),
          ),
        );
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }

        expect(tester.takeException(), isNull,
            reason: 'HomePage overflowed at ${scale}x text scale');

        await unmount(tester);
      });
    }
  });

  group(
      'HomePage quick-action circle alignment: longer "About Gurudev" '
      'label does not push its circle out of line (layout bug fix)', () {
    // The "About Gurudev" label (`quick_about_guruji`) is longer than
    // "Kundalini"/"Chakras"/"Kalpataru" and wraps to 2 lines where the
    // others stay on 1. Each quick-action's label now reserves a fixed
    // 2-line height regardless of how many lines its own text takes, so
    // all 4 Columns (and therefore all 4 circles) stay the same height
    // and the enclosing Row's `CrossAxisAlignment.center` never shifts
    // one relative to the others.
    Future<void> expectCirclesAligned(WidgetTester tester) async {
      final tops = <String, double>{};
      for (final entry in quickActionImagePaths.entries) {
        final circleFinder = find
            .ancestor(
              of: findQuickActionIcon(entry.value),
              matching: find.byType(Container),
            )
            .first;
        tops[entry.key] = tester.getTopLeft(circleFinder).dy;
      }
      final firstId = quickActionImagePaths.keys.first;
      final firstTop = tops[firstId]!;
      for (final entry in tops.entries) {
        expect(entry.value, closeTo(firstTop, 0.5),
            reason:
                '${entry.key} circle top Y (${entry.value}) is misaligned '
                'with $firstId circle top Y ($firstTop)');
      }
    }

    // `disableAnimations: true` is used so the staggered per-item
    // fadeIn/slideY entrance animation (60ms * index delay, see
    // `_buildQuickActionItem` above) collapses to its already-settled end
    // state immediately instead of leaving later items mid-slide — the
    // same reduce-motion mechanism `press_scale_test.dart`/
    // `main_scaffold_test.dart` use to make a widget's post-entrance
    // position/state deterministic under a bounded `pump` (HomePage's
    // other `AnimationController`/`Timer` mean `pumpAndSettle` never
    // returns, so a handful of fixed pumps is this suite's convention).
    testWidgets('all 4 circles share the same top Y offset at default '
        'text scale', (tester) async {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: buildApp(),
        ),
      );
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      await expectCirclesAligned(tester);

      await unmount(tester);
    });

    // Varied one dimension at a time (matching the existing "text
    // scaling"/"responsive layout" groups above/below, which likewise
    // vary text scale and width independently rather than crossed):
    // the supported text-scale range at the default width, then the
    // supported 360–480lp phone-width range at the default text scale.
    for (final scale in <double>[0.85, 1.0, 1.5, 2.0]) {
      testWidgets('all 4 circles stay aligned at ${scale}x text scale',
          (tester) async {
        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(
              textScaler: TextScaler.linear(scale),
              disableAnimations: true,
            ),
            child: buildApp(),
          ),
        );
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }

        await expectCirclesAligned(tester);

        await unmount(tester);
      });
    }

    for (final width in <double>[360, 390, 480]) {
      testWidgets('all 4 circles stay aligned at ${width}lp width',
          (tester) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: buildApp(),
          ),
        );
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }

        await expectCirclesAligned(tester);

        await unmount(tester);
      });
    }
  });

  group(
      'HomePage responsive layout: no overflow across the supported width '
      'ranges (Requirement 12.1)', () {
    // Task 30.1: 360/390/480lp cover the supported phone range, 600/900/
    // 1280lp cover the supported tablet range. The viewport's logical
    // width is set via `tester.view.physicalSize`/`devicePixelRatio`
    // (see `main_scaffold_test.dart` for why this is used instead of a
    // wrapping ancestor `MediaQuery`). Uses `pumpHomePage`'s bounded-pump
    // helper rather than `pumpAndSettle` for the same reason as every
    // other test in this file.
    for (final width in <double>[360, 390, 480, 600, 900, 1280]) {
      testWidgets('renders with no overflow at ${width}lp width',
          (tester) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await pumpHomePage(tester);

        expect(tester.takeException(), isNull,
            reason: 'HomePage overflowed at ${width}lp width');

        await unmount(tester);
      });
    }
  });

  // ── The regression the field report would have caught ────────────────
  //
  // Each case below pumps the SAME widget twice — once under
  // `ThemeManager.light`, once under `ThemeManager.dark` — then reads the
  // rendered foreground and the rendered background out of the tree and
  // computes a live `contrastRatio()`. It deliberately does not re-assert
  // the token table: the defect was a fixed light panel paired with a
  // theme-derived text color, and every token involved measured fine on
  // its own.
  //
  // Measured on `main` for reference: the info-card body was 1.86:1, the
  // value labels 1.06:1 and the quote 1.00:1 in dark mode.
  group('HomePage dark/light rendered contrast (the reported defect)', () {
    const double bodyFloor = 4.5;

    Future<void> pumpThemed(WidgetTester tester, {required bool dark}) async {
      await tester.pumpWidget(buildThemedApp(dark: dark));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    for (final bool dark in <bool>[false, true]) {
      final String theme = dark ? 'dark' : 'light';
      final AppColorTokens tokens =
          dark ? AppColorTokens.dark : AppColorTokens.light;

      testWidgets(
          '_buildInfoCard body text clears 4.5:1 on its own panel in $theme',
          (tester) async {
        await pumpThemed(tester, dark: dark);
        // `LocalizationService` is not initialized in these tests, so
        // `context.tr(key)` returns the key itself — that is what is on
        // screen.
        for (final String key in <String>['vision_text', 'mission_text']) {
          final Finder body = find.text(key);
          expect(body, findsOneWidget);
          final Color fg = renderedTextColor(tester, body);
          final Color bg = requireFlatBackground(tester, body);
          expect(bg, tokens.parchment,
              reason: '$key must sit on the parchment panel, which is the '
                  'panel its text color is bound to');
          expect(contrastRatio(fg, bg), greaterThanOrEqualTo(bodyFloor),
              reason: '$key measured '
                  '${contrastRatio(fg, bg).toStringAsFixed(2)}:1 in $theme');
        }
        await unmount(tester);
      });

      testWidgets(
          '_buildOurValues labels clear 4.5:1 on their own panel in $theme',
          (tester) async {
        await pumpThemed(tester, dark: dark);
        const List<String> valueKeys = <String>[
          'value_surrenderance',
          'value_practice',
          'value_service',
          'value_gratitude',
          'value_acceptance_forgiveness',
        ];
        for (final String key in valueKeys) {
          final Finder label = find.text(key);
          expect(label, findsOneWidget);
          final Color fg = renderedTextColor(tester, label);
          final Color bg = requireFlatBackground(tester, label);
          expect(bg, tokens.parchment);
          expect(contrastRatio(fg, bg), greaterThanOrEqualTo(bodyFloor),
              reason: '$key measured '
                  '${contrastRatio(fg, bg).toStringAsFixed(2)}:1 in $theme');
        }
        await unmount(tester);
      });

      testWidgets(
          'the quick-action label clears 4.5:1 against the page canvas in '
          '$theme', (tester) async {
        await pumpThemed(tester, dark: dark);
        final Finder label = find.text('quick_about_guruji');
        expect(label, findsOneWidget);
        final Color fg = renderedTextColor(tester, label);
        // The label sits on the scaffold canvas, not on the disc above it.
        expect(nearestFlatBackground(tester, label), isNot(tokens.parchment));
        expect(contrastRatio(fg, tokens.background),
            greaterThanOrEqualTo(bodyFloor),
            reason: 'the quick-action label measured '
                '${contrastRatio(fg, tokens.background).toStringAsFixed(2)}'
                ':1 on the canvas in $theme');
        await unmount(tester);
      });

      testWidgets(
          'the quick-action disc is a parchment plate, and its opaque '
          'artwork is dimmed only in dark ($theme)', (tester) async {
        await pumpThemed(tester, dark: dark);
        final Finder artwork =
            findQuickActionIcon(quickActionImagePaths['home.guruji']!);
        expect(artwork, findsOneWidget);
        expect(requireFlatBackground(tester, artwork), tokens.parchment,
            reason: 'the disc is the fixed warm plate in both themes, so it '
                'can never be the bright white ring the field report '
                'described');
        // Three of the four PNGs have no alpha channel, so dark mode has to
        // dim them; light mode must not insert a filter at all.
        final Finder filtered = find.ancestor(
          of: artwork,
          matching: find.byType(ColorFiltered),
        );
        if (dark) {
          expect(filtered, findsWidgets);
        } else {
          expect(filtered, findsNothing);
        }
        await unmount(tester);
      });

      testWidgets(
          "_QuoteRotatorWidget text clears 4.5:1 across the wash's "
          'full-strength band in $theme', (tester) async {
        await pumpThemed(tester, dark: dark);
        // The quote card paints a translucent parchment wash over a
        // photograph, so the quote has no flat background: it is measured
        // against that wash composited over the worst-case image pixels
        // design.md states (a blown highlight, a bright warm region and a
        // mid-tone).
        final Finder quote = find.descendant(
          of: find.byType(AnimatedSwitcher),
          matching: find.byType(Text),
        );
        expect(quote, findsOneWidget);
        final Color fg = renderedTextColor(tester, quote);
        expect(fg, tokens.onParchment,
            reason: 'the quote sits on the parchment wash, so it must take '
                "that panel's bound text color");
        // The wash is a sibling layer of the text inside the card's
        // Stack, not an ancestor of it, so it is read off the same card
        // rather than by walking up from the text.
        final Finder card =
            find.ancestor(of: quote, matching: find.byType(Stack)).last;
        final LinearGradient wash = tester
            .widgetList<DecoratedBox>(
                find.descendant(of: card, matching: find.byType(DecoratedBox)))
            .map((DecoratedBox box) => box.decoration)
            .whereType<BoxDecoration>()
            .map((BoxDecoration decoration) => decoration.gradient)
            .whereType<LinearGradient>()
            .first;
        final List<Color> bands = wash.colors;
        // The quote block is laid out inside the first two stops' band.
        for (final Color band in <Color>[bands[0], bands[1]]) {
          for (final Color imagePixel in <Color>[
            const Color(0xFFFFFFFF),
            const Color(0xFFC8C2BA),
            const Color(0xFF767270),
          ]) {
            final Color composited = Color.alphaBlend(band, imagePixel);
            final double ratio = contrastRatio(fg, composited);
            expect(ratio, greaterThanOrEqualTo(bodyFloor),
                reason: 'the quote measured ${ratio.toStringAsFixed(2)}:1 '
                    'over ${imagePixel.toARGB32().toRadixString(16)} in '
                    '$theme');
          }
        }
        await unmount(tester);
      });
    }

    testWidgets(
        "the info-card body keeps its typography while gaining the panel's "
        'own text color', (tester) async {
      await pumpThemed(tester, dark: true);
      final RenderParagraph paragraph =
          tester.renderObject<RenderParagraph>(find.text('vision_text'));
      expect(paragraph.text.style?.height, 1.7);
      expect(paragraph.text.style?.letterSpacing, 0.2);
      expect(paragraph.text.style?.color, AppColorTokens.dark.onParchmentMuted);
      await unmount(tester);
    });
  });
}
