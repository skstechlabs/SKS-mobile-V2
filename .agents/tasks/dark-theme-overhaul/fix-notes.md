# Fix notes

Appended per iteration. Each entry names what was changed, what was run, and what the
result was, so the reviewer can check the claim rather than take it.

## Iteration 1 — no `review.json` yet

`.agents/tasks/dark-theme-overhaul/review.json` did not exist, so this pass took its scope
from `runtime-verification.md` alone: fix anything that file records as a **defect** or as
**NOT VERIFIED** *and* that is actually fixable here.

### What was in scope, and what was not

`runtime-verification.md` records exactly one defect. Everything else it leaves open is a
gap in the evidence, not a fault in the build:

| Open item | Fixable in this pass? |
|---|---|
| Release-only startup crash, `flutter_local_notifications` boot receiver under R8 | **yes — fixed below** |
| Appearance screen, in-app toggle as a user action, signed-in Profile, Onboarding slides (Android) | no. All sit behind a sign-in that needs an SMS OTP this environment cannot receive. iOS verified the toggle as a real user action (`ios-combo-1-appearance.png` -> `ios-toggle-dark-applied.png`), which is the same code path |
| Scroll smoothness, both platforms | no. Needs frame timings from a profile build; the VM Service never answered on either platform. Not a code change |
| Reminders / video / sealed screens on Android, `main` baseline captures | no. Capture gaps, not defects. iOS captured Reminders (5.73:1) and the video player |
| Physical hardware, iOS release build | no. Not available here |
| Live OS flip under in-app Light/Dark on Android | no. Verified on iOS (`ios-prefdark-*.png`: 58.49 -> 58.36 -> 58.36 across light -> dark -> light) |
| Combination 5 light native splash (OS light + pref Dark) | **not attempted.** Recorded in that file as a known limitation, not a regression. The native splash window's background is resolved from the launch theme before `MainActivity.onCreate` runs, so the in-app preference cannot reach it; forcing it would change what every user sees at launch. Left for a product decision |

### The change

`android/app/proguard-rules.pro` — one new section, the Gson keep rules the
`flutter_local_notifications` README asks for (it defers to the Gson project's own ProGuard
example). Nothing else in the repository was touched.

The crash, from `release-coldstart-crash.txt`:

```
java.lang.RuntimeException: Unable to start receiver
    com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver
Caused by: java.lang.IllegalStateException: TypeToken must be created with a type argument
```

Confirmed against the plugin source in `~/.pub-cache`: `FlutterLocalNotificationsPlugin.java:508`
reads the persisted schedule back with an anonymous
`new TypeToken<ArrayList<NotificationDetails>>() {}`. R8 3.0+ needs the TypeToken subclass's
generic signature kept explicitly; `-keepattributes Signature` on its own is not enough, which is
why line 109 did not prevent this. The rules added:

- `-keep,allowobfuscation,allowshrinking class com.google.gson.reflect.TypeToken` and the same for
  `* extends …TypeToken` — the rule that fixes the crash;
- the `TypeAdapter` / `TypeAdapterFactory` / `JsonSerializer` / `JsonDeserializer` keeps, so the
  plugin's own `RuntimeTypeAdapterFactory` still resolves;
- `@SerializedName` field keep, and `-keep class com.dexterous.flutterlocalnotifications.models.** { *; }`
  — those field names are the on-disk JSON keys for notifications persisted by an earlier build,
  so obfuscating them would break reminders across an app update.

### What was run

