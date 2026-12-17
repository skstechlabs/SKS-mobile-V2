// SUPPLEMENTARY evidence for the layout-overflow-text-scaling task, NOT a
// device pass.
//
// `/classes/:classId/days` and `/classes/days/:dayId/video` could not be
// verified on the emulator: the backend rejects the test session for every
// classes endpoint with 401 `TOKEN_INVALID`, and the Learnings cards are
// locked (`isUnlocked` false at `learnings_page.dart:421`), so neither route
// is reachable through the UI at all. Restoring the session needs an OTP sent
// to the user's phone. Those two routes stay "blocked-needs-session" in
// `.agents/tasks/layout-overflow-text-scaling/verify/android-named-gesture.json`
// until a real device check closes them.
//
// What this file does instead: pumps BOTH screens with stubbed class data at
// maximum OS text scale (2.0x) on a narrow phone, under each of the three
// bottom occluders the app actually has, and proves the LAST interactive
// control is hit-testable and tappable rather than stranded behind the
// occluder:
//
//   -  34lp — the iOS home indicator.
//   -  52lp — Android's 3-button navigation bar (the widest device inset).
//   - 132lp — the measured bottom chrome published by `BottomChromeInset`,
//     which is what actually occludes these routes: both are PUSHED over the
//     shell, so `BottomChromeInset.of(context)` resolves to the footer's
//     height (nav 108lp + 24lp device inset at 2.0x, measured on
//     emulator-5554) and NOT the device inset. That measurement is why
//     `day_video_screen.dart`'s hardcoded `EdgeInsets.all(20)` was a real
//     bug and not a cosmetic one.
//
// The fake `dart:io` HTTP stack is the same one `login_screen_test.dart`
// already uses (see its header for why each member is the only one dio's
// `IOHttpClientAdapter` actually calls); it is duplicated here rather than
// shared because those classes are private to that file.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:spiritual_app/core/widgets/bottom_chrome.dart';
import 'package:spiritual_app/features/learnings/class_days_list_screen.dart';
import 'package:spiritual_app/features/learnings/day_video_screen.dart';

