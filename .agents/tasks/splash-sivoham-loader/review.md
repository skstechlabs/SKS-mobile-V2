# Deferred startup chain and the Sivoham launch loader (pass 2)

Four commits restructure cold start and replace the frozen launch logo with an animated loader. The pre-`runApp()` chain now holds only what the first Flutter frame needs; version migration, notification storage, connectivity, OneSignal, CometChat and the whole audio stack run in one post-first-frame callback, with Firebase and `AuthState` started unawaited and handed to a `StartupFutures` holder. `SplashScreen` paints the same Guruji badge at the native splash's 150 logical px, screen-centred, with three pulsing dots and the word Sivoham directly below it. This pass reviews the fixer commit `2e400b9`, which answers the eight findings of pass 1: the blocking one (`VersionMigrationService.ready` wired to nothing) now has two consumers, and the awaited logo read — which pass 1 measured as the entire remaining frozen window — was cut by shipping a pre-sized 450×450 copy of the asset, taking the median frozen-logo window from 1533 ms to 607 ms and the worst case from 2597 ms to 1140 ms on profile builds.

**Watch for:** `ChatService.login()` on the splash's cached-user path can now run before `main()`'s post-frame callback has kicked off `ChatService().init()`, and its `_waitForInit()` does not wait when init has not started — so login logs "SDK not initialized, skipping", returns false, and `ChatUnreadCountService().start()` never runs for that session (confirmed; not blocking because nothing in `lib/` navigates to `/chat`). `precacheSksLogo`'s surviving 150 ms `timeout()` bounds nothing by the implementer's own measurement but can still fire on a device whose asset read lands between 150 ms and one frame after `runApp()`, which paints the logo-less first frame the task forbids (likely; never observed in 9 profile runs). The reported 10-20 s was never reproducible on the available hardware — the measured baseline window was 1354 ms on `emulator-5554` — so the case for the fix is structural rather than a before/after of the actual symptom (confirmed, recorded).

**Verdict**: APPROVED

## High-level view

The user's arrangement is delivered and pinned. The badge stays at 150 logical px, screen-centred, with no entry animation on it, and the dots plus the word sit below its bottom edge in a `Stack` rather than a `Column` that would push it off centre. A widget test asserts that contract on the *first* frame — the frame that has to match the native splash — and the device captures show the full badge with `శివోహం` in Telugu on Android and `Sivoham` on iOS.

Pass 1's blocking finding is closed. `VersionMigrationService.ready` now has two consumers: `main()`'s post-frame callback holds the unawaited kick-off's future and awaits it before `AudioProvider().initialize()`, and `DataCacheService.getWithDiskFallback` awaits it before its disk read. Two scope caveats are recorded rather than hidden — `getWithDiskFallback` has no call sites in `lib/`, and `_clearApiCache`'s key patterns match nothing at HEAD — so the guard is forward-looking and the live launch-path reader is ordered by the `main()` await alone.

The timing work is measured on profile builds throughout, including the re-measurement that showed pass 1's finding was understated: the awaited logo read was 1533 ms median, not the 545 ms the integration section had claimed. The pre-sized asset brought it to 607 ms. Both of the plan's time targets are still missed and still flagged as missed — pre-`runApp` 556 ms against a 400 ms target, and icon-to-loader dominated by 1.4-1.9 s of engine start that no Dart change reaches — and the window has no bound: the emulator's asset read is bimodal at ~45 ms or ~1.05 s, and a Dart `timeout()` cannot cap it because the stall delays the timeout's own `Timer`.

Race guards cover four of the five deferred services the brief names. Firebase is awaited before the synchronous `AuthService().currentUser` read, `AuthState` before the cached-user routing decision, and notification storage's single-flight gate is now awaited by `getById` as well as `addNotification`, `markAsRead` and `getAll`, with `getByIdSync` preserving the first-frame snapshot so the already-loaded case does not flash "not found". CometChat is the gap, and it is a regression of the deferral rather than a pre-existing hole: the splash's fire-and-forget `login()` races the deferred `init()` and loses silently when it wins.

