# Verification — splash-sivoham-loader

Device for every startup measurement: `emulator-5554` (Android 17 / API 37), **profile**
build, `--dart-define-from-file=.env.prod.json`. A cached session was present on the
device (OneSignal logged `login(externalId: V561DSF7Igfs…)`), so every run below is the
cached-user path. Debug numbers are not quoted anywhere.

Protocol per plan.md A.6:

* traced run: `flutter run --profile --trace-startup --dart-define-from-file=.env.prod.json -d emulator-5554`
  → `build/start_up_info.json`
* launcher-icon cold starts: `adb shell am force-stop com.spiritual.app` then
  `adb shell monkey -p com.spiritual.app -c android.intent.category.LAUNCHER 1`,
  read back with `adb logcat -d -s flutter | grep '\[startup\]'`
* no-network run: same, after `adb shell svc wifi disable && adb shell svc data disable`

`[startup]` lines come from the new `lib/core/utils/startup_trace.dart`. It logs through
`debugPrint`, not `developer.log`: a first traced profile run proved `developer.log`
output never reaches logcat/`flutter run` on a profile build (the app's own
`developer.log` lines, e.g. `🚀 APP STARTING`, were absent while `debugPrint`-based
`[AudioRepository]` lines were present), so `developer.log` cannot carry profile
evidence.

---

## Baseline (before changes)

Code state: instrumentation only — `StartupTrace` added, `_safe()` timed, marks around
the non-`_safe` steps and at `FlutterNativeSplash.remove()`. **No ordering changed.**

### Per-initializer table, 3 launcher-icon cold starts (ms)

| Step (order as in `main()` today) | Run 1 | Run 2 | Run 3 | Median |
|---|---|---|---|---|
| `WidgetsFlutterBinding.ensureInitialized` | 38 | 9 | 4 | 9 |
| `FlutterNativeSplash.preserve` | 0 | 0 | 0 | 0 |
| `initializeAppIconRegistry` | 1 | 1 | 0 | 1 |
| `AssetCacheService.configureCacheLimits` | 0 | 0 | 1 | 0 |
| `EnvironmentChecker` | 1 | 0 | 0 | 0 |
| **`VersionMigration`** | **829** | **724** | **806** | **806** |
| **`Firebase.initializeApp`** | **318** | **405** | **259** | **318** |
| `SecureStorageService` | 0 | 0 | 0 | 0 |
| `ApiService` | 0 | 0 | 0 | 0 |
| `NotificationStorage` | 0 | 0 | 0 | 0 |
| `ConnectivityService` | 16 | 6 | 4 | 6 |
| `LocalizationService` | 20 | 15 | 14 | 15 |
| **`AuthState`** | **159** | **140** | **179** | **159** |
| `AudioService` (foreground-service bind) | 7 | 8 | 5 | 7 |
| `EnhancedAudioPlayerService` | 12 | 10 | 11 | 11 |
| `OneSignal` | 1 | 1 | 0 | 1 |
| `CometChat` (`ChatService().init()`) | 0 | 0 | 0 | 0 |
| **`main()` entry → `runApp()`** | **1409** | **1329** | **1288** | **1329** |
| `FlutterNativeSplash.remove` (frozen-logo window, t+) | 1458 | 1354 | 1299 | 1354 |
| `SystemChrome` (fire-and-forget, lands post-`runApp`) | 102 | 75 | 123 | 102 |
| `AudioProvider` (already deferred post-`runApp`) | 945 | 632 | 721 | 721 |

**Baseline median `main()` → `runApp()` = 1329 ms. Frozen-logo window (start →
`FlutterNativeSplash.remove`) = 1354 ms.**

### `build/start_up_info.json` (traced profile run, baseline)

| Field | µs |
|---|---|
| `engineEnterTimestampMicros` | 35244495407 |
| `timeToFrameworkInitMicros` | 733163 |
| `timeToFirstFrameMicros` | 2405576 |
| `timeToFirstFrameRasterizedMicros` | 2470126 |
| `timeAfterFrameworkInitMicros` | 1672413 |

`[startup]` marks from that same traced run: pre-`runApp` 1644 ms
(VersionMigration 833, Firebase 531, AuthState 188, EnhancedAudioPlayerService 17,
LocalizationService 18, AudioService 4, OneSignal 3, CometChat 0).

### No-network run (baseline)

`svc wifi disable && svc data disable`, one launcher-icon cold start:

| Step | ms |
|---|---|
| `VersionMigration` | 673 |
| `Firebase.initializeApp` | 379 |
| `AuthState` | 151 |
| `LocalizationService` | 24 |
| `AudioService` | 6 |
| `EnhancedAudioPlayerService` | 15 |
| `OneSignal` | 0 |
| `CometChat` | 0 |
| **`main()` → `runApp()`** | **1283** |
| `FlutterNativeSplash.remove` (t+) | 1303 |

