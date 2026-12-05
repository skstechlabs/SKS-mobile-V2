// Widget test for task 30.1 ("Audit and fix clipped/overlapping elements")
// of the ui-modernization-production-readiness spec, Phase 5 task group 30
// ("Fix responsive layout issues").
//
// `KundaliniSciencePage` has no pre-existing dedicated widget test, so
// this file adds the minimal smoke coverage task 30.1 needs: pump the
// screen's first (cover) slide at every width across the supported phone
// (360–480lp) and tablet (600–1280lp) ranges and confirm no `RenderFlex`
// overflow/clip exception occurs.
//
// See `main_scaffold_test.dart` for why the viewport width is set via
// `tester.view.physicalSize`/`devicePixelRatio`, `app_image_test.dart` for
// why `.network` images (used throughout every slide via
// `AppImage.network`) need the `path_provider`/`sqflite` mocking set up
// below, and `chakra_landing_page_test.dart` for why a single long `pump`
// (rather than a short bounded-pump loop) is used to flush this page's own
// un-cancelled 5-second swipe-hint `Future.delayed`.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:spiritual_app/features/kundalini_science/kundalini_science_page.dart';

void main() {
  const pathProviderChannel =
      MethodChannel('plugins.flutter.io/path_provider');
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

  Widget buildApp() => const MaterialApp(home: KundaliniSciencePage());

  group(
      'KundaliniSciencePage responsive layout: no overflow across the '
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

        expect(tester.takeException(), isNull,
            reason: 'KundaliniSciencePage overflowed at ${width}lp width');

        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  });

  group(
      'KundaliniSciencePage keeps interactive controls clear of system UI '
      'insets (Requirement 12.2)', () {
    // Simulates an iPhone-14-Pro-class device: a ~59lp Dynamic-Island/
    // notch inset at the top and a ~34lp home-indicator inset at the
    // bottom. `devicePixelRatio` is kept at 1.0 so the `FakeViewPadding`
    // values below (which `tester.view` treats as physical pixels) read
    // directly as logical pixels, matching the Rects `tester.getRect`
    // returns.
    testWidgets('the back button never lands under the top inset',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      tester.view.padding = const FakeViewPadding(top: 59, bottom: 34);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(buildApp());
      await tester.pump(const Duration(seconds: 6));

      final backButtonRect = tester.getRect(find.byIcon(Icons.arrow_back));
      expect(backButtonRect.top, greaterThanOrEqualTo(59),
          reason: 'back button overlapped the simulated top inset');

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
}