The Sivoham word cannot render a raw key or an empty string — `sksBrandWord()` falls back to the literal `Sivoham` on service-not-ready, on `translate()` returning the key, and on an empty value; `splash_loading_brand` exists in both locales and the Telugu value renders on device. `SivohamBrandLoader` now subscribes to `LocalizationService` itself, so a Telugu user flips off the English fallback the moment the bounded localization read lands.

Baselines verified independently in this pass: 388 issues with exactly one error (the pre-existing `lib/test_audio_infrastructure.dart:103`), and `+1250 ~1 -1` with `test/widget_test.dart` the only failure — seven tests over the previous pass, which are the seven added here.

<details>
<summary>Issues (8)</summary>

1. **CometChat login lost to the deferral race** (confirmed, non-blocking) — `ChatService.login()`'s `_waitForInit()` returns immediately when init has neither completed nor started, so the splash's fire-and-forget login on the cached-user path can skip entirely; `ChatUnreadCountService().start()` and the CometChat push-token registration are its only effects and both are then skipped for the session, and `conversations_screen` calls `init()` but never `login()`. Replace `await _waitForInit()` with `await init()` inside `login()` — `init()` is already idempotent and single-flight.
2. **Splash comment overstates `login()`'s guarantee** (confirmed) — `splash_screen.dart` says CometChat's "`login()` waits for it internally and returns false rather than throwing"; it returns false *without* waiting whenever init has not started. Correct the comment, or make it true via the fix above.
3. **`precacheSksLogo`'s 150 ms timeout can drop the logo guarantee** (likely) — if the asset read lands between ~150 ms and one frame after `runApp()`, the timeout fires, `main()` proceeds, and the frames after `FlutterNativeSplash.remove()` paint an empty box where the native splash's badge was. The timeout bounds nothing by the implementer's own measurement, so delete it rather than keep a cap that can only break the one guarantee the task requires.
4. **Pre-`runApp` window still has no bound** (confirmed, measured) — median frozen-logo window 607 ms, worst case 1140 ms, and the plan's ≤400 ms pre-`runApp` / ≤1.2 s icon-to-loader targets are both missed. The remaining cost is one awaited asset read whose stall is not proportional to file size, so the next lever is the `await` itself, not the asset.
5. **The migration gate's live half is forward-looking only** (confirmed) — `DataCacheService.getWithDiskFallback` has no call sites in `lib/`, and `_clearApiCache`'s `cache_*` / `api_*` / `*_timestamp` patterns match no key at HEAD (`PersistentCacheService` uses `pcache_v1_*`). The actual launch-path disk reader, `audio_repository` → `PersistentCacheService().get`, is ordered behind the purge by the `await migrationReady` in `main()` alone. Either gate `PersistentCacheService.get` directly or accept that callback ordering is the only live protection.
6. **`_clearImageCache()` still races the asset warmups** (confirmed, accepted) — on an upgrade launch the migration's `imageCache.clear()` / `clearLiveImages()` can land on top of both `AssetCacheService().scheduleWarmup()` and the splash's own `warmWithContext()`, whatever `main()` orders. Cost is a re-decode of ten bundled assets on upgrade launches only; closing it means changing what the migration does.
7. **The logo now ships and decodes twice** (confirmed) — `kSksLogoImage` is the new 285 KB 450 px copy, while the 517 KB original stays in `AssetCacheService`'s warmup list and in `SKSLoader`/`SKSLoaderStatic`/login, so the APK carries both and a cold start decodes both. Point the other launch-path consumers at the small copy, or accept the 285 KB.
8. **Evidence gaps on the headline symptom and iOS** (confirmed) — the reported 10-20 s was never reproduced (baseline was 1354 ms on `emulator-5554`), there is no real iPhone so no iOS profile timing is quotable, Android 12+ hand-off behaviour is emulator-only, and "no logo jump" rests on still frames either side of the hand-off rather than video. Needs one launch on the user's own device to confirm the symptom is gone.