**No-network delta: 1283 ms vs 1329 ms with network — none.** On this emulator the
unbounded CometChat/OneSignal/Firebase network waits predicted in plan.md A.2 do **not**
reproduce: `ChatService().init()` returns in 0 ms here (its own `developer.log` success/
failure line is invisible on a profile build, so whether the CometChat callback
succeeded or failed fast could not be distinguished), and `Firebase.initializeApp`
is *faster* offline than online in some runs.

### What actually costs the time at baseline (answer to "why 20 seconds")

On `emulator-5554` the frozen-logo window is **~1.3 s**, not 10-20 s, and it is
dominated by three local, serial `await`s rather than by network:

1. `VersionMigrationService.initialize()` — **806 ms median** (first
   `SharedPreferences.getInstance()` in the process, i.e. the full prefs decode over a
   platform channel, plus `PackageInfo.fromPlatform()`), 61 % of the whole window.
2. `Firebase.initializeApp` — **318 ms median**, 24 %.
3. `AuthState().initialize()` — **159 ms median** (prefs + `PackageInfo` +
   secure-storage read), 12 %.

Those three are 1283 of the 1329 ms. The structural fault is that *all* of it is awaited
before `runApp()` while `FlutterNativeSplash.preserve()` holds the static Guruji bitmap
on screen, so every millisecond of it is a motionless logo. The emulator is a
best case: it has fast local storage, a validated network and a warm page cache. On a
real device each of these grows (slower flash for the prefs decode, a cold Play-services
Firebase init, and — per plan.md A.2 — a CometChat socket handshake with **no timeout
anywhere in its chain**), which is how the same serial chain reaches the 10-20 s the
user reported. The fix is therefore structural, not a per-step micro-optimisation: get
to `runApp()` with only what the first frame needs and let the rest run behind the
frame.

Because `VersionMigration` measured **806 ms ≫ 250 ms**, plan.md A.3 step 11 forces it
out of the pre-`runApp` block and into the post-frame group with a `ready` future.

---

## After FEAT-001

Same device, same protocol, profile build, cached session. Pre-`runApp` now holds only
binding + error handler + `preserve` + fonts/license/icon-registry/cache-limits +
`EnvironmentChecker` + `SecureStorageService` + `ApiService` + `LocalizationService`
(1 s timeout). Everything else is either kicked off unawaited into `StartupFutures` or
runs in one `addPostFrameCallback`.

### 3 launcher-icon cold starts (ms)

| Step | Run 1 | Run 2 | Run 3 | Median |
|---|---|---|---|---|
| `WidgetsFlutterBinding.ensureInitialized` | 6 | 2 | 15 | 6 |
| `FlutterNativeSplash.preserve` | 0 | 0 | 0 | 0 |
| `initializeAppIconRegistry` | 0 | 0 | 0 | 0 |
| `AssetCacheService.configureCacheLimits` | 0 | 0 | 0 | 0 |
| `EnvironmentChecker` | 0 | 0 | 0 | 0 |
| `SecureStorageService` | 0 | 0 | 0 | 0 |
| `ApiService` | 0 | 0 | 0 | 0 |
| `LocalizationService` (1 s cap) | 915 | 14 | 13 | 14 |
| **`main()` entry → `runApp()`** | **923** | **18** | **30** | **30** |
| `FlutterNativeSplash.remove` (t+) | 930 | 476 | 529 | 529 |
| — below here: after the first frame — | | | | |
| `SystemChrome` (fire-and-forget) | 183 | 580 | 788 | 580 |
| `NotificationStorage (deferred)` | 0 | 0 | 1 | 0 |
| `VersionMigration (deferred)` | 186 | 166 | 362 | 186 |
| `ConnectivityService (deferred)` | 204 | 168 | 367 | 204 |
| `AuthState (background)` | 326 | 687 | 1055 | 687 |
| `Firebase.initializeApp (background)` | 422 | 796 | 1142 | 796 |
| `OneSignal (deferred)` | 0 | 0 | 0 | 0 |
| `CometChat (deferred)` | 2 | 2 | 0 | 2 |
| `AudioBootstrap (deferred)` | 42 | 21 | 29 | 29 |
| `AudioProvider (deferred)` | 317 | 249 | 349 | 317 |
| `OneSignal post-runApp re-link` | 0 | 0 | 0 | 0 |

**Median `main()` → `runApp()` = 30 ms** (target ≤ 400 ms ✅), **44x better than the
1329 ms baseline** (target ≥ 5x ✅).

Run 1 is the first launch after the fresh install, where
`LocalizationService.initialize()` paid 915 ms for a cold asset-bundle read; the new
`.timeout(const Duration(seconds: 1))` is what stops that from being unbounded, and
`_SpiritualAppState.initState` retries it. It is the only remaining step that can push
pre-`runApp` past 400 ms, and it is capped at 1 s by construction.