| Step | Command | Result |
|---|---|---|
| Release build | `flutter build apk --release --dart-define-from-file=.env.classes-service.json` | exit 0, Gradle 183.5 s, `app-release.apk` 281.8 MB (`release-build-keeprules.txt`; `.log` is gitignored, so the log keeps
the `.txt` extension this directory already uses for `ios-flutter-run.txt`). `android/key.properties` and `android/app/sks-release-key.jks` were copied in for the build as before and remain uncommitted — `git status` is clean on both |
| Rules reached R8 | `grep` on `build/app/outputs/mapping/release/configuration.txt` | lines 394-395 and 412 are the new rules. `mapping.txt:472711` shows `com.google.gson.reflect.TypeToken -> u5.a` — shrunk and renamed, as `allowobfuscation,allowshrinking` intends, with its signature kept |
| Install identity | `adb install -r`, then `md5sum` on the installed `base.apk` | `42a42d3dbf8a60972cfa34cb8d968812`, byte-identical to the host APK. `dumpsys package` reports `flags=0x0`; `run-as com.spiritual.app` is refused with `package not debuggable`. Every measurement below is from the real release build |
| **The crash loop** | `release_coldstart_loop.sh 4` — `force-stop` -> `start` -> 12 s -> `topResumedActivity` + logcat grep | **4/4 reached `com.spiritual.app/.MainActivity`, 0 crash lines each** (`release-coldstart-after-keeprules.txt`). Before the fix the same loop was 4/4 *failures*: launcher in front, exactly one crash each |
| The receiver itself | `adb logcat -c` then `adb install -r`, which fires `MY_PACKAGE_REPLACED` — one of the two actions the receiver is registered for (`AndroidManifest.xml:121-130`) | logcat shows `Start proc …:com.spiritual.app for broadcast {com.spiritual.app/com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver}` and **no** `TypeToken` / `Unable to start receiver` / `FATAL EXCEPTION`. This is the exact frame that used to throw. `BOOT_COMPLETED` could not be used directly: `am broadcast` refuses it as a protected broadcast (`SecurityException: Permission Denial … uid=2000`), so the reboot path specifically is still inferred from the shared `onReceive`, not observed |
| Static analysis | `flutter analyze --no-pub` | 298 issues, 1 error — the same pre-existing `lib/test_audio_infrastructure.dart:103` `undefined_method` as `analyze-baseline.txt`, which had 387 issues and the identical single error. No new diagnostic (`analyze-after-keeprules.txt`) |

### Theme re-verification on the rebuilt APK

A ProGuard keep rule cannot change Dart rendering, but the binary is new, so the field
condition was re-walked: OS dark (`cmd uimode night yes`), app data cleared so no stored
preference exists — combination 2, the exact field-report state.

| Capture | Measurement |
|---|---|
| `android-keeprules-recheck-mission-values.png` | **`IDENTICAL (1080x2324, 2509920 px)`** to the committed `android-release-combo-2-mission-values.png` below the status bar. Pixel-for-pixel the frame the previous pass measured |
| `android-keeprules-recheck-vision-block.png` | Our Mission heading 17.28:1, its body `#BFB4A8` on `#2A2521` **7.44:1**, Our Values rows `#E8E3DC` on `#2A2521` **11.88:1**, app title 14.61:1, bottom nav 15.90:1 (`textscan.py`). Same numbers as the recorded pass. OCR reads the full Mission and Values copy, so the text is present and legible, not merely dark-on-dark |
| Light frames | none. Every frame captured across both walks under OS dark measures mean luma 30-55; a light palette sits near 200-240 |

One sub-4.5 band appears at rows 2133-2145: `#A9653E` on `#100D0B`, 4.26:1, centred near x=490.
That is the raised centre meditation button's accent fill at the top edge of the nav bar — the
same graphical element already documented on iOS, above the 3:1 floor for non-text, and OCR finds
no text in those rows.

Two notes on how the walk went, since they affect how the files should be read:

- `release_walk.sh` was first run with the app's existing data and landed on the Create Profile
  gate — the cached-Google-credential trap its own comment warns about. That frame was
  `IDENTICAL` to the committed `android-combo-6-createprofile.png`, which is itself a small piece
  of no-regression evidence, but it is not Home, so the data was cleared and the walk redone.
