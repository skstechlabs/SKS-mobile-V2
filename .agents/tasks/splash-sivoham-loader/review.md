# Deferred startup chain and the Sivoham launch loader

Three commits restructure cold start and replace the frozen launch logo with an animated loader. `main()` no longer awaits twelve initializers before `runApp()`: Firebase and `AuthState` are started unawaited and handed to a new `StartupFutures` holder, and version migration, notification storage, connectivity, OneSignal, CometChat and the whole audio stack moved into one post-first-frame callback, with per-consumer guards at the places that read them. `SplashScreen` now paints the same `Guruji_logo.JPG` at the native splash's 150 logical px, screen-centred, with three pulsing dots and the word Sivoham directly below it, over the flat `#FFFFFF`/`#1A1512` background that matches `flutter_native_splash.yaml`. The pre-`runApp` window was measured on profile builds before and after (1329 ms baseline → 30 ms after the deferral → 545 ms once the logo precache was added back as an awaited step), and the integration pass caught and fixed a real regression the deferral introduced: three copies of the auto-advance listener making playback skip three tracks.

**Watch for:** `VersionMigrationService.ready` was created as the gate for the 806 ms initializer that moved behind the first frame, and nothing awaits it — on an upgrade launch the prefs-cache purge and `imageCache.clear()` now race the readers and the asset warmup they used to run in front of (confirmed). The awaited `precacheSksLogo()` gives back almost all of the measured startup win, 30 ms → 545 ms pre-`runApp`, and its documented 150 ms bound does not actually bound it (confirmed). The recorded claim that the logo keeps "the same centre and the same apparent size" across the hand-off holds on iOS (413 px ink in both frames, exact) but not on Android 12+, where the OS icon mask renders it at 269 px and 503 px in two captures against the loader's 361 px (confirmed).

**Verdict**: NEEDS_CHANGES

## High-level view

The structural diagnosis is right and is backed by numbers rather than estimates. The frozen logo was never a slow splash screen; it was the pre-`runApp` await chain running while `FlutterNativeSplash.preserve()` held a static bitmap. On the emulator that chain measured 1329 ms, 97% of it in three local serial awaits (`VersionMigrationService` 806 ms, `Firebase.initializeApp` 318 ms, `AuthState` 159 ms), and the predicted unbounded CometChat network wait did not reproduce there. The user's 10-20 s was never reproduced on the emulator, which is recorded honestly rather than papered over; the fix is structural, so the steps that plausibly stretch to 10-20 s on a real device are all off the critical path now whether or not they were measured at their worst.