The post-frame step durations are *larger* than the same steps' baseline numbers
(`Firebase` 796 vs 318, `AuthState` 687 vs 159) precisely because they now run
concurrently with the first frame, the splash work and each other instead of serially in
front of the user. They no longer gate anything the user is waiting on.

Order check (acceptance criterion 3): in every run above, the marks for
`NotificationStorage`, `ConnectivityService`, `OneSignal`, `CometChat`, `AudioBootstrap`
(AudioService + EnhancedAudioPlayerService) and `AudioProvider` appear **after** the
`pre-runApp (main() -> runApp)` mark. ✅

### `build/start_up_info.json` (traced profile run, after)

| Field | Baseline µs | After µs | Change |
|---|---|---|---|
| `engineEnterTimestampMicros` | 35244495407 | 36320443323 | n/a (absolute clock) |
| `timeToFrameworkInitMicros` | 733163 | 403304 | 1.8x faster |
| `timeToFirstFrameMicros` | 2405576 | 477583 | **5.0x faster** |
| `timeToFirstFrameRasterizedMicros` | 2470126 | 1275108 | 1.9x faster |
| `timeAfterFrameworkInitMicros` | 1672413 | 74279 | **22.5x faster** |

`[startup]` marks from that traced run: pre-`runApp` **47 ms**,
`FlutterNativeSplash.remove` at t+82 ms.

### No-network run (after)

`svc wifi disable && svc data disable`, one launcher-icon cold start:

| Step | ms |
|---|---|
| `LocalizationService` | 23 |
| **`main()` → `runApp()`** | **65** |
| `FlutterNativeSplash.remove` (t+) | 126 |
| `VersionMigration (deferred)` | 753 |
| `ConnectivityService (deferred)` | 752 |
| `AuthState (background)` | 937 |
| `Firebase.initializeApp (background)` | 1205 |
| `CometChat (deferred)` | 0 |
| `AudioBootstrap (deferred)` | 82 |

**65 ms offline vs 30 ms online** — the no-network run is no longer materially slower
before `runApp()` (plan.md A.6 target 5). Offline, the slow steps (Firebase 1205 ms,
AuthState 937 ms) all land behind the first frame.

### Analyzer / tests (after)

| Check | Baseline | After |
|---|---|---|
| `flutter analyze` | 390 issues, 1 error (`lib/test_audio_infrastructure.dart:103`) | **390 issues, same 1 error** ✅ |
| `flutter test` | `+1241 ~1 -1` (`test/widget_test.dart`) | **`+1241 ~1 -1`, same single failure** ✅ |
| `flutter test test/auth_test.dart test/core/services test/chat` | — | **+38, all passed** ✅ |

---

## On-device functional smoke test — NOT VERIFIED

FEAT-001 step 10 (launch to home, play a bhajan from Home and from `all_songs_page` and
let it run to the end of the track to prove auto-advance, open the chat tab, open
Notifications, toggle airplane mode for the offline banner) **could not be run**. Two
independent blockers, both recorded rather than assumed (project policy: never conclude
"works" from reading code):

1. **Home is unreachable with the session on this device.** The cached-user path *does*
   work — a launcher-icon cold start on the profile build resolved from the local cache
   and navigated off the splash within ~2 s, with no 15 s timeout fallback, and the
   destination screen was pre-filled with the cached user's name ("srinath puppala"),
   which can only come from `AuthState().user`. But that destination is
   **`/profile-setup`**, not `/`, because the cached user's `isProfileComplete` is
   `false` and `splash_screen.dart` `_handleAuthenticatedUser` routes incomplete
   profiles there. `/profile-setup` (`EnhancedProfileSetupScreen`) has no skip path, the
   app declares no deep-link intent filter, and the only way through is submitting the
   3-step profile form against the live backend for the user's real account — not
   something to do unasked. Without reaching `MainScaffold` there is no mini player, no
   chat tab, no Notifications page and no offline banner to exercise.
2. **`emulator-5554` was taken over mid-task.** At 07:07:20 the app's
   `lastUpdateTime` changed: three concurrent `flutter run -d emulator-5554 --debug`
   sessions from another task (`.worktrees/daily-reminders-token-fix`, one with
   `--route /reminders`) replaced `com.spiritual.app` with a debug APK built *without*
   `--dart-define-from-file` (its log shows `API_BASE_URL: ""` and a `kernel_blob.bin`
   extraction). Reinstalling the profile APK over it would break that task's session, so
   the device was left alone. All numbers above were measured before that, on profile
   APKs installed at 06:44 (baseline) and ~06:58 (after) — the `[startup]` lines prove
   which build they came from, and `build/start_up_info.json` was written by the
   `--profile --trace-startup` tool invocations themselves.