- After `pm clear` the first-run screens shift the script's tap coordinates, so the walk was
  finished by reading the screen with the `ocr` helper and tapping the notification primer's
  "Maybe later" at its OCR'd centre (537, 2200). `android-keeprules-recheck-vision-block.png` was
  therefore captured with Home already scrolled, which is why it does not match
  `android-release-combo-2-home-top.png`; the 8-swipe parity frame after it does match, exactly.

### Still not verified after this pass

Unchanged from `runtime-verification.md`, plus one narrowing: the startup crash is fixed on the
`force-stop` -> `start` path and on `MY_PACKAGE_REPLACED`, both observed. A real device **boot**
is still not exercised — the emulator refuses a synthetic `BOOT_COMPLETED` — and the fix rests on
both actions entering the same `onReceive`.

## Iteration 2 — `review.json`, verdict CHANGES_REQUESTED, 12 findings

Every finding below names the change, what was run and the result. Two findings are product
decisions and were raised with the user instead of being implemented; they are marked as such.

### F1 (blocking) — iOS "Our Vision" was never captured

**Fixed with a capture, not a restatement.** `ios_vision.sh` (new) cold-starts combination 2 on the
booted iPhone 17 Pro simulator (OS dark, no stored `flutter.theme_preference`), clears the
notification prompt, goes to the walk's parity anchor — the clamped end of Home, which is
self-normalising — and then drags **back up** one screen at a time until the OCR'd frame contains
the "Our Vision" heading.

| What was run | Result |
|---|---|
| `./ios_vision.sh dark unset 2` | `settled after 8 drags`, then `captured Our Vision after 1 reverse drags` → `ios-combo-2-home-vision-card.png` |
| `./ocr ios-combo-2-home-vision-card.png` | "Our Vision" at y=814 and the complete body paragraph across rows 1062-1569. The copy is present and readable, not dark-on-dark |
| `python3 textscan.py … 780 1650 120 1086` | heading `#FFFFFF` on `#1E1A17` **17.28:1**; **all 20 body glyph rows** ink `#BFB4A8` on panel `#2A2521` **7.44:1** (`ios-contrast-vision-card.txt`) |
| `./ios_vision.sh light unset 1` + the same scan | light side: ink `#6E5A4A` on `#FFF3E8` **5.97:1** (`ios-contrast-vision-card-light.txt`). The 2.43:1 row at 891-897 is the ornamental gold divider, already documented as non-text |

Same numbers as Android, which is what a shared token set predicts. `runtime-verification.md`'s iOS
item (a) now carries the Vision rows and names both captures.

### F2 (blocking) — Kalpataru slide 7 never compared across combinations

**Fixed in the widget test**, which is the option the review offered and the one that survives this
session (the emulator is occupied — see F5). `kalpataru_page_test.dart`:

- `paintedUnder` takes a `slide:` argument and uses
  `tester.widget<PageView>(…).controller!.jumpToPage(8)` — index 8 is "Proof & Experiences", the
  slide that hosts the theme-reading `YouTubePlaylistSection` (deck order: cover 0, closing CTA 1,
  chapters 0-6 at 2-8);
- a new invariance case compares every painted color on slide 7 under `themeManager.light` and
  `.dark`;
- a second new case asserts `YouTubePlaylistSection` is `findsNothing` on slide 1 and
  `findsOneWidget` on slide 8, so the comparison cannot pass vacuously the way the slide-1 case
  could.

`flutter test test/features/kalpataru/kalpataru_page_test.dart` → **+12, all passed**.

### F3 (major) — a stored preference was dropped when the prefs read exceeded 300 ms

**Fixed: the gate is now the first frame, not the clock.** `loadFromPrefs` is awaited *before*
`runApp`, so the budget never shortened the launch — the launch waited for the read either way — and
discarding a late result meant paying the full latency and then rendering the whole launch as
`system`, i.e. pref Dark coming up light on an OS-light device.

