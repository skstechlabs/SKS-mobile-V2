# Implementation Plan — Sivoham startup loader + cold-start fix

Task artifacts: `/Users/srinath/SKS Techlabs/SKS-mobile-V2/.agents/tasks/splash-sivoham-loader/`
Work directly in the repo at `/Users/srinath/SKS Techlabs/SKS-mobile-V2` (no worktree), branch `main`.

## User request (authoritative)

> one last thing to fix when we click on sks app icon to launch the app it is showing Guruji_logo.JPG for 10-20 seconds after that app is loading. show some kind of loader with word Sivoham, add loader also see why it was taking 20 seconds of time for loading app initially.

Layout clarification from the user: the `Guruji_logo.JPG` image **stays visible**; the animated loader and the word "Sivoham" go **directly below that logo**. Do not replace, remove, off-center or needlessly shrink the logo.

---

## Part A — Findings from exploration (why the logo is frozen for 10-20s)

Everything below was read in the repo, not assumed.

### A.1 The frozen image is the NATIVE splash, not a Flutter screen

- `flutter_native_splash.yaml` generates a static launch screen: `assets/images/splash/guruji_logo_splash.png` (a byte-identical PNG copy of `assets/images/Guruji_logo.JPG`, 517,818 bytes, 600x600) centered on `#FFFFFF` (light) / `#1A1512` (dark).
- Generated native assets confirm the geometry: `android/app/src/main/res/drawable-mdpi/splash.png` is **150x150** and `drawable-xxhdpi/splash.png` is 450x450, drawn by `drawable/launch_background.xml` with `android:gravity="center"` → **150dp, screen-centered**. iOS matches: `LaunchImage.png` is 150x150, `@3x` is 450x450, and `ios/Runner/Base.lproj/LaunchScreen.storyboard` uses `contentMode="center"` → **150pt, screen-centered**.
- `lib/main.dart` calls `FlutterNativeSplash.preserve(widgetsBinding: widgetsBinding)` as its second statement, so that static image stays on screen until `FlutterNativeSplash.remove()` runs in `lib/features/splash/splash_screen.dart` `_performInitialization()` (after `await WidgetsBinding.instance.endOfFrame`).
- `remove()` is therefore already as early as it can be *relative to the first frame*. The 10-20s is the time `main()` spends **before `runApp()`**, during which there is no Flutter UI at all and the only thing on screen is that frozen bitmap. **This is the root cause: a long serial await chain in `main()`, not a slow splash screen.**

### A.2 Per-initializer audit of every awaited step in `main()`

Order is as in `lib/main.dart` today. "Blocks first frame?" means: does it currently run before `runApp()`.