What this leaves unverified, and the specific risk each one carries:

| Unverified | Risk if wrong |
|---|---|
| Bhajan plays from Home / `all_songs_page` | `AudioBootstrap.ensureStarted()` is now on the playback entry points instead of `main()`; a bug there means no playback |
| Auto-advance to the next track | `EnhancedAudioPlayerService.initialize()` attaches the `processingStateStream` listener; deferral is the specific regression this risks |
| Media notification / lock-screen controls | `initialize()` picks a standalone `AudioPlayer` when `MyAudioHandler.isServiceRunning` is false — the race closed by routing `main_scaffold`'s `initState` through `AudioBootstrap.ensureStarted()` |
| Chat tab loads | `conversations_screen.dart` already awaits `ChatService().init()` itself; the deferred unawaited init should only warm it |
| Notifications page loads | `getAll()` is now async and awaits the deferred `initialize()` |
| Offline banner on airplane mode | `ConnectivityService` is deliberately unguarded (optimistic `_isOnline = true` + `ChangeNotifier`) |

`flutter test` covers none of these end to end (no integration tests exist in this
repo). They need a device with a *complete* profile session, or a one-off manual pass by
the user.

---

## After FEAT-002 (final)

Code state: the Sivoham loader is live. `SplashScreen` renders `kSksLogoImage` at 150
logical px, screen-centred, in a `Stack` over a solid `#FFFFFF`/`#1A1512` background, with
`SivohamBrandLoader` (three pulsing dots + the word) and the two brand lines positioned
below the logo's bottom edge; `main()` awaits `precacheSksLogo()` before `runApp()`.

Same protocol and device as the sections above (`emulator-5554`, **profile** build,
`--dart-define-from-file=.env.prod.json`, cached session, launcher-icon cold starts).
`START`/`[startup]` wall-clock pairs come from `adb logcat -v time` (±~50ms: logcat
timestamps are the write time of the line).

### 3 launcher-icon cold starts (ms)

| | run 1 | run 2 | run 3 | median |
|---|---|---|---|---|
| `precacheSksLogo` | 534 | 489 | 451 | **489** |
| `LocalizationService` | 66 | 31 | 52 | 52 |
| **`main()` -> `runApp()`** | 635 | 545 | 521 | **545** |
| `FlutterNativeSplash.remove` (t+, frozen-logo window) | 708 | 570 | 577 | **577** |
| icon tap -> `FlutterNativeSplash.remove` (animated loader visible) | 2375 | 2161 | 2153 | **2161** |

Pre-`main()` engine/process start (icon tap -> `[startup] trace started`) is **1.1-1.6s**
of that, i.e. roughly three quarters of the icon-tap-to-loader time is Dart-side-invisible
engine startup on this emulator (391MB profile APK).

### `build/start_up_info.json` (traced profile run, after FEAT-002)

| field | FEAT-001 after | FEAT-002 final |
|---|---|---|
| `timeToFrameworkInitMicros` | 403304 | 515682 |
| `timeToFirstFrameMicros` | 477583 | 1178170 |
| `timeToFirstFrameRasterizedMicros` | 1275108 | **1206245** |
| `timeAfterFrameworkInitMicros` | 74279 | 662488 |

First frame is ~700ms later than FEAT-001 because that frame now *contains the logo* —
first-frame-**rasterized** is slightly better (1206 vs 1275ms), i.e. the extra wait buys
content rather than cost. Traced run's own `[startup]`: precache 520ms, pre-`runApp` 607ms,
`NativeSplash.remove` t+671ms.

### No-network run (after FEAT-002)

`adb shell svc wifi disable && adb shell svc data disable`, then one launcher-icon cold
start: precache **446ms**, LocalizationService 7ms, pre-`runApp` **461ms**,
`NativeSplash.remove` t+475ms, icon tap -> loader **1584ms**. Offline is *faster* than
online, so nothing before the first frame waits on the network. Post-frame marks all land
after the pre-`runApp` mark, unchanged from FEAT-001 (Firebase 320ms, CometChat 2ms,
AudioBootstrap 41ms, AuthState 382ms).

### Where the 489ms of `precacheSksLogo` actually goes (measured, not assumed)

The 150ms timeout inside `precacheSksLogo()` does **not** cap the call. Two experiments on
the same profile build settled why:

1. **Diagnostic build** — a `rootBundle.load('assets/images/Guruji_logo.JPG')` + an
   `AssetManifest.bin` read placed *before* the precache: bundle bytes **2-10ms**, manifest
   **5-9ms**, and `precacheSksLogo` itself then **0-2ms** (3 runs). So the manifest lookup,
   the 600x600 -> 450x450 resize and the decode cost ~2ms. In 2 of those 3 runs the big
   cost simply reappeared on `LocalizationService` instead (1122ms, 894ms).
