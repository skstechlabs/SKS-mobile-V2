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
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
// See `theme_preference_persistence_property_test.dart` for why this is
// imported under a prefix: `glados` re-exports `package:test`'s
// `test`/`group`/`setUp`/`tearDown`/`expect`, which collide with
// `flutter_test`'s leak-tracking-aware versions already used throughout
// this file. Only `glados`'s `Glados2`/`any` entry points are used below,
// under the `glados.` prefix.
import 'package:glados/glados.dart' as glados;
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

  // ──────────────────────────────────────────────────────────────────────
  // Bug condition exploration tests (ios-ringtone-wallpaper-fixes spec,
  // task 1 — "Write bug condition exploration tests (BEFORE any fix)").
  //
  // These sub-cases (1a–1d) encode design.md's Properties 1, 2, 3, 4 — the
  // EXPECTED (fixed) behavior — and are run here against the current
  // UNFIXED code. flutter_test's `WidgetTester` runs on the host OS, where
  // `Platform.isAndroid` is false, which is exactly the `!Platform
  // .isAndroid` branch the page takes for iOS — no separate platform stub
  // is required to exercise the iOS-shaped code path.
  //
  // Each sub-case is EXPECTED TO FAIL on the current unfixed code — the
  // failure is the counterexample confirming the corresponding bug exists
  // (see design.md's `isBugCondition`). Task 6.7/8.5 re-run these same
  // assertions against the fixed code, where they are expected to pass.
  //
  // _Requirements: 1.1, 1.2, 1.3, 1.4_
  group('Bug condition exploration (Task 1, Properties 1-4)', () {
    const ringtoneChannel = MethodChannel('app.sivakundalini.org/ringtone');
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    final List<String> invokedMethods = [];

    setUp(() {
      invokedMethods.clear();
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        ringtoneChannel,
        (call) async {
          invokedMethods.add(call.method);
          // Return permissive/neutral values so any call that does happen
          // to fire doesn't throw and derail the rest of the flow.
          return false;
        },
      );
    });
    tearDown(() {
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        ringtoneChannel,
        null,
      );
    });

    testWidgets(
        '1a: tapping SET on "Phone Ringtone" on iOS SHALL NOT show the '
        'generic "Only supported on Android" message (Property 1)',
        (tester) async {
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      // First "SET" in build order is the Phone Ringtone card (index 0).
      await tester.tap(find.text('SET').first);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(
        find.text('Only supported on Android'),
        findsNothing,
        reason: 'BUG CONFIRMED (1.1): iOS "Phone Ringtone" SET still shows '
            'the generic "Only supported on Android" snackbar instead of '
            'iOS-specific guidance.',
      );
    });

    testWidgets(
        '1b: tapping SET on "App Notification Sound" on iOS SHALL request '
        'iOS notification permission, not show the generic Android-only '
        'message (Property 2)', (tester) async {
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      // With the ringtone card rendering a non-"SET" info pill on this
      // platform (see task 6.5), "SET" now appears exactly once — on the
      // App Notification Sound card — scroll it into view first since it
      // can sit below the initial viewport.
      await tester.ensureVisible(find.text('SET').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('SET').first);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(
        find.text('Only supported on Android'),
        findsNothing,
        reason: 'BUG CONFIRMED (1.2): iOS "App Notification Sound" SET '
            'still shows the generic "Only supported on Android" snackbar.',
      );
      expect(
        invokedMethods,
        contains('checkNotificationPermission'),
        reason: 'BUG CONFIRMED (1.2): iOS "App Notification Sound" SET '
            'never calls checkNotificationPermission (or any channel '
            'method) — invoked methods were: $invokedMethods',
      );
    });

    testWidgets(
        '1c: loading the Ringtone page on iOS SHALL query real state for '
        '"App Notification Sound" (Property 3)', (tester) async {
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      expect(
        invokedMethods,
        contains('checkAppNotification'),
        reason: 'BUG CONFIRMED (1.3): _checkAllStates() short-circuits on '
            'iOS and never queries checkAppNotification — invoked methods '
            'were: $invokedMethods',
      );
    });

    testWidgets(
        '1d: the Ringtone page SHALL NOT render a redundant AppBar refresh '
        'icon (Property 4)', (tester) async {
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      final appBar = tester.widget<AppBar>(find.byType(AppBar));
      final hasRefreshIcon = (appBar.actions ?? []).any((action) =>
          action is IconButton && action.icon is Icon &&
          (action.icon as Icon).icon == Icons.refresh);

      expect(
        hasRefreshIcon,
        isFalse,
        reason: 'BUG CONFIRMED (1.4): the AppBar still renders a redundant '
            'Icons.refresh IconButton action, duplicating the existing '
            'resume-based lifecycle refresh.',
      );
    });
  });

  // ──────────────────────────────────────────────────────────────────────
  // iOS ringtone-page behavior coverage (ios-ringtone-wallpaper-fixes spec,
  // task 6.9 — "Update/extend test/features/settings/
  // ringtone_settings_page_test.dart"). Runs against the FIXED code (post
  // task 6.1-6.6) and asserts more precise channel-invocation behavior
  // than the Task-1 bug-condition sub-cases (1a-1d) above:
  //   - 1a only asserts the generic Android-only snackbar is absent when
  //     tapping the Phone Ringtone card's control on iOS; it never asserts
  //     the channel itself goes untouched. The first test below replaces
  //     that with a direct "the channel receives zero new invocations"
  //     assertion.
  //   - 1b asserts `checkNotificationPermission` is invoked and the
  //     generic snackbar is absent; it does not assert the *ordering*
  //     relative to `setAppNotification`. The second test below mocks
  //     permission as DENIED (see that test's own comment for why the
  //     granted path can't be exercised from this host) and asserts
  //     `checkNotificationPermission` is invoked while `setAppNotification`
  //     is never reached — i.e. `setAppNotification` only ever follows
  //     `checkNotificationPermission`, never precedes or replaces it.
  //   - 1c asserts `checkAppNotification` is invoked on page load; it does
  //     not assert the complementary negative — that `checkRingtone` is
  //     never invoked on this (non-Android) host. The first test below
  //     adds that precise negative assertion alongside the positive one.
  //   - 1d already asserts no `Icons.refresh` `IconButton` exists in the
  //     AppBar's `actions`, which is exactly this task's AppBar
  //     requirement — intentionally NOT duplicated here to avoid two
  //     tests asserting the identical thing.
  //
  // _Requirements: 2.1, 2.2, 2.3, 2.4_
  group('iOS ringtone-page behavior coverage (Task 6.9)', () {
    const ringtoneChannel = MethodChannel('app.sivakundalini.org/ringtone');
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    final List<String> invokedMethods = [];

    // Default mock: every method reports "not set"/"denied"/"no-op" —
    // `checkAppNotification` returns `false` so the App Notification
    // Sound card renders its "SET" pill (rather than "ON") on page load,
    // matching the state tests below rely on. Individual tests may
    // reassign this to vary the response for a specific method.
    Future<Object?> Function(MethodCall call) handler = (call) async => false;

    setUp(() {
      invokedMethods.clear();
      handler = (call) async => false;
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        ringtoneChannel,
        (call) async {
          invokedMethods.add(call.method);
          return handler(call);
        },
      );
    });
    tearDown(() {
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        ringtoneChannel,
        null,
      );
    });

    testWidgets(
        '_checkAllStates() queries checkAppNotification on both platforms '
        'but checkRingtone only on Android — and tapping the Phone '
        "Ringtone card's N/A pill (_set('ringtone')) on iOS adds NO new "
        'channel invocations at all', (tester) async {
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      expect(invokedMethods, contains('checkAppNotification'),
          reason: '_checkAllStates() should query checkAppNotification on '
              'every platform, including this non-Android host — invoked '
              'methods were: $invokedMethods');
      expect(invokedMethods, isNot(contains('checkRingtone')),
          reason: '_checkAllStates() should only query checkRingtone on '
              'Android, never on this non-Android host — invoked methods '
              'were: $invokedMethods');

      final afterLoad = List<String>.from(invokedMethods);

      // On this iOS-shaped host the Phone Ringtone card renders its
      // neutral "N/A" info pill instead of "SET" (see
      // `_buildCardContent`'s `isAvailableOnPlatform` branch) — tapping it
      // still calls `_set('ringtone')` under the hood.
      await tester.tap(find.text('N/A'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(
        invokedMethods,
        equals(afterLoad),
        reason: "_set('ringtone') on iOS must never invoke the "
            'app.sivakundalini.org/ringtone channel at all — the iOS guidance '
            'dialog is shown entirely locally, with no native call. '
            'Invoked methods were: $invokedMethods',
      );
      // Confirms the tap actually reached `_set('ringtone')` (and took
      // the guidance-dialog branch), rather than the pill silently doing
      // nothing.
      expect(find.text('Not Available on iOS'), findsOneWidget);
    });

    testWidgets(
        "_set('appNotification') on iOS invokes checkNotificationPermission "
        'BEFORE setAppNotification can ever be reached — with permission '
        'denied, checkNotificationPermission is invoked and '
        'setAppNotification is never invoked at all',
        (tester) async {
      // Permission-GRANTED is not exercisable from this test host: once
      // granted, `_executeSet` would copy the bundled asset via
      // `_copyAsset()` -> `path_provider`'s `getExternalStorageDirectory
      // ()`, which throws `UnsupportedError('Functionality only available
      // on Android')` synchronously for any non-Android `Platform`
      // (`path_provider_platform_interface`'s
      // `MethodChannelPathProvider.getExternalStoragePath()`) — this host
      // is never Android, so that throw happens regardless of how the
      // `app.sivakundalini.org/ringtone` channel itself is mocked, before
      // `setAppNotification` could ever be invoked. The DENIED path below
      // is unaffected by that and still proves the required ordering:
      // `setAppNotification` must never appear in the invocation log
      // unless `checkNotificationPermission` already does, and here it
      // provably never appears at all.
      handler = (call) async => false; // checkNotificationPermission denied

      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      // The Phone Ringtone card shows "N/A" (not "SET") on this host, so
      // the only "SET" pill belongs to the App Notification Sound card.
      await tester.ensureVisible(find.text('SET').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('SET').first);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(
        invokedMethods,
        contains('checkNotificationPermission'),
        reason: 'checkNotificationPermission was never invoked — invoked '
            'methods were: $invokedMethods',
      );
      expect(
        invokedMethods,
        isNot(contains('setAppNotification')),
        reason: 'setAppNotification must never be invoked while '
            'permission is denied — invoked methods were: $invokedMethods',
      );
      // Confirms the permission-denied branch was actually reached.
      expect(find.text('Permission Required'), findsOneWidget);
    });
  });

  // ──────────────────────────────────────────────────────────────────────
  // Preservation property tests (ios-ringtone-wallpaper-fixes spec,
  // task 2 — "Write preservation property tests (BEFORE implementing
  // fix)"). Sub-cases 2a and 2c, encoding design.md's Properties 7 and 8.
  //
  // IMPORTANT CONSTRAINT, observed before writing any assertion below:
  // `_set`/`_disable`/`_checkAllStates` all gate every Android-only
  // channel call behind `if (!Platform.isAndroid)` (`dart:io`'s
  // `Platform`, not a test-overridable seam). Under `flutter_test`,
  // `Platform.isAndroid` is always `false` on this host — the exact fact
  // the task-1 tests above rely on to exercise the iOS-shaped branch — so
  // there is no way to *run* the widget under test and observe the
  // Android-only `methodMap`s inside `_executeSet`/`_disable`, or the
  // method names `_checkAllStates` invokes, without changing the source
  // under test (out of scope for this exploration step). Sub-case 2a
  // therefore pins today's exact Android channel method names and
  // argument-map shape by reading the page's own source text — the same
  // "pin exact current behavior" approach `home_page_test.dart` already
  // uses for its asset-reference regression check — rather than by
  // exercising the (unreachable-from-here) runtime branch. Sub-case 2c has
  // no such constraint (`_togglePreview()` has no platform branch at all)
  // and is verified dynamically below.
  group('Preservation (Task 2, Property 7 — sub-case 2a): Android '
      'ringtone/notification channel calls unchanged', () {
    late String pageSource;

    setUpAll(() {
      pageSource = File(
        'lib/features/settings/ringtone_settings_page.dart',
      ).readAsStringSync();
    });

    test(
        '_executeSet still maps "ringtone"/"appNotification" to '
        'setRingtone/setAppNotification', () {
      expect(pageSource, contains("'ringtone': 'setRingtone',"));
      expect(pageSource, contains("'appNotification': 'setAppNotification',"));
    });

    test(
        '_disable still maps "ringtone"/"appNotification" to '
        'resetRingtone/resetAppNotification', () {
      expect(pageSource, contains("'ringtone': 'resetRingtone',"));
      expect(
          pageSource, contains("'appNotification': 'resetAppNotification',"));
    });

    test(
        '_checkAllStates still queries checkRingtone and '
        'checkAppNotification by the same method names', () {
      expect(pageSource, contains("invokeMethod<bool>('checkRingtone')"));
      expect(
          pageSource, contains(".invokeMethod<bool>('checkAppNotification')"));
    });

    test(
        '_executeSet still sends the same {path, title} argument-map shape',
        () {
      expect(pageSource, contains("'path': file.path,"));
      expect(pageSource, contains("'title': 'Sivoham',"));
    });

    test(
        'the WRITE_SETTINGS permission pre-check is still skipped only for '
        '"appNotification" (ringtone still requires it), in both _set and '
        '_disable', () {
      final occurrences =
          RegExp(r"type != 'appNotification'").allMatches(pageSource).length;
      expect(occurrences, 2,
          reason: '_set and _disable should each gate the checkPermission '
              'pre-check behind exactly this condition today — found '
              '$occurrences occurrence(s) instead');
    });

    // Property-based test: `_set(type)`'s Android-only decision between
    // "show the permission dialog" and "call _executeSet immediately" is
    // fully determined by (type, permissionGranted) today — only
    // "ringtone" ever requires the WRITE_SETTINGS pre-check, and whichever
    // branch is eventually taken, the native method invoked is always the
    // one pinned above for that `type`, regardless of `permissionGranted`.
    // `_AndroidSetAction.expectedFor` below is a pure reference model of
    // that decision; the fixed `test()`s above independently confirm the
    // real source text still matches the method names/guard this model
    // assumes, so the model stays grounded in the actual file rather than
    // just this test's own assumptions.
    glados.Glados2<String, bool>(
      glados.any.choose(const ['ringtone', 'appNotification']),
      glados.any.bool,
    ).test(
      'the Android set-action (dialog vs. immediate execute) and eventual '
      'native method name depend on (type, permissionGranted) exactly as '
      "today's _set() implements, for any generated pair (Property 7)",
      (type, permissionGranted) {
        final action = _AndroidSetAction.expectedFor(type, permissionGranted);
        final expectedMethod =
            type == 'ringtone' ? 'setRingtone' : 'setAppNotification';

        // "appNotification" never requires the permission pre-check, so it
        // always executes immediately regardless of permissionGranted.
        if (type == 'appNotification') {
          expect(action, _AndroidSetAction.executeSetImmediately);
        } else {
          // "ringtone" requires it: granted -> immediate; denied -> dialog
          // first (then a resume-retry eventually reaches the same
          // method).
          expect(
            action,
            permissionGranted
                ? _AndroidSetAction.executeSetImmediately
                : _AndroidSetAction.showPermissionDialogFirst,
          );
        }

        // Whichever path is taken, the native method name that will
        // eventually be invoked (pinned in the fixed tests above) is
        // determined by `type` alone.
        expect(pageSource, contains("'$type': '$expectedMethod',"));
      },
    );
  });

  group('Preservation (Task 2, Property 8 — sub-case 2c): Play/Stop '
      'Preview state transitions unchanged across platforms', () {
    late String pageSource;
    setUpAll(() {
      pageSource = File(
        'lib/features/settings/ringtone_settings_page.dart',
      ).readAsStringSync();
    });

    test(
        '_togglePreview contains no Platform.isAndroid branch — identical '
        'on both platforms by construction, confirmed on unfixed code', () {
      final start = pageSource.indexOf('Future<void> _togglePreview()');
      final end = pageSource.indexOf('Future<File> _copyAsset()');
      expect(start, greaterThanOrEqualTo(0));
      expect(end, greaterThan(start));
      final togglePreviewBody = pageSource.substring(start, end);
      expect(togglePreviewBody.contains('Platform.'), isFalse,
          reason: '_togglePreview should remain platform-agnostic so '
              'Preview behaves identically on Android and iOS');
    });

    testWidgets(
        'tapping the preview button immediately flips the icon from '
        'play_arrow to stop, with no exception, identically regardless of '
        'platform (observed on unfixed code)', (tester) async {
      // The button's label comes from `context.tr('play_preview')`/
      // `context.tr('stop_preview')`, which — since `LocalizationService`
      // is never explicitly initialized in this widget test — falls back
      // to returning the raw translation KEY (`'play_preview'`), not the
      // English sentence. The button's `Icons.play_arrow`/`Icons.stop`
      // icon has no such dependency, so this test keys off that instead.
      //
      // Observed on unfixed code: under `flutter_test`, `just_audio` has
      // no native platform implementation to respond to `setAudioSource`,
      // and that call never resolves or throws within this test's time
      // budget — `_togglePreview()`'s own `await` simply stays pending
      // forever. What *is* immediate and deterministic (and is what this
      // test pins) is the synchronous `setState(() => _isPlaying = true)`
      // that runs before that await — the icon flips right away, with no
      // Platform branch involved, so this is identical on both platforms.
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.play_arrow), findsOneWidget);
      expect(find.byIcon(Icons.stop), findsNothing);

      await tester.tap(find.byIcon(Icons.play_arrow));
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.byIcon(Icons.stop), findsOneWidget);
      expect(find.byIcon(Icons.play_arrow), findsNothing);
    });
  });
}

/// Pure reference model of `_set(type)`'s Android-only decision logic as it
/// exists today in `ringtone_settings_page.dart` (see the fixed source-text
/// tests above, which confirm the real source still matches the method
/// names/guard this model assumes): "appNotification" always skips the
/// WRITE_SETTINGS permission pre-check; "ringtone" always requires it.
enum _AndroidSetAction {
  executeSetImmediately,
  showPermissionDialogFirst;

  static _AndroidSetAction expectedFor(String type, bool permissionGranted) {
    final needsPermissionPreCheck = type != 'appNotification';
    if (needsPermissionPreCheck && !permissionGranted) {
      return _AndroidSetAction.showPermissionDialogFirst;
    }
    return _AndroidSetAction.executeSetImmediately;
  }
}