</details>

<details>
<summary>Details</summary>

## CometChat is the one deferred service whose consumer guard does not hold

Before this task, `main()` awaited `ChatService().init()` before `runApp()`, so by the time the splash reached `_handleAuthenticatedUser` the SDK was either initialized or definitively failed. Now init is kicked off unawaited from the post-frame callback, behind four awaits:

```
post-frame callback                     SplashScreen._performInitialization
  scheduleWarmup()                        await endOfFrame
  VersionMigration (kick-off)             FlutterNativeSplash.remove()
  await NotificationStorage               localization check (usually no-op)
  await ConnectivityService               await isLanguageSelected()   (prefs)
  await StartupFutures.firebase           await StartupFutures.auth    (~159ms, often done)
  await OneSignal                         _handleAuthenticatedUser()
  ChatService().init()   ◄── race ──────►   ChatService().login(uid)   (fire-and-forget)
```

`login()` opens with `await _waitForInit()`, and that helper waits only when `_initializing` is already true:

```dart
Future<void> _waitForInit() async {
  if (_initialized) return;
  if (_initializing) {
    await _initCompleter?.future;
  }
}
```

When the splash wins the race neither flag is set, `_waitForInit()` returns on the same microtask, and `login()` takes its `if (!_initialized)` branch — logging "SDK not initialized, skipping" and returning false. `ChatUnreadCountService().start()` is called from exactly one place, `login()`'s `onSuccess`, so it never starts for that session, and the CometChat push-token registration in the same callback is skipped too. Nothing recovers it: `conversations_screen._checkReady()` awaits `init()` but never calls `login()`.

Which side wins is genuinely open. The splash's path has two short prefs awaits before reaching `login()`; the callback's path has a prefs read plus a connectivity platform channel plus the Firebase future plus the OneSignal channel call before reaching `init()`. The recorded marks put the splash's auth gate at t+1467 ms and the migration landing at t+1251-1711 ms, the same window. The functional smoke test could not settle it either way — chat is recorded as "NOT exercised — this build's bottom navigation has no chat entry."

That last point is why this is not blocking: nothing in `lib/` navigates to `/chat`, the chat screens exist as routes only, and `main_scaffold`'s badge is the notification unread count rather than the chat one. The fix is one line — `await init()` in place of `await _waitForInit()`, since `init()` already returns the in-flight future to concurrent callers and `login()` is fire-and-forget at both splash call sites, so it cannot put a CometChat handshake in front of the routing decision.

## The 150 ms timeout is the one thing left that can produce a logo-less frame

The pre-sized asset moved `precacheSksLogo` to 37-1118 ms over 6 launcher cold starts, from 909-2478 ms for the 517 KB original, and the stall turns out to be bimodal rather than proportional to file size: with the small asset the read is either ~45 ms (3 of 6 runs) or ~1.05 s (3 of 6), never in between.

What survives is the `timeout()` inside the call:

```dart
try {
  await completer.future.timeout(const Duration(milliseconds: 150));
} catch (_) {
  // Timed out — the decode continues on its own; the widget's own
  // ImageStream listener picks it up when it lands.
}
```

The doc comment above it now states, correctly, that this bounds nothing: on the emulator the stall delays the timeout's own `Timer`, so the call was observed returning at 37-51 ms or 1016-1118 ms and never near 150 ms. But the timeout is still live, and on a device where the event loop is healthy and the read takes, say, 400 ms it fires: `main()` proceeds, `runApp()` paints a first frame whose `Image` has only a pending `ImageStreamCompleter`, and `FlutterNativeSplash.remove()` runs one frame later — uncovering a white screen with the loader and the word but an empty box where the badge was, until the decode lands. That is the specific outcome the screen's own header comment forbids. Since the timeout provides no bound, deleting it costs nothing and closes the hole.

## What the migration gate actually protects