The loader matches what the user asked for. The logo stays at 150 logical px, screen-centred, with no entry animation that could make it jump, and the dots plus the word sit below its bottom edge in a `Stack` rather than a `Column` that would push the logo off centre. The screenshot evidence shows the full badge, the dots at different pulse phases, and `శివోహం` in Telugu, and a widget test pins the geometry contract (150×150, centred within 0.5 lp, indicator and word both below the logo's bottom edge).

The precache is the one place where the two halves of the task fight each other. Rendering the logo in the first Flutter frame requires the 517 KB asset decoded before `runApp()`, and on this emulator any awaited asset read in the first ~950 ms stalls — so pre-`runApp` went from 30 ms back to 545 ms. The implementer measured this two ways, named the dominant step, and kept the `await` because a logo-less first frame is the one thing the task forbids. The lever that resolves it, a pre-sized ~450 px copy of the asset, was identified and scoped out.

Race guards are in place for four of the five deferred services the brief asks about. Firebase is awaited at the top of `_tryFirebaseRestore` before the synchronous `AuthService().currentUser` read, `AuthState` before the cached-user check, CometChat's two `login()` calls became fire-and-forget, and notification storage gained a single-flight `_ready` that its write paths and the now-async `getAll()` await. `VersionMigrationService` is the gap: the gate exists, no consumer reads it.

The Android 12+ hand-off is not seamless and the recorded verification understates it. The OS draws the splash icon into its own circular mask with its own exit animation, so the badge's outer ring is cropped and its apparent diameter is both different from the Flutter logo's and not fixed. iOS matches exactly. The `android_12:` block in `flutter_native_splash.yaml` is currently fed the same unpadded 600×600 image as the legacy path, which is why the mask crops it.

Analyzer and test baselines hold, verified independently: 388 issues with exactly one error (the pre-existing `lib/test_audio_infrastructure.dart:103`), and `+1243 ~1 -1` with `test/widget_test.dart` the only failure.

<details>
<summary>Issues (8)</summary>

1. **`VersionMigrationService.ready` has no consumer** (confirmed, blocking) — the gate was added for the 806 ms initializer that moved behind the first frame, and the only two references to it are a comment and the unawaited kick-off in `main.dart`. On an upgrade launch the `cache_*`/`api_*` prefs purge and `imageCache.clear()`/`clearLiveImages()` now run concurrently with the readers and with `AssetCacheService().scheduleWarmup()` they used to precede. Await it before `AudioProvider().initialize()` in the post-frame callback and at the top of `DataCacheService.getWithDiskFallback`.
2. **Nothing bounds the pre-`runApp` window** (confirmed) — `precacheSksLogo()`'s documented 150 ms timeout does not cap the call (measured 450-1030 ms) because the early-startup stall also delays the timeout's `Timer`, so pre-`runApp` went from 30 ms back to 545 ms and both plan timing targets (≤400 ms, ≤1.2 s to loader) are missed. Ship a pre-sized ~450×450 copy of the logo (~100 KB) so the awaited read is small, and fix the doc comment that still claims the call is bounded.
3. **Android 12+ hand-off size claim is wrong** (confirmed) — `verification.md` says the logo keeps "the same centre and the same apparent size" across the hand-off; measured ink widths are 413/413 px on iOS (exact) but 269 px and 503 px for the Android native splash against 361 px for the loader. Correct the record; the lever, if the discontinuity is to be closed, is feeding `flutter_native_splash.yaml`'s existing `android_12:` block a padded asset instead of the same unpadded 600×600 image.
4. **`getById` is the one unguarded notification-storage read** (confirmed) — it stayed synchronous and `notification_detail_screen._loadNotification()` calls it once from `initState` with no listener and no retry, so a screen opened before the deferred load renders "not found" permanently. Nothing reaches it today only because the post-frame callback awaits `NotificationStorage` before registering the OneSignal handlers; give it the same `_awaitReady()` treatment rather than leaving it to ordering.
5. **Below-logo block can be silently clipped** (likely) — `Positioned(top: …, left: 0, right: 0)` leaves the column unbounded inside a `Stack` that clips with `Clip.hardEdge`; at a 2x text scale on a short screen the `Sri Jeeveswara Yogi` line is cut off with no overflow indication. Add `bottom: 0` with `MainAxisAlignment.start`, or a `FittedBox`.
6. **Telugu users see the English fallback when localization times out** (confirmed) — `SivohamBrandLoader` reads `sksBrandWord()` in `build()` with no subscription of its own, so during the 1 s-bounded localization window it renders `Sivoham` rather than `శివోహం` until the app-level retry rebuilds. Acceptable as a trade, but subscribing the loader to `LocalizationService` would remove the flip.
7. **The audio fixes have no test** (confirmed) — the single-flight `initialize()` and the subscription cancellation that fixed the triple auto-advance are verified only by a manual emulator pass; same for `AudioBootstrap`'s single-flight and `NotificationStorageService`'s `_ready` gating. Add unit tests for the single-flight behaviour, which is cheap and guards the regression that actually shipped.
8. **iOS and dark mode have no measurement** (confirmed) — `flutter run --profile` refuses the simulator, so no iOS timing is quotable and the hand-off was only checked on debug; the `#1A1512` dark background was never exercised on either device. Needs a real iPhone and one dark-mode launch.

</details>

<details>
<summary>Details</summary>

## Pre-`runApp` now holds only what the first frame needs

`FlutterError.onError` also moved from last to second, so a failure anywhere in the rest of startup is now logged instead of swallowed.

```
main()
  ├─ StartupTrace.start()
  ├─ binding, FlutterError.onError, preserve, fonts, icons, cache limits
  ├─ _runInitialization()
  │    ├─ start precacheSksLogo() ──────────────┐ (awaited at the bottom)
  │    ├─ EnvironmentChecker, SecureStorage, ApiService
  │    ├─ start Firebase ─────► StartupFutures.firebase ─┐
  │    ├─ start AuthState ───► StartupFutures.auth ──┐   │
  │    ├─ LocalizationService (timeout 1s)           │   │
  │    └─ await logoDecode ◄───────────────────┘     │   │
  ├─ runApp()                                        │   │
  └─ addPostFrameCallback                            │   │
       ├─ AssetCacheService.scheduleWarmup()         │   │
       ├─ VersionMigrationService.ready (unawaited)  │   │
       ├─ NotificationStorage, ConnectivityService   │   │
       ├─ await firebase ──────────────────────────────── ┘ → OneSignal
       ├─ ChatService().init()      (unawaited)      │
       ├─ AudioBootstrap.ensureStarted() (unawaited) │
       ├─ AudioProvider().initialize()               │
       └─ await auth ─────────────────────────────────┘ → OneSignal re-link

SplashScreen._performInitialization()
  ├─ FlutterNativeSplash.remove()
  ├─ await StartupFutures.auth   → cached-user routing decision
  └─ _tryFirebaseRestore(): await StartupFutures.firebase first
```

The ordering inside the post-frame group matters and is deliberate: notification storage completes before the OneSignal handlers are registered, so a cold-start push tap cannot reach a storage service that has not loaded its list.

`StartupTrace` logs through `debugPrint` rather than `developer.log` because a first traced run proved `developer.log` output never reaches logcat on a profile build — which is what makes the numbers in `verification.md` profile evidence rather than debug evidence.

## The awaited logo decode is the whole pre-`runApp` window now

`precacheSksLogo()` resolves one shared `const ResizeImage(AssetImage('assets/images/Guruji_logo.JPG'), width: 450, height: 450)` with `ImageConfiguration.empty`, because `precacheImage` needs a `BuildContext` that does not exist yet. The precache and the widget land on the same `imageCache` key because the asset has no density variants and the `ResizeImage` dimensions are fixed constants — deriving them from `devicePixelRatio` is what would make the keys diverge and waste the decode.

The cost is the problem. Measured on profile builds: `precacheSksLogo` 489 ms median (451/489/534), pre-`runApp` 545 ms median against 30 ms for the deferral alone. Two experiments established that the decode itself is ~2 ms and the time is an early-startup asset-read stall that lands on whichever awaited read hits it — with the precache absent, `LocalizationService` absorbed 823 ms and 926 ms instead. The integration commit mitigates this by starting the decode first and awaiting it last, so Firebase, `AuthState` and localization run inside the decode window instead of behind it; the same-session A/B shows the splash's routing gate landing at t+1467 ms instead of t+2032 ms.

Two things to note anyway. The function's doc comment says "Bounded at 150ms and the timeout is swallowed" and then, further down, that the bound was observed not to hold because the stall delays the timeout's own `Timer`. Nothing bounds the pre-`runApp` window now: a device where that read takes 3 s shows 3 s of frozen native splash, which is the exact failure mode the task was filed against. The identified fix — ship a pre-sized ~450×450 copy of the logo (~100 KB instead of 517 KB) and point `kSksLogoImage` at it — removes the stalled read rather than racing it, and is a smaller change than the trade-off discussion suggests.

## `VersionMigrationService.ready` is wired to nothing

`initialize()` measured 806 ms, 61% of the baseline window, so it had to move behind the first frame; plan A.4 required the matching guard, "expose `static Future<void> get ready` and await it in `DataCacheService`-style readers before their first read". The getter was added. `grep` finds exactly two references to it: the comment in `main.dart` and the unawaited kick-off on the next line. No reader awaits it.

What that changes on an upgrade launch (`_previousVersion != _currentVersion`, i.e. the first launch after this build ships):

`_clearApiCache(prefs)` walks `prefs.getKeys()` and removes every `cache_*` / `api_*` / `*_timestamp` entry, one awaited `remove()` each. It used to finish before `runApp()`, so no reader could see those keys. It now runs concurrently with the post-frame group and with the splash, and `DataCacheService().getWithDiskFallback` / `PersistentCacheService` reads — reached through `AudioProvider().initialize()` in the same callback and through the home page — can read an entry the purge is about to delete. The stale data the migration exists to purge can be served for that session, which is the failure this service was written to prevent.

`_clearImageCache()` calls `PaintingBinding.instance.imageCache.clear()` and `clearLiveImages()`. In the post-frame group `AssetCacheService().scheduleWarmup()` runs first and precaches ten assets including the logo; the migration's cache clear then lands on top of it. The already-painted splash logo keeps its own `ImageStreamCompleter` so it will not visibly blink, but the warmup is discarded and the home page's icons re-decode.

The fix is small: `await _safe('VersionMigration (deferred)', () => VersionMigrationService.ready)` before `AudioProvider().initialize()` closes the in-callback ordering, and `await VersionMigrationService.ready` at the top of `DataCacheService.getWithDiskFallback` closes the screen-side reads. Either way the 806 ms stays off the pre-`runApp` path, which was the point of deferring it. `getVersionInfo()` has no consumers in `lib/`, so the settings-display half of plan A.4's row is moot.

## Triple auto-advance from racing `initialize()` calls

The integration pass found this on device, and it is precisely the regression FEAT-001 named as the risk of deferring `EnhancedAudioPlayerService().initialize()` and then could not verify. Five widgets call that `initialize()` from `initState` without awaiting it; while `main()` awaited it before `runApp()`, every one hit the `_isInitialized` fast path. With the audio stack behind the first frame they race `AudioBootstrap` instead, and because `_isInitialized` is set part-way through, each racer got past the guard and attached its own copy of the four player stream subscriptions — including the `processingStateStream` listener that calls `nextSong()`. Measured: playback advanced 6/7 → 2/7 → 5/7 → 1/7, a consistent +3.

The fix makes `initialize()` single-flight through a stored `_initFuture`, holds the four subscriptions in `_playerSubscriptions` and cancels them before a re-initialization re-attaches them, and cancels them in `dispose()`. The subscription-cancel half matters independently of the race: the handler's `AudioPlayer` is a singleton that outlives a re-initialization, so a warm-restart re-init would have leaked a second auto-advance listener onto it even in the old code. Re-verified on device at 6/7 → 7/7.

`main_scaffold`'s `initState` was also rerouted from `EnhancedAudioPlayerService().initialize()` to `AudioBootstrap.ensureStarted()`, which closes a second seam: `initialize()` picks a standalone `AudioPlayer` with no media notification and no lock-screen controls whenever `MyAudioHandler.isServiceRunning` is still false, and then sets `_isInitialized`, so the later bootstrap would return early and the handler player would never be adopted. The device evidence for the fix is `dumpsys media_session` showing an active `com.spiritual.app/media-session` with the audio-service media-button receiver.

## Notification storage: guarded writes, one unguarded read

`initialize()` became single-flight via `_ready`, awaited by `addNotification`, `markAsRead` and the now-async `getAll()`, and `_initialize()` notifies listeners after loading so the unread badge and an already-open page pick up the real list instead of staying on the empty pre-init value.

`getById` stayed synchronous and unguarded, and `notification_detail_screen._loadNotification()` calls it once from `initState` with no listener and no retry — so a detail screen opened before the deferred load lands renders "not found" permanently. Today the only route to it is `/notifications/:id`, reached either from the notifications page (which awaits `getAll()` first) or from OneSignal's `onNavigateToNotification`, and the post-frame group awaits `NotificationStorage` before registering the OneSignal handlers. So nothing hits it now; it is held closed by callback ordering rather than by a guard, and reordering that callback or adding a deep link reopens it.

## Android 12+ hand-off: iOS matches exactly, Android does not

Measured ink width of the logo in the captured frames (non-white span, same device and resolution per row):

| capture | ink width |
|---|---|
| iOS native `LaunchImage` | 413 px |
| iOS Flutter loader | 413 px |
| Android 12+ native splash, `feat002` capture | 269 px |
| Android 12+ native splash, `integration` capture | 503 px |
| Android Flutter loader (all four captures) | 361 px |

iOS is exact, which is what the 150 logical px contract was derived for. On Android 12+ the OS renders `@drawable/android12splash` inside `windowSplashScreenAnimatedIcon`'s own circular mask with its own exit animation — hence two captures 234 px apart — and crops the badge's outer ring, so at hand-off the ring text and tridents appear and the apparent diameter changes. `verification.md` records the content crop but states that "the centre and the diameter are the same"; the centre is (1212 vs ~1205 px), the diameter is not.

plan A.5 accepted this compromise in advance, so the behaviour is a known trade-off rather than a surprise, and the user's constraints are not violated — the logo is not replaced, removed or off-centred, and the Flutter side does not shrink it; the native side is what changes size. The recorded claim still needs correcting, and the lever is in-tree: `flutter_native_splash.yaml`'s `android_12:` block is fed the same unpadded `guruji_logo_splash.png` as the legacy path, which is why the mask crops it. Supplying a padded asset for that block (the badge centred inside the inner masked area) would let the OS draw the full badge at a predictable size.

## The Sivoham word and its fallback chain

`sksBrandWord()` covers all three ways the word could come out wrong — service not initialized, `translate()` returning the key on a miss, and an empty value — and falls back to the literal `'Sivoham'` in each. `splash_loading_brand` exists in both locales (en `Sivoham`, te `శివోహం`), `en.json`'s BOM is preserved and `te.json` still has none, and the Telugu value renders on device. The splash's two brand lines got the same guard through a private `_tr(key, fallback)`, which also fixes their having been hardcoded English before.

One consequence of localization being bounded at 1 s: on a cold first launch where that read times out, the loader renders the English fallback for a Telugu user until `_SpiritualAppState.initState`'s retry lands and rebuilds. `SivohamBrandLoader` reads `sksBrandWord()` in `build()` and has no subscription of its own, so it depends on that app-level rebuild. Showing `Sivoham` instead of `శివోహం` for a few hundred milliseconds is the right trade against blocking the frame, but it is worth knowing it is the fallback, not the translation, that ships in that window.

## The below-logo block has no bottom constraint

`Positioned(top: (constraints.maxHeight + 150) / 2 + spacing[3], left: 0, right: 0)` gives the column an unbounded height inside a `Stack` whose default `clipBehavior` is `Clip.hardEdge`. With the token scale (`spacing` `[4, 8, 16, 24, 32]`, `h3` 22, `body` 16, `h1` 32) the block is ~150 lp tall and fits comfortably at the default text scale. At a 2x accessibility text scale it grows past ~215 lp, and on a short screen the `Sri Jeeveswara Yogi` line is then silently clipped rather than overflowing visibly. Constraining the block (`bottom: 0` plus `MainAxisAlignment.start`, or wrapping it in a `FittedBox`) keeps it on screen.

## Test coverage

Two new tests pin the two things the user asked for: the brand-word fallback (asserted as a plain function with the localization singleton untouched, declared first so it cannot depend on singleton ordering) and the launch geometry (logo uses `kSksLogoImage`, is exactly 150×150, centred within 0.5 lp, with the indicator and the word both below its bottom edge, and `splash_loading_brand` nowhere on screen). Asserting on the first frame instead of after `pumpAndSettle` is deliberate and explained in the test: the first frame is the one that has to match the native splash, and settling swaps the dots for the check mark.

Not tested: the `done`/check-mark state, the Telugu value of the new key, the dark `#1A1512` background, `AudioBootstrap`'s single-flight behaviour, the `EnhancedAudioPlayerService.initialize()` single-flight fix that resolved the triple auto-advance (verified only by hand on the emulator), `NotificationStorageService`'s `_ready` gating, and `StartupFutures` being null in a test process. The repo has no integration tests, so the deferral's functional surface rests on the manual pass recorded in `verification.md` — which was actually run this time, and which is where the auto-advance defect surfaced.

## Evidence gaps carried forward

iOS has no profile numbers at all: `flutter run --profile` refuses the iPhone 17 Pro simulator, so the iOS hand-off was checked on a debug build and no iOS timing is quotable. The dark background variant was never exercised on either device. "No logo jump" rests on still frames either side of the hand-off rather than video. The Android 12+ behaviour was only observed on the emulator. All four are recorded in `verification.md` rather than glossed, as is the integration session's contamination — six concurrent `flutter run` processes from another task on the host — which is why those absolute numbers are confined to a same-session A/B and the earlier tables are marked not comparable.

</details>

<details>
<summary>File map</summary>

* `lib/main.dart` — pre-`runApp` chain cut to first-frame needs; one post-frame callback for the rest; `StartupTrace` instrumentation; logo decode started first, awaited last.
* `lib/core/utils/startup_trace.dart` (new) — stopwatch, per-step `[startup]` lines via `debugPrint`, timeline spans, release-gated.
* `lib/core/services/startup_futures.dart` (new) — holds the unawaited Firebase/`AuthState` futures plus `firebaseOk`.
* `lib/core/services/audio_bootstrap.dart` (new) — single-flight `AudioService.init` + `EnhancedAudioPlayerService().initialize()`.
* `lib/core/services/enhanced_audio_player_service.dart` — single-flight `initialize()`, tracked and cancelled stream subscriptions, `ensureStarted()` on the three playback entry points.
* `lib/core/services/audio_player_service.dart` — `ensureStarted()` + `initialize()` on `setPlaylist`/`play` (class has no call sites in `lib/`).
* `lib/core/services/notification_storage_service.dart` — single-flight `_ready`, awaited by `addNotification`/`markAsRead`/`getAll`; `getAll()` now async; notifies listeners after the deferred load.
* `lib/core/services/version_migration_service.dart` — adds the `ready` gate (no consumer).
* `lib/core/widgets/sks_loader.dart` — `kSksLogoImage`, `precacheSksLogo()`, `sksBrandWord()`, `SivohamLoadingIndicator`, `SivohamBrandLoader`; existing `SKSLoader`/`SKSLoaderStatic` untouched.
* `lib/features/splash/splash_screen.dart` — `Stack` layout with the centred 150 px logo and the loader block below it, solid native-matched background, no logo entry animation, `StartupFutures` gates, fire-and-forget `ChatService().login()`, translated brand lines, rewritten header comment.
* `lib/core/widgets/main_scaffold.dart` — `initState` routed through `AudioBootstrap.ensureStarted()`.
* `lib/features/notifications/notifications_page.dart` — awaits the now-async `getAll()`, `mounted` check before `setState`.
* `assets/translations/en.json`, `te.json` — `splash_loading_brand`: `Sivoham` / `శివోహం`.
* `test/features/splash/splash_loader_test.dart` (new) — brand-word fallback and launch-layout geometry.
* `test/auth_test.dart` — `pumpAndSettle()` added to the splash build test.

Full diff: `git diff a32fb00..HEAD -- lib test assets` (commits `40e94d4`, `9edd4d3`, `66f873c`).

</details>