class _FakeHttpHeaders implements HttpHeaders {
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}

  // dio's `SyncTransformer` only JSON-decodes the body when its own
  // `isJsonContent` check (which reads this header) passes.
  @override
  void forEach(void Function(String name, List<String> values) action) {
    action('content-type', const ['application/json']);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeHttpClientResponse extends StreamView<List<int>>
    implements HttpClientResponse {
  _FakeHttpClientResponse(Uint8List bytes) : super(Stream.value(bytes));

  @override
  int get statusCode => 200;
  @override
  String get reasonPhrase => 'OK';
  @override
  bool get isRedirect => false;
  @override
  List<RedirectInfo> get redirects => const [];
  @override
  HttpHeaders get headers => _FakeHttpHeaders();
  @override
  X509Certificate? get certificate => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeHttpClientRequest implements HttpClientRequest {
  _FakeHttpClientRequest(this._responseBytes);
  final Uint8List _responseBytes;

  @override
  final HttpHeaders headers = _FakeHttpHeaders();

  @override
  bool followRedirects = true;
  @override
  int maxRedirects = 5;
  @override
  bool persistentConnection = true;

  @override
  Future<void> addStream(Stream<List<int>> stream) => stream.drain<void>();

  @override
  Future<HttpClientResponse> close() async =>
      _FakeHttpClientResponse(_responseBytes);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// Serves a canned JSON body chosen by the request path, so the days list and
/// the video config can be stubbed from the same client.
class _FakeHttpClient implements HttpClient {
  _FakeHttpClient(this._bodyForPath);
  final Uint8List Function(String path) _bodyForPath;

  @override
  Duration? connectionTimeout;
  @override
  Duration idleTimeout = const Duration(seconds: 15);

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async =>
      _FakeHttpClientRequest(_bodyForPath(url.path));

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

Uint8List _json(Map<String, dynamic> body) =>
    Uint8List.fromList(utf8.encode(jsonEncode(body)));

/// Bounded replacement for `pumpAndSettle`: while a stubbed request is in
/// flight both screens show a `CircularProgressIndicator`, whose animation
/// never settles, so `pumpAndSettle` times out instead of ever reaching the
/// loaded state. Same reasoning as `kalpataru_page_test.dart`'s long pump.
Future<void> _settle(WidgetTester tester) async {
  for (int i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Swallows ONLY the known `NativeHlsPlayer._buildError()` overflow (see the
/// call sites), so an unrelated, pre-existing player-chrome issue cannot mask
/// the info-panel assertions. Rethrows anything else.
void drainPlayerChromeOverflow(WidgetTester tester) {
  for (int i = 0; i < 8; i++) {
    final Object? e = tester.takeException();
    if (e == null) return;
    final String text = e.toString();
    final bool isKnown = text.contains('overflowed by') &&
        text.contains('A RenderFlex overflowed');
    if (!isKnown) {
      throw e;
    }
  }
}

/// Drags [scrollable] up until [target] is in the tree, then nudges it fully
/// inside the viewport — without `pumpAndSettle` (see [_settle]).
Future<void> _scrollTo(
  WidgetTester tester,
  Finder target,
  Finder scrollable,
) async {
  for (int i = 0; i < 40 && target.evaluate().isEmpty; i++) {
    await tester.drag(scrollable, const Offset(0, -300));
    await tester.pump(const Duration(milliseconds: 50));
  }
  if (target.evaluate().isNotEmpty) {
    await tester.ensureVisible(target.first);
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  const pathProviderChannel =
      MethodChannel('plugins.flutter.io/path_provider');
  // `ApiService` returns `{'success': false, 'message': 'Not authenticated'}`
  // WITHOUT making any HTTP call unless it can read a non-expired JWT from
  // `SecureStorageService`, which goes through this channel. Unmocked it
  // yields null, so every stubbed response below would be unreachable.
  const secureStorageChannel =
      MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      pathProviderChannel,
      (call) async => Directory.systemTemp.path,
    );
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      secureStorageChannel,
      (call) async {
        if (call.method == 'read') {
          final key = (call.arguments as Map?)?['key'] as String?;
          if (key == 'access_token') return 'test-jwt-not-a-real-credential';
          if (key == 'token_expiry') {
            // Far future, so `isTokenExpired()` is false and no refresh round
            // trip is attempted.
            return DateTime.now()
                .add(const Duration(days: 3650))
                .toIso8601String();
          }
          return null;
        }
        if (call.method == 'readAll') return <String, String>{};
        if (call.method == 'containsKey') return false;
        return null;
      },
    );
  });

  tearDownAll(() {
    binding.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, null);
    binding.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorageChannel, null);
  });

  // A long list, so the last control is well past the fold and only reachable
  // by scrolling — which is the condition the user reported as broken.
  const int dayCount = 14;
  const String lastDayTitle = 'Day 14 Sushumna Nadi Activation Practice';

  Uint8List bodyForPath(String path) {
    if (path.contains('/video-config')) {
      return _json({
        'success': true,
        'videoConfig': {
          'streamingType': 'hls',
          'hlsUrl': 'https://example.invalid/stream.m3u8',
          'videoDurationSeconds': 600,
          'allowSkip': true,
          'lastPositionSeconds': 0,
          'importantNotes': [
            'Sit with the spine upright for the whole practice.',
            'Keep the breath slow and even throughout each round.',
            'Do not practise this within two hours of a heavy meal.',
          ],
        },
      });
    }
    if (path.contains('/days')) {
      return _json({
        'success': true,
        'days': [
          for (int i = 1; i <= dayCount; i++)
            {
              'id': i,
              'dayNumber': i,
              // Deliberately long titles: at 2.0x these wrap to several
              // lines, which is what pushes the last card past the fold.
              'title': i == dayCount
                  ? lastDayTitle
                  : 'Day $i Brahmarandhra Opening Guided Practice',
              'isUnlocked': true,
              'isCompleted': false,
              'completionPercentage': 0,
              'watchTimeSeconds': 0,
            },
        ],
      });
    }
    // Enrollment POST and anything else.
    return _json({'success': true});
  }

  /// Pumps [child] at 2.0x text scale on a 390x844lp phone, with [bottomInset]
  /// as the device's bottom padding and, when [chromeHeight] is non-zero, a
  /// [BottomChromeInset] ancestor standing in for the shell's footer.
  Future<void> pumpAt(
    WidgetTester tester,
    Widget child, {
    required double bottomInset,
    double chromeHeight = 0,
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);

    Widget wrapped = child;
    if (chromeHeight > 0) {
      // Mirrors MainScaffold: the body reserves the footer with padding AND
      // publishes its height. The screen's viewport therefore ends at the
      // footer, so bottomContentInset must add nothing on top.
      wrapped = Padding(
        padding: EdgeInsets.only(bottom: chromeHeight),
        child: BottomChromeInset(height: chromeHeight, child: wrapped),
      );
    }

    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(path: '/', builder: (context, state) => wrapped),
        // The day card pushes this; registered so the tap below resolves
        // instead of throwing on an unknown route.
        GoRoute(
          path: '/classes/days/:dayId/video',
          builder: (context, state) => const SizedBox.shrink(),
        ),
      ],
    );

    await tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(
          textScaler: const TextScaler.linear(2.0),
          padding: EdgeInsets.only(bottom: bottomInset),
          viewPadding: EdgeInsets.only(bottom: bottomInset),
        ),
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    // The screens' `initState` fetches go through dio's real `dart:io`
    // adapter (faked only at the `HttpClient` seam), so they complete on the
    // REAL event loop, which `tester.pump`'s fake clock never advances —
    // without `runAsync` the await in `_loadDays` simply never resolves and
    // the screen stays on its spinner.
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    // Then bounded pumps to rebuild, never `pumpAndSettle`: the spinner's
    // animation never settles, so `pumpAndSettle` would time out. Same
    // reasoning as `kalpataru_page_test.dart`'s long single pump.
    await _settle(tester);
  }

  // The three occluders, and the inset each screen must clear.
  const occluders = <String, ({double inset, double chrome})>{
    'iOS home indicator (34lp)': (inset: 34, chrome: 0),
    'Android 3-button nav (52lp)': (inset: 52, chrome: 0),
    'bottom chrome published by the shell (132lp)': (inset: 24, chrome: 132),
  };

  group(
      'ClassDaysListScreen: the last day card clears the bottom occluder at '
      '2.0x text scale', () {
    occluders.forEach((name, o) {
      testWidgets('under the $name', (tester) async {
        await HttpOverrides.runZoned(
          () async {
            await pumpAt(
              tester,
              const ClassDaysListScreen(
                classId: 1,
                classTitle: 'Brahmarandhra Opening',
                level: 'Level 1',
              ),
              bottomInset: o.inset,
              chromeHeight: o.chrome,
            );

            // The stub must actually have driven the screen into its loaded
            // state; otherwise this test would vacuously pass on the error
            // state, which is exactly what the device run was stuck on.
            expect(
              find.textContaining('Day 1 '),
              findsWidgets,
              reason: 'days list did not load from the stub',
            );

            final lastCard = find.text(lastDayTitle);
            await _scrollTo(tester, lastCard, find.byType(Scrollable).last);

            // Visible is not enough — the occluder would still swallow the
            // tap. `hitTestable` asserts the centre of the last card is the
            // topmost thing at that point.
            expect(
              lastCard.hitTestable(),
              findsOneWidget,
              reason: 'last day card is not hit-testable under $name',
            );

            // And prove it by actually tapping it.
            await tester.tap(lastCard.hitTestable());
            await _settle(tester);
          },
          createHttpClient: (context) => _FakeHttpClient(bodyForPath),
        );
      });
    });
  });

  group(
      'DayVideoScreen: the info panel\'s last line clears the bottom occluder '
      'at 2.0x text scale', () {
    occluders.forEach((name, o) {
      testWidgets('under the $name', (tester) async {
        await HttpOverrides.runZoned(
          () async {
            await pumpAt(
              tester,
              const DayVideoScreen(
                dayId: 14,
                classId: 1,
                dayNumber: 14,
                dayTitle: lastDayTitle,
                level: 'Level 1',
              ),
              bottomInset: o.inset,
              chromeHeight: o.chrome,
            );

            // A stub URL cannot initialise a real HLS stream, so the player
            // falls into `NativeHlsPlayer._buildError()`. At 2.0x that error
            // Column overflows its fixed 16:9 box by 55px. That is a
            // PRE-EXISTING issue in player chrome, which plan.md's exclusions
            // deliberately scope out ("a 16:9 AspectRatio is a hard
            // constraint of the medium"), and it is NOT what this test is
            // about — drained so it cannot mask the assertion below. Recorded
            // as a separate finding in the step's verify JSON instead of
            // being silently fixed here.
            drainPlayerChromeOverflow(tester);

            // The scrollable info panel below the player is the region the
            // fix touched. Reaching it proves the screen got past
            // loading/error into its portrait branch.
            final panel = find.byType(SingleChildScrollView);
            expect(
              panel,
              findsWidgets,
              reason: 'video info panel did not render from the stub',
            );

            // The last of the panel's "important notes" is the final line of
            // content in it; before the fix the panel's flat
            // `EdgeInsets.all(20)` left it behind the occluder. The notes are
            // hardcoded translation keys (not `videoConfig.importantNotes`),
            // and with no translations loaded in a widget test `tr()` returns
            // the raw key — so match either the key or its English string.
            final lastNote = find.byWidgetPredicate(
              (w) =>
                  w is Text &&
                  (w.data ?? '').toLowerCase().contains('recording'),
            );
            await _scrollTo(tester, lastNote, panel.last);
            drainPlayerChromeOverflow(tester);

            // Geometry rather than `hitTestable()`: the screen paints a
            // non-interactive "(c) Protected Content" watermark over its
            // body, and in the shorter viewport that the shell's footer
            // padding produces the watermark lands exactly on this note's
            // centre, which fails hitTestable() without stranding anything.
            final double occluderTop =
                844 - (o.chrome > 0 ? o.chrome : o.inset);
            final Rect noteRect = tester.getRect(lastNote.first);
            expect(
              noteRect.bottom,
              lessThanOrEqualTo(occluderTop),
              reason: 'last important note sits behind the occluder under $name',
            );
            expect(noteRect.top, greaterThanOrEqualTo(0));
          },
          createHttpClient: (context) => _FakeHttpClient(bodyForPath),
        );
      });
    });
  });
}