2. **Not-awaited build** — `_safe('...', precacheSksLogo)` without `await`: pre-`runApp`
   dropped to 43/82/109ms in 3 of 5 runs, but in the other 2 `LocalizationService` absorbed
   823ms and 926ms, and the precache future itself still completed only at 962/255/86ms.

Conclusion: early startup on this emulator has a window (~0-950ms after `main()`) in which
asset reads do not come back, and it also delays the Dart `Timer` the timeout depends on.
Whichever awaited asset read overlaps that window pays for it — with the precache it is the
logo, without it it is the translation file. The precache's *own* work is ~2ms. This also
explains FEAT-001's own spread (923 / 18 / 30ms).

### Targets

| target (plan.md A.6) | result |
|---|---|
| `main()` -> `runApp()` <= 400ms median | **NOT met: 545ms** (489ms of it the stalled logo asset read; 461ms on the no-network run) |
| animated loader visible <= 1.2s after icon tap | **NOT met: 2.16s median** — 1.1-1.6s of that is pre-`main()` engine start, which no Dart-side change can reach; `main()` -> loader is 577ms |
| no regression in time-to-home on the cached-user path | met — the cached-user path still leaves the splash immediately after the hand-off: an un-delayed screenshot taken ~1.9s after the icon tap already shows the loader in its `done` (check-mark) state with the home page painting behind it |
| no-network not materially slower before `runApp` | met — 461ms offline vs 545ms online |

Both time targets are missed on this emulator and both misses are dominated by the same
two device-level costs (engine start, asset-read stall), not by the loader widgets. The
user-visible outcome the task was filed for *is* fixed: the window with a motionless logo
and no feedback is now ~0.6s after `main()` instead of 1.3s (FEAT-001 baseline) and the
screen that follows it animates.

### Visual hand-off check — both platforms

| file | what it shows |
|---|---|
| `feat002-android-native-splash.png` | `emulator-5554`, Android 12+ native splash mid-fade: logo centred inside the OS icon mask (the accepted A.5 compromise) |
| `feat002-android-loader-1.png` | the Flutter loader: logo centred at 150dp, three dots with the **middle** one pulsed, `శివోహం`, `మోక్ష గురు`, `శ్రీ జీవేశ్వర యోగి` on solid white |
| `feat002-android-loader-2.png` | the next frame, **third** dot pulsed — proves the dots animate |
| `feat002-ios-native-splash.png` | iPhone 17 Pro simulator native `LaunchImage`, logo centred on white |
| `feat002-ios-loader-1.png` | the Flutter loader on iOS: same centred logo, **first** dot pulsed, `Sivoham` / `Moksha Guru` / `Sri Jeeveswara Yogi` |
| `feat002-ios-loader-2.png` | **third** dot pulsed — dots animate on iOS too |

Comparing the native and loader pairs: the logo keeps the same centre and the same apparent
size across the hand-off on both platforms, the background stays flat white, and no
captured frame is blank or logo-less. The Telugu build renders `శివోహం`, so the new
`splash_loading_brand` key resolves on device.

Caveats on this evidence:

* The two loader screenshots per platform were taken with a **temporary**
  `await Future.delayed(const Duration(seconds: 3))` after `FlutterNativeSplash.remove()`,
  because on the cached-user path the dots phase lasts only ~60ms (the navigation decision
  lands almost immediately after the hand-off) and `adb exec-out screencap` / `simctl io`
  each need ~0.5s. That delay is **not** committed — `grep -rn TEMP-SHOT lib/` is clean —
  and it changes nothing about how the loader renders. Android screenshots taken *without*
  it, on the committed build, show the same screen with the check mark in place of the dots
  (the `done` state) — same logo geometry, same word, same brand lines.
* iOS has **no startup numbers**: `flutter run --profile` refuses the simulator
  (`Profile mode is not supported by iPhone 17 Pro`), so the iOS check is a debug build and
  is visual only.
* The iOS simulator has no logged-in session, so its splash resolves to `/login`; the
  Android emulator has one and resolves to home.

### Analyzer / tests (after FEAT-002)

* `flutter analyze` -> **388 issues, exactly 1 error** (the pre-existing
  `lib/test_audio_infrastructure.dart:103 undefined_method`). Two issues *fewer* than the
  390 baseline: the deleted gradient/`TextStyle` block in `splash_screen.dart`'s old
  `build()` carried them; nothing was added.
* `flutter test` -> **`+1243 ~1 -1`** = baseline `+1241` plus the 2 new tests in
  `test/features/splash/splash_loader_test.dart`, with `test/widget_test.dart`
  (`Counter increments smoke test`) still the only failure.
