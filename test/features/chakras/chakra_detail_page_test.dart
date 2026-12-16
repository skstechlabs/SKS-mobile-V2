// Widget test for the layout-overflow-text-scaling task (defect 2: text
// spilling out of its box when the OS font size is raised).
//
// `ChakraDetailPage` is the only one of the five slide pages with no test
// file at all, and it is also the one the repro measured as the worst
// per-slide offender outside Kundalini — so this file adds the same two
// things its siblings have: a width sweep across the supported phone
// (360–480lp) and tablet (600–1280lp) ranges, and a text-scale sweep that
// drags the `PageView` through every chakra instead of checking the first
// one only.
//
// See `main_scaffold_test.dart` for why the viewport is set via
// `tester.view.physicalSize`/`devicePixelRatio` rather than a wrapping
// ancestor `MediaQuery`, and `app_image_test.dart` for why the page's
// `CachedNetworkImage` hero needs the `path_provider`/`sqflite` mocking
// set up below.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:spiritual_app/features/chakras/chakra_detail_page.dart';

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

  Widget buildApp() => const MaterialApp(home: ChakraDetailPage());

  group(
      'ChakraDetailPage responsive layout: no overflow across the '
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
        await tester.pump(const Duration(seconds: 6));

        final Object? exception = tester.takeException();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 6));

        expect(exception, isNull,
            reason: 'ChakraDetailPage overflowed at ${width}lp width');
      });
    }
  });

  // ── Every slide, at every supported text scale ──────────────────────────
  //
  // `PageView.builder` builds just the visible page, so a single pump only
  // ever sees the first chakra. These cases drag the PageView once per
  // chakra and check for a rendering exception after each one.
  //
  // Exceptions are COLLECTED rather than asserted inline: an inline
  // `expect` aborts at the first bad slide and hides the rest, and the
  // point of this group is to name every slide that still overflows.
  group(
      'ChakraDetailPage drives every slide without overflow across the '
      'supported text-scale range (Requirements 7.3, 7.5, 12.1)', () {
    // One page per chakra — `chakra_detail_page.dart` builds `itemCount:
    // chakras.length`, "7 chakras only, no intro".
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

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 6));

        expect(overflowed, isEmpty,
            reason: 'ChakraDetailPage overflowed at ${scale}x text scale');
      });
    }
  });
}
