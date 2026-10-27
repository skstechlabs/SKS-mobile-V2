# Verification — CometChat Messaging Feature

All commands below were actually run against this worktree
(`feature/cometchat-messaging`), from its root, after the implementation
described in this task folder. Flutter/Dart toolchain: Flutter 3.38.5 /
Dart 3.10.4 (confirmed via `flutter --version` before starting — matches
`design.md`'s stated toolchain exactly).

## 1. `flutter pub get`

**Result: PASS.**

```
+ cometchat_calls_sdk 5.0.10
+ cometchat_chat_uikit 6.0.1 (6.2.1 available)
+ cometchat_sdk 5.0.1 (5.0.9 available)
Changed 21 dependencies!
```

No existing direct dependency was downgraded or removed (spot-checked
`pubspec.lock`: `flutter_secure_storage 9.2.4`, `firebase_auth 5.7.0`,
`go_router 12.1.3`, `webview_flutter 4.9.0`, `cached_network_image 3.4.1`,
`flutter_bloc 8.1.6` all resolve at or above this project's declared
constraints).

**Deviation from `design.md`'s pin:** `design.md` specified
`cometchat_sdk: 5.0.5`. That version resolves fine via `pub get` and
`flutter analyze`, but fails to *compile* (see §3 and §4 below) — a real,
empirically-discovered incompatibility between `cometchat_sdk 5.0.2+`'s own
`CardMessage` class and `cometchat_chat_uikit 6.0.1`'s internal
`CardMessage`. Re-pinned to `cometchat_sdk: 5.0.1` (that package's own
declared minimum and tested-against version), which resolves cleanly and
compiles cleanly. Documented in `COMETCHAT_SETUP.md` §4.

## 2. `flutter analyze`

**Result: PASS — zero new errors or warnings from the chat feature.**

Full-project run: 518 issues found, identical in count and content to a
baseline run taken partway through this implementation (before main.dart/
router.dart/main_scaffold.dart/auth wiring was added) — i.e. every file
added after that baseline run introduced exactly zero new analyzer
findings. The one pre-existing `error`-severity line in the full run
(`lib/test_audio_infrastructure.dart:103:46 • undefined_method`) is
unrelated to this feature — confirmed present on `main` before any chat
changes.

No file under `lib/features/chat/` appears anywhere in the analyzer output.

## 3. `flutter test`

**Result: 17 passed, 2 failed — both pre-existing failures, confirmed
unrelated to this feature.**

New tests added for this feature, all passing:
- `test/chat/chat_uid_mapper_test.dart` (8 tests) — pure-function unit
  tests for `ChatUidMapper` (determinism, charset sanitization, case
  normalization, truncation + collision-safety, empty input).
- `test/chat/chat_service_login_logout_test.dart` (7 tests) — exercises
  `ChatService.init()`/`login()`/`logout()`'s error-swallowing behavior via
  an injected fake `CometChatGateway`, asserting every one of them
  degrades to `false`/completes-without-throwing on both a thrown
  exception and an SDK-reported `onError`, never propagating.

Pre-existing tests, unmodified:
- `test/widget_test.dart` ("Counter increments smoke test") — **fails**,
  but this is the unmodified default `flutter create` boilerplate test
  (expects a counter UI that this app has never had). Confirmed by running
  the identical test against `main` (no chat changes) in the parent
  checkout: it fails there too, identically.
- `test/auth_test.dart` ("SplashScreen should build without errors") —
  **fails** with `A Timer is still pending even after the widget tree was
  disposed`. Confirmed by running the identical test against `main` (no
  chat changes) in the parent checkout: it fails there too, with the same
  assertion, at the same `splash_screen.dart` line number (pre-existing
  `Future.delayed`/retry timers in the splash screen's own init logic, not
  anything added by this feature).
- `test/auth_test.dart`'s other two tests ("LoginScreen should build
  without errors", "OtpInputWidget should build without errors") — pass.

**Real issue discovered and fixed during this step (not a pre-existing
condition):** the first `flutter test` run, with `cometchat_sdk` pinned at
`design.md`'s originally specified `5.0.5`, failed to even *compile* any
test file that transitively imports `cometchat_chat_uikit` (which, after
wiring, is every test file that imports `login_screen.dart`/
`splash_screen.dart`, since those now import `ChatService`) — including
the two pre-existing test files above, which do not reference chat code at
all. The compiler error:

```
Error: 'CardMessage' is exported from both
'package:cometchat_chat_uikit/.../card_message.dart' and
'package:cometchat_sdk/.../card_message.dart'.
```

This did not show up in `flutter pub get` or `flutter analyze` (neither
does full kernel compilation) — only in `flutter test` and
`flutter build apk`. Re-pinning `cometchat_sdk` to `5.0.1` (§1) resolved it
project-wide; re-running the full suite after that fix produced the 17/2
result above, with the 2 failures independently reproduced as pre-existing
on `main`.

## 4. `flutter build apk --debug` with dummy credentials

**Result: PASS.**

```
flutter build apk --debug \
  --dart-define=COMETCHAT_APP_ID=test-app-id \
  --dart-define=COMETCHAT_REGION=test-region \
  --dart-define=COMETCHAT_AUTH_KEY=test-auth-key
...
✓ Built build/app/outputs/flutter-apk/app-debug.apk
```

This also empirically confirms:
- `android/app/build.gradle.kts`'s `minSdk = 26` change (forced by
  `cometchat_calls_sdk`, pulled in transitively) does not break the Android
  build.
- `android/app/proguard-rules.pro`'s new CometChat keep rules don't need to
  be exercised for a debug build (`isMinifyEnabled` is release-only), so
  this specific build doesn't prove them — they follow the exact pattern
  already used for Firebase/Google Sign-In/OneSignal in the same file and
  were not independently verified against a *release* build in this pass
  (no real CometChat credentials were available to produce a meaningful
  release build).
- `ChatService.init()`/`login()` degrade gracefully with syntactically
  well-formed but fake credentials — the build/launch path never throws
  past `ChatService`'s own try/catch boundaries (exercised directly by the
  dedicated unit tests in §3, not by this build step alone, since a debug
  APK build doesn't run the app or assert runtime behavior).

## 5. What was **not** verified (no real CometChat credentials were supplied)

- Actual message send/receive between two real CometChat accounts.
- Group creation, member add/remove, scope promotion against a real
  CometChat backend.
- Server-side rejection of a non-privileged client's privileged action
  (kick/ban/scope-change/message-delete) — the client-side gating logic
  was confirmed by reading the installed SDK/UI Kit source directly (see
  `design.md` §6 and `COMETCHAT_SETUP.md` §6), but the server-side
  enforcement itself needs a live CometChat app to observe.
- Blocking/unblocking enforcement against a real backend.
- The exact CometChat UID/group-name charset/length rules (the mapping
  function is deliberately conservative rather than relying on an
  unverified published rule — see `COMETCHAT_SETUP.md` §5).
- Whether a backgrounded/killed-app push notification actually displays
  after `CometChat.registerTokenForPushNotification` (see
  `COMETCHAT_SETUP.md` §7).
- The existing OneSignal flow's continued correctness under real push
  traffic (`build-and-test-onesignal.bat` was not re-run with real
  credentials in this pass; the code paths it would exercise were
  confirmed unmodified by this feature via code review, not a live test).

All of the above are listed as the manual testing checklist in
`COMETCHAT_SETUP.md` §8, to be run once real CometChat dashboard
credentials are available.