The post-frame ordering holds on device: `VersionMigration (deferred)` lands at t+1421/1711/1251 ms and `AudioProvider (deferred)` starts only after it, at t+3241/3264/2843 ms, in every run, with nothing moved in front of the first frame.

The caveats matter for how much the gate buys. `getWithDiskFallback` has no call sites in `lib/` — the guard sits at the chokepoint plan A.4 named, so a future reader inherits it, but no present one does. And `_clearApiCache` removes prefs keys matching `cache_*` / `api_*` / `*_timestamp`, none of which any current key matches: `PersistentCacheService` namespaces everything under `pcache_v1_` / `pcache_meta_v1_`. So the "stale data served for the session" failure the gate was added for has no live reader at HEAD; the purge exists for legacy keys from older builds. The live disk reader on the launch path is `audio_repository.dart` → `PersistentCacheService().get(CacheKeys.audios)`, ordered behind the purge only by the `await migrationReady` in `main()`. That is sufficient today and fragile tomorrow — reordering that callback reopens it, exactly as the notification-storage `getById` hole was held closed by ordering until this pass gated it properly.

The image-cache half is explicitly not closed. The splash's `_preloadImages()` → `warmWithContext(context)` warms right after the first frame too, so on an upgrade launch `imageCache.clear()` can discard a warm cache whatever `main()` orders. The cost is a re-decode of ten bundled assets on upgrade launches only, and it is recorded rather than claimed fixed.

## The below-logo block at a 2x text scale