| # | Step (file) | What it does | Likely cold cost | Must block first frame? | Who consumes it |
|---|---|---|---|---|---|
| 1 | `WidgetsFlutterBinding.ensureInitialized()` | binding | <5ms | **Yes** — required by every plugin | everything |
| 2 | `FlutterNativeSplash.preserve` | keeps native splash | ~1ms | **Yes** | hand-off to splash screen |
| 3 | `GoogleFonts.config.allowRuntimeFetching = false` | sync flag | ~0 | **Yes** (before first text paint) | `theme_manager.dart` |
| 4 | `LicenseRegistry.addLicense(...)` | registers a **lazy** generator; the `rootBundle.loadString('assets/fonts/google_fonts/OFL.txt')` inside only runs when the licenses page is opened | ~0 | Yes (cheap) | Flutter licenses page |
| 5 | `initializeAppIconRegistry()` (`lib/core/icons/app_icon_registry_init.dart`, 158 lines) | fills an in-memory icon map | ~1ms | Yes (cheap) | every `AppIcon`/`AppIconButton` |
| 6 | `AssetCacheService.configureCacheLimits()` | sets `imageCache.maximumSize=200`, `maximumSizeBytes=150MB` | ~0 | Yes (must precede any decode) | all images |
| 7 | `EnvironmentChecker.checkEnvironment()` | ~12 `debugPrint`s of `AppEnv` consts | ~1ms (debug only cost) | No, but free | nothing (diagnostic) |
| 8 | `VersionMigrationService.instance.initialize()` | `SharedPreferences.getInstance()` (**first** call → platform channel + full prefs decode), `PackageInfo.fromPlatform()` (channel), stale-wallpaper key cleanup, on upgrade also `_clearApiCache` (per-key `prefs.remove` loop) + `imageCache.clear()` | 50-400ms steady state; **upgrade runs are worse** (one awaited `remove()` per cache key) | No — but must precede any cache read | settings version display (`getVersionInfo`), and the "clear stale cache" contract for prefs-backed caches |
| 9 | `Firebase.initializeApp(...)` | native Firebase init | 150-700ms | No | `AuthService` (`FirebaseAuth.instance`), splash `_tryFirebaseRestore`/`_completeSilentGoogleLogin`, `login_screen`, and the `firebaseOk` gate on OneSignal |
| 10 | `SecureStorageService().initialize()` | synchronous (`void`); it kicks off `_verifyStorageWorks()` **unawaited** (keystore write+read probe) | ~2ms blocking | Yes (cheap, and `ApiService`/`AuthState` read tokens) | `ApiService._getStoredJwt`, `AuthState.initialize` |
| 11 | `ApiService().initialize()` | synchronous Dio/`BaseOptions` + `IOHttpClientAdapter` + DNS-bypass interceptor setup; **no network** | ~5ms | Yes (cheap) | every HTTP call |
| 12 | `NotificationStorageService().initialize()` | prefs read + JSON decode of up to 100 stored notifications + possible re-save | 20-150ms | **No** | `onesignal_service` (`addNotification`), `main_scaffold` unread badge, `notifications_page`, `notification_detail_screen` |
| 13 | `ConnectivityService().initialize()` | `Connectivity().checkConnectivity()` channel call + stream subscription | 20-150ms | **No** (field defaults to `_isOnline = true`, and it is a `ChangeNotifier`) | `api_service`, `offline_banner`, `learnings_page` |
| 14 | `LocalizationService().initialize()` | prefs read + `rootBundle.loadString('assets/translations/<lang>.json')` + decode (~800 keys) | 20-200ms | **Yes, keep** — but bound it. Everything user-facing goes through `context.tr()`, and `_SpiritualAppState.initState` already retries `initialize()` and `setState`s | every screen |
| 15 | `AuthState().initialize()` | prefs read, `PackageInfo.fromPlatform()`, `SecureStorageService().getAccessToken()` | 30-200ms | **No** — splash already does `if (!authState.isInitialized) await authState.initialize()` | splash routing, `auth_guard`, `main_scaffold`, profile, the post-`runApp` OneSignal re-link |
| 16 | `AudioService.init(...)` (`audio_service`) | starts/binds the Android media **foreground service** (`MediaBrowserService` connection) | **300ms-3s on Android cold start** | **No** — nothing plays audio at launch | `MyAudioHandler`, `enhanced_audio_player_service.dart:80`, `audio_player_service.dart:41` (both read `MyAudioHandler.isServiceRunning`) |
| 17 | `EnhancedAudioPlayerService().initialize()` | `AudioCacheService.initialize()` → `getApplicationDocumentsDirectory()` + `Directory.list()` over every cached `.mp3` (grows with cache), then `AudioPlayer()` creation + 4 stream subscriptions | 100ms-2s, grows with cache size | **No** | mini player, home, songs, now-playing, playlist, meditation timer, profile, `main_scaffold`, `audio_provider` — note `main.dart:184` is the **only** call site of `initialize()` today |
| 18 | `_safe('SystemChrome', ...)` | overlay style + `setPreferredOrientations`; **called without `await`** today (fire-and-forget) | ~0 blocking | n/a | system chrome |
| 19 | OneSignal block (`!kIsWeb && firebaseOk`) | `OneSignal.Debug.setLogLevel`, `OneSignal.initialize`, handler registration, `OneSignal.Notifications.permission` channel read, `OneSignal.login` | 50-500ms (SDK registration continues async) | **No** | notification taps (`svc.onNavigateToNotification` → `appRouter.push`), permission screens, `OneSignalService._waitForInit` (already polls `markInitialized`) |
| 20 | `ChatService().init()` (CometChat) | `CometChatUIKit.init` with `autoEstablishSocketConnection = true` → DNS + TLS + **websocket handshake**, and there is **no timeout anywhere in the chain** (`chat_service.dart` `init()` awaits a completer driven only by the SDK's callbacks) | **0.5s on good Wi-Fi, tens of seconds on a bad/blocked/captive network** | **No** | chat tab (`conversations_screen.dart:32` **already calls `await ChatService().init()` itself**), `ChatService.login` (which already awaits `_waitForInit`), `auth_service.logout` |
| 21 | `FlutterError.onError = ...` | sets error handler | ~0 | should be **first**, not last | error logging |
| 22 | `runApp(const SpiritualApp())` | — | — | — | — |
| 23 | post-`runApp` microtask | `AssetCacheService().scheduleWarmup()` (post-frame precache of 10 assets incl. the 517KB logo), `AudioProvider().initialize()` → `fetchAllAudios()` (**network**), OneSignal re-link reading `AuthState().user` | already off the critical path | No | home/audio lists |

**Primary suspects, in order:** #20 CometChat (unbounded network wait, the only step that can plausibly account for a full 10-20s by itself), #16 + #17 audio stack (0.4-5s), #9 Firebase (0.15-0.7s), #8 version migration (0.05-0.4s, worse on upgrade), #12 + #13 + #15 prefs/channel round-trips (0.07-0.5s combined). Part C measures this instead of trusting the estimate.

**Secondary (after `remove()`, so these show *with* the loader, not frozen):** `splash_screen.dart` `_handleAuthenticatedUser` does `await ChatService().login(user.uid)` (line 235) and `_completeSilentGoogleLogin` does the same (line 405) — both **block the navigation decision** on a CometChat round-trip. The localization poll loop has a 3s ceiling. For logged-out/first-run users `_tryFirebaseRestore` can spend 5s in `attemptSilentSignIn` + 2x5s in `getIdToken` + 10s in `loginWithGoogle` — the path `APP_LOADING_FIX.md` describes. That path is **out of scope** for the frozen-logo fix (it is covered by the animated loader being on screen), but it is why "the app is loading" can still feel slow after the logo unfreezes; recorded as a finding, timeouts left unchanged.

### A.3 Target startup order (the design)

**Before `runApp()` — only what a correct, non-flashing first frame needs:**

1. `WidgetsFlutterBinding.ensureInitialized()`
2. `FlutterError.onError = ...` (moved up from last, so failures during startup are logged)
3. `FlutterNativeSplash.preserve(...)`
4. `GoogleFonts.config.allowRuntimeFetching = false`
5. `LicenseRegistry.addLicense(...)` (lazy)
6. `initializeAppIconRegistry()`
7. `AssetCacheService.configureCacheLimits()`
8. `SecureStorageService().initialize()` + `ApiService().initialize()` (both synchronous, ~7ms combined)
9. `await precacheSksLogo()` with a **150ms** timeout — see A.5; needed so the logo is painted in the *first* Flutter frame
10. `await LocalizationService().initialize()` with a **1s** timeout — kept because every string goes through `context.tr()`; bounded because `_SpiritualAppState.initState` already retries and `setState`s, and the new loader has a non-localized fallback
11. `VersionMigrationService.instance.initialize()` — **keep awaited only if measured < 250ms** (Part C decides). If above, move it to the post-frame group and have it expose a `Future<void> ready` that prefs-cache readers await.
12. Start **without awaiting**, storing the futures in a new `StartupFutures` holder: `Firebase.initializeApp(...)` → `StartupFutures.firebase`, `AuthState().initialize()` → `StartupFutures.auth`
13. `SystemChrome` block (unchanged, still fire-and-forget)
14. `runApp(const SpiritualApp())`

**After the first frame (one `addPostFrameCallback`, then sequential inside it):**

- `AssetCacheService().scheduleWarmup()` (unchanged)
- `NotificationStorageService().initialize()`
- `ConnectivityService().initialize()`
- `await StartupFutures.firebase` then the OneSignal block (unchanged body, same `firebaseOk` semantics — the bool becomes "did that future complete without error")
- `ChatService().init()` **unawaited**
- `AudioBootstrap.ensureStarted()` **unawaited** (wraps #16 `AudioService.init` + #17 `EnhancedAudioPlayerService().initialize()`, idempotent, single-flight)
- `AudioProvider().initialize()` and the OneSignal re-link (unchanged, but the re-link first `await StartupFutures.auth`)

**Splash awaits only routing gates:** `StartupFutures.auth` (replacing its own `authState.initialize()` call, keeping the `isInitialized` guard as a fallback), and `StartupFutures.firebase` **only** on the no-cached-user branch, immediately before the first `AuthService().currentUser` read in `_tryFirebaseRestore` (that getter is synchronous and touches `FirebaseAuth.instance`, so it must not run before Firebase is ready). `await ChatService().login(...)` at `splash_screen.dart:235` and `:405` becomes fire-and-forget (`unawaited(...)`), since `login()` already internally waits for init and returns `false` rather than throwing.

`FlutterNativeSplash.remove()` stays exactly where it is (after `endOfFrame` in `_performInitialization`) — it is already optimal; the gain comes from `main()` reaching `runApp()` in a few hundred ms instead of 10-20s.

### A.4 Consumer audit for each deferred service (race prevention)

| Deferred | Consumers that could read it uninitialized | Guard |
|---|---|---|
| `Firebase` | `lib/features/auth/auth_service.dart` (`FirebaseAuth.instance` — `currentUser` is a **sync** getter), `splash_screen.dart` `_tryFirebaseRestore` (line ~290) + `_completeSilentGoogleLogin`, `login_screen.dart`, the OneSignal `firebaseOk` gate | `await StartupFutures.firebase` at the top of `_tryFirebaseRestore` and before the OneSignal block. `Firebase.apps.isNotEmpty` as a cheap assertion in `AuthService`. Cached-user path never touches Firebase, so the common case does not wait. |
| `AuthState` | `splash_screen.dart` (already guards on `isInitialized`), `lib/core/widgets/auth_guard.dart`, `main_scaffold`, `profile_screen`, the post-`runApp` OneSignal re-link (`auth.user`) | `await StartupFutures.auth` in the splash before the cached-user check and in the OneSignal re-link microtask. `AuthState.initialize()` is already idempotent/re-entrant, so the existing fallback calls stay correct. |
| `NotificationStorageService` | `onesignal_service.dart` (`addNotification` on a push received during the first second), `main_scaffold` badge, `notifications_page`, `notification_detail_screen` | Add a private `Future<void>? _ready` set by `initialize()`; have `addNotification`/`getAll`/`markAsRead` `await _ready ?? initialize()`. Prevents a push arriving pre-init from being written into an empty list that `_loadNotifications` then overwrites. |
| `ConnectivityService` | `api_service`, `offline_banner`, `learnings_page` | None needed: `_isOnline` defaults to `true` (optimistic, same as today's pre-check value) and it is a `ChangeNotifier`, so the banner updates when the real value lands. Document this. |
| `ChatService` | `conversations_screen.dart:32` already awaits `init()` itself; `ChatService.login` awaits `_waitForInit`; `auth_service.logout` | None needed beyond making the two splash `login()` calls unawaited. Verify `_waitForInit`'s "not initialized and not initializing → return, then `if (!_initialized) return false`" path logs and degrades instead of hanging. |
| Audio stack (`AudioService.init` + `EnhancedAudioPlayerService.initialize`) | `mini_audio_player`, `main_scaffold`, `home_page`, `all_songs_page`, `now_playing_screen`, `playlist_screen`, `meditation_timer_page`, `profile_screen`, `audio_provider`; plus `MyAudioHandler.isServiceRunning` readers at `enhanced_audio_player_service.dart:80` and `audio_player_service.dart:41` | New `lib/core/services/audio_bootstrap.dart` with a single-flight `static Future<void> ensureStarted()` doing exactly what `main.dart` steps 16-17 do today (including the `isServiceRunning` guard). Call it (a) unawaited from the post-frame group and (b) `await`ed at the top of the playback entry points — `EnhancedAudioPlayerService.playSong`/`setPlaylist`/`playPlaylist` and `AudioPlayerService`'s play path. Do **not** touch the 8 UI files: the existing `player` getter already lazily creates a fallback `AudioPlayer`, and `ChangeNotifier.addListener` is safe pre-init. Critically, `initialize()` is what attaches the `processingStateStream` auto-advance listener, so playback entry points must await it or next-song would break. |
| `VersionMigrationService` (only if measurement forces deferral) | prefs-backed caches read by home/wallpapers, `getVersionInfo()` in settings | Expose `static Future<void> get ready` and await it in `DataCacheService`-style readers before their first read. Prefer keeping it pre-`runApp` if it measures < 250ms. |

### A.5 The "Sivoham" loader design

**Layout (the user's explicit arrangement), top to bottom, in one `Stack`:**

- `Guruji_logo.JPG` rendered at **150x150 logical px, screen-centered** — identical to the native splash geometry derived in A.1 (`drawable-mdpi/splash.png` = 150x150 centered; iOS `LaunchImage.png` = 150x150, `contentMode="center"`). Using a `Stack` with the logo in `Alignment.center` and the text block positioned *below* it keeps the logo exactly where the native splash left it instead of letting a `Column` push it upward.
- Directly below: the animated indicator.
- Below that: the word **"Sivoham"**.
- Below that, preserved from today's screen: `splash_title` / `splash_subtitle` ("Moksha Guru" / "Sri Jeeveswara Yogi"), now read through `context.tr()` — both keys already exist in `assets/translations/en.json:25-26` and `te.json:25-26` but the screen currently hardcodes English. Keeping them avoids an unrequested removal of brand content the user did not complain about.

**Continuity with the native splash:** background becomes a **solid** `AppTheme.white` (`#FFFFFF`) in light and `AppColorTokens.dark.background` (`#1A1512`) in dark, chosen by `Theme.of(context).brightness` — exactly the two colors in `flutter_native_splash.yaml`. This replaces today's white→beige→white `LinearGradient`, which no flat native splash color can match (recorded as finding #1 in `.agents/tasks/splash-icons/review.json`). Entry animation: the logo gets **no** scale/fade (today's `Tween(0.5 → 1.0)` would make it jump at hand-off); only the below-logo block fades in over ~200ms.

**Accepted compromise (call it out in the implementation):** Android 12+ uses `windowSplashScreenAnimatedIcon` (`android/app/src/main/res/values-v31/styles.xml`), where the OS scales the drawable into its own circular icon area. Exact size parity there is not achievable from Flutter; the logo stays centered and may change apparent size slightly at hand-off on Android 12+. Legacy Android and iOS match exactly at 150.

**Theme tokens:** spacing from `DesignTokens.of(context).spacing`, radius/elevation and the indicator color from `DesignTokens.of(context).colors.primary`, text styles derived from `DesignTokens.of(context).typography` (`h3` for the Sivoham word, `caption`/`body` for the two brand lines). The two background colors are the documented exception, because they must byte-match `flutter_native_splash.yaml`. Note that `splash_screen.dart`'s header comment currently declares the screen a fixed-palette exception that does not read `DesignTokens.of(context)` — that comment must be rewritten, since the screen now does read tokens while keeping the two native-matched background colors fixed.

**Reuse/extend `lib/core/widgets/sks_loader.dart`** (existing `SKSLoader`/`SKSLoaderStatic`, used by `lib/core/utils/permission_checker.dart:5` and `lib/features/audio/playlist_screen.dart:9` — both must keep working unchanged). Add to that same file:

- `final ImageProvider kSksLogoImage = ResizeImage(const AssetImage('assets/images/Guruji_logo.JPG'), width: 450, height: 450);` — one shared instance so the pre-`runApp` precache and the widget resolve to the **same `imageCache` key**. 450 = the native `@3x`/xxhdpi size, so it is sharp to 3x DPR while decoding 600x600 → 450x450 (~44% less RGBA memory than the raw asset). It must be a single shared object and must not depend on `devicePixelRatio`, or the keys diverge and the precache is wasted.
- `Future<void> precacheSksLogo()` — context-free precache: `kSksLogoImage.resolve(ImageConfiguration.empty)`, add an `ImageStreamListener`, complete on first frame or error, remove the listener, `.timeout(const Duration(milliseconds: 150))` swallowing the timeout. Callable from `main()` before `runApp`. (`precacheImage` needs a `BuildContext`, which does not exist yet — hence `resolve`.) `AssetImage` has no density variants for this asset, so `ImageConfiguration.empty` yields the same key the widget will use.
- `String sksBrandWord()` — returns `LocalizationService().translate('splash_loading_brand')` when `LocalizationService().isInitialized`, and falls back to the literal `'Sivoham'` whenever the service is not ready, the result is empty, or the result equals the key (which is what `translate()` returns for a miss). **Never** render a raw key or an empty string.
- `class SivohamLoadingIndicator extends StatefulWidget` — three dots pulsing in sequence on a repeating ~1200ms `AnimationController` (same `SingleTickerProviderStateMixin` + `AnimatedBuilder` pattern `SKSLoader` already uses), colored from `DesignTokens.of(context).colors.primary`.
- `class SivohamBrandLoader extends StatelessWidget` — composes indicator + `sksBrandWord()` text (+ optional `done` flag that swaps the indicator for the existing `Icons.check_circle`, preserving today's `_isLoading` behavior).

**Translation keys** (add to both `assets/translations/en.json` and `assets/translations/te.json`, preserving each file's existing BOM state — `en.json` has a UTF-8 BOM, `te.json` does not):
`"splash_loading_brand"` → en `"Sivoham"`, te `"శివోహం"`.

### A.6 Measurement method

1. **In-app per-step timings.** New `lib/core/utils/startup_trace.dart`: a `Stopwatch` started on the first line of `main()`; `StartupTrace.mark(label)` logging `[startup] <label> took <d>ms (t+<elapsed>ms)` via `developer.log`; `_safe(...)` in `main.dart` wraps every init with it so each gets a line; a `StartupTrace.summary()` line printed immediately before `runApp()` and another when the splash calls `FlutterNativeSplash.remove()`. Also emit `developer.TimelineTask` spans per step so they appear in DevTools' timeline and in `--trace-startup` output. Keep it release-safe (guard the logging with `kDebugMode || kProfileMode` so release builds pay nothing but the stopwatch).
2. **Engine-level numbers.** `flutter run --profile --trace-startup --dart-define-from-file=.env.prod.json -d emulator-5554` writes `build/start_up_info.json` with `engineEnterTimestampMicros`, `timeToFrameworkInitMicros`, `timeToFirstFrameRasterizedMicros`, `timeToFirstFrameMicros`. Record all four.
3. **True cold start, the user's scenario.** Profile build installed, then for each of 3 runs: `adb shell am force-stop com.spiritual.app`, launch from the launcher icon (`adb shell monkey -p com.spiritual.app -c android.intent.category.LAUNCHER 1`), capture `adb logcat -s flutter` and take the median. Repeat **once with the network disabled** (airplane mode / `adb shell svc wifi disable && adb shell svc data disable`) to prove or disprove that CometChat/OneSignal/Firebase network waits dominate.
4. **Judge on profile/release only.** Debug builds are 3-10x slower at startup (JIT + asset loading); never quote a debug number as the result.
5. **Targets:** `main()` entry → `runApp()` ≤ **400ms** median (profile, emulator-5554); animated loader visible ≤ **1.2s** after the icon tap; no regression in total time-to-home on the cached-user path; the no-network run must not be materially slower than the with-network run before `runApp()`.
6. Record baseline and after tables in `.agents/tasks/splash-sivoham-loader/verification.md` and in the FEAT `findings`.

### A.7 Tests referencing splash

- `test/auth_test.dart` — the one real splash test ("SplashScreen should build without errors", line 11). It pre-initializes `LocalizationService` inside `tester.runAsync` and does **not** `pumpAndSettle`. The new ~200ms fade controller and the dot-pulse controller will leave pending timers, so this test needs `await tester.pumpAndSettle()` (the same fix the `LoginScreen` test in the same file already documents). Assertions stay valid.
- `test/features/home/home_page_test.dart` — only a **comment** mentions splash/icons (lines 22-31); nothing to change, but it must still pass.
- `test/widget_test.dart` — stale default Flutter counter test that pumps `SpiritualApp` and looks for `'0'`; it is the **single pre-existing failure** in the baseline. Do not fix, do not break it further.
- New `test/features/splash/splash_loader_test.dart` — asserts the logo `Image` uses `kSksLogoImage` at 150x150, that `SivohamLoadingIndicator` is present, and that the text `Sivoham` is on screen below the logo (compare `tester.getCenter`/`getTopLeft` Y coordinates: indicator and word are both **below** the logo's bottom edge). Plus a direct unit test of `sksBrandWord()` with `LocalizationService` uninitialized asserting `'Sivoham'` and never `'splash_loading_brand'` — tested as a plain function, not through a pumped widget, to avoid depending on singleton test ordering.

### A.8 Baselines measured in this repo on 2026-12-xx (pre-change)

- `flutter analyze` → **390 issues, exactly 1 error**: the pre-existing `lib/test_audio_infrastructure.dart:103 undefined_method 'isAudioCached'`. A second error is a regression.
- `flutter test` → **`+1241 ~1 -1`**; the only failure is `test/widget_test.dart` (stale counter smoke test).
- Devices available: `emulator-5554` (Android 17 / API 37), iOS simulator `iPhone 17 Pro` (`9F83A07B-6E8A-4E74-8A99-7F398C3C531F`).
- Repo has **unrelated uncommitted work** (ringtone/wallpaper/panchang: `ios/Runner/*`, `lib/core/services/wallpaper_service.dart`, `lib/features/settings/*`, `lib/features/home/home_page.dart`, `lib/core/constants/app_constants.dart`, plus untracked `ios/Runner/{Ringtone,Wallpaper}Channel.swift` and `.kiro/specs/*`). Do **not** revert, stash or commit those files; stage only the files this task touches.

### A.9 Gaps and assumptions

- Exact per-step costs are estimates until Part C measures them; the plan therefore measures first and makes deferral of `VersionMigrationService` conditional on the number.
- The 10-20s figure is the user's observation on a real device; the emulator may be faster. If the measured pre-`runApp` time on `emulator-5554` is already low, re-measure with the network throttled/disabled, which is the condition under which the unbounded CometChat wait reproduces.
- No `AGENTS.md`, `CONTRIBUTING.md` or `.kiro/steering/*` exists. Conventions are taken from the code: singleton services (`static final X _instance = X._internal(); factory X() => _instance;`), emoji-prefixed `debugPrint`/`developer.log`, every user-facing string via `context.tr()` with the key added to **both** translation files.

---

## Part B — Implementation Plan

- [ ] 1. Add a startup tracer and instrument every init in `main()`, then capture the **baseline** cold-start profile before changing any ordering.
      Create `StartupTrace` (stopwatch started at the first line of `main()`, `mark(label)` logging `[startup] <label> took Xms (t+Yms)`, `summary()`, `TimelineTask` spans, logging gated on `kDebugMode || kProfileMode`). Wire it through `_safe(...)` and around each non-`_safe` step in `lib/main.dart`, plus one mark at `FlutterNativeSplash.remove()` in `splash_screen.dart`. Then run the measurement protocol in A.6 (3 cold starts with network, 1 without) and write the baseline table to `verification.md`. No ordering changes in this item.
      Files: `lib/core/utils/startup_trace.dart` (new), `lib/main.dart`, `lib/features/splash/splash_screen.dart`, `.agents/tasks/splash-sivoham-loader/verification.md`
      Verify: `flutter analyze` → still 390 issues / 1 error; `flutter test` → still `+1241 ~1 -1` (±0 new failures); `flutter run --profile --trace-startup --dart-define-from-file=.env.prod.json -d emulator-5554` produces `build/start_up_info.json` and the logcat shows one `[startup]` line per init with a total that accounts for the frozen-logo window.

- [ ] 2. Introduce `StartupFutures` and `AudioBootstrap`, and move the deferrable initializers out of the pre-`runApp` chain per A.3.
      `StartupFutures` holds the unawaited `firebase` and `auth` futures; `AudioBootstrap.ensureStarted()` is a single-flight wrapper around today's `AudioService.init(...)` block (keeping the `MyAudioHandler.isServiceRunning` guard) plus `EnhancedAudioPlayerService().initialize()`. Rewrite `_runInitialization()` to the A.3 order: pre-`runApp` keeps only binding/error-handler/preserve/fonts/license/icon-registry/cache-limits/secure-storage/api-service/localization(1s timeout)/version-migration(conditional on item 1's number), and one `addPostFrameCallback` runs notification storage, connectivity, OneSignal (after `await StartupFutures.firebase`), `ChatService().init()` unawaited, `AudioBootstrap.ensureStarted()` unawaited, `AudioProvider().initialize()`, and the OneSignal re-link (after `await StartupFutures.auth`). Move `FlutterError.onError` to the top.
      Files: `lib/core/services/startup_futures.dart` (new), `lib/core/services/audio_bootstrap.dart` (new), `lib/main.dart`
      Verify: `flutter test` → `+1241 ~1 -1` unchanged; `flutter analyze` → 390 issues / 1 error; profile cold start on `emulator-5554` shows `main() → runApp` ≤ 400ms median and the `[startup]` log no longer contains CometChat/AudioService/OneSignal before the `runApp` mark.

- [ ] 3. Add the race guards identified in the A.4 consumer audit for every service deferred in item 2.
      `await StartupFutures.firebase` at the top of `_tryFirebaseRestore` (before the `AuthService().currentUser` read) and before the OneSignal block; `await StartupFutures.auth` in the splash's cached-user check and in the OneSignal re-link; a `_ready` future in `NotificationStorageService` awaited by `addNotification`/`getAll`/`markAsRead`; `await AudioBootstrap.ensureStarted()` at the top of `EnhancedAudioPlayerService.playSong`/`setPlaylist`/`playPlaylist` and the `AudioPlayerService` play path; make `splash_screen.dart:235` and `:405` `ChatService().login(...)` fire-and-forget. Leave `ConnectivityService` unguarded (optimistic default) with a comment saying why.
      Files: `lib/features/splash/splash_screen.dart`, `lib/main.dart`, `lib/core/services/notification_storage_service.dart`, `lib/core/services/enhanced_audio_player_service.dart`, `lib/core/services/audio_player_service.dart`
      Verify: `flutter test test/core/services test/features/auth test/chat` passes; full `flutter test` → `+1241 ~1 -1`; on `emulator-5554` with a cached session, launch → home works, then play a bhajan from Home and from `all_songs_page` (auto-advance to the next track must still work, which is what proves the deferred `initialize()` stream listeners were re-attached), open the chat tab, and open Notifications.

- [ ] 4. Add the shared logo image provider, the context-free precache, the brand-word fallback and the loader widgets to `sks_loader.dart`, and the `splash_loading_brand` key to both translation files.
      Implements A.5: `kSksLogoImage`, `precacheSksLogo()`, `sksBrandWord()`, `SivohamLoadingIndicator`, `SivohamBrandLoader`. Existing `SKSLoader`/`SKSLoaderStatic` stay byte-compatible for their two call sites. Add `"splash_loading_brand"` (en `Sivoham`, te `శివోహం`) to both JSON files, preserving `en.json`'s BOM and `te.json`'s lack of one.
      Files: `lib/core/widgets/sks_loader.dart`, `assets/translations/en.json`, `assets/translations/te.json`
      Verify: `flutter test test/features/audio test/core/widgets` passes; `flutter analyze lib/core/widgets/sks_loader.dart` adds no new error/warning; a BOM-stripping key-parity check confirms the new key exists in both locales (note: `node verify_translations.js` **fails at baseline** because it does not strip `en.json`'s BOM — use a BOM-aware check instead).

- [ ] 5. Call `precacheSksLogo()` before `runApp()` (inside the 150ms budget from A.3 step 9).
      Depends on item 4 for the function and on item 2 for the new `main()` shape.
      Files: `lib/main.dart`
      Verify: profile cold start on `emulator-5554` — the `[startup]` log shows the precache mark under 150ms and `main() → runApp` still ≤ 400ms median.

- [ ] 6. Rebuild `SplashScreen.build()` to the A.5 layout: centered 150x150 logo in a `Stack` with the indicator, the `Sivoham` word and the (now translated) `splash_title`/`splash_subtitle` lines below it, on the solid native-matched background.
      Remove the logo's scale/fade tween (keep a ~200ms fade for the below-logo block only), drop the `ClipOval`+shadow+200px sizing, drop the gradient, keep the `_isLoading` → check-icon behavior, and rewrite the file's "does not read `DesignTokens.of(context)`" header comment to describe the new token usage and the two fixed native-matched background colors. Depends on item 4.
      Files: `lib/features/splash/splash_screen.dart`
      Verify: `flutter test test/auth_test.dart` passes (after item 7); on `emulator-5554` and the `iPhone 17 Pro` simulator, a cold launch shows the native logo hand off to the Flutter loader with **no blank/white flash** and the logo staying put (capture a screen recording or `flutter screenshot` of the loader frame and attach both to `verification.md`).

- [ ] 7. Add the new splash loader tests and update the existing splash test for the new animation controllers.
      New `test/features/splash/splash_loader_test.dart` per A.7 (logo provider + 150x150 size, indicator present, `Sivoham` text present and positioned below the logo's bottom edge, `sksBrandWord()` falls back to `Sivoham` with the localization singleton uninitialized). Add `await tester.pumpAndSettle()` to the `SplashScreen` test in `test/auth_test.dart`.
      Files: `test/features/splash/splash_loader_test.dart` (new), `test/auth_test.dart`
      Verify: `flutter test test/features/splash test/auth_test.dart test/features/home/home_page_test.dart` passes; full `flutter test` → `+1241+N ~1 -1` where N is the number of new tests and `test/widget_test.dart` is still the only failure.

- [ ] 8. Re-measure cold start end to end and record the before/after evidence.
      Repeat the A.6 protocol on a profile build (3 cold starts with network, 1 without, plus one iOS simulator run), and record: `main()`→`runApp` ms, time to the first animated-loader frame, total time to home on the cached-user path, and the `build/start_up_info.json` numbers. Append the after-table next to the baseline table and state explicitly whether the ≤400ms / ≤1.2s targets were met.
      Files: `.agents/tasks/splash-sivoham-loader/verification.md`
      Verify: `verification.md` holds both tables plus the no-network run; targets met, or the shortfall explained with the measured dominant step named.