- `theme_manager.dart`: `_loadWindowClosed` becomes `_budgetElapsed` (diagnostic only) plus
  `_firstFrameRendered`, set by the new `markFirstFrameRendered()`. A read is applied unless the
  first frame has already painted; only then is it deferred to the next launch, which is the
  mid-session flip the rule was really about.
- `main.dart`: `_SpiritualAppState.initState` registers a post-frame callback that calls
  `markFirstFrameRendered()`.
- The slow-read notice stays on `debugPrint`, which routes to `print` and therefore **does** appear
  in `logcat`/`oslog` on a release build — the review's "silent in release" reading of `debugPrint`
  is not how Flutter's `debugPrint` behaves.
- Physical-device measurement of the read is still not available here; recorded as a follow-up.

`theme_manager_test.dart` replaces its late-path case with two: a `budget: Duration.zero` read **is**
applied and does notify, and a read landing after `markFirstFrameRendered()` is **not** applied, does
not notify, and still sets `hasStoredPreference`. `flutter test test/core/theme/theme_manager_test.dart
test/core/theme/theme_preference_persistence_property_test.dart` → **+35, all passed**.

### F4 (major) — the light widget-fill allowlist compared the test to itself

**Fixed by reading the source**, the pattern `kalpataru_page_test.dart` already uses for
`fixedPalette`. `light_palette_golden_test.dart` gains, per allowlisted fill row: the file the site
names is resolved and read; every old bespoke-cream literal must be absent from it; and
`colors.<token>` must appear in it. Plus one case asserting neither `home_page.dart` nor
`profile_screen.dart` paints any `Color(0x…)` literal outside the four documented
experience-card exemptions, and one asserting each row's `newValue` equals the token's actual value
in `AppColorTokens.light.tokenMap`.

Negative control, because an assertion that has never failed proves nothing: replacing
`colors.parchment` with `const Color(0xFFFFF8F0)` in `home_page.dart` fails the test with
`0xFFFFF8F0 is back in home_page.dart … home_page.dart:1454 event card`, and the raw-literal case
fails too. The edit was reverted (`git diff --stat` clean). `flutter test
test/core/theme/light_palette_golden_test.dart` → **+69, all passed**.

### F5 (major) — scroll smoothness unmeasured

**Attempted, newly blocked, recorded with the reason.** The reviewer is right that
`dumpsys gfxinfo … framestats` does not need the VM Service. It does need the profile build
installed, and the only AVD on this machine (`Pixel_9` = `emulator-5554`) is currently running
**another worktree's** session of the same `applicationId`:

```
pgrep -fl flutter  → flutter_tools … run -d emulator-5554 --debug --route /reminders
                      (.worktrees/daily-reminders-token-fix)
adb shell dumpsys activity activities → topResumedActivity=com.spiritual.app/.MainActivity
```

Installing a profile APK of `com.spiritual.app` evicts that session, and measuring the app that *is*
installed would measure another branch's code. Recorded in `runtime-verification.md` item (h) with
the exact command sequence to run, and as a follow-up in the new decisions table.

### F6 (minor) — FEAT-007 contradicted its own report

`features/FEAT-007.json` is now `"status": "blocked"` with a `blocked_reason` that states which
items remain unobserved and where each one's decision is recorded.

### F7 (minor) — the iOS quote figures cited a file that did not contain them

`ios-contrast-quote.txt` is regenerated and now holds the quote measurement. The card's ground is a
photograph behind a scrim, where no colour is modal in a row, so `textscan.py` reports nothing and
`boxscan.py` reports ink-vs-ink at 1.00:1 — both confirmed by running them. `quotescan.py` (new)
splits each row on luminance instead: ink `#DFDAD3` on scrim `#3F372E`-`#463C32`, **7.7:1 to 8.4:1**
across all four OCR'd glyph bands. The report's 8.6-9.6 figure was slightly high and is corrected;
the conclusion is unchanged.