* `flutter test test/features/splash test/auth_test.dart test/features/home/home_page_test.dart`
  -> `+32 All tests passed`.
* Key parity:
  `python3 -c "import json;a=json.load(open('assets/translations/en.json',encoding='utf-8-sig'));b=json.load(open('assets/translations/te.json',encoding='utf-8-sig'));print('splash_loading_brand' in a,'splash_loading_brand' in b)"`
  -> `True True` (en `Sivoham`, te `శివోహం`); `en.json` keeps its BOM, `te.json` still has none.

## Integration verification (FEAT-001 + FEAT-002 combined), 2026-12-09

This is the cross-FEAT pass: both features in one tree, re-measured end to end, plus the
seam fixes described below. Everything here supersedes the per-feature numbers above where
they disagree.

### Measurement confound — read this before comparing to the sections above

`emulator-5554` is shared with another workflow. During this pass six
`flutter run -d emulator-5554 --debug` processes and two `frontend_server` instances from
`.worktrees/daily-reminders-token-fix` were resident on the host, and the emulator held
that task's debug APK. Absolute startup numbers in this session come out **1.5-3x slower
than FEAT-002's**, so none of them are comparable to the "After FEAT-002 (final)" table.
Every claim below is therefore a **same-session A/B**: the committed FEAT-002 state
(`9edd4d3`) and the integrated state were each built as a profile APK, installed, and
measured back to back on the same emulator within the same 30 minutes.

### Seam 1 — the precache serialised FEAT-001's background futures (fixed)

FEAT-002 inserted `await precacheSksLogo()` as the FIRST statement of
`_runInitialization()`. That put its whole cost (450-1650 ms on this emulator, dominated by
the 517 KB / 600x600 `Guruji_logo.JPG` read, not by the decode) in front of every step
FEAT-001 had ordered after it — including the `Firebase.initializeApp` and
`AuthState().initialize()` futures that FEAT-001 deliberately kicks off *without* awaiting
and that `splash_screen.dart` blocks its routing decision on. The logo decode and the
`LocalizationService` asset read also queued one behind the other, so a cold first launch
paid for both.

Fix in `lib/main.dart`: the precache is now **started** first and **awaited last** (the new
`await logoDecode;` immediately before `_runInitialization()` returns), and the
Firebase/AuthState kick-off moved above `LocalizationService`. The first frame's guarantee
is unchanged — the logo is still in the `imageCache` before `runApp()` — but everything
else now runs inside the decode window instead of after it. A second `StartupTrace` mark,
`precacheSksLogo (remaining wait)`, reports how much of the decode was NOT absorbed.

Evidence that the overlap is real, from the traced first-launch-after-install runs (the
worst case, where the asset path is cold):

| build | precacheSksLogo | LocalizationService | pre-`runApp` |
|---|---|---|---|
| committed `9edd4d3` | 1651 ms | 156 ms (after it) | **1922 ms** |
| integrated | 904 ms | 902 ms (**concurrent**) | **924 ms** |

On iOS the same reordering shows up as `Firebase.initializeApp (background)` completing at
`t+189 ms` — i.e. before `runApp()` — while `precacheSksLogo` was still the longest step at
165 ms.

### Seam 2 — `StartupTrace` coverage

`_safe('precacheSksLogo', precacheSksLogo)` still produces one `[startup]` line and one
timeline span with the step's real duration (it is marked when the future completes, not
when it is awaited), and the new `precacheSksLogo (remaining wait)` line makes the overlap
visible. Both appear before the `pre-runApp` mark in every captured run. Acceptance
criterion 3 of FEAT-001 still holds in the combined build: no `CometChat`, `AudioBootstrap`,
`OneSignal`, `ConnectivityService`, `VersionMigration` or `NotificationStorage` mark ever
appears before `pre-runApp`.

### Seam 3 — duplicate auto-advance listeners (a real FEAT-001 regression, fixed)

This is the one functional defect the integration pass found, and it is exactly the
regression FEAT-001 named as the risk of deferring
`EnhancedAudioPlayerService().initialize()` and then could not verify on device.

Measured on `emulator-5554` with the committed state: play a bhajan, seek to the end, and
playback advances **three** tracks instead of one (6/7 -> 2/7, then 2/7 -> 5/7, then
5/7 -> 1/7 — a consistent +3 every time).

Cause, confirmed with temporary `[AUDIODIAG]` instrumentation (not committed):

```
09:18:35.760 [AUDIODIAG] attach listener #1
09:18:35.760 [AUDIODIAG] attach listener #2
09:18:35.773 [AUDIODIAG] attach listener #3   <- AudioBootstrap (deferred), t+2131ms
09:19:02.841 [AUDIODIAG] listener #1 state=ProcessingState.completed idx=5
09:19:02.841 [AUDIODIAG] nextSong() from idx=5
09:19:02.842 [AUDIODIAG] listener #2 state=ProcessingState.completed idx=6
09:19:02.842 [AUDIODIAG] nextSong() from idx=6
09:19:02.842 [AUDIODIAG] listener #3 state=ProcessingState.completed idx=0
09:19:02.842 [AUDIODIAG] nextSong() from idx=0
```

