// Widget test for task 30.1 ("Audit and fix clipped/overlapping elements")
// of the ui-modernization-production-readiness spec, Phase 5 task group 30
// ("Fix responsive layout issues").
//
// `LoginScreen` renders without any pre-existing dedicated widget test
// (unlike `MainScaffold`/`HomePage`/`RingtoneSettingsPage`), so this file
// adds the minimal smoke coverage task 30.1 needs: pump the screen at
// every width across the supported phone (360–480lp) and tablet
// (600–1280lp) ranges and confirm no `RenderFlex` overflow/clip exception
// occurs. See `main_scaffold_test.dart` for why the viewport width is set
// via `tester.view.physicalSize`/`devicePixelRatio` rather than a wrapping
// ancestor `MediaQuery`.
//
// _Requirements: 12.1_
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:spiritual_app/features/auth/login_screen.dart';

/// Minimal fake `dart:io` HTTP stack so the "Send OTP" round trip below can
/// reach `ApiService.sendOtp`'s success branch without a real network call
/// (which `flutter_test`'s own binding would otherwise short-circuit to a
/// flat 400 response — see the "At least one test in this suite creates an
/// HttpClient" warning). Scoped to a single test via
/// `HttpOverrides.runZoned`, so it never affects any other test in this
/// suite. Each class below overrides `noSuchMethod` so it only needs to
/// implement the handful of `HttpClient`/`HttpClientRequest`/
/// `HttpClientResponse`/`HttpHeaders` members `dio`'s `IOHttpClientAdapter`
/// actually calls (verified by reading `package:dio`'s `io_adapter.dart`),
/// leaving every other interface member to the production class's own
/// setters/getters being silently accepted as no-ops.
class _FakeHttpHeaders implements HttpHeaders {
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}

  // `dio`'s `SyncTransformer` only JSON-decodes the response body when its
  // own `isJsonContent` check (reading this header) passes — without this,
  // `response.data` stays the raw JSON *string*, failing the `as
  // Map<String, dynamic>` cast every `ApiService` method performs.
  @override
  void forEach(void Function(String name, List<String> values) action) {
    action('content-type', const ['application/json']);
  }

  // Swallows every other `HttpHeaders` member (getters/setters this fake
  // never needs) as a no-op rather than forwarding to `Object`'s default
  // `noSuchMethod`, which throws.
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

  // Swallows every other `HttpClientResponse` member this fake never
  // needs (e.g. `connectionInfo`, `cookies`, `detachSocket`) as a no-op.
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

  // Swallows every other `HttpClientRequest` member this fake never
  // needs (e.g. `bufferOutput`, `encoding`, `write*`) as a no-op.
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeHttpClient implements HttpClient {
  _FakeHttpClient(this._responseBytes);
  final Uint8List _responseBytes;

  @override
  Duration? connectionTimeout;
  @override
  Duration idleTimeout = const Duration(seconds: 15);

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async =>
      _FakeHttpClientRequest(_responseBytes);

  // Swallows every other `HttpClient` member this fake never needs (e.g.
  // `maxConnectionsPerHost`, `badCertificateCallback`, `autoUncompress`,
  // the various other `open*` methods) as a no-op setter/getter rather
  // than forwarding to `Object`'s default `noSuchMethod`, which throws.
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeHttpOverrides extends HttpOverrides {
  _FakeHttpOverrides(Map<String, dynamic> responseJson)
      : _bytes = Uint8List.fromList(utf8.encode(jsonEncode(responseJson)));
  final Uint8List _bytes;

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      _FakeHttpClient(_bytes);
}

void main() {
  // `LoginScreen` navigates via `context.go(...)` from a handful of
  // callbacks (Skip, post-OTP-verify routing) that these tests never
  // trigger, but it needs a real `GoRouter` ancestor regardless, since
  // `context.go`/`context.push` assume one exists.
  Widget buildApp() {
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => const LoginScreen(),
        ),
      ],
    );
    return MaterialApp.router(routerConfig: router);
  }

  group(
      'LoginScreen responsive layout: no overflow across the supported '
      'width ranges (Requirement 12.1)', () {
    // 360/390/480lp cover the supported phone range, 600/900/1280lp cover
    // the supported tablet range.
    for (final width in <double>[360, 390, 480, 600, 900, 1280]) {
      testWidgets('renders with no overflow at ${width}lp width',
          (tester) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(buildApp());
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull,
            reason: 'LoginScreen overflowed at ${width}lp width');
      });
    }
  });

  group(
      'LoginScreen "Send OTP" critical-path action is not delayed by its '
      'PressScale press animation (Requirement 8.4)', () {
    testWidgets(
        'tapping "Send OTP" runs _sendOtp\'s validation and shows its '
        'result after a single frame, well before the 120ms press '
        'animation finishes', (tester) async {
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      // Phone field is left empty — `_sendOtp` validates and calls
      // `_showSnackBar` synchronously, before making any network request,
      // which keeps this test from depending on network access while
      // still exercising the real `onTap` wired to the real button.
      await tester.tap(find.widgetWithText(ElevatedButton, 'Send OTP'));

      // A single frame (not `pumpAndSettle`) is enough for the resulting
      // SnackBar to appear. `PressScale`'s own press/release animation
      // (120ms default) is still mid-flight at this point, which is the
      // point: the underlying action's feedback is not waiting on it.
      await tester.pump();

      expect(find.text('Please enter your mobile number'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group(
      'LoginScreen single-active-method: Google/divider hide during OTP '
      'entry and reappear on back (Requirement 3.1)', () {
    testWidgets(
        'Google button and "or" divider are removed from the tree once '
        'OTP is sent, and reappear (with the typed number preserved) after '
        'tapping back', (tester) async {
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      // Both methods are visible before any interaction.
      expect(find.byType(OutlinedButton), findsOneWidget);
      expect(find.text('or'), findsOneWidget);

      // Enter a phone number and send the OTP. `_apiService.sendOtp` is a
      // real network call made through the `ApiService` singleton (no
      // test seam exists, by design — see context.json's `key_patterns`),
      // so it is faked here purely at the `dart:io` `HttpClient` layer via
      // `HttpOverrides.runZoned`, scoped to just this call.
      //
      // Deliberately zero-duration `pump()` calls, not `pumpAndSettle()`,
      // for both this transition and the one after tapping back: once the
      // OTP step mounts, `AppOtpField` (Pinput)'s blinking-cursor
      // `AnimationController` calls `.repeat()` after its initial 450ms
      // fade, which `pumpAndSettle` can never consider "settled". A
      // handful of zero-duration pumps (no simulated time elapses, so
      // that controller never ticks) are enough to drain `_sendOtp`'s
      // `await` chain and rebuild the tree with `_otpStep` flipped — the
      // Google button/divider are removed from the tree the instant
      // `setState` runs, before any animation frame (see design.md's
      // "Edge cases" for Item 3).
      await HttpOverrides.runZoned<Future<void>>(
        () async {
          await tester.enterText(
              find.byType(TextField).first, '9876543210');
          await tester.tap(find.widgetWithText(ElevatedButton, 'Send OTP'));
          // Small *non-zero* steps (unlike a bare `pump()`, which elapses
          // no fake time at all) are needed to let the faked network
          // `Future` chain actually resolve. The total (320ms) is pumped
          // past `_sendOtp`'s own 300ms post-success `Future.delayed`
          // autofocus call (so that one-shot timer fires and isn't left
          // "pending" at test teardown, which `flutter_test` treats as a
          // failure) while staying well under the OTP field's 450ms
          // one-shot cursor fade, so that animation's `.repeat()` never
          // starts.
          for (var i = 0; i < 32; i++) {
            await tester.pump(const Duration(milliseconds: 10));
          }
          // One more zero-duration pump flushes the zero-duration Timer
          // `flutter_animate`'s `Animate` widget (used by `PressScale`,
          // wrapping the OTP step's "Verify OTP" button, which just
          // mounted) schedules in its own `initState` — otherwise it is
          // still "pending" at test teardown, which `flutter_test` treats
          // as a failure (see `test/auth_test.dart`'s identical note on
          // this same widget).
          await tester.pump();
        },
        createHttpClient: (context) =>
            _FakeHttpOverrides({'success': true}).createHttpClient(context),
      );

      // Once the OTP step is active, the Google button/divider must be
      // fully absent from the tree, not just invisible.
      expect(find.byType(OutlinedButton), findsNothing);
      expect(find.text('or'), findsNothing);

      // Tap back to return to the phone step. A non-zero (if small)
      // duration, not a bare `pump()`, is required here too: the
      // re-mounted phone step's "Send OTP" button is wrapped in the same
      // `PressScale`/`flutter_animate` `Animate` widget (see above), whose
      // zero-duration `initState` `Timer` a bare `pump()` never elapses
      // the fake clock far enough to flush.
      await tester.tap(find.byIcon(Icons.arrow_back_ios));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 1));
      }

      // Both methods reappear, and the previously-typed number survives
      // the round trip. `findsWidgets` (not `findsOneWidget`): a populated
      // `TextField`'s `EditableText` renders its value through an internal
      // duplicate `Text` descendant (a Flutter-internal implementation
      // detail, unrelated to this feature), so two matches is expected.
      expect(find.byType(OutlinedButton), findsOneWidget);
      expect(find.text('or'), findsOneWidget);
      expect(find.text('9876543210'), findsWidgets);
    });
  });
}