The missing quick-action disc item is added to the iOS list as item (a2), measured at the disc band
y 1540-1790 (OCR puts the labels at y=1798-1851): `ios-combo-2-home-top.png` brightest pixel
`#A79F96`, relLuma 0.352, **0.00%** of the band above 0.75, against `#FFFFFF` and 65.62% at identical
coordinates in `ios-combo-1-home-top.png` (`ios-quickaction-discs.txt`).

### F8 (major) and F9 (minor) — the two product decisions

Not implemented. Both change what a user sees or how they navigate, so they were raised with the
user via `send_message` rather than decided here:

- **F8** — `/settings/theme` has one entry point (`profile_screen.dart:348`) behind Profile's
  `LoginGate`, so a signed-out user cannot override the OS in either direction.
- **F9** — under OS light with the preference on Dark, five native-splash frames paint at mean luma
  247 before the dark app does. The splash background resolves from the launch theme before
  `MainActivity.onCreate`, so the in-app preference cannot reach it.

### F10 (minor) — the overlay-style restore was partial

- `onboarding_screen.dart`: `_restoreStyle` is gone. `dispose()` now computes
  `overlayStyleFor(themeManager.resolvedBrightness)` at exit, so an OS flip while the slides are on
  screen under a `system` preference no longer restores the pre-flip chrome.
- `onboarding_screen_test.dart` gains a case for exactly that: pump under `system`/light, flip to
  dark with `onSystemBrightnessChanged`, dispose, and assert the restored nav-bar color is
  `AppColorTokens.dark.background`. `flutter test …/onboarding_screen_test.dart` → **+7, all
  passed**.
- `now_playing_screen.dart` is left untouched — it is outside this branch's diff — and `design.md`
  is corrected instead: the table row now says the file was not changed, and the "both screens
  restore" claim is replaced with a correction naming the three pop-back captures that show the root
  `AnnotatedRegion` reasserting.

### F11 (minor) — residual items were a list, not decisions

`runtime-verification.md` gains "Decisions on the residual unobserved items": one row per item,
each marked **Accepted**, **Follow-up** (with where and how) or **Product decision, raised with the
user**, with the evidence or the reason behind the call.

### F12 (minor) — 164 MB of screenshots on the branch

`.agents/tasks/dark-theme-overhaul/.gitignore` (new) ignores `*.png` and the two compiled Swift
helpers (`ocr`, `frames`), and `git rm --cached` untracks the **149** PNGs. The frames stay on disk
in the worktree, so the review can still read and re-measure them; the markdown reports, the contrast
dumps and the capture scripts stay tracked. Rewriting the already-committed history (`filter-repo`)
is deliberately NOT done here — it is destructive, and it is the caller's call at merge time.

### Gates re-run after all of the above