Five widgets call `EnhancedAudioPlayerService().initialize()` from `initState` **without
awaiting it** (`main_scaffold`, `home_page`, `mini_audio_player`, `all_songs_page`,
`playlist_screen`). While `main()` still awaited that `initialize()` before `runApp()`,
every one of those calls hit the `_isInitialized` fast path and did nothing. With the audio
stack moved behind the first frame, they race the post-frame `AudioBootstrap` instead, and
because `_isInitialized` is only set part-way through `initialize()`, each racer got past
the guard and attached its **own** copy of the four player stream listeners — including the
`processingStateStream` listener that calls `nextSong()`. Three copies, three `nextSong()`
calls per completion.

Fix in `lib/core/services/enhanced_audio_player_service.dart`:
* `initialize()` is now **single-flight** — it stores the in-flight future in `_initFuture`
  and concurrent callers share it. The disposed-player recovery path clears `_initFuture`
  so a genuinely dead player is still rebuilt.
* the four subscriptions are held in `_playerSubscriptions` and cancelled before a
  re-initialization re-attaches them, so a re-init can no longer leak a second listener
  onto the handler's long-lived `AudioPlayer` either.
* `dispose()` cancels them too.

Re-verified on device: 6/7 -> **7/7**, one step
(`integration-android-autoadvance-after.png`). No call site changed, so none of the
unrelated uncommitted files (`home_page.dart` among them) were touched.

### Android profile cold starts — same-session A/B

Launcher-icon cold starts (`am force-stop` then `monkey ... LAUNCHER 1`), profile build,
`--dart-define-from-file=.env.prod.json`, cached session.

