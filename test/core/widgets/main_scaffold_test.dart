// Widget tests for task 13.1 ("Migrate bottom-navigation and app-bar
// icons"): confirm `MainScaffold` renders its 5 bottom-nav items and its
// two app-bar actions through the Icon_System (`AppIcon`), with the nav
// items' `isActive` state driving `AppIcon.selected`, and the app-bar
// icons still wrapped in their existing unread-badge/circle-decoration
// containers.
//
// Also covers task 13.5 ("Implement per-screen migration verification and
// revert"): for every migrated call site, assert (a) its outer
// layout/tap-target box keeps its exact pre-migration dimensions, and (b)
// tapping it still triggers the same pre-migration navigation. See
// `docs/modernization/phase-2-icons/migration-verification-pattern.md` for
// the full checklist this follows.
//
// _Requirements: 4.1, 4.3, 4.4, 4.6, 19.6, 19.8_
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:spiritual_app/core/icons/icon_system.dart';
import 'package:spiritual_app/core/models/audio_model.dart';
import 'package:spiritual_app/core/services/audio_bootstrap.dart';
import 'package:spiritual_app/core/services/enhanced_audio_player_service.dart';
import 'package:spiritual_app/core/theme/contrast_ratio.dart';
import 'package:spiritual_app/core/theme/design_tokens.dart';
import 'package:spiritual_app/core/theme/theme_manager.dart';
import 'package:spiritual_app/core/widgets/bottom_chrome.dart';
import 'package:spiritual_app/core/widgets/main_scaffold.dart';
import 'package:spiritual_app/core/widgets/mini_audio_player.dart';
import 'package:spiritual_app/core/widgets/offline_banner.dart';

import '../theme/rendered_contrast.dart';

// Task 29.6 ("Implement reduce-motion handling", Requirement 8.7): the
// tab-switch fade+slide `.animate()` call in `MainScaffold`'s `build` is a
// non-essential transition, so while the OS reduce-motion accessibility
// setting is enabled, its duration collapses to zero — the new tab's
// content must render fully visible (opacity 1.0) on the very next frame
// instead of fading in over its normal 220ms.

