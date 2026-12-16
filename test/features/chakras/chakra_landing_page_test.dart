// Widget test for task 30.1 ("Audit and fix clipped/overlapping elements")
// of the ui-modernization-production-readiness spec, Phase 5 task group 30
// ("Fix responsive layout issues").
//
// `ChakraLandingPage` has no pre-existing dedicated widget test, so this
// file adds the minimal smoke coverage task 30.1 needs: pump the screen's
// first (cover) slide at every width across the supported phone
// (360–480lp) and tablet (600–1280lp) ranges and confirm no `RenderFlex`
// overflow/clip exception occurs.
//
// See `main_scaffold_test.dart` for why the viewport width is set via
// `tester.view.physicalSize`/`devicePixelRatio` rather than a wrapping
// ancestor `MediaQuery`, and `app_image_test.dart` for why `.network`
// images (used throughout every slide via `AppImage.network`) need the
// `path_provider`/`sqflite` mocking set up below.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:spiritual_app/main.dart' show themeManager;
import 'package:spiritual_app/features/chakras/chakra_landing_page.dart';

void main() {
  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      pathProviderChannel,
      (call) async => Directory.systemTemp.path,
    );
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  tearDownAll(() {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      pathProviderChannel,
      null,
    );
  });

  Widget buildApp() => const MaterialApp(home: ChakraLandingPage());

  /// The same screen under an explicit palette, for the seal
  /// assertion below. `darkTheme` is deliberately left unset: with a
  /// single `theme`, `MaterialApp` uses it for either platform
  /// brightness, so the palette under test is unambiguous.
  Widget buildThemedApp(ThemeData theme) =>
      MaterialApp(theme: theme, home: const ChakraLandingPage());

  /// Every color the screen EXPLICITLY paints, in deterministic tree order:
  /// `Container`/`DecoratedBox` fills, gradient stops, border colors,
  /// non-null `Icon` tints, and the non-null half of every `Text` style.
  ///
  /// Colors a widget merely INHERITS (a bare `Text` picking up the ambient
  /// `DefaultTextStyle`, an `Icon` with `color: null` picking up
  /// `IconTheme`, the `Scaffold`'s own canvas behind the screen's fixed
  /// backdrop) are deliberately excluded: the seal is a claim about what
  /// this screen paints, not about the `ThemeData` wrapped around it.
  List<String> paintedColors(WidgetTester tester) {
    final painted = <String>[];
    void add(String slot, Color? color) {
      if (color != null) painted.add('$slot=${color.toARGB32()}');
    }

    for (final Widget widget in tester.allWidgets) {
      Decoration? decoration;
      if (widget is Container) {
        decoration = widget.decoration;
        add('container', widget.color);
      } else if (widget is DecoratedBox) {
        decoration = widget.decoration;
      } else if (widget is Icon) {
        add('icon', widget.color);
      } else if (widget is Text) {
        add('text', widget.style?.color);
      }
      if (decoration is BoxDecoration) {
        add('fill', decoration.color);
        final Gradient? gradient = decoration.gradient;
        if (gradient != null) {
          for (final Color stop in gradient.colors) {
            add('gradient', stop);
          }
        }
        final BoxBorder? border = decoration.border;
        if (border is Border) add('border', border.top.color);
      }
    }
    return painted;
  }

  Future<List<String>> paintedUnder(
    WidgetTester tester,
    ThemeData theme,
  ) async {
    await tester.pumpWidget(buildThemedApp(theme));
    await tester.pump(const Duration(seconds: 6));
    final List<String> painted = paintedColors(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    return painted;
  }

  group(
      'ChakraLandingPage responsive layout: no overflow across the '
      'supported width ranges (Requirement 12.1)', () {
    // 360/390/480lp cover the supported phone range, 600/900/1280lp cover
    // the supported tablet range.
    for (final width in <double>[360, 390, 480, 600, 900, 1280]) {
      testWidgets('renders with no overflow at ${width}lp width',
          (tester) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(buildApp());
        // The cover slide drives a repeating (`repeat(reverse: true)`)
        // bounce/pulse `AnimationController`, so `pumpAndSettle` would
        // never settle. It also schedules a bare 5-second
        // `Future.delayed` (dismissing the swipe hint) that is never
        // cancelled on dispose — advancing the fake clock past that mark
        // in one `pump` flushes it before this test ends, avoiding
        // flutter_test's "pending timer after dispose" failure.
        await tester.pump(const Duration(seconds: 6));

        expect(tester.takeException(), isNull,
            reason: 'ChakraLandingPage overflowed at ${width}lp width');

        // Unmount so dispose() (and its AnimationControllers/
        // PageController) runs before the next iteration.
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  });

  group(
      'ChakraLandingPage keeps interactive controls clear of system UI '
      'insets (Requirement 12.2)', () {
    // Simulates an iPhone-14-Pro-class device: a ~59lp Dynamic-Island/
    // notch inset at the top and a ~34lp home-indicator inset at the
    // bottom. `devicePixelRatio` is kept at 1.0 so the `FakeViewPadding`
    // values below (which `tester.view` treats as physical pixels) read
    // directly as logical pixels, matching the Rects `tester.getRect`
    // returns.
    testWidgets(
        'the back button and slide-counter badge never land under the '
        'top inset', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      tester.view.padding = const FakeViewPadding(top: 59, bottom: 34);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(buildApp());
      await tester.pump(const Duration(seconds: 6));

      final backButtonRect = tester.getRect(find.byIcon(Icons.arrow_back));
      expect(backButtonRect.top, greaterThanOrEqualTo(59),
          reason: 'back button overlapped the simulated top inset');

      final counterBadgeRect = tester.getRect(find.textContaining('/ 7'));
      expect(counterBadgeRect.top, greaterThanOrEqualTo(59),
          reason: 'slide-counter badge overlapped the simulated top inset');

      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets(
        'the dot-nav "next slide" tap target never lands under the '
        'bottom inset', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      tester.view.padding = const FakeViewPadding(top: 59, bottom: 34);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(buildApp());
      await tester.pump(const Duration(seconds: 6));

      final nextButtonRect = tester.getRect(find
          .ancestor(
            of: find.byIcon(Icons.arrow_forward_ios),
            matching: find.byType(GestureDetector),
          )
          .first);
      final screenHeight =
          tester.view.physicalSize.height / tester.view.devicePixelRatio;
      expect(nextButtonRect.bottom, lessThanOrEqualTo(screenHeight - 34),
          reason: 'dot-nav "next slide" tap target overlapped the '
              'simulated bottom (home-indicator) inset');

      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group(
      'ChakraLandingPage re-lays out on landscape rotation without '
      'overlap or clipping (Requirement 12.6)', () {
    testWidgets(
        'rotating to landscape on the explore slide re-lays out '
        'immediately and keeps the CTA button reachable and fully '
        'on-screen (no silent clipping)', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(buildApp());
      await tester.pump(const Duration(seconds: 6));

      // Advance from the cover slide (page 0) to the explore slide
      // (page 6, the last of the 7 slides) by dragging the `PageView`.
      // `PageScrollPhysics` snaps each drag's release to the nearest
      // page via its own ballistic simulation rather than landing on
      // a whole page per drag, so this repeats (bounded by a guard)
      // until the controller reports the target page instead of
      // assuming a fixed number of drags. The repeating bounce/pulse
      // `AnimationController`s rule out `pumpAndSettle` here, same as
      // the groups above, so each drag is followed by a fixed-duration
      // `pump` long enough for that one snap to finish.
      final controller =
          tester.widget<PageView>(find.byType(PageView)).controller!;
      var guard = 0;
      while (controller.page! < 6 - 0.01 && guard < 10) {
        await tester.drag(find.byType(PageView), const Offset(-500, 0));
        await tester.pump(const Duration(milliseconds: 500));
        guard++;
      }
      expect(tester.takeException(), isNull,
          reason: 'navigating to the explore slide overflowed/threw in '
              'portrait');
      expect(controller.page, 6.0,
          reason: 'did not land on the explore slide (page 6)');
      expect(find.byIcon(Icons.explore_outlined), findsOneWidget,
          reason: 'did not land on the explore slide');

      // Rotate — a real device rotation swaps the reported width/height.
      // A single `pump()` with no extra elapsed time proves the re-layout
      // is applied in that very frame, far inside the 300ms budget,
      // because a `MediaQuery` size change triggers a synchronous
      // rebuild/relayout rather than an animated one.
      tester.view.physicalSize = const Size(844, 390);
      await tester.pump();

      expect(tester.takeException(), isNull,
          reason: 'ChakraLandingPage threw while re-laying out the '
              'explore slide after rotating to landscape');

      final landscapeWidth =
          tester.view.physicalSize.width / tester.view.devicePixelRatio;
      expect(tester.getSize(find.byType(Scaffold)).width, landscapeWidth,
          reason: 'Scaffold did not re-layout to the rotated width '
              'within the same frame');

      // Before the fix, this content (title + rainbow strip + 7-chip
      // Wrap + CTA button) sat in a `Positioned(bottom: 100, ...)` that
      // shrink-wrapped to the Column's natural (portrait-sized) height,
      // so on the shorter landscape viewport its top portion (starting
      // with the ornamental rule immediately below) was pushed above
      // y=0 and silently clipped by the Stack — permanently, since
      // nothing there was scrollable. It is now the child of a
      // `SingleChildScrollView`, so dragging it must actually move it
      // (proving it is reachable) and bring its top edge fully within
      // the rotated viewport (proving nothing is left clipped).
      final contentFinder = find.byKey(const ValueKey('chakraExploreContent'));
      final rectBeforeDrag = tester.getRect(contentFinder);
      await tester.drag(contentFinder, const Offset(0, 1000));
      await tester.pump();
      final contentRect = tester.getRect(contentFinder);

      expect(contentRect.top, isNot(rectBeforeDrag.top),
          reason: 'explore slide content did not move at all when '
              'dragged — it is not inside a scrollable, so any part '
              'clipped by the rotated viewport is permanently '
              'unreachable');
      expect(contentRect.top, greaterThanOrEqualTo(-1),
          reason: 'explore slide content (title/ornamental rule) was '
              'still clipped above the top of the rotated landscape '
              'viewport even after scrolling toward it');

      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  // ── The seal, expressed as a widget test ────────────────────────────────
  //
  // `ChakraLandingPage` is one of the seven sealed fixed-palette screens
  // (design.md > "Intentionally fixed"): a fixed backdrop under full-bleed
  // photography, deliberately theme-independent. `theme_token_scan.dart`'s
  // rule 6 asserts that from the SOURCE side (no theme read in the file);
  // this asserts it from the RENDERED side, which is the half a source scan
  // cannot see.
  group('ChakraLandingPage is sealed: identical pixels in both palettes', () {
    testWidgets('paints the same colors under themeManager.light and .dark',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final List<String> light = await paintedUnder(tester, themeManager.light);
      final List<String> dark = await paintedUnder(tester, themeManager.dark);

      expect(light, isNotEmpty,
          reason: 'the fixture painted nothing, so the comparison below '
              'would pass vacuously');
      expect(dark, light,
          reason: 'a sealed screen must render identically in both '
              'palettes — a color that moved means one half of '
              'a fixed pair started following the theme while the other '
              'half did not, which is the reported defect.');
    });
  });

  // ── Every slide, at every supported text scale ──────────────────────────
  //
  // Everything above pumps the COVER slide only. `PageView.builder` builds
  // just the visible page, so no amount of resizing or rescaling a cover
  // pump can see slide 4's layout — which is how the 250px overflow at
  // `kundalini_science_page.dart:787` survived task 30.1 on the sibling
  // screen. These cases drag the PageView once per slide and check for a
  // rendering exception after each one.
  //
  // Exceptions are COLLECTED rather than asserted inline: an inline
  // `expect` aborts at the first bad slide and hides the rest, and the
  // point of this group is to name every slide that still overflows.
  group(
      'ChakraLandingPage drives every slide without overflow across the '
      'supported text-scale range (Requirements 7.3, 7.5, 12.1)', () {
    // Mirrors `_ChakraLandingPageState._totalSlides`, which is private.
    const int totalSlides = 7;

    for (final double scale in <double>[1.0, 1.5, 2.0]) {
      testWidgets(
          'every slide renders with no overflow at ${scale}x text scale',
          (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: buildApp(),
          ),
        );
        // Flushes the page's un-cancelled 5-second swipe-hint
        // `Future.delayed`, as the width group above does.
        await tester.pump(const Duration(seconds: 6));

        final List<String> overflowed = <String>[];
        void check(int slide) {
          final Object? exception = tester.takeException();
          if (exception != null) overflowed.add('slide $slide: $exception');
        }

        check(0);
        for (int slide = 1; slide < totalSlides; slide++) {
          await tester.drag(
              find.byType(PageView).first, const Offset(-400, 0));
          await tester.pump(const Duration(seconds: 1));
          check(slide);
        }

        // Unmount before asserting so a failing case still disposes the
        // page's animation controllers and pending futures.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 6));

        expect(overflowed, isEmpty,
            reason: 'ChakraLandingPage overflowed at ${scale}x text scale');
      });
    }
  });
}