| Gate | Command | Result |
|---|---|---|
| Token scan | `dart run tool/audit/theme_token_scan.dart` | 150 files, **0 blocking hits**, 31 warnings, 82 suppressions — unchanged. `theme-token-scan.md` moves by two lines only (the `_restoreStyle` field's removal shifted two onboarding suppression line numbers) |
| Static analysis | `flutter analyze --no-pub` | **298 issues, 1 error** — identical file-and-rule set to `analyze-after-keeprules.txt`, diffed after stripping line numbers: **no new diagnostic**. The one error is the pre-existing `lib/test_audio_infrastructure.dart:103` (`analyze-after-review-fixes.txt`) |
| Full suite | `flutter test --reporter compact` | **+1848 ~1 -2** against the recorded +1833 ~1 -2 — 15 new passing cases, same two `[E]` lines, both documented baseline failures (`protected_asset_preservation_test.dart` load failure, `widget_test.dart`'s stock counter smoke test). Trimmed to `test-after-review-fixes-summary.txt`; the 3 MB raw log was not committed |

## Iteration 2b — the two product decisions, answered by the orchestrator

### F8 — Appearance while signed out: **implemented**

Decision: add it, but only by mirroring an existing pre-login surface, and only if Language is
reachable there. It is — `/language-selection` is a top-level route (`router.dart:121`), shown on
first run before any session, and the iOS pass already captured it as "First-run Choose Your
Language" in both palettes.

So `language_selection_screen.dart` gains one `TextButton.icon` below the Continue button, gated on
`if (!widget.isFromSettings)`: the same `context.push('/settings/theme')`, the same
`Icons.brightness_6_outlined`, and the same `appearance` translation key Profile already uses. No new
route, no new screen, no gating logic — `ThemeManager` is on `SharedPreferences` and has never been
auth-dependent. Settings mode omits the entry because the user arrived from Profile, which lists
Appearance directly above the Language row. The label takes `colors.accentText` (5.00:1 on the light
canvas, 9.31:1 on the dark one, per `contrast-dump.md`).

New `test/features/language/language_selection_screen_test.dart`, 4 cases: the entry is present on
first run, tapping it opens `ThemeSettingsPage` with its three options, choosing **Dark** there with
no session applies it *and* writes `flutter.theme_preference = dark`, and settings mode does not
repeat the entry. `flutter test …/language_selection_screen_test.dart` → **+4, all passed**.

### F9 — splash frames: **measured, and the suggested fix has nothing to apply to**

Decision: do not darken or neutralise the splash for everyone; instead apply the resolved night mode
as early as Android allows (`Application.onCreate`, or `setTheme()` in `MainActivity.onCreate` before
`super`) so the frames painted once the process is alive follow the stored preference; one attempt,
then revert and document.

Measuring the frames first settles it without touching the launch path
(`splash-window-diagnosis.txt`):

| Frame | Modal colour, 7px grid | Centre relLuma | Edge relLuma |
|---|---|---|---|
| `persist-2.png` … `persist-6.png` (combo 5, the bright five) | **92.1% `#FFFFFF`** | 0.431 (icon) | 1.000 |
| `android-g-combo6-launch-frame02-splash.png` (combo 6) | **92.0% `#151210`** | 0.381 | 0.006 |

`#FFFFFF` and `#151210` are `android:windowSplashScreenBackground` in `values-v31/styles.xml` and
`values-night-v31/styles.xml` verbatim, and the centre carries `windowSplashScreenAnimatedIcon`.
Those five frames are the **Android 12+ system splash window** — created by the system from the
activity theme it resolves out of the manifest *before the app process exists* (the emulator is API
37, the path every modern device takes). `Application.onCreate` and `MainActivity.onCreate` both run
after that window is already on screen, so neither can repaint it; the activity's own window
background (`NormalTheme` → `@color/window_background`), which `setTheme()` *could* reach, never
appears as a frame of its own in the capture set — the trace is launcher (134.2) → five splash frames
(247.4) → the dark app.

So the early-apply was not implemented: there is no post-process frame for it to change, and adding
an unverifiable change to the launch path is the regression risk the decision's own bound names.
The one remaining lever is `Activity.getSplashScreen().setSplashScreenTheme(…)` (API 31+), which sets
the theme for this activity's **next** splash. It is recorded as a follow-up rather than shipped
blind: its effect only shows on the launch after the one that sets it, and it could not be measured
here — all three Android emulator sessions on this machine belong to other worktrees, so an install
would evict them (the same blocker as item (h)). Today's behaviour stands as a known limitation, with
the numbers above, in `runtime-verification.md` under item (g) and in the decisions table.

### Gates after these two

| Gate | Result |
|---|---|
| `dart run tool/audit/theme_token_scan.dart` | 150 files, **0 blocking hits**, 31 warnings, 82 suppressions. The report moves by one line (the new button shifted one suppression line number in `language_selection_screen.dart`'s neighbourhood) |
| `flutter analyze --no-pub` | **298 issues, 1 error** — the same pre-existing one, no new diagnostic |
| `flutter test --reporter compact` | **+1852 ~1 -2**, the same two documented baseline failures (`test-after-review-fixes-summary.txt`) |