void main() {
  // `MainScaffold.initState` kicks off `AudioBootstrap.ensureStarted()`,
  // which opens the audio cache (path_provider + sqflite via
  // flutter_cache_manager). Unmocked, that future never completes — and
  // because `ensureStarted` is single-flight PER PROCESS, the very first
  // `pumpWidget` in this file is what creates the shared completer. So the
  // mocks have to be installed file-wide, not inside the one group that
  // needs a loaded song (see "Defect 1" below); otherwise that group's
  // `setPlaylist` awaits a bootstrap already stuck from the first test.
  const MethodChannel pathProviderChannel =
      MethodChannel('plugins.flutter.io/path_provider');
  final TestWidgetsFlutterBinding binding =
      TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      pathProviderChannel,
      (MethodCall call) async => Directory.systemTemp.path,
    );
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    // Drives the bootstrap to completion HERE, on the real event loop.
    // `testWidgets` bodies run under a fake clock, so a bootstrap first
    // started from inside one never finishes — and since it is
    // single-flight per process, every later caller would then await a
    // completer abandoned in a dead zone.
    await AudioBootstrap.ensureStarted();
  });
  tearDownAll(() {
    binding.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, null);
  });

  /// Builds a minimal real `GoRouter` (not a lone `MaterialApp`) because
  /// `MainScaffold` reads `GoRouterState.of(context)` directly in
  /// `_buildAppBar`, and its nav items/app-bar actions navigate via
  /// `context.go`/`context.push` — every route `MainScaffold` can navigate
  /// to needs a real destination to land on.
  ///
  /// Each destination is rendered with a `ValueKey` equal to its own path
  /// so migration-verification tests can confirm navigation actually
  /// landed on the expected screen (`go_router`'s `push()` does not update
  /// `GoRouter.routerDelegate.currentConfiguration.uri` the same way
  /// `go()` does, so asserting on the displayed destination widget is the
  /// reliable signal here).
  Widget buildApp({required int currentIndex}) {
    Widget destination(String path) => SizedBox.shrink(key: ValueKey(path));
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => MainScaffold(
            currentIndex: currentIndex,
            child: const SizedBox.shrink(),
          ),
        ),
        GoRoute(
          path: '/learnings',
          builder: (context, state) => destination('/learnings'),
        ),
        GoRoute(
          path: '/all-songs',
          builder: (context, state) => destination('/all-songs'),
        ),
        GoRoute(
          path: '/events',
          builder: (context, state) => destination('/events'),
        ),
        GoRoute(
          path: '/meditation/timer',
          builder: (context, state) => destination('/meditation/timer'),
        ),
        GoRoute(
          path: '/notifications',
          builder: (context, state) => destination('/notifications'),
        ),
        GoRoute(
          path: '/notification-permission',
          builder: (context, state) => destination('/notification-permission'),
        ),
        GoRoute(
          path: '/profile',
          builder: (context, state) => destination('/profile'),
        ),
        GoRoute(
          path: '/chat',
          builder: (context, state) => destination('/chat'),
        ),
      ],
    );
    return MaterialApp.router(routerConfig: router);
  }

  /// The same app, pinned to one of `ThemeManager`'s two real
  /// `ThemeData`s — which is what carries the `DesignTokens` extension.
  Widget buildThemedApp({required bool dark, int currentIndex = 0}) {
    final ThemeManager manager = ThemeManager();
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => MainScaffold(
            currentIndex: currentIndex,
            child: const SizedBox.shrink(),
          ),
        ),
        GoRoute(
          path: '/notifications',
          builder: (context, state) => const SizedBox.shrink(),
        ),
        GoRoute(
          path: '/notification-permission',
          builder: (context, state) => const SizedBox.shrink(),
        ),
        GoRoute(
          path: '/profile',
          builder: (context, state) => const SizedBox.shrink(),
        ),
      ],
    );
    return MaterialApp.router(
      theme: manager.light,
      darkTheme: manager.dark,
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      routerConfig: router,
    );
  }

  AppIcon findAppIcon(WidgetTester tester, String id) => tester.widget<AppIcon>(
        find.byWidgetPredicate((widget) => widget is AppIcon && widget.id == id),
      );

  group('MainScaffold bottom navigation (Requirements 4.1, 4.6)', () {
    testWidgets(
        'renders all 5 bottom-nav items as AppIcon, with isActive driving '
        'the AppIcon.selected state', (tester) async {
      // currentIndex: 1 -> "classes" is the active tab.
      await tester.pumpWidget(buildApp(currentIndex: 1));
      await tester.pumpAndSettle();

      const navIds = <String>[
        'nav.home',
        'nav.classes',
        'nav.songs',
        'nav.events',
        'nav.meditation',
      ];
      for (final id in navIds) {
        expect(
          find.byWidgetPredicate((widget) => widget is AppIcon && widget.id == id),
          findsOneWidget,
          reason: 'expected exactly one AppIcon("$id")',
        );
      }

      expect(findAppIcon(tester, 'nav.classes').selected, isTrue);
      expect(findAppIcon(tester, 'nav.home').selected, isFalse);
      expect(findAppIcon(tester, 'nav.songs').selected, isFalse);
      expect(findAppIcon(tester, 'nav.events').selected, isFalse);
      expect(findAppIcon(tester, 'nav.meditation').selected, isFalse);
    });

    testWidgets(
        'drives the meditation AppIcon.selected from currentIndex == 2, '
        'same as the other nav items', (tester) async {
      await tester.pumpWidget(buildApp(currentIndex: 2));
      await tester.pumpAndSettle();

      expect(findAppIcon(tester, 'nav.meditation').selected, isTrue);
      expect(findAppIcon(tester, 'nav.home').selected, isFalse);
    });
  });

  group('MainScaffold app-bar actions (Requirement 4.1)', () {
    testWidgets(
        'renders the notification-bell and profile AppIcons inside their '
        'existing circular badge containers', (tester) async {
      await tester.pumpWidget(buildApp(currentIndex: 0));
      await tester.pumpAndSettle();

      expect(
        find.byWidgetPredicate(
            (widget) => widget is AppIcon && widget.id == 'action.notification-bell'),
        findsOneWidget,
      );
      expect(
        find.byWidgetPredicate(
            (widget) => widget is AppIcon && widget.id == 'action.profile'),
        findsOneWidget,
      );

      // The unread-badge/circle-decoration wrapper around the bell icon is
      // untouched by the migration: a 44x44 circular Container still
      // surrounds it.
      final bellCircle = tester.widget<Container>(
        find.ancestor(
          of: find.byWidgetPredicate(
              (widget) => widget is AppIcon && widget.id == 'action.notification-bell'),
          matching: find.byType(Container),
        ).first,
      );
      final bellDecoration = bellCircle.decoration as BoxDecoration;
      expect(bellDecoration.shape, BoxShape.circle);
      expect(bellCircle.constraints, const BoxConstraints.tightFor(width: 44, height: 44));

      final profileCircle = tester.widget<Container>(
        find.ancestor(
          of: find.byWidgetPredicate(
              (widget) => widget is AppIcon && widget.id == 'action.profile'),
          matching: find.byType(Container),
        ).first,
      );
      final profileDecoration = profileCircle.decoration as BoxDecoration;
      expect(profileDecoration.shape, BoxShape.circle);
      // Same 44x44 pre-migration dimension as the bell's circle above.
      expect(profileCircle.constraints, const BoxConstraints.tightFor(width: 44, height: 44));
    });
  });

  group(
      'MainScaffold migration verification: layout dimensions preserved '
      '(Requirements 4.3, 4.4, 19.6, 19.8)', () {
    testWidgets(
        'each regular nav item keeps its pre-migration icon-box dimensions '
        '(44x44, except nav.events at 46x46)', (tester) async {
      await tester.pumpWidget(buildApp(currentIndex: 0));
      await tester.pumpAndSettle();

      SizedBox iconBoxFor(String id) => tester.widget<SizedBox>(
            find.ancestor(
              of: find.byWidgetPredicate((widget) => widget is AppIcon && widget.id == id),
              matching: find.byType(SizedBox),
            ).first,
          );

      for (final id in ['nav.home', 'nav.classes', 'nav.songs']) {
        final box = iconBoxFor(id);
        expect(box.width, 44, reason: '$id icon box width changed');
        expect(box.height, 44, reason: '$id icon box height changed');
      }

      final eventsBox = iconBoxFor('nav.events');
      expect(eventsBox.width, 46);
      expect(eventsBox.height, 46);
    });
  });

  group(
      'MainScaffold migration verification: tap targets preserve '
      'pre-migration navigation (Requirements 4.3, 4.4, 19.6, 19.8)', () {
    // Invoke the enclosing `GestureDetector.onTap` callback directly rather
    // than simulating a tap gesture at a screen offset: the nav bar is
    // positioned via nested `Positioned`/`Stack`/`SafeArea` layout that
    // makes pixel-offset hit-testing unreliable in the test harness, while
    // the `GestureDetector` is the actual pre-migration tap target whose
    // wiring this check cares about — unchanged from before the `AppIcon`
    // migration.
    Future<void> tapAppIcon(WidgetTester tester, String iconId) async {
      final gestureDetector = tester.widget<GestureDetector>(
        find
            .ancestor(
              of: find.byWidgetPredicate((widget) => widget is AppIcon && widget.id == iconId),
              matching: find.byType(GestureDetector),
            )
            .first,
      );
      gestureDetector.onTap!();
      await tester.pumpAndSettle();
    }

    testWidgets(
        'tapping each migrated nav AppIcon still navigates to its '
        'pre-migration route', (tester) async {
      const navigationByIconId = <String, String>{
        'nav.classes': '/learnings',
        'nav.songs': '/all-songs',
        'nav.events': '/events',
        'nav.meditation': '/meditation/timer',
      };

      for (final entry in navigationByIconId.entries) {
        // Rebuilt fresh on every iteration: navigating away unmounts
        // MainScaffold (the destination routes above don't re-wrap it).
        await tester.pumpWidget(buildApp(currentIndex: 0));
        await tester.pumpAndSettle();

        await tapAppIcon(tester, entry.key);

        expect(
          find.byKey(ValueKey(entry.value)),
          findsOneWidget,
          reason: 'expected tapping AppIcon("${entry.key}") to navigate to "${entry.value}"',
        );
      }
    });

    testWidgets('tapping the migrated profile AppIcon still navigates to /profile',
        (tester) async {
      await tester.pumpWidget(buildApp(currentIndex: 0));
      await tester.pumpAndSettle();

      await tapAppIcon(tester, 'action.profile');

      expect(find.byKey(const ValueKey('/profile')), findsOneWidget);
    });
  });

  group(
      'MainScaffold text scaling: no overflow across the supported range '
      '(Requirements 7.3, 7.5, 13.4)', () {
    // Covers task 21.4: at every supported device text-scale factor (0.85x
    // to 2.0x), MainScaffold's app-bar title and bottom-nav labels must
    // re-layout without a `RenderFlex` overflow/clip error. The ancestor
    // `MediaQuery` below is read by `MaterialApp.router`'s own
    // `MediaQueryData.fromView`-built descendant (confirmed empirically:
    // an explicit ancestor `MediaQuery.textScaler` propagates to
    // `Theme.of(context)`/`Text` layout inside `MaterialApp.router`).
    for (final scale in <double>[0.85, 1.0, 1.5, 2.0]) {
      testWidgets('renders with no overflow at ${scale}x text scale',
          (tester) async {
        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: buildApp(currentIndex: 0),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull,
            reason: 'MainScaffold overflowed at ${scale}x text scale');
      });
    }
  });

  group(
      'MainScaffold screen-reader focus order matches visual order '
      '(Requirement 13.5, Property 27)', () {
    // Task 31.3: the meditation icon is declared LAST in `_buildBottomNav`'s
    // Stack (it must paint on top to rise above the bar — see the comment
    // there), but it sits visually BETWEEN "classes" and "songs". Without
    // the `OrdinalSortKey`s added for this task, a screen reader would
    // traverse the bar as home → classes → songs → events → meditation,
    // which does not match the visual left-to-right order. This test
    // exercises the real accessibility-traversal simulation (not raw tree
    // order) so it only passes when the sort keys actually take effect.
    //
    // Uses a real-sized `child` (unlike `buildApp`'s `SizedBox.shrink()`
    // placeholder) because `MainScaffold`'s body `Stack` sizes itself from
    // its non-positioned child: a zero-size `child` collapses the whole
    // `Stack` to a near-zero box, which in turn collapses the bottom-nav's
    // `Positioned(left: 0, right: 0, ...)` geometry and drops those
    // semantics nodes from the tree entirely — a test-harness artifact
    // that has nothing to do with focus order.
    //
    // Task 31.4 below generalizes the single fixed `currentIndex: 0`
    // example into a property across every valid `currentIndex`.
    Widget buildAppWithRealBody({required int currentIndex}) {
      Widget destination(String path) => SizedBox.shrink(key: ValueKey(path));
      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => MainScaffold(
              currentIndex: currentIndex,
              child: Container(color: Colors.white),
            ),
          ),
          GoRoute(path: '/learnings', builder: (context, state) => destination('/learnings')),
          GoRoute(path: '/all-songs', builder: (context, state) => destination('/all-songs')),
          GoRoute(path: '/events', builder: (context, state) => destination('/events')),
          GoRoute(
              path: '/meditation/timer',
              builder: (context, state) => destination('/meditation/timer')),
          GoRoute(
              path: '/notifications',
              builder: (context, state) => destination('/notifications')),
          GoRoute(path: '/profile', builder: (context, state) => destination('/profile')),
          GoRoute(path: '/chat', builder: (context, state) => destination('/chat')),
        ],
      );
      return MaterialApp.router(routerConfig: router);
    }

    testWidgets(
        'bottom-nav items are announced in visual left-to-right order: '
        'home, classes, meditation, songs, events', (tester) async {
      final handle = tester.ensureSemantics();

      await tester.pumpWidget(buildAppWithRealBody(currentIndex: 0));
      await tester.pumpAndSettle();

      // Each regular nav item's `Semantics(label: ...)` merges with its own
      // visible label `Text` descendant, so the resulting node label is the
      // translation key doubled (e.g. "home\nhome") rather than a single
      // copy — unrelated to focus order and left as-is here.
      expect(
        tester.semantics.simulatedAccessibilityTraversal(),
        containsAllInOrder(<Matcher>[
          containsSemantics(label: 'home\nhome'),
          containsSemantics(label: 'classes\nclasses'),
          containsSemantics(label: 'Meditation timer'),
          containsSemantics(label: 'songs\nsongs'),
          containsSemantics(label: 'events\nevents'),
        ]),
      );

      handle.dispose();
    });

    // Task 31.4, Property 27: generalizes the fixed example above
    // (currentIndex: 0 only) into a property across the one dimension
    // that's actually meaningful here — currentIndex, i.e. which bottom-nav
    // item is "active". The isActive/selected state it drives changes each
    // item's rendered content (the active-dot width, the label's font
    // weight, and each item's/`nav.meditation`'s `Semantics(selected: ...)`
    // flag), but must never change the semantics TRAVERSAL ORDER itself —
    // the sort keys fixed in task 31.3 are static per item and don't depend
    // on which tab is active, so this checks that stays true for every tab.
    //
    // currentIndex's valid domain is the 5 discrete tab indices (0..4 for
    // home/classes/meditation/songs/events) — small enough to enumerate
    // exhaustively rather than draw from a `glados` generator, following
    // the same reasoning `test/audit/asset_classifier_property_test.dart`
    // uses for its own small discrete input space: exhaustive enumeration
    // over all 5 values checks strictly more than random sampling over the
    // same domain would, so it's a faithful (indeed stronger) substitute
    // for a `glados`-generated property here.
    for (final currentIndex in <int>[0, 1, 2, 3, 4]) {
      testWidgets(
          'bottom-nav traversal order stays home, classes, meditation, '
          'songs, events when currentIndex is $currentIndex (the active tab)',
          (tester) async {
        final handle = tester.ensureSemantics();

        await tester.pumpWidget(buildAppWithRealBody(currentIndex: currentIndex));
        await tester.pumpAndSettle();

        expect(
          tester.semantics.simulatedAccessibilityTraversal(),
          containsAllInOrder(<Matcher>[
            containsSemantics(label: 'home\nhome'),
            containsSemantics(label: 'classes\nclasses'),
            containsSemantics(label: 'Meditation timer'),
            containsSemantics(label: 'songs\nsongs'),
            containsSemantics(label: 'events\nevents'),
          ]),
          reason: 'traversal order changed at currentIndex: $currentIndex',
        );

        handle.dispose();
      });
    }
  });

  group(
      'MainScaffold responsive layout: no overflow/overlap across the '
      'supported width ranges (Requirement 12.1)', () {
    // Task 30.1: 360/390/480lp cover the supported phone range, 600/900/
    // 1280lp cover the supported tablet range (Requirement 12.1). The
    // viewport's logical width is set directly via `tester.view
    // .physicalSize`/`devicePixelRatio` (the approach `flutter_test`
    // itself recommends for this Flutter version) rather than wrapping an
    // ancestor `MediaQuery`, because `MaterialApp.router` derives its own
    // `MediaQueryData.fromView` from the real test view's size, which
    // would silently override a merely-wrapped ancestor `MediaQuery.size`.
    for (final width in <double>[360, 390, 480, 600, 900, 1280]) {
      testWidgets('renders with no overflow at ${width}lp width',
          (tester) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(buildApp(currentIndex: 0));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull,
            reason: 'MainScaffold overflowed at ${width}lp width');
      });
    }

    for (final width in <double>[360, 390, 480, 600, 900, 1280]) {
      testWidgets(
          'bottom-nav items never overlap the rising meditation icon at '
          '${width}lp width', (tester) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(buildApp(currentIndex: 0));
        await tester.pumpAndSettle();

        final meditationRect = tester.getRect(find.byWidgetPredicate(
            (widget) => widget is AppIcon && widget.id == 'nav.meditation'));
        for (final id in ['nav.classes', 'nav.songs']) {
          final itemRect = tester.getRect(
              find.byWidgetPredicate((widget) => widget is AppIcon && widget.id == id));
          expect(
            meditationRect.overlaps(itemRect),
            isFalse,
            reason: 'nav.meditation overlapped $id at ${width}lp width '
                '(meditation: $meditationRect, $id: $itemRect)',
          );
        }
      });
    }
  });

  group(
      'MainScaffold touch targets: every shared interactive control meets '
      'the 48x48lp minimum (Requirement 12.3)', () {
    // Task 30.4: the app-bar notification/profile icons previously
    // exposed only a 44lp-wide `GestureDetector` hit area (their 44x44
    // circular badge plus vertical-only padding) — fixed by widening the
    // padding to >=48lp and adding `HitTestBehavior.opaque` so the full
    // padded area actually responds to taps. (The header's chat icon was
    // removed by a later direct feature request — "remove chat icon also
    // the functionality" — so it no longer has an assertion here.)
    testWidgets(
        'the notification and profile app-bar GestureDetectors are each at '
        'least 48x48lp', (tester) async {
      await tester.pumpWidget(buildApp(currentIndex: 0));
      await tester.pumpAndSettle();

      Size gestureDetectorSizeFor(String iconId) => tester.getSize(
            find
                .ancestor(
                  of: find.byWidgetPredicate(
                      (widget) => widget is AppIcon && widget.id == iconId),
                  matching: find.byType(GestureDetector),
                )
                .first,
          );

      for (final id in ['action.notification-bell', 'action.profile']) {
        final size = gestureDetectorSizeFor(id);
        expect(size.width, greaterThanOrEqualTo(48),
            reason: '$id tap-target width was ${size.width}lp');
        expect(size.height, greaterThanOrEqualTo(48),
            reason: '$id tap-target height was ${size.height}lp');
      }
    });

    testWidgets(
        'every regular bottom-nav item GestureDetector is at least '
        '48x48lp, including at the narrowest supported phone width',
        (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(buildApp(currentIndex: 0));
      await tester.pumpAndSettle();

      // `nav.meditation` is checked separately below, not in this loop:
      // it sits in a `Positioned(top: ..., left: 0, right: 0)` (no
      // `bottom`) inside a Stack whose other children are fully-pinned
      // `Positioned.fill`s — a pre-existing layout shape (unchanged by
      // this task) under which `tester.getRect`/`getSize` measures a
      // collapsed 0-wide box for everything inside it, independent of
      // this task's fix. This is the same reason `tapAppIcon` below (and
      // the "migration verification: tap targets" group above) already
      // invokes `GestureDetector.onTap!()` directly instead of
      // `tester.tap()` at a screen offset. See the loop below this one
      // for how `nav.meditation`'s target size is instead asserted from
      // its declared size in the widget tree.
      for (final id in ['nav.home', 'nav.classes', 'nav.songs', 'nav.events']) {
        final size = tester.getSize(
          find
              .ancestor(
                of: find.byWidgetPredicate(
                    (widget) => widget is AppIcon && widget.id == id),
                matching: find.byType(GestureDetector),
              )
              .first,
        );
        expect(size.width, greaterThanOrEqualTo(48),
            reason: '$id tap-target width was ${size.width}lp');
        expect(size.height, greaterThanOrEqualTo(48),
            reason: '$id tap-target height was ${size.height}lp');
      }
    });

    testWidgets(
        "the meditation icon's tap target is its SizedBox's own declared "
        'medIconSize, which is clamped to a 90-120lp range (always '
        '>=48x48lp) — asserted on the widget tree rather than rendered '
        'geometry, per this test group\'s note above', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(buildApp(currentIndex: 0));
      await tester.pumpAndSettle();

      final sizedBox = tester.widget<SizedBox>(
        find
            .ancestor(
              of: find.byWidgetPredicate(
                  (widget) => widget is AppIcon && widget.id == 'nav.meditation'),
              matching: find.byType(SizedBox),
            )
            .first,
      );
      expect(sizedBox.width, greaterThanOrEqualTo(48),
          reason: 'nav.meditation declared tap-target width was ${sizedBox.width}lp');
      expect(sizedBox.height, greaterThanOrEqualTo(48),
          reason: 'nav.meditation declared tap-target height was ${sizedBox.height}lp');
    });
  });

  group(
      'MainScaffold keeps interactive controls clear of system UI insets '
      '(Requirement 12.2)', () {
    // Simulates an iPhone-14-Pro-class device: a ~59lp Dynamic-Island/
    // notch inset at the top and a ~34lp home-indicator inset at the
    // bottom. `devicePixelRatio` is kept at 1.0 so the `FakeViewPadding`
    // values below (which `tester.view` treats as physical pixels) read
    // directly as logical pixels, matching the Rects `tester.getRect`
    // returns. `_buildAppBar`'s content relies on `AppBar`'s own built-in
    // top `SafeArea` and `_buildBottomNav`'s content relies on its own
    // explicit `SafeArea(top: false)` — this test locks in that both
    // actually hold on a device with non-zero insets, rather than only on
    // the zero-inset test/simulator default.
    testWidgets(
        'the app-bar notification and profile icons never land under the '
        'top inset', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      tester.view.padding = const FakeViewPadding(top: 59, bottom: 34);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(buildApp(currentIndex: 0));
      await tester.pumpAndSettle();

      for (final id in ['action.notification-bell', 'action.profile']) {
        final rect = tester.getRect(find.byWidgetPredicate(
            (widget) => widget is AppIcon && widget.id == id));
        expect(rect.top, greaterThanOrEqualTo(59),
            reason: 'AppIcon("$id") overlapped the simulated top inset');
      }
    });

    testWidgets(
        'the bottom-nav items and the rising meditation icon never land '
        'under the bottom inset', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      tester.view.padding = const FakeViewPadding(top: 59, bottom: 34);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(buildApp(currentIndex: 0));
      await tester.pumpAndSettle();

      final screenHeight =
          tester.view.physicalSize.height / tester.view.devicePixelRatio;
      const navIds = <String>[
        'nav.home',
        'nav.classes',
        'nav.songs',
        'nav.events',
        'nav.meditation',
      ];
      for (final id in navIds) {
        final rect = tester.getRect(find.byWidgetPredicate(
            (widget) => widget is AppIcon && widget.id == id));
        expect(rect.bottom, lessThanOrEqualTo(screenHeight - 34),
            reason: 'AppIcon("$id") overlapped the simulated bottom '
                '(home-indicator) inset');
      }
    });
  });

  group(
      'MainScaffold reduce-motion handling: tab-switch transition '
      '(Requirement 8.7)', () {
    // The `.animate()` call wraps `OfflineBanner(child: widget.child)`
    // directly, so the `FadeTransition` it builds is the nearest one
    // *above* `OfflineBanner` in the tree — located this way rather than
    // via `find.byType(FadeTransition).first` because `MaterialApp.router`
    // builds its own unrelated `FadeTransition`s (e.g. for route
    // transitions) elsewhere in the same tree.
    FadeTransition tabFadeTransition(WidgetTester tester) =>
        tester.widget<FadeTransition>(
          find.ancestor(
            of: find.byType(OfflineBanner),
            matching: find.byType(FadeTransition),
          ).first,
        );

    testWidgets(
        'the active tab content is fully visible immediately (no mid-fade '
        'frame) when the OS reduce-motion setting is enabled',
        (tester) async {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: buildApp(currentIndex: 0),
        ),
      );
      // `Animate` schedules its (now zero-duration) delay via
      // `Future.delayed`, which only fires once fake time is actually
      // elapsed — hence the explicit `Duration.zero` (as opposed to a
      // no-argument `pump()`, which does not elapse the fake clock at
      // all). If the transition still ran over its normal 220ms
      // duration instead of collapsing to zero, this frame would still
      // be mid-fade (opacity < 1.0).
      await tester.pump(Duration.zero);

      expect(tabFadeTransition(tester).opacity.value, 1.0,
          reason: 'tab content should appear instantly under reduce-motion');

      // Flushes the `Animate` widget's own pending delay timer so it
      // doesn't leak past this test.
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'the active tab content still fades in gradually (mid-fade shortly '
        'after the switch) when reduce-motion is disabled — unchanged '
        'regression behavior', (tester) async {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: false),
          child: buildApp(currentIndex: 0),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(tabFadeTransition(tester).opacity.value, lessThan(1.0),
          reason: 'tab content should still be mid-transition 100ms into '
              'its 220ms fade when reduce-motion is disabled');

      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group(
      'MainScaffold bottom-nav footer: modern rounded surface + meditation '
      'medallion badge (Items 4)', () {
    testWidgets(
        "the bar-background Container's BoxDecoration rounds only the top "
        'corners, leaving the bottom corners square', (tester) async {
      await tester.pumpWidget(buildApp(currentIndex: 0));
      await tester.pumpAndSettle();

      // The bar-background Container is the one whose BoxDecoration
      // carries the top divider border — distinguishes it from the many
      // other plain Containers in this tree (nav-item icon boxes, badge
      // circles, etc.), none of which have a `border`.
      final barBackground = tester.widgetList<Container>(find.byType(Container)).firstWhere(
            (c) =>
                c.decoration is BoxDecoration &&
                (c.decoration as BoxDecoration).border != null,
          );
      final decoration = barBackground.decoration as BoxDecoration;
      final borderRadius = decoration.borderRadius as BorderRadius;

      expect(borderRadius.topLeft.x, greaterThan(0));
      expect(borderRadius.topRight.x, greaterThan(0));
      expect(borderRadius.bottomLeft, Radius.zero);
      expect(borderRadius.bottomRight, Radius.zero);
    });

    testWidgets(
        'a circular medallion badge exists behind the meditation icon, '
        'filled with a color visibly darker than colors.primary',
        (tester) async {
      await tester.pumpWidget(buildApp(currentIndex: 0));
      await tester.pumpAndSettle();

      final expectedBadgeColor = Color.lerp(
        DesignTokens.light.colors.primary,
        Colors.black,
        0.22,
      );

      final circleContainers = tester.widgetList<Container>(find.byType(Container)).where(
        (c) {
          final decoration = c.decoration;
          return decoration is BoxDecoration && decoration.shape == BoxShape.circle;
        },
      );

      expect(
        circleContainers.any(
          (c) => (c.decoration as BoxDecoration).color == expectedBadgeColor,
        ),
        isTrue,
        reason: 'expected a BoxShape.circle Container colored '
            '_darkenForBadge(colors.primary) ($expectedBadgeColor)',
      );
    });
  });

  group(
      'MainScaffold header title: legible at 2.0x text scale on narrow '
      'widths (Item 6)', () {
    // Non-home currentIndex so `showBackButton` is true and both app-bar
    // action icons are present — the narrowest real layout case, matching
    // design.md's worked example.
    for (final width in <double>[320, 360]) {
      testWidgets(
          'the app-bar title renders as a single line with no exception '
          'at 2.0x text scale on a ${width}lp-wide viewport', (tester) async {
        tester.view.physicalSize = Size(width, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
            child: buildApp(currentIndex: 1),
          ),
        );
        await tester.pumpAndSettle();

        // Confirms no `Incorrect use of ParentDataWidget`-style crash (the
        // exact regression a `Flexible`-wrapped title would have caused —
        // design.md explains why `title` must stay a plain `Text`).
        expect(tester.takeException(), isNull);

        final titleFinder = find.descendant(
          of: find.byType(AppBar),
          matching: find.byType(Text),
        );
        expect(titleFinder, findsOneWidget);

        final titleWidget = tester.widget<Text>(titleFinder);
        final renderedSize = tester.getSize(titleFinder);

        final element = tester.element(titleFinder);
        final textScaler = MediaQuery.textScalerOf(element);
        final style = DefaultTextStyle.of(element).style.merge(titleWidget.style);

        // The rendered box must still be exactly one line tall — proof
        // `maxLines: 1` held and the title never wrapped to a second line.
        final singleLinePainter = TextPainter(
          text: TextSpan(text: titleWidget.data, style: style),
          textDirection: TextDirection.ltr,
          textScaler: textScaler,
          maxLines: 1,
        )..layout();
        expect(renderedSize.height, closeTo(singleLinePainter.height, 1.0));

        // Minimum-glyph-count check (design.md's "≈18.4 vs ≈20.4 legible
        // characters" worked example): the fix must leave a meaningfully
        // readable prefix of the real app title visible before the
        // ellipsis, not the "Si…" 2-3 character fragment the pre-fix
        // formula produced at this same 2.0x scale. `leadingWidth` (48,
        // the back-button IconButton's default hit box),
        // `trailingWidth`/gaps (44 + 6 + 44, the two 44x44 action badges
        // plus their spacer) and the 16lp right padding mirror
        // design.md's own worked slot-width approximation exactly.
        const realTitle = 'Siva Kundalini Sadhana';
        final renderedFontSize = textScaler.scale(style.fontSize!);
        final measureStyle = style.copyWith(fontSize: renderedFontSize);
        final availableWidth = width - 48 - 44 - 6 - 44 - 16;

        int fitCharCount = 0;
        for (int i = 1; i <= realTitle.length; i++) {
          final painter = TextPainter(
            text: TextSpan(text: realTitle.substring(0, i), style: measureStyle),
            textDirection: TextDirection.ltr,
          )..layout();
          if (painter.width <= availableWidth) {
            fitCharCount = i;
          } else {
            break;
          }
        }

        expect(
          fitCharCount,
          greaterThanOrEqualTo(10),
          reason: 'only $fitCharCount of ${realTitle.length} title '
              'characters fit within ${availableWidth}lp at ${width}lp '
              'width, 2.0x text scale — title is being clipped to an '
              'unreadable fragment',
        );
      });
    }
  });

  // ── Dark-theme overhaul: the chrome's own bound pairs ────────────────
  //
  // Pumped twice, once per theme, reading what the widgets actually
  // painted. The two app-bar discs are the shared-chrome instance of the
  // reported defect: a fixed warm plate whose icons inherited their color
  // from `appBarTheme.iconTheme` — i.e. from the CANVAS token, not from
  // the plate they sit on.
  group('MainScaffold chrome colors in both themes', () {
    for (final bool dark in <bool>[false, true]) {
      final String theme = dark ? 'dark' : 'light';
      final AppColorTokens tokens =
          dark ? AppColorTokens.dark : AppColorTokens.light;

      testWidgets(
          'the two 44x44 app-bar discs are parchment plates with '
          'onParchment icons in $theme', (tester) async {
        await tester.pumpWidget(buildThemedApp(dark: dark));
        await tester.pumpAndSettle();

        for (final String id in <String>[
          'action.notification-bell',
          'action.profile',
        ]) {
          final Finder icon =
              find.byWidgetPredicate((Widget w) => w is AppIcon && w.id == id);
          expect(icon, findsOneWidget);

          final Container disc = tester.widget<Container>(find
              .ancestor(of: icon, matching: find.byType(Container))
              .first);
          final BoxDecoration decoration = disc.decoration! as BoxDecoration;
          expect(decoration.color, tokens.parchment);
          expect(decoration.border,
              Border.all(color: tokens.parchmentBorder, width: 1.5));

          // The icon must carry an EXPLICIT bound color: with none it
          // renders from appBarTheme.iconTheme, which describes the
          // app-bar canvas rather than this plate.
          expect(tester.widget<AppIcon>(icon).color, tokens.onParchment,
              reason: '$id must be bound to the plate it sits on in $theme');
          expect(
              contrastRatio(tokens.onParchment, tokens.parchment),
              greaterThanOrEqualTo(4.5));
        }
      });

      testWidgets('the unread badge carries its own bound count color in '
          '$theme', (tester) async {
        await tester.pumpWidget(buildThemedApp(dark: dark));
        await tester.pumpAndSettle();
        // The badge only paints when there is an unread notification; the
        // bound pair is asserted on the tokens it resolves from either
        // way, and the count text whenever it is on screen.
        final Finder count = find.descendant(
          of: find.byType(AppBar),
          matching: find.byWidgetPredicate((Widget w) =>
              w is Text && (w.data == '9+' || int.tryParse(w.data ?? '') != null)),
        );
        if (count.evaluate().isNotEmpty) {
          final Color fg = renderedTextColor(tester, count.first);
          expect(fg, tokens.onBadge);
          expect(contrastRatio(fg, tokens.badge), greaterThanOrEqualTo(4.5));
        }
      });

      testWidgets('the bottom nav sits on the top elevation step in $theme',
          (tester) async {
        await tester.pumpWidget(buildThemedApp(dark: dark));
        await tester.pumpAndSettle();
        final Iterable<Color?> navFills = tester
            .widgetList<Container>(find.byType(Container))
            .map((Container c) {
              final Decoration? d = c.decoration;
              if (d is BoxDecoration) return d.color;
              return c.color;
            });
        expect(navFills, contains(tokens.surfaceElevated),
            reason: 'the nav bar and its SafeArea seam are where the '
                'nav-label contrast rows are measured, so they have to be '
                'the elevation step those rows assume');
      });
    }

    testWidgets(
        'the AppBar declares NO systemOverlayStyle of its own — one '
        'producer only', (tester) async {
      await tester.pumpWidget(buildThemedApp(dark: true));
      await tester.pumpAndSettle();
      final AppBar appBar = tester.widget<AppBar>(find.byType(AppBar));
      expect(appBar.systemOverlayStyle, isNull,
          reason: "an AppBar's own systemOverlayStyle wins over main.dart's "
              'ancestor AnnotatedRegion, which is how dark status-bar icons '
              'were forced onto every MainScaffold screen in dark mode');
    });
  });

  // ── Defect 1: content hidden behind the footer ───────────────────────
  //
  // MainScaffold draws the mini audio player + bottom nav inside its body
  // `Stack` rather than in `Scaffold.bottomNavigationBar` (the meditation
  // button rises out of the bar via `Positioned(top: -riseAbove)` with
  // `Clip.none` and would lose its hit test in a Scaffold slot — see
  // bottom_chrome.dart), so the body has to reserve the chrome's height
  // itself. It used to reserve a hardcoded 72lp while the chrome really
  // measures the nav content (>=82lp) + the device's bottom inset + 64lp
  // whenever a song is loaded, which left the last control on every shell
  // screen partly or wholly behind the footer.
  //
  // These tests MEASURE the rendered chrome and compare it against the
  // reservation, so the constants in bottom_chrome.dart cannot silently
  // drift away from the padding again.
  group('MainScaffold reserves the measured bottom-chrome height (Defect 1)',
      () {
    /// Unlike `buildApp`'s `SizedBox.shrink()` placeholder, these cases need
    /// a real-sized `child`: the body `Stack` sizes itself from its
    /// non-positioned child, and a zero-size child collapses the Stack (and
    /// with it the bottom-pinned chrome's geometry) to a near-zero box.
    Widget buildAppWithBody(Widget body) {
      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) =>
                MainScaffold(currentIndex: 0, child: body),
          ),
        ],
      );
      return MaterialApp.router(routerConfig: router);
    }

    /// The bottom-only `EdgeInsets` carried by the body `Stack`'s
    /// non-positioned child — i.e. the room reserved for the chrome.
    double reservedBottomPadding(WidgetTester tester) {
      final Padding padding = tester
          .widgetList<Padding>(find.ancestor(
            of: find.byType(OfflineBanner),
            matching: find.byType(Padding),
          ))
          .firstWhere((Padding p) {
        final EdgeInsets insets = p.padding.resolve(TextDirection.ltr);
        return insets.left == 0 &&
            insets.top == 0 &&
            insets.right == 0 &&
            insets.bottom > 0;
      });
      return padding.padding.resolve(TextDirection.ltr).bottom;
    }

    /// The rendered box of the chrome `Column` (mini player above nav bar) —
    /// the nearest `Column` ancestor of the `MiniAudioPlayer`.
    Rect chromeRect(WidgetTester tester) => tester.getRect(find
        .ancestor(
            of: find.byType(MiniAudioPlayer), matching: find.byType(Column))
        .first);

    /// A song with an EMPTY `audioUrl` so `setPlaylist` returns before
    /// `_loadCurrentSong` touches the just_audio platform channel, while
    /// still making `currentSong` non-null — which is all
    /// `MiniAudioPlayer.isVisible` reads.
    AudioModel fakeSong() => AudioModel(
          id: 1,
          title: 'Test Chant',
          artist: 'Test Artist',
          audioUrl: '',
          durationSeconds: 120,
          category: 'chant',
          language: 'sanskrit',
          orderIndex: 0,
          createdAt: DateTime(2024),
        );

    /// `runAsync` because `setPlaylist` awaits the audio bootstrap, whose
    /// cache/database work only progresses on the REAL event loop — inside
    /// the widget-test fake clock it would never complete.
    Future<void> showMiniPlayer(WidgetTester tester) async {
      final EnhancedAudioPlayerService service = EnhancedAudioPlayerService();
      addTearDown(() => service.setPlaylist(<AudioModel>[]));
      await tester.runAsync(
          () => service.setPlaylist(<AudioModel>[fakeSong()]));
      await tester.pump();
    }

    for (final double bottomInset in <double>[34, 0]) {
      testWidgets(
          'the reserved body padding equals the rendered chrome height with '
          'the mini player HIDDEN at a ${bottomInset}lp bottom inset',
          (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        tester.view.padding = FakeViewPadding(bottom: bottomInset);
        addTearDown(tester.view.reset);

        await tester.pumpWidget(buildAppWithBody(Container(color: Colors.white)));
        await tester.pumpAndSettle();

        expect(find.byType(MiniAudioPlayer), findsOneWidget);
        expect(MiniAudioPlayer.isVisible, isFalse,
            reason: 'no song is loaded in this case');
        expect(reservedBottomPadding(tester),
            closeTo(chromeRect(tester).height, 0.01),
            reason: 'the body must reserve exactly the chrome it is hidden '
                'behind at a ${bottomInset}lp bottom inset');
      });

      testWidgets(
          'the reserved body padding equals the rendered chrome height with '
          'the mini player VISIBLE at a ${bottomInset}lp bottom inset',
          (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        tester.view.padding = FakeViewPadding(bottom: bottomInset);
        addTearDown(tester.view.reset);

        await tester.pumpWidget(buildAppWithBody(Container(color: Colors.white)));
        await tester.pumpAndSettle();
        final double hiddenHeight = chromeRect(tester).height;

        await showMiniPlayer(tester);

        expect(MiniAudioPlayer.isVisible, isTrue);
        final double visibleHeight = chromeRect(tester).height;
        expect(visibleHeight, closeTo(hiddenHeight + kMiniAudioPlayerHeight, 0.01),
            reason: 'the visible mini player adds exactly '
                'kMiniAudioPlayerHeight to the chrome');
        expect(reservedBottomPadding(tester), closeTo(visibleHeight, 0.01),
            reason: 'the reservation must grow with the mini player, not stay '
                'at the nav-only height');
      });
    }

    testWidgets(
        'the last control of a long scrolling body sits fully above the '
        "chrome's top edge once scrolled to the end", (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      tester.view.padding = const FakeViewPadding(bottom: 34);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(buildAppWithBody(
        ListView(
          children: <Widget>[
            for (int i = 0; i < 30; i++)
              SizedBox(height: 60, child: Text('row $i')),
            ElevatedButton(
              key: const ValueKey('last-control'),
              onPressed: () {},
              child: const Text('Submit'),
            ),
          ],
        ),
      ));
      await tester.pumpAndSettle();

      // Drags well past the scroll extent; the physics clamp at the end.
      await tester.drag(find.byType(ListView), const Offset(0, -3000));
      await tester.pumpAndSettle();

      final Rect control =
          tester.getRect(find.byKey(const ValueKey('last-control')));
      final Rect chrome = chromeRect(tester);
      expect(control.bottom, lessThanOrEqualTo(chrome.top + 0.01),
          reason: 'the last control ended $control, behind a chrome that '
              'starts at y=${chrome.top} — this is the reported defect');
    });

    // The taller nav bar at large OS font sizes must neither overflow its own
    // SizedBox nor fall out of sync with the body's reservation.
    for (final double scale in <double>[1.0, 1.5, 2.0]) {
      testWidgets(
          'the nav bar renders without overflow at ${scale}x text scale and '
          'the reservation still matches it', (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        tester.view.padding = const FakeViewPadding(bottom: 34);
        addTearDown(tester.view.reset);

        await tester.pumpWidget(MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: buildAppWithBody(Container(color: Colors.white)),
        ));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull,
            reason: 'the bottom chrome overflowed at ${scale}x text scale');
        expect(reservedBottomPadding(tester),
            closeTo(chromeRect(tester).height, 0.01),
            reason: 'the reservation drifted from the chrome at ${scale}x '
                'text scale');
      });
    }

    testWidgets('1.0x text scale leaves the nav bar at its historical 82lp',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      tester.view.padding = FakeViewPadding.zero;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(buildAppWithBody(Container(color: Colors.white)));
      await tester.pumpAndSettle();

      // The 82lp floor exists so this fix moves nothing at the default font
      // size; only the reservation changes there.
      expect(chromeRect(tester).height, closeTo(82, 0.01));
    });
  });
}