`Positioned` gained `bottom: 0` and a `FittedBox(fit: scaleDown, alignment: topCenter)` around a full-width `SizedBox`, with `blockTop` clamped to `maxHeight` so a viewport shorter than the logo cannot produce a negative height. The inner `SizedBox(width: constraints.maxWidth)` is load-bearing — a `FittedBox` lays its child out unconstrained, which would stop the brand lines from wrapping. The accompanying test was confirmed to fail without the fix (the `Sri Jeeveswara Yogi` line's bottom at 882.0 px on a 500 px screen) and runs at `TextScaler.linear(2)`, the app's own `MediaQuery` clamp maximum, rather than an arbitrary scale.

## Test coverage

`startup_single_flight_test.dart` pins the property whose absence caused the shipped regression — `EnhancedAudioPlayerService().initialize()` and `AudioBootstrap.ensureStarted()` each hand the identical future to concurrent callers — plus the `getById` gate from three angles, including that the snapshot is null before the deferred load and that an unknown id returns null rather than throwing.

Not tested: the CometChat login race above (no integration tests exist in this repo and chat has no UI entry point to drive), the `done`/check-mark state, the Telugu value of the new key, the dark `#1A1512` background, `StartupFutures` being null in a test process, and the subscription-cancellation half of the audio fix — only the future-identity half is asserted, because creating a real player needs the `just_audio` platform channel. The triple auto-advance itself is still verified only by the manual device pass that found it.

## Hand-off geometry, corrected

The record now matches the measurements: iOS is exact at 414 px ink width and centre x 602.5 in both the native `LaunchImage` and the Flutter loader, while Android 12+ keeps the identical centre (539.5 px on a 1080 px screen, light and dark) but changes diameter 504 px → 362 px at hand-off, because the OS draws the drawable inside `windowSplashScreenAnimatedIcon`'s circular mask and crops the badge's outer ring. The earlier "same centre and the same apparent size" wording is marked superseded in the sections that carried it.

The user's constraints survive this: the logo is not replaced, removed, off-centred or shrunk on the Flutter side, and the native side is what changes size — a compromise plan A.5 accepted in advance. The lever remains in-tree, `flutter_native_splash.yaml`'s `android_12:` block being fed the same unpadded 600×600 image as the legacy path, and was deliberately not pulled because it changes what the user sees during the native splash.

## Two copies of the logo

`kSksLogoImage` points at the new 285 KB `assets/images/splash/guruji_logo_450.png`, regenerable from the command recorded next to the pubspec entry. The 517 KB original stays in `AssetCacheService`'s warmup list ("splash, login, loader, audio") and in `SKSLoader`/`SKSLoaderStatic`, so the bundle carries both and a cold start decodes both — the small one before `runApp()`, the large one in the post-frame warmup. Pointing the other launch-path consumers at the small copy would reclaim the 285 KB and the second decode.

## The headline symptom is still unconfirmed on the user's device

The baseline is 1354 ms of frozen logo on `emulator-5554`, dominated by three local serial awaits (`VersionMigrationService` 806 ms, `Firebase.initializeApp` 318 ms, `AuthState` 159 ms — 1283 of 1329 ms), with no delta on the no-network run and the predicted unbounded CometChat wait not reproducing. The 10-20 s the user reported was never seen. The argument that the fix addresses it is structural — all three dominant steps plus the whole audio stack and CometChat are off the critical path now, so whatever stretched them on the real device can no longer hold the frozen bitmap — but it is an argument, not a measurement. One launch on the user's own device closes it, along with the iOS profile timing the simulator refuses to produce and the Android 12+ hand-off that has only been seen on an emulator.

</details>

<details>
<summary>File map</summary>

Commits `40e94d4`, `9edd4d3`, `66f873c`, `2e400b9` against `a32fb00`.

* `lib/main.dart` — pre-`runApp` chain cut to first-frame needs; one post-frame callback for the rest; logo decode started first and awaited last; `migrationReady` awaited before `AudioProvider().initialize()`.
* `lib/core/utils/startup_trace.dart` (new) — per-step `[startup]` lines via `debugPrint` (the only channel that reaches logcat on a profile build), timeline spans, release-gated.
* `lib/core/services/startup_futures.dart` (new) — holds the unawaited Firebase/`AuthState` futures plus `firebaseOk`.
* `lib/core/services/audio_bootstrap.dart` (new) — single-flight `AudioService.init` + `EnhancedAudioPlayerService().initialize()`.
* `lib/core/services/enhanced_audio_player_service.dart` — single-flight `initialize()`, tracked and cancelled stream subscriptions, `ensureStarted()` on the three playback entry points.
* `lib/core/services/notification_storage_service.dart` — single-flight `_ready` awaited by `addNotification`/`markAsRead`/`getAll`/`getById`; `getByIdSync` keeps the first-frame snapshot.
* `lib/core/services/version_migration_service.dart` — the `ready` gate.
* `lib/core/services/data_cache_service.dart` — awaits `VersionMigrationService.ready` before the L2 disk read.
* `lib/core/widgets/sks_loader.dart` — `kSksLogoImage` (now the pre-sized asset), `precacheSksLogo()`, `sksBrandWord()`, `SivohamLoadingIndicator`, `SivohamBrandLoader` (now subscribes to `LocalizationService`).
* `lib/features/splash/splash_screen.dart` — `Stack` with the centred 150 px logo and the bounded, scale-down block below it; native-matched flat background; `StartupFutures` gates; translated brand lines.
* `lib/features/notifications/notification_detail_screen.dart` — snapshot read then awaited re-read.
* `lib/features/notifications/notifications_page.dart`, `lib/core/widgets/main_scaffold.dart` — async `getAll()`; `initState` routed through `AudioBootstrap.ensureStarted()`.
* `assets/images/splash/guruji_logo_450.png` (new), `pubspec.yaml` — the pre-sized launch asset and its regeneration command.
* `assets/translations/en.json`, `te.json` — `splash_loading_brand`: `Sivoham` / `శివోహం`.
* `test/features/splash/splash_loader_test.dart` (new) — brand-word fallback, first-frame launch geometry, 2x-text-scale layout.
* `test/core/services/startup_single_flight_test.dart` (new) — single-flight behaviour and the `getById` gate.
* `test/auth_test.dart` — `pumpAndSettle()` added to the splash build test.

Full diff: `git diff a32fb00..HEAD -- lib test assets pubspec.yaml`.

</details>
