// Widget tests for task 25.1 ("Implement `AppImage` (.network/.asset/.svg)")
// of the ui-modernization-production-readiness spec, Image_Component.
//
// Covers:
//  - layout space is reserved via SizedBox/AspectRatio before the
//    underlying asset resolves, and stays constant across loading ->
//    loaded/fallback (Requirement 10.3).
//  - `.asset` renders via Image.asset.
//  - `.svg` disambiguates network vs. asset sources from the `source`
//    string itself (see app_image.dart's file-level comment for why).
//  - `.network`'s failure path falls back inline (via `AppImageFallback`,
//    task 25.2) without changing the reserved box size (Requirement 10.4).
//
// _Requirements: 10.1, 10.2, 10.3_
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:spiritual_app/core/widgets/app_image.dart';
import 'package:spiritual_app/core/widgets/app_image_fallback.dart';

Widget _wrap(Widget child) => MaterialApp(
      home: Scaffold(body: Center(child: child)),
    );

void main() {
  // `cached_network_image`'s cache manager asks `path_provider` for a
  // storage directory. The widget test binding has no real platform to
  // answer that channel call, so every test that exercises `.network`
  // (even one whose HTTP request the test binding itself fakes a response
  // for) needs this mocked, or it fails with a MissingPluginException
  // before the image pipeline ever gets to the HTTP response.
  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      pathProviderChannel,
      (call) async => Directory.systemTemp.path,
    );
    // `flutter_cache_manager` (used by SksCacheManager, which AppImage's
    // `.network` path reuses) persists cache metadata via `sqflite`. There
    // is no real platform plugin in a widget test, so point `sqflite` at
    // its pure-Dart/FFI implementation for the duration of this suite.
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  tearDownAll(() {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      pathProviderChannel,
      null,
    );
  });

  group('AppImage layout reservation (Requirement 10.3)', () {
    testWidgets(
        'reserves the configured width/height before the network image '
        'resolves, and keeps that size after it fails', (tester) async {
      // The fake HTTP response (and our ported retry/backoff `Future.delayed`
      // calls) only make progress against the real event loop, not the
      // widget-test frame clock, so this needs `runAsync` — see
      // `WidgetTester.runAsync`'s doc comment.
      await tester.runAsync(() async {
        await tester.pumpWidget(_wrap(const AppImage.network(
          'https://this-domain-does-not-exist-sks-app-test.invalid/missing.png',
          width: 120,
          height: 90,
        )));
        // First frame: the network request hasn't resolved yet.
        expect(tester.getSize(find.byType(AppImage)), const Size(120, 90));

        // The test binding fakes every HTTP request's response (returning a
        // non-200 status), which `CachedImage`'s ported retry logic treats
        // as a retryable error until `_maxRetries` is exhausted. Wait out
        // every retry delay (800 + 1600 + 2400ms) and land on the fallback.
        for (var i = 0; i < 12; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 900));
          await tester.pump();
        }

        expect(tester.getSize(find.byType(AppImage)), const Size(120, 90));
        expect(find.byType(AppImageFallback), findsOneWidget);
      });
    });

    testWidgets('reserves an AspectRatio box for .asset before it resolves',
        (tester) async {
      await tester.pumpWidget(_wrap(const SizedBox(
        width: 200,
        child: AppImage.asset(
          'assets/images/Guruji_logo.JPG',
          aspectRatio: 2.0,
        ),
      )));

      // No settle yet — this is the box reserved ahead of image resolution.
      final sizeBeforeSettle = tester.getSize(find.byType(AppImage));
      expect(sizeBeforeSettle, const Size(200, 100));

      await tester.pumpAndSettle();

      expect(tester.getSize(find.byType(AppImage)), const Size(200, 100));
    });
  });

  group('AppImage.errorBuilder (task 25.4 follow-up)', () {
    testWidgets(
        'renders the default AppImageFallback when errorBuilder is not '
        'supplied, for a missing asset (regression check for already-'
        'migrated call sites)', (tester) async {
      await tester.pumpWidget(_wrap(const AppImage.asset(
        'assets/images/does_not_exist_sks_app_test.png',
        width: 50,
        height: 50,
      )));
      await tester.pumpAndSettle();

      expect(find.byType(AppImageFallback), findsOneWidget);
    });

    testWidgets(
        'a supplied errorBuilder replaces the default AppImageFallback on '
        'a missing-asset failure', (tester) async {
      await tester.pumpWidget(_wrap(AppImage.asset(
        'assets/images/does_not_exist_sks_app_test.png',
        width: 50,
        height: 50,
        errorBuilder: (_) =>
            const Icon(Icons.warning, key: Key('custom-error')),
      )));
      await tester.pumpAndSettle();

      expect(find.byType(AppImageFallback), findsNothing);
      expect(find.byKey(const Key('custom-error')), findsOneWidget);
    });
  });

  group('AppImage.asset', () {
    testWidgets('renders via Image.asset', (tester) async {
      await tester.pumpWidget(_wrap(const AppImage.asset(
        'assets/images/Guruji_logo.JPG',
        width: 50,
        height: 50,
      )));
      await tester.pumpAndSettle();

      expect(find.byType(Image), findsOneWidget);
      expect(tester.getSize(find.byType(AppImage)), const Size(50, 50));
    });

    testWidgets(
        'renders AppImageFallback, keeping the reserved box size, for a '
        'missing asset (Requirement 10.4)', (tester) async {
      await tester.pumpWidget(_wrap(const AppImage.asset(
        'assets/images/does_not_exist_sks_app_test.png',
        width: 50,
        height: 50,
      )));
      await tester.pumpAndSettle();

      expect(find.byType(AppImageFallback), findsOneWidget);
      expect(tester.getSize(find.byType(AppImage)), const Size(50, 50));
    });
  });

  group('AppImage.svg source disambiguation', () {
    // These two check the disambiguation *rule* directly, via the exposed
    // `AppImage.isNetworkSource` helper, rather than pumping a full
    // `.svg` widget for an `http(s)://` source: `flutter_svg`'s loader
    // attempts to parse whatever bytes the test binding's faked HTTP
    // response returns as real SVG XML, which throws from inside a
    // `compute()` call in a way the test framework reports as an
    // uncaught error rather than routing to `errorBuilder` — a
    // `flutter_svg` test-environment quirk unrelated to the disambiguation
    // logic itself.
    test('an http(s) source is classified as a network source', () {
      expect(AppImage.isNetworkSource('https://example.com/icon.svg'), isTrue);
      expect(AppImage.isNetworkSource('http://example.com/icon.svg'), isTrue);
    });

    test('a non-URL source is classified as an asset source', () {
      expect(
        AppImage.isNetworkSource('assets/icons/does_not_exist.svg'),
        isFalse,
      );
    });

    testWidgets('a non-URL source routes through SvgPicture.asset',
        (tester) async {
      await tester.pumpWidget(_wrap(const AppImage.svg(
        'assets/icons/does_not_exist.svg',
        width: 24,
        height: 24,
      )));

      final picture = tester.widget<SvgPicture>(find.byType(SvgPicture));
      expect(picture.bytesLoader, isA<SvgAssetLoader>());
    });

    // "renders for an asset-based SVG if any exist in `assets/`" — this
    // project currently bundles no .svg assets (the disambiguation above
    // already covers the asset-routing branch without needing a real
    // file). If an .svg asset is added under assets/ in the future, this
    // confirms AppImage.svg actually renders it end to end.
    final existingSvgAssets = Directory('assets')
        .existsSync()
        ? Directory('assets')
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.toLowerCase().endsWith('.svg'))
            .toList()
        : <File>[];

    if (existingSvgAssets.isEmpty) {
      test(
          'skipped: no .svg assets exist under assets/ yet to exercise '
          'end-to-end asset rendering', () {}, skip: true);
    } else {
      for (final asset in existingSvgAssets) {
        testWidgets('renders the bundled asset ${asset.path}',
            (tester) async {
          await tester.pumpWidget(_wrap(AppImage.svg(
            asset.path,
            width: 24,
            height: 24,
          )));
          await tester.pumpAndSettle();

          expect(find.byType(SvgPicture), findsOneWidget);
          expect(find.byType(AppImageFallback), findsNothing);
        });
      }
    }
  });
}