| metric | committed `9edd4d3` (n=4) | integrated (n=11) |
|---|---|---|
| `main()` -> `runApp()` median | **1050 ms** (908 / 938 / 1162 / 1922) | **826 ms** (68 / 304 / 679 / 751 / 771 / 826 / 848 / 903 / 910 / 976 / 1054) |
| icon tap -> animated loader visible, median | **3455 ms** (3066 / 3071 / 3840 / 8598) | **2701 ms** |
| `AuthState` future ready (the splash's routing gate), median | **t+2032 ms** | **t+1467 ms** |
| `Firebase` future ready, median | **t+2332 ms** | **t+1800 ms** |

"icon tap -> loader visible" is the wall-clock gap between `ActivityTaskManager`'s
`START u0 ... com.spiritual.app/.MainActivity` line and the `[startup]
FlutterNativeSplash.remove` line, both from `adb logcat -v time`.

`build/start_up_info.json`, integrated traced run (first launch after install, worst case):
`engineEnterTimestampMicros` 43052251217, `timeToFrameworkInitMicros` **832863**,
`timeToFirstFrameMicros` **1815827**, `timeToFirstFrameRasterizedMicros` **1843242**,
`timeAfterFrameworkInitMicros` 982964.

No-network run (`adb shell svc wifi disable && svc data disable`), integrated:
pre-`runApp` **811 ms**, `FlutterNativeSplash.remove` t+827 ms, icon tap -> loader 3006 ms,
and the cached-user path still reaches home offline
(`integration-android-home.png`). So nothing before the first frame waits on the network.

### Targets — combined end state

| target (plan.md A.6) | result |
|---|---|
| `main()` -> `runApp()` <= 400 ms median | **NOT met: 826 ms median** (met in 2 of 11 runs: 68 ms and 304 ms). Measured dominant remaining step: the single awaited `Guruji_logo.JPG` read, 52-1016 ms on this emulator. |
| animated loader visible <= 1.2 s after icon tap | **NOT met: 2701 ms median** (best run 983 ms). 1.4-1.9 s of that is engine/process start before Dart's `main()` runs, which no Dart-side change can reach. |
| no regression in time-to-home on the cached-user path | met, and improved: the `AuthState` gate the splash waits on now lands at t+1467 ms vs t+2032 ms. |
| no-network not materially slower before `runApp` | met (811 ms offline vs 826 ms online median). |

Both time targets were already missed and flagged by FEAT-002. The integration moves both
in the right direction (-21% pre-`runApp`, -22% icon-to-loader, -28% to the routing gate)
without reaching them. The remaining lever is the one FEAT-002 scoped out: a smaller,
pre-sized copy of the logo asset, or dropping the `await` — which reintroduces the
logo-less first frame the task forbids. Both are product calls and were not taken here.

### Visual hand-off — correction to the FEAT-002 claim

| file | what it shows |
|---|---|
| `integration-android-native-splash.png` | `emulator-5554` native splash: logo cropped to a **plain circle by the Android 12+ icon mask** — the ring text and tridents are cut off |
| `integration-android-loader-dots.png` | the Flutter loader: **full** logo badge (ring text visible) at 150dp centred, three dots at different pulse phases, `శివోహం`, `మోక్ష గురు`, `శ్రీ జీవేశ్వర యోగి` on solid white |
| `integration-android-loader-done.png` | the same screen in its `done` state (check mark), captured without any temporary delay |
| `integration-android-home.png` | the cached-user path reaching home, captured on the no-network run |
| `integration-ios-native-splash.png` | iPhone 17 Pro simulator native `LaunchImage`: **full** logo badge, centred, same apparent size as the Flutter loader |

FEAT-002's section above claims the logo "keeps the same centre and the same apparent size
across the hand-off on both platforms". That is **true on iOS and not true on Android 12+**:
the OS icon mask crops the badge's outer ring, so at hand-off the ring text and tridents
appear. The logo does not move and does not flash — the centre and the diameter are the
same — but the image content changes. This is the compromise plan.md A.5 explicitly accepts
("the OS scales the drawable into its own circular icon area ... the logo stays centered and
may change apparent size slightly at hand-off on Android 12+"), so it is recorded here
rather than changed: closing it means either altering the native splash asset or cropping
the Flutter logo to match, both of which change what the user sees.

Also measured: on a warm cached-user start the **dots phase lasts under 250 ms** (three
consecutive `adb exec-out screencap` frames went native splash -> loader-with-check-mark ->
home). It is the no-network/cold run that shows the dots, which is the case the loader
exists for. The dots were captured with no temporary delay in the code this time
(`integration-android-loader-dots.png`); `grep -rn TEMP-SHOT lib/` is clean.

### On-device functional smoke test — now actually run

FEAT-001 step 10 and its acceptance criterion 6 were "NOT VERIFIED" because the emulator's
cached user had `isProfileComplete == false` and routed to `/profile-setup`. That session's
profile is now complete, so the cached-user path reaches `/` and the whole list could be
exercised on the integrated profile build:

| check | result |
|---|---|
| cold launch -> home on the cached-user path | PASS (`integration-android-home.png`) |
| Notifications page (FEAT-001 made `getAll()` async) | PASS — opens, renders the empty state, no crash and no stuck spinner |
| All-songs page | PASS — 7 songs listed |
| bhajan playback from the songs list | PASS — Now Playing 6/7, position advancing |
| OS media session / lock-screen path (FEAT-001 guard (e)) | PASS — `dumpsys media_session` shows an active `com.spiritual.app/media-session` with `com.ryanheise.audioservice.MediaButtonReceiver`, and `dumpsys audio` an `AudioTrack ... state:started` for the app's pid, i.e. the handler player, not a standalone fallback |
| auto-advance to the next track | **FAILED on the committed state (+3 tracks), fixed, re-verified PASS (6/7 -> 7/7)** — see Seam 3 |
| offline launch | PASS — reaches home with the network off |
| chat tab | NOT exercised — this build's bottom navigation has no chat entry (Home / Classes / Meditate / Songs / Events) |

### Analyzer / tests — combined end state

* `flutter analyze` -> **388 issues, exactly 1 error**, the pre-existing
  `lib/test_audio_infrastructure.dart:103 undefined_method 'isAudioCached'`. Unchanged by
  the integration edits (2 fewer than the 390 baseline, for the reason FEAT-002 recorded).
* `flutter test` -> **`+1243 ~1 -1`**, with `test/widget_test.dart`
  (`Counter increments smoke test`) the only failure. Verified separately that this is the
  single failing test. Identical before and after the integration edits.
* `flutter test test/features/splash test/auth_test.dart test/features/home/home_page_test.dart`
  -> `+32 All tests passed`.
* iOS: no Swift or plist file was touched; the iOS target was built and launched on the
  iPhone 17 Pro simulator (debug — `flutter run --profile` refuses the simulator), which
  exercises the same `main()` restructuring.

### Still not verified

* **iOS timings.** `flutter run --profile` refuses the simulator, so no iOS number here is
  quotable as a result. The iOS debug trace (pre-`runApp` 210 ms, precache 165 ms,
  `FlutterNativeSplash.remove` t+596 ms) is evidence the ordering works, not a measurement.
* **The dark (`#1A1512`) background variant** was never exercised; both devices are in
  light mode.
* **The Android 12+ hand-off on a real device** — only the emulator's icon-mask behaviour
  was observed.
* "No logo jump" still rests on still frames either side of the hand-off, not on video;
  there is no `ffmpeg` on this machine.
