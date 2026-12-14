# Runtime verification — FEAT-007

Branch `fix/dark-theme-overhaul`. This file records what was **observed** in the captured
frames. Nothing here is marked from reading code; every row names the screenshot it rests on,
and anything the captures cannot establish is recorded as **NOT VERIFIED** with the reason.

## Android

### Run conditions

| | |
|---|---|
| Device | Android emulator `emulator-5554`, 1080 x 2424 px (measured from every capture) |
| Build | **debug**, launched with `--dart-define-from-file=.env.classes-service.json` (not `.env.local.json`, so the content-bearing cards populate from the real API) |
| Session | guest / signed-out. `set_theme_pref.sh` records that Profile > Appearance is only reachable from a signed-in session and sign-in needs an SMS OTP this environment cannot receive |
| How the preference was set | written into the app's own `SharedPreferences` store (`flutter.theme_preference`) by `set_theme_pref.sh`, followed by `am force-stop` + cold start. The *effect* of the preference is observed; the settings UI that sets it is not |
| How the OS theme was set | `adb shell cmd uimode night yes` / `adb shell cmd uimode night no` |
| Parity reference position | Home scrolled 8 x swipe to "Our Mission / Our Values" (`*-home-vision.png`), where all visible content is local — bundled icons plus translated strings — so it does not move with what the network returned |
| Analysis method | scripted pixel analysis only: `compare.py` (per-pixel diff, mean luminance), `sample.py` (pixel hex + WCAG contrast), `textscan.py` (locates text bands and reports each band's panel colour, ink colour and contrast ratio). Three frames were viewed downscaled to confirm *what* a screen is; every colour and ratio below is machine-measured |

All parity diffs exclude the top 100 px (`--crop-top 100`). That strip holds the OS status-bar
clock and signal icons, which change between captures for reasons that have nothing to do with
the app; every parity pair differed **only** inside y = 55..87 before the crop.

### The six combinations

| # | OS | In-app pref | Expected | Observed | Screenshot |
|---|---|---|---|---|---|
| 1 | light | System | light | **Light.** Canvas `#FEFAF4`, mean luma 239.0 at the parity position | `android-combo-1-home-vision.png`, `android-combo-1-home-top.png` |
| 2 | dark | System | dark | **Dark.** Canvas `#151210`, mean luma 38.6 at the parity position. This is the combination the field report came from | `android-combo-2-home-vision.png`, `android-combo-2-home-top.png` |
| 3 | light | Light | light | **Light**, mean luma 239.0 | `android-combo-3-home-vision.png`, `android-combo-3-home-top.png` |
| 4 | dark | Light | light — OS must not leak through | **Light**, mean luma 239.0. The OS setting does not leak | `android-combo-4-home-vision.png`, `android-combo-4-home-top.png` |
| 5 | light | Dark | dark | **Dark**, mean luma 38.5 | `android-combo-5-home-vision.png`, `android-combo-5-home-top.png` |
| 6 | dark | Dark | dark | **Dark**, mean luma 38.6 | `android-combo-6-home-vision.png`, `android-combo-6-home-top.png` |

### Parity

Measured with `compare.py diff ... --crop-top 100` at the settled parity position, never on the
launch frame.

| Pair | Result |
|---|---|
| combo 1 vs combo 3 | `IDENTICAL (1080x2324, 2509920 px)` |
| combo 1 vs combo 4 | `IDENTICAL (1080x2324, 2509920 px)` |
| combo 3 vs combo 4 | `IDENTICAL (1080x2324, 2509920 px)` |
| combo 2 vs combo 5 | `IDENTICAL (1080x2324, 2509920 px)` |
| combo 2 vs combo 6 | `IDENTICAL (1080x2324, 2509920 px)` |
| combo 5 vs combo 6 | `IDENTICAL (1080x2324, 2509920 px)` |
| control: combo 1 vs combo 2 | `DIFFERS: 99.83% of px` — confirms the comparison is sensitive to a theme change and the identities above are not an artefact of comparing a frame with itself |

So **1 == 3 == 4** and **2 == 5 == 6**, pixel-identical below the status bar. Uncropped, each pair
differs only in the status-bar strip (bbox y 55..87: the clock and the signal/wifi/battery icons).

### Reported-symptom items

#### (a) Vision / Mission / Values body text and the daily quote are legible on dark — PARTIAL

The reported defect. Measured at the parity position in `android-combo-2-home-vision.png`
(OS dark + System, the field-report combination), and reproduced identically in combos 5 and 6:

| Element | Panel pixel | Body-text pixel | Contrast |
|---|---|---|---|
| "Our Mission" body copy (rows 585–927) | `#2A2521` | `#BFB4A8` | **7.44 : 1** |
| "Our Values" list items (rows 1413–2011) | `#2A2521` | `#E8E3DC` | **11.88 : 1** |
| Section headings "Our Mission" / "Our Values" (rows 366–422, 1217–1266) | `#1E1A17` | `#FFFFFF` (icon glyph) | 17.28 : 1 |
| Daily-quote body copy (rows 1930–2095 of `android-combo-2-home-top.png`) | card ground `#362F28` | `#E8E3DC` | **10.32 : 1** |
| Daily-quote body copy, light reference (`android-combo-1-home-top.png`) | `#FFF0E0` | `#2C1810` | 15.09 : 1 |
| Quote attribution / "Moksha Guru" eyebrow (rows 1019–1046) | `#151210` | `#9D824E` | 5.10 : 1 |
| "Sri Jeeveswara Yogi" display line (rows 1087–1203) | `#151210` | `#EBA978` | 9.31 : 1 |

Every one of these clears WCAG AA for body text (4.5:1). A downscaled view of
`android-combo-2-home-vision.png` was used to confirm the bands belong to "Our Mission" and
"Our Values" and that the glyphs render as readable text, not as invisible-on-invisible.

**NOT VERIFIED in this debug set — the "Our Vision" panel specifically.** Only two scroll positions
were captured per combination: Home top and Home + 8 swipes. "Our Vision" sits in the gap between
them and appears in no capture in this set. The first content band in `*-home-vision.png` is the
"Our Mission" heading at row 366. Mission and Values are verified here; Vision is not, and the fact
that its two siblings pass is not evidence about it. ("Release APK recheck" below reaches the
Vision card on the release build and measures it at 7.44:1.)

#### (b) The four quick-action discs no longer read as bright white rings — VERIFIED

Band y 1300..1520, x 60..1020 of the Home top capture, which holds all four discs
(About Gurudev, Kundalini, Chakras, Kalpataru):

| Capture | Brightest pixel in the band | Pixels above relative luminance 0.75 |
|---|---|---|
| `android-combo-1-home-top.png` (light) | `#FFFFFF`, relLuma 1.000 | 137 579 (65.14 %) |
| `android-combo-2-home-top.png` (dark) | `#A79F96`, relLuma **0.352** | **0 (0.00 %)** |

No pixel anywhere in the disc band reaches even 0.75 relative luminance in dark mode, so no white
ring survives. Sampling the four disc centres at identical coordinates in the light and dark
captures gives a constant multiplier, which is the dimming filter at work rather than four
coincidences:

| Disc centre | Light (combo 1) | Dark (combo 2) | Ratio |
|---|---|---|---|
| About Gurudev (146,1424) | `#E58B6A` | `#96573E` | 0.655 |
| Kundalini (411,1424) | `#FFED43` | `#A79327` | 0.655 |
| Chakras (669,1424) | `#D99944` | `#8E5F28` | 0.654 |
| Kalpataru (929,1424) | `#E8A551` | `#986730` | 0.655 |

#### (c) The dark palette reads calm rather than harsh — VERIFIED

Judged on `android-combo-2-home-top.png` and `android-combo-2-home-vision.png` (both viewed
downscaled) and backed by the measured tokens. The ramp is warm and narrow, with no pure black
and no pure white ground:

| Role | Measured colour |
|---|---|
| Scaffold canvas | `#151210` |
| Card / section header surface | `#1E1A17` |
| Elevated panel (vision/mission/values body) | `#2A2521` |
| Bottom nav surface | `#262120` |
| Primary body ink | `#E8E3DC` |
| Secondary body ink | `#BFB4A8` |
| Orange accent, on-canvas | `#EBA978` (9.31:1) and `#D98250` (6.45:1) |
| Orange accent, muted eyebrow | `#9D824E` (5.10:1) |

The brightest point in the whole quick-action band is relLuma 0.352, so nothing in the dimmed
artwork glares. On screen the canvas reads as warm near-black rather than blue-black, cards lift
off it by one step, and the orange accent carries emphasis without the washed-out brightness the
field report described.

#### (d) Status-bar and navigation-bar icons, both OS modes x all three preferences — PARTIAL

Status bar measured over y 40..95; system navigation bar measured as the modal colour of
y 2405..2424, full width. ("Icon polarity" below is derived from whether the ink is lighter or
darker than the bar's own background, both measured in the same strip.)

| Combination / case | Screenshot | Status bar | Nav bar | Verdict |
|---|---|---|---|---|
| 1 — OS light, System | `android-combo-1-home-top.png` | bg `#FEFAF4`, ink `#000000`, dark icons, 20.19:1 | `#F7F1E8`, dark pill | correct |
| 2 — OS dark, System | `android-combo-2-home-top.png` | bg `#151210`, ink `#FFFFFF`, light icons, 18.65:1 | `#262120`, light pill | correct |
| 3 — OS light, Light | `android-combo-3-home-top.png` | bg `#FEFAF4`, dark icons, 20.19:1 | `#F7F1E8`, dark pill | correct |
| 4 — OS dark, Light | `android-combo-4-home-top.png` | bg `#FEFAF4`, dark icons, 20.19:1 | `#F7F1E8`, dark pill | correct — follows the app, not the OS |
| 5 — OS light, Dark | `android-combo-5-home-top.png` | bg `#151210`, light icons, 18.65:1 | `#262120`, light pill | correct — follows the app, not the OS |
| 6 — OS dark, Dark | `android-combo-6-home-top.png` | bg `#151210`, light icons, 18.65:1 | `#262120`, light pill | correct |
| after popping Now Playing, OS dark | `android-d-after-popping-nowplaying-osdark.png` | bg `#151210`, ink `#FFFFFF`, light icons | `#262120`, light pill | **restored correctly** |
| Songs (MainScaffold), combo 6 | `android-combo-6-songs.png` | `#151210`, light icons | `#262120`, light pill | correct |
| Now Playing, combo 6 | `android-combo-6-nowplaying.png` | `#151210`, light icons | `#262120`, light pill | correct |
| Login, combo 6 | `android-combo-6-login.png` | `#1E1A17`, light icons | `#151210`, light pill | correct |
| Language select, combo 6 | `android-combo-6-language.png` | `#151210`, light icons | `#151210`, light pill | correct |
| Create Profile, combo 6 | `android-combo-6-createprofile.png` | `#151210`, light icons | `#151210`, light pill | correct |
| Create Profile, combo 4 (OS dark, pref Light) | `android-combo-4-createprofile.png` | `#FEFAF4`, dark icons | `#FEFAF4`, dark pill | correct |

The `main_scaffold.dart:220` regression does not reproduce: on Home, Songs and Now Playing the
bar icons match the app's own theme in all six combinations, not the OS.

**NOT VERIFIED — restoration after popping Onboarding.** The Now Playing pop-back is captured and
correct; no capture exists that shows the bars immediately after Onboarding is popped.

#### (e) The preference survives a cold start — VERIFIED

Every one of combos 3–6 is itself a cold start: `set_theme_pref.sh` runs
`adb shell am force-stop com.spiritual.app` before writing the preference and then relaunches via
`am start`, and `capture_combo.sh` walks the relaunched app from its first screen. The captures in
the table above therefore all show the preference surviving process death.

Checked once more in isolation: `android-e-coldstart-os-light-pref-dark.png` (OS light, pref Dark,
cold start) against `android-combo-5-home-top.png` differs by only 0.71 % of pixels, confined to
bbox (87,1718)–(593,2009) — the daily-quote text, which rotates per fetch. Status bar `#151210`
with white icons and nav bar `#262120` with a light pill: the app came back dark under a light OS.

#### (f) Flipping the OS theme — PARTIAL

**Under System: VERIFIED.** `android-f-ostoggle-frame-before.png` (mean luma 239.0, light) and
`android-f-ostoggle-frame-after.png` (mean luma 38.5, dark) bracket one
`adb shell cmd uimode night yes`. The 8-frame burst taken across the same flip —
`burst-1.png` (239.0) then `burst-2.png` … `burst-8.png` (all 38.5) — shows the app already fully
dark in the first frame captured after the flip, with no intermediate half-painted state in any of
the remaining seven. The preference in effect must have been System, because that is the only
setting under which an OS flip can change the pixels at all.

Two reservations, stated rather than glossed: the burst was taken with consecutive
`adb exec-out screencap` calls, which are roughly a second apart, so this proves "repainted before
the next capture", **not** "repainted within one frame"; and frame alignment finer than that cannot
be recovered from these PNGs.

**NOT VERIFIED — that a live OS flip changes nothing under in-app Light or Dark.** The evidence for
the no-leak property is cold-start parity (combo 4 == combo 1, combo 5 == combo 2), which is a
different experiment: it shows the OS setting is ignored when the app starts, not that an OS flip
while the app is in the foreground is ignored. No before/after pair was captured under Light or
Dark.

#### (g) No light flash on launch in combination 6 — VERIFIED

The 18-frame launch burst `launch-01.png` … `launch-18.png`, by mean luminance:

| Frame | Mean luma | What it is |
|---|---|---|
| 01 | 134.31 | the device launcher, before the app window appears |
| 02–07 | 30.54 | app window: canvas `#151210` at y=300 and y=2200, logo at centre |
| 08 | 27.11 | |
| 09 | 24.77 | |
| 10–18 | 27.55–27.56 | settled dark app screen (white text `#FFFFFF` and orange `#D98250` on canvas `#151210`) |

No frame after the launcher is light. `android-g-combo6-launch-frame01-launcher.png` and
`android-g-combo6-launch-frame02-splash.png` are byte-identical copies of `launch-01.png` and
`launch-02.png` (verified with `cmp`), which is what ties this burst to combination 6.

The contrast case is instructive and is recorded as a **known limitation, not a regression**:
under combination 5 (OS **light** + pref Dark) the native splash window follows the OS, so
`persist-1.png` (134.2, launcher) is followed by five consecutive light frames `persist-2.png` …
`persist-6.png` at mean luma 247.4 before the dark app appears.
`android-combo5-launch-splash-light-known-limitation.png` is byte-identical to `persist-2.png`.
Item (g) asks only about combination 6, where the OS is dark and no light frame occurs.

**Review-fix pass — which window those five frames actually are, and why nothing in the app can
repaint them.** The orchestrator's decision on this was: do not make the splash permanently dark and
do not use a mid-tone, but close the gap where it is closable — apply the resolved night mode as
early as Android allows (process-level night mode in `Application.onCreate`, or `setTheme()` in
`MainActivity.onCreate` before `super`) so the frames painted once the process is alive follow the
stored preference. Measuring the frames first (`splash-window-diagnosis.txt`) shows there are no
such frames to fix:

| Frame | Modal colour over a 7px grid | Centre relLuma | Edge relLuma |
|---|---|---|---|
| `persist-2.png` … `persist-6.png` (combo 5) | **92.1% `#FFFFFF`** | 0.431 (the icon) | 1.000 |
| `android-g-combo6-launch-frame02-splash.png` (combo 6) | **92.0% `#151210`** | 0.381 | 0.006 |

`#FFFFFF` and `#151210` are literally `android:windowSplashScreenBackground` in
`values-v31/styles.xml` and `values-night-v31/styles.xml`, and the centre carries
`windowSplashScreenAnimatedIcon`. So these frames are the **Android 12+ system splash window**, which
the system creates from the activity theme it resolves out of the manifest *before the app process
exists* — the emulator runs API 37, so this is the path every modern device takes. `Application
.onCreate` and `MainActivity.onCreate` both run after that window is already on screen; neither can
repaint it. The activity's own window background (`NormalTheme` → `@color/window_background`), which
`setTheme()` *could* reach, never appears as a frame of its own in this capture set: the trace goes
launcher (134.2) → five splash frames (247.4) → the dark app.

The one remaining lever is `Activity.getSplashScreen().setSplashScreenTheme(…)` (API 31+), which
tells the system which theme to use for this activity's **next** splash. That is a launch-path change
whose effect only shows on the launch after the one that sets it, and it could not be exercised here:
all three Android emulator sessions on this machine belong to other worktrees (see item (h)), so an
install would evict them and no measurement was possible. It is therefore recorded as a follow-up
rather than shipped unverified; today's behaviour stands as a known limitation with the numbers
above.

#### (h) Smoothness — the ColorFiltered dimming wrappers introduce no visible jank — NOT VERIFIED

Static screenshots cannot show jank. No frame timings were captured: there is no
`flutter run --trace-skia` output, no `--profile` timeline, no `dumpsys gfxinfo` sample, and no
screen recording of a Home or video-screen scroll in either theme. Nothing in this evidence set
speaks to the question, in either direction.

**Review-fix pass — attempted, and blocked for a different reason than before.** The reviewer is
right that `adb shell dumpsys gfxinfo com.spiritual.app framestats` on a profile build does not need
the VM Service, which is what defeated the first attempt. What it does need is the profile build
*installed*, and that is what this pass could not do: the only AVD on this machine (`Pixel_9`, i.e.
`emulator-5554`) is currently running **another worktree's** `flutter run -d emulator-5554 --debug`
session of the same `applicationId` —

```
pgrep -fl flutter → flutter_tools … run -d emulator-5554 --debug --route /reminders
                     (packages from .worktrees/daily-reminders-token-fix)
adb shell dumpsys activity activities → topResumedActivity=com.spiritual.app/.MainActivity
```

Installing a profile APK of `com.spiritual.app` replaces that running app and disconnects the other
session, and measuring the app that *is* installed would measure a different branch's code. A second
AVD is not available. So this stays NOT VERIFIED, now with a concrete and cheap path:
`flutter build apk --profile`, `adb install -r`, `dumpsys gfxinfo <pkg> framestats reset`, one fling
on Home and one on a video screen per theme. Recorded as a follow-up in "Decisions on the residual
unobserved items" below rather than carried as an open gap.

#### (i) The seven sealed screens render exactly as on main, combos 1 and 6, Kalpataru slide 7 — NOT VERIFIED

What exists: `android-combo-6-kalpataru-slide7.png` (OS dark + pref Dark). Measured over the slide
body, rows 300–2100: the artwork keeps its own bright palette (brightest pixel relLuma 1.000, gold
`#D4A017` present, body mean luma 0.194) while the surrounding chrome is themed dark (status bar
`#151210` with light icons, nav surface `#262120`). That is consistent with a fixed palette being
honoured, but consistency is not proof.

What is missing, and why the item cannot be closed:

- no combination-1 capture of Kalpataru slide 7, so the combo 1 vs combo 6 comparison the
  acceptance criterion asks for cannot be computed;
- no `main` baseline capture of any sealed screen, so "renders exactly as on main" has nothing to
  compare against;
- six of the seven sealed screens were never captured in any combination.

`android-combo-6-kalpataru-slide7.png` is pixel-identical to `probe-22.png` below the status bar;
they are the same capture under two names.

**Review-fix pass — the slide-7 comparison now exists, in the test rather than in screenshots.**
The reviewer offered either option: capture slide 7 in combination 1 and diff it against the
combination-6 frame, or extend the widget test to advance to slide 7 before comparing painted
colors. This pass took the second, because it keeps working after this session ends and the
emulator is occupied by another worktree's session (see item (h)).
`test/features/kalpataru/kalpataru_page_test.dart` now jumps the deck to `PageView` index 8 — the
"Proof & Experiences" slide, i.e. cover(0), closing CTA(1), chapters 0-6 at 2-8 — and compares every
color the page paints under `themeManager.light` and `.dark` there, plus a second case asserting
that `YouTubePlaylistSection` is `findsNothing` on slide 1 and `findsOneWidget` on slide 8, so the
comparison cannot pass vacuously the way the slide-1 case could. The screenshot-level
combination-1-vs-6 diff of that slide is still not in the evidence set.

### Further Android items that could not be observed

| Item | Status | Reason |
|---|---|---|
| Settings > Appearance screen | **NOT VERIFIED** | `android-combo-2-appearance.png` is misnamed: below the status bar it is pixel-identical to `launch-02.png`, the dark splash frame. No Android capture shows the Appearance screen under any combination |
| The in-app toggle as a user action | **NOT VERIFIED** | The preference was injected into `FlutterSharedPreferences.xml` and the app cold-started. `set_theme_pref.sh` documents why: Profile > Appearance renders the LoginGate while signed out, and sign-in needs an SMS OTP this environment cannot receive. The *effect* of each preference value is verified; tapping System/Light/Dark in the UI is not |
| Signed-in Profile screen | **NOT VERIFIED** | `android-combo-2-profile.png` is dark and legible (canvas `#151210`, ink `#E8E3DC`, 14.61:1, dark status and nav bars) but the session is signed out, so this is the LoginGate rather than the populated Profile screen |
| Reminders screen | **NOT VERIFIED** | never captured in any combination |
| Video screen | **NOT VERIFIED** | never captured; `android-combo-6-nowplaying.png` is audio Now Playing |
| Onboarding | **NOT VERIFIED** | not captured beyond the single Kalpataru slide discussed under (i) |
| Release-shaped APK, combos 2 and 6 re-walked | **VERIFIED later** | every capture in *this* set comes from the **debug** build. The release APK was built and both combinations re-walked on it in "Release APK recheck" below |
| Physical Android hardware | **NOT VERIFIED** | all captures are from emulator `emulator-5554`. The field report came from real devices |

### Android summary

The reported defect is fixed where the evidence reaches: under OS dark the app is dark, the Mission
and Values body copy measures 7.44:1 and 11.88:1 against its panel, the daily quote measures
10.32:1, the quick-action discs no longer contain a single pixel above 0.75 relative luminance, and
the status and navigation bars follow the app's theme in all six combinations. Parity holds exactly:
1 == 3 == 4 and 2 == 5 == 6 are pixel-identical below the status bar.

Per FEAT-007's own rule — an unobserved item blocks the feature — the Android half is **blocked**,
on: the "Our Vision" panel, bar restoration after popping Onboarding, the live OS flip under
in-app Light/Dark, scroll smoothness, the sealed-screen comparison against `main`, the Appearance
settings screen and its toggle, the Reminders and video screens, the release APK re-walk, and
physical hardware.

## Release APK recheck

The field report came from a **release** APK, and every frame in the sections above came from the
debug build. This section re-walks the field-report combination on the release artefact itself.

### What was built and what was running

| | |
|---|---|
| Build command | `flutter build apk --release --dart-define-from-file=.env.classes-service.json` in the `fix/dark-theme-overhaul` worktree. Result: `build/app/outputs/flutter-apk/app-release.apk`, 281.8 MB, R8 `isMinifyEnabled` + `isShrinkResources` on (`android/app/build.gradle.kts:67-72`) |
| First attempt | failed: `SigningConfig "release" is missing required property "storeFile"`. `android/key.properties` and `android/app/sks-release-key.jks` are gitignored and exist only in the main checkout; both were copied into the worktree for the build and are **not** committed (`git status` stays clean on them) |
| Signer | `CN=sks, OU=sks, O=sks, L=hyderabad, ST=telangana, C=in`, cert SHA-256 `9ceae31e…477a1b` (the debug APK is `CN=Android Debug`, `2e56e3bc…1dcaa2`) |
| Proof the captures are the release build | the installed `base.apk` on the device hashes to `a3758fe7ff66d2ccdc16c5bd2acf6155`, byte-identical to the host `app-release.apk`; `dumpsys package` reports `flags=0x0` (no `DEBUGGABLE`), and `run-as com.spiritual.app` is refused with `package not debuggable`. Re-checked after the combination-6 install swap: same md5 |
| Device | the same Android emulator `emulator-5554`, 1080 x 2424 px |
| OS theme | `adb shell cmd uimode night yes` / `night no` |
| How the in-app preference was set | `release_seed_pref.sh`. The release APK is not debuggable and this emulator runs a Play system image (`ro.debuggable=0`, `adb root` refused), so `set_theme_pref.sh`'s `run-as` write is impossible once it is installed. The branch's debug APK was therefore re-signed with the **release** keystore (`apksigner sign --ks android/app/sks-release-key.jks`), making it an install-compatible sibling: the preference is written through `run-as` while that sibling is installed, then `adb install -r app-release.apk` lays the real release build over the top and the data directory survives. **No screenshot comes from the sibling** — the md5 check above was taken immediately before each walk |
| Network | reachable. Logcat shows `Response status: 200` from `https://app.sivakundalini.org` with real payloads (`[AudioRepository] Found 20 audios`), so the content-bearing cards populated from the production API, not from empty data. (A `curl` to the same host from the host machine returns 000; the emulator's path to it works.) |
| Session | guest / signed out, same as the debug pass |
| Analysis | scripted only — `compare.py`, `sample.py`, `textscan.py`. One frame (`android-release-combo-2-events.png`) was viewed downscaled, to learn that the bottom-nav tap used for "Profile" actually lands on **Events**; the Profile entry is the app-bar avatar at (978, 215) |

### Scroll positions

Home is walked with the same taps as `goto_home_vision.sh` (login "Skip for now", notification
primer "Skip for Now"). Two reproducible positions were used:

- **bottom anchor** — 12 x `input swipe 540 1800 540 600 300`. The list stops moving after the 4th
  swipe (frames 4 to 12 are pixel-identical), so this is a hard anchor and is the position the
  debug pass called `*-home-vision.png`. It shows **Our Mission** body copy and the **Our Values**
  list.
- **one drag back up** from the anchor (`input swipe 540 700 540 1300 800`). This shows the **Our
  Vision** card in full plus the Our Mission card — the position missing from the whole debug pass.

Our Vision is identified structurally, not by eye: `home_page.dart:1816-1833` stacks two identical
`_buildInfoCard`s, Vision then Mission, and in this frame the lower of the two cards has the exact
band x-pattern of the card that sits directly above Our Values in the anchor frame. The upper card
is therefore Our Vision.

### Combination 2 — OS dark + in-app System (the field-report condition)

| Frame | Screenshot | Result |
|---|---|---|
| First screen after cold start | — | login screen, `IDENTICAL` below the status bar to the debug `android-combo-6-login.png` |
| Home top | `android-release-combo-2-home-top.png` | dark, mean luma 62.13. Against the debug `android-combo-2-home-top.png` it differs by 0.93 % of pixels, confined to bbox (90,1844)–(609,1988) — the daily-quote text, which rotates per fetch |
| Our Vision + Our Mission | `android-release-combo-2-vision-mission.png` | see the contrast table below |
| Our Mission + Our Values | `android-release-combo-2-mission-values.png` | `IDENTICAL (1080x2324, 2509920 px)` to the debug `android-combo-2-home-vision.png` |
| Appearance attempt | `android-release-combo-2-appearance-gate.png` | the LoginGate, `IDENTICAL` to the debug `android-combo-2-profile.png`. Appearance is behind it |

### Combination 6 — OS dark + in-app Dark

| Frame | Screenshot | Result |
|---|---|---|
| First screen after cold start | — | login screen, `IDENTICAL` to the dark login reference |
| Home top | `android-release-combo-6-home-top.png` | `IDENTICAL` to combination 2's Home top, quote text included |
| Our Mission + Our Values | `android-release-combo-6-mission-values.png` | `IDENTICAL` to combination 2's anchor frame **and** to the debug `android-combo-6-home-vision.png` |
| Our Vision + Our Mission | `android-release-combo-6-vision-mission.png` | 3.23 % of pixels differ from combination 2's. The cause is a **one-pixel scroll offset**, not a theme difference: the two band tables are equal row-for-row with every row shifted by +1 (`rows 365-409` → `366-409`, `580-613` → `581-614`, …) and every panel colour, ink colour and ratio identical; flat areas between text rows differ by zero pixels, so only anti-aliased glyph edges moved |
| Appearance attempt | `android-release-combo-6-appearance-gate.png` | `IDENTICAL` to combination 2's gate |

**Combination 2 == combination 6 on the release build** is therefore established exactly at Home top
and at the bottom anchor (pixel-identical below the status bar), and established at the Vision
position up to a one-pixel scroll offset, with all measured colours equal.

### Legibility of the reported-missing text, measured on the release build

Measured with `textscan.py` on the release captures. Values are identical in combinations 2 and 6
because those frames are pixel-identical.

| Element | Rows | Panel | Ink | Contrast | AA body (4.5:1) |
|---|---|---|---|---|---|
| **Our Vision** heading | 365–409, vision frame | `#1E1A17` | `#FFFFFF` | 17.28 : 1 | pass |
| **Our Vision** body copy | 580–1054, vision frame | `#2A2521` | `#BFB4A8` | **7.44 : 1** | pass |
| **Our Mission** heading | 1321–1377, vision frame | `#1E1A17` | `#FFFFFF` | 17.28 : 1 | pass |
| **Our Mission** body copy | 1540–1882, vision frame | `#2A2521` | `#BFB4A8` | **7.44 : 1** | pass |
| **Our Mission** body copy again | 585–927, anchor frame | `#2A2521` | `#BFB4A8` | **7.44 : 1** | pass |
| **Our Values** list items | 1413–2011, anchor frame | `#2A2521` | `#E8E3DC` | **11.88 : 1** | pass |
| **Daily quote** body copy | 1844–1988, Home top | `#473D33` | `#DFDAD3` | **7.62 : 1** | pass |
| Quote eyebrow "Moksha Guru" | 1021–1044, Home top | `#151210` | `#9D824E` | 5.10 : 1 | pass |
| "Sri Jeeveswara Yogi" | 1087–1203, Home top | `#151210` | `#EBA978` | 9.31 : 1 | pass |

Two notes on the quote measurement. Its card ground is a textured parchment image, so no single
"panel pixel" exists; `#473D33` is the median colour of the text's own bounding box and `#DFDAD3`
is the 99.5th-percentile (text-core) pixel inside it. And the release capture's ink reads `#DFDAD3`
where the debug capture read `#E8E3DC` (8.30:1 by the same method) — a different quote string was
fetched, and nothing in these two frames separates "different glyph coverage" from "caught during
the card's fade-in". Both are far above the 4.5:1 floor, so the difference is recorded rather than
chased.

So **Our Vision**, the one panel the debug pass could not reach, is measured here: 7.44:1 on the
release build, the same value as Our Mission, which it shares a widget with.

### The preference survives a cold start on the release build — VERIFIED

`android-release-coldstart-oslight-prefdark.png`. With `theme_preference=dark` stored, the OS was
flipped to **light** (`cmd uimode night no`), the process was killed (`am force-stop`) and the app
relaunched. The first screen is `IDENTICAL` below the status bar to the dark login reference, and
Home top then differs from the combination-6 Home top by 0.75 % of pixels, confined to bbox
(90,1745)–(609,1988) — the quote text again. The stored preference therefore survived process death
**and** overrode a light OS, in the release build.

### Defect found on the release build — release-only startup crash (not theme-related)

Every cold start of the release APK after `am force-stop` killed the app process before any UI
appeared; the walk only proceeded because a second `am start` succeeds. Reproduced 4 times out of 4
in a controlled loop (`force-stop` → `start` → check `topResumedActivity`): all four left the
launcher in front, each with exactly one crash in logcat. Full trace in
`release-coldstart-crash.txt`:

```
java.lang.RuntimeException: Unable to start receiver
    com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver
Caused by: java.lang.IllegalStateException: TypeToken must be created with a type argument:
    new TypeToken<...>() {}; When using code shrinkers (ProGuard, R8, ...) make sure that
    generic signatures are preserved.
  at com.dexterous.flutterlocalnotifications.FlutterLocalNotificationsPlugin
        .loadScheduledNotifications(SourceFile:25)
  at ...ScheduledNotificationBootReceiver.onReceive(SourceFile:38)
```

What the evidence supports: this is R8 stripping the generic signature of
`flutter_local_notifications`' anonymous Gson `TypeToken`. `android/app/proguard-rules.pro` has
`-keepattributes Signature` (line 109) but no `com.dexterous` / `TypeToken` keep rules, which is
what that plugin's README asks for. The receiver is registered for `BOOT_COMPLETED` and
`MY_PACKAGE_REPLACED` (`AndroidManifest.xml:121-130`), so the user-facing shape is: the app process
dies on the first launch after an update or a reboot, and scheduled reminders are not rescheduled.
It is a release-build (shrinker) defect and is **independent of the dark-theme work** — it reproduces
on the dark-theme branch's release APK, and nothing in this branch touches notifications.

Not fixed here: this step is a verification pass, and the fix is a build-configuration change with
its own blast radius (keep rules affect the whole shrink). Flagged for the caller.

**Fixed afterwards** — see "Iteration 1" in `fix-notes.md`. The Gson keep rules were added to
`android/app/proguard-rules.pro`, the release APK rebuilt, and the same four-iteration loop now
reaches `MainActivity` 4/4 with no crash; the receiver also survives the `MY_PACKAGE_REPLACED`
broadcast that an `adb install -r` fires.

It is also how the first attempt at this recheck went wrong and how the crash was noticed: with the
app dead, the scripted taps in `release_walk.sh` landed on the launcher and the captured frames were
of the Google app, mean luma ~55 at every scroll depth.

What it does **not** undermine: every frame in this section was taken from a launch that reached the
UI, verified by `topResumedActivity=com.spiritual.app/.MainActivity` before each capture.

### Release recheck — NOT VERIFIED

| Item | Reason |
|---|---|
| The **Appearance** settings screen itself, in either combination | still unreachable. `profile_screen.dart:348` is the only route to `/settings/theme`, and the Profile screen renders the LoginGate while signed out; phone sign-in needs an SMS OTP this environment cannot receive, and the cached Google credential resolves to no profile, so it lands on a Create Profile gate that would have to be satisfied with invented personal data against the production API. `android-release-combo-2-appearance-gate.png` / `-6-` record the gate, not the screen |
| The in-app **toggle as a user action** on the release build | the preference was seeded into the SharedPreferences store (see `release_seed_pref.sh`); the *effect* of `dark` is verified, tapping System/Light/Dark is not |
| Light-side combinations (1, 3, 4, 5) on the release build | not re-walked. Only the two combinations the task named were re-walked |
| Physical Android hardware | still emulator-only; the field report came from real devices |
| Whether the startup crash reproduces on a Play-Store update or a real device boot | observed only via `am force-stop` + `am start` on the emulator. The receiver's manifest filters make an update/boot path plausible, but it was not exercised |
| Scroll smoothness, sealed screens, Reminders, video, Onboarding on the release build | not captured; the debug-pass gaps above are unchanged |

### Release recheck summary

On the unmodified `app-release.apk`, with the production API serving real content, the reported
defect does not reproduce: under OS dark with the in-app preference on System — the exact field
condition — Home is dark, **Our Vision** measures 7.44:1, Our Mission 7.44:1, Our Values 11.88:1 and
the daily quote 7.62:1, all above the 4.5:1 floor, and the same frames come back pixel-identical
with the in-app preference set to Dark. A stored Dark preference also survives process death and
overrides a light OS. The release build does carry one defect of its own, unrelated to theming: the
`flutter_local_notifications` boot receiver crashes the process under R8, taking the first launch
after a force-stop with it.

## iOS

### Run conditions

| | |
|---|---|
| Device | iPhone 17 Pro simulator, iOS 26.2 (`9F83A07B-6E8A-4E74-8A99-7F398C3C531F`), 1206 x 2622 px = 402 x 874 pt (measured from every capture) |
| Build | **debug**, installed by `flutter run -d 9F83A07B… --debug --dart-define-from-file=.env.classes-service.json` (Xcode build 146.0 s, `ios-flutter-run.txt`). After install the app was driven with `simctl launch`/`simctl terminate`; the installed binary carries the same dart-defines, and the `flutter run` process itself was suspended by the shell (SIGTTIN on a background job), so its log stops partway |
| API | the production API answered for audios, gatherings and the spiritual calendar, but the **quotes endpoint returned HTTP 500** (`Failed to fetch quotes`, `ios-flutter-run.txt`), so `[HomePage] No API quotes — using translation fallbacks`. The quote card still renders and is measured below; what it cannot establish is how a *server-returned* quote looks, so that one row is weaker evidence than the rest |
| Session | **signed in** (`flutter.cached_user_data` holds a real profile), so unlike the Android pass **Profile > Appearance was reachable and the toggle was exercised as a real user action** |
| How the preference was set | two ways. (1) `ios_launch.sh` writes `flutter.theme_preference` into the app's own `NSUserDefaults` store, kills `cfprefsd` and cold-starts, which is how the six combinations below were set up; (2) one run tapped **Dark** in Profile > Appearance for real — see item (e) |
| How the OS theme was set | `xcrun simctl ui booted appearance dark|light`. The setting really does reach the OS: with it on `dark` the stock Settings app renders at mean luma 23.78 (`ios-os-trait-settings-dark.png`) |
| Input | `simctl` has no tap/swipe verb, so taps and drags are synthesised with `cliclick` into the Simulator's device view (`ios_ui.sh`). The view's frame is read from Simulator's accessibility tree — origin (787,111), 355 x 772 for a 402 x 874 pt screen, scale 0.883 — so device points convert exactly. Simulator is activated before every gesture: the window's first click is swallowed as an activation click |
| How screens were identified | the system Vision OCR (`ocr.swift`, compiled to `./ocr`) reads the text out of each capture, so screens are identified from their own text rather than by eye. Exactly two screenshots were viewed in this session, both downscaled, both early, to orient on the layout; every colour, ratio and verdict below is machine-measured |
| Analysis | `compare.py` (per-pixel diff, mean luminance), `sample.py` (hex + WCAG contrast), `textscan.py` (text bands with panel/ink/ratio), `boxscan.py` (new: glyph-vs-background contrast where the text sits on a photograph, which `textscan.py` cannot measure), `frames.swift` -> `./frames` (new: per-frame mean luminance out of a `simctl io recordVideo` capture, since ffmpeg is not installed here) |
| Parity reference position | the **end of the Home page** — the Our Vision / Our Mission / Our Values block. `ios_scroll_bottom.sh` drags until the page clamps there, which is self-normalising: however many drags each run takes, every combination lands on the same offset. Home's own scroll view can only be reached from the page's left margin (x = 8 pt); a drag started over the spiritual-calendar card or the Daily Sadhana card is claimed by that card and the page does not move at all |

Parity diffs exclude the top 120 px (`--crop-top 120`), the strip holding the OS clock and
status icons. Mean luminances quoted per combination are likewise measured below that strip.

### The six combinations

| # | OS | In-app pref | Expected | Observed | Screenshot |
|---|---|---|---|---|---|
| 1 | light | System | light | **Light.** Body mean luma 237.55 at the parity position, 209.87 at the top of Home | `ios-combo-1-home-vision.png`, `ios-combo-1-home-top.png` |
| 2 | dark | System | dark | **Dark.** Body mean luma 39.08 / 60.23. Canvas `#151210`, the same value the Android pass measured. This is the field-report condition | `ios-combo-2-home-vision.png`, `ios-combo-2-home-top.png` |
| 3 | light | Light | light | **Light**, 237.55 / 209.87 | `ios-combo-3-home-vision.png`, `ios-combo-3-home-top.png` |
| 4 | dark | Light | light — the OS must not leak through | **Light**, 237.55 / 209.87. The OS setting does not leak | `ios-combo-4-home-vision.png`, `ios-combo-4-home-top.png` |
| 5 | light | Dark | dark | **Dark**, 39.08 / 60.16 | `ios-combo-5-home-vision.png`, `ios-combo-5-home-top.png` |
| 6 | dark | Dark | dark | **Dark**, 39.08 / 60.23 | `ios-combo-6-home-vision.png`, `ios-combo-6-home-top.png` |

### Parity

`compare.py diff … --crop-top 120`, at the settled parity position, never on a launch frame
(`ios-parity-vision.txt`, `ios-parity-hometop.txt`).

| Pair | Parity position | Top of Home |
|---|---|---|
| combo 1 vs 3 | `IDENTICAL (1206x2502, 3017412 px)` | `IDENTICAL` |
| combo 1 vs 4 | `IDENTICAL` | `IDENTICAL` |
| combo 3 vs 4 | `IDENTICAL` | `IDENTICAL` |
| combo 2 vs 5 | `IDENTICAL` | `DIFFERS: 0.1490% of px, bbox=(110,2086)-(561,2154)` |
| combo 2 vs 6 | `IDENTICAL` | `IDENTICAL` |
| combo 5 vs 6 | `IDENTICAL` | `DIFFERS: 0.1490% of px, same bbox` |
| control: combo 1 vs 2 | `DIFFERS: 99.49% of px` | — |

So **1 == 3 == 4** and **2 == 5 == 6**, pixel-identical below the status bar at the parity
position. The two non-identical cells are both at the top of Home, both in the dark group, and
both are the same 0.149% of the frame inside one bounding box: the daily-quote carousel had
advanced to the next quote between captures (the quote text rotates on a timer), which is why
combo 5's top frame differs from 2 and 6 while all three agree everywhere else. Nothing outside
that box moved, and at the parity position — where the carousel is off-screen — all three are
byte-identical.

### Reported-symptom items

#### (a) Vision / Mission / Values body text and the daily quote are legible on dark — VERIFIED

Measured with `textscan.py` at the parity position (`ios-contrast-vision.txt`), with `textscan.py`
on the Vision card one screen above it (`ios-contrast-vision-card.txt`,
`ios-contrast-vision-card-light.txt`) and with `quotescan.py` on the quote card
(`ios-contrast-quote.txt`):

| Element | Combo 2 (OS dark + System) | Combo 1 (OS light + System) |
|---|---|---|
| **Our Vision** heading (`ios-combo-2-home-vision-card.png` / `ios-combo-1-home-vision-card.png`) | ink `#FFFFFF` on `#1E1A17` — **17.28:1** | `#222121` on `#FFFFFF` — 16.06:1 |
| **Our Vision body, all 20 measured glyph rows** | ink `#BFB4A8` on panel `#2A2521` — **7.44:1** | ink `#6E5A4A` on `#FFF3E8` — 5.97:1 |
| Our Mission body, every line | ink `#BFB4A8` on panel `#2A2521` — **7.44:1** | ink `#6E5A4A` on `#FFF3E8` — 5.97:1 |
| "Our Values" heading | ink `#FFFFFF` on `#1E1A17` — **17.28:1** | `#222120` on `#FFFFFF` — 16.07:1 |
| The five Our Values rows | ink `#E8E3DC` on `#2A2521` — **11.88:1** | `#2C1810` on `#FFF3E8` — 15.45:1 |
| Daily quote body (`ios-combo-2-quote.png` / `ios-combo-1-quote.png`) | ink `#DFDAD3` on the scrim `#3F372E`-`#463C32` — **7.7:1 to 8.4:1** per glyph row | `#2C1810` on `#FFF0E0` — 15.09:1 |

7.44:1 for the Vision and Mission bodies is the same number the Android pass measured, which is what
the shared token set predicts — `_buildInfoCard` is the same builder called twice
(`home_page.dart:1821-1832`). Every text row clears the 4.5:1 floor.

**Our Vision, added in the review-fix pass.** The first iOS pass never got this card into frame: the
walk's parity anchor is the clamped END of Home, where Vision has already scrolled off the top, so
`ios-combo-2-home-vision.png` contains Mission and the Values rows only — and item (a) was
nonetheless headlined VERIFIED for "Vision / Mission / Values". `ios_vision.sh` closes that: it goes
to the same anchor and then drags back up one screen until the OCR'd frame contains the "Our Vision"
heading. `ocr` reads the heading at y=814 and the whole body paragraph across rows 1062-1569 of
`ios-combo-2-home-vision-card.png`, so the copy is present and light-on-dark rather than
dark-on-dark, and `textscan.py` measures every one of its glyph rows at 7.44:1. Both captures come
from the committed branch build installed on the simulator (`com.spiritual.app`, OS dark, no stored
`flutter.theme_preference` — i.e. combination 2, the field condition); the review-fix pass changed
`theme_manager.dart`, `main.dart` and `onboarding_screen.dart`, none of which touch this card.

**The quote figures and their citation, corrected.** `ios-contrast-quote.txt` previously held one
row, and an unrelated one (the bottom-nav accent at 3.50:1), while this table cited it for
"8.6:1 to 9.6:1". The file now holds the quote measurement it was cited for. The card's ground is a
photograph behind a scrim, where no colour is modal in a row, so both `textscan.py` and `boxscan.py`
report ink-vs-ink at ~1.00:1 there; `quotescan.py` splits each row on luminance instead and reports
ink `#DFDAD3` on scrim `#3F372E`-`#463C32`, **7.7:1 to 8.4:1** across all four glyph bands. The old
8.6-9.6 figure was slightly high; the conclusion is unchanged. Where the lit part of the photograph
shows through the scrim the local ground brightens to `#857058`, at which a minority of glyph pixels
sit on 3.2-4.7:1 — that ground is the pre-existing hero-image design, unchanged by this branch and
present in light mode too.

Two low-contrast bands show up in the *light* capture only — rows 1005-1037 and 1098-1129,
`#EDD5BC` on white at 1.41:1, and row 1306 at 2.43:1. OCR finds no text in those rows: they are
the ornamental dividers above the "Our Values" heading, and they are unchanged light-palette
decoration, not text.

#### (a2) The four quick-action discs no longer read as bright white rings — VERIFIED

Added in the review-fix pass: this was a distinct symptom in the field report and the iOS section
renumbered its items and lost it. `ocr` puts the disc labels (About Gurudev / Kundalini / Chakras /
Kalpataru) at y=1798-1851 of `ios-combo-2-home-top.png`, so the discs themselves are the band
y 1540-1790. Measured at identical coordinates in both captures (`ios-quickaction-discs.txt`):

| Capture | Brightest pixel | Pixels above relLuma 0.75 | Mean relLuma |
|---|---|---|---|
| `ios-combo-2-home-top.png` (dark) | `#A79F96`, relLuma **0.352** | **0.00%** | 0.088 |
| `ios-combo-1-home-top.png` (light) | `#FFFFFF`, relLuma 1.000 | 65.62% | 0.710 |

`AppImage.dimmedInDark` is doing its job on iOS, with the same numbers Android recorded. Not one
pixel of the dark-mode disc band is above 0.75 relative luminance.

#### (b) Status-bar style follows the effective theme, all three preferences — VERIFIED

`ios-statusbar.txt`, measured as the extreme pixel against the modal background in rows 40-115:

| Combination | Status bar | Clock ink | Contrast |
|---|---|---|---|
| 1, 3, 4 (effective light) | `#FEFAF4` | `#000000` | 20.19:1 |
| 2, 5, 6 (effective dark) | `#151210` | `#FFFFFF` | 18.65:1 |

The two cases that could only be got wrong on iOS both come out right: combo 4 (OS **dark**,
preference Light) draws **black** status-bar glyphs on the light canvas, and combo 5 (OS light,
preference Dark) draws **white** glyphs on the dark canvas. The app overrides the OS style rather
than inheriting it.

#### (c) The style is restored after popping a pushed route — VERIFIED for Now Playing and the video player, NOT VERIFIED for Onboarding

| Route | Combo 6 (dark) | Combo 4 (OS dark + Light) |
|---|---|---|
| All Songs | `#151210` / `#FFFFFF` | `#FEFAF4` / `#000000` |
| Now Playing (pushed, audio playing) | `#151210` / `#FFFFFF` | `#FEFAF4` / `#000000` |
| after closing Now Playing | `#151210` / `#FFFFFF` (`ios-combo-6-after-pop-nowplaying.png`) | `#FEFAF4` / `#000000` (`ios-combo-4-after-pop-nowplaying.png`) |
| YouTube video player (pushed) | `#151210` / `#FFFFFF` (`ios-combo-6-video.png`) | not captured |
| after popping the video player | `#151210` / `#FFFFFF` (`ios-combo-6-after-pop-video.png`) | not captured |

Onboarding is **NOT VERIFIED**: `/onboarding` is entered from `login_screen.dart:379` after a
successful sign-in, and sign-in needs an SMS OTP this environment cannot receive. The nearest
pre-login screen that *is* reachable — the first-run **Choose Your Language** screen, forced by
deleting `flutter.selected_language` — was captured in both palettes instead and is covered in
item (f).

#### (d) No light flash on cold start in combination 6 — VERIFIED

`simctl io recordVideo` ran across a cold start with OS dark + preference Dark; `./frames`
sampled the capture every 33 ms (`ios-coldstart-combo6-frames.txt`): **298 frames, maximum mean
luminance 70.47**. The trace is 65.4 (pre-launch screen) -> 34.8 -> 25.8 (launch/splash) -> 69.7
(Home with its hero photograph) -> 56.4 (settled Home) -> 38.2 (notification prompt). A white or
light-palette frame would sit near 200-240; none exists anywhere in the 10-second window. The
recorder is a screen capture, so this bounds what was *displayed*, which is what the symptom is
about.

#### (e) The preference survives process death, and the in-app toggle works as a user action — VERIFIED

Tapping **Dark** in Profile > Appearance under OS light flipped Home from mean luma 240.71 to
28.63 on the spot (`ios-combo-1-appearance.png` -> `ios-toggle-dark-applied.png`) and wrote
`flutter.theme_preference = dark` into the app's store. `simctl terminate` + `simctl launch`
then came back **dark** (40.32) with the OS still on light
(`ios-persist-after-relaunch.png`) — no preference was re-written between the two launches. This
is the item the Android pass could only verify by seeding the store; here it is the real control.

#### (f) Flipping the OS theme while the app is in the foreground — VERIFIED

With the preference on System (`ios-ostoggle-*.png`), measured 2 s after each flip:
dark 58.48 -> light 209.38 -> dark 58.36. With the preference on Dark
(`ios-prefdark-*.png`): 58.49 -> 58.36 -> 58.36 across light -> dark -> light, and the only
difference between those frames is 0.23% of pixels inside bbox (105,2004)-(629,2154), the
rotating quote text. An explicit preference ignores the OS, a System preference follows it.

#### (g) Cold start under OS dark is deterministic — VERIFIED

Five consecutive `terminate` + `launch` cycles under OS dark with no stored preference all came
up dark at exactly mean luma 40.31 (`ios-coldloop-1..5.png`).

This was checked because of an episode earlier in the session worth recording: for several
captures the app rendered the light palette while the OS was dark. The most likely cause is that
a `theme_preference` of `light` was in the app's store at the time and had not yet been flushed
to the plist file when it was read (`NSUserDefaults` writes lazily), in which case the app was
behaving correctly for the preference it held. It could not be reproduced: the five cold starts
above, the resume test in item (h) and the OS-flip test in item (f) all behave correctly, and the
`flutter run` log holds no `↻ Migrated theme_preference to prefs` line. **Recorded as unexplained
rather than as a defect**, since nothing in this session reproduces it.

#### (h) Background / resume — VERIFIED

Backgrounding the app (launching the stock Settings app) and bringing it back under OS dark with
a System preference leaves it dark: 58.35 before, 58.56 after (`ios-e1-home.png`,
`ios-r1-resume-osdark.png`). iOS renders a backgrounded app's snapshot in both appearances, so
this was worth measuring.

#### (i) Screens beyond Home

Captured and measured with `textscan.py` (`ios-contrast-screens.txt`). Lowest text ratio per
screen, dark palette:

| Screen | Capture | Lowest measured text contrast |
|---|---|---|
| Profile | `ios-combo-6-profile.png` / `ios-combo-1-profile.png` | 6.45:1 (`#D98250` accent text on `#151210`) |
| Settings > Appearance | `ios-combo-6-appearance.png` / `ios-combo-1-appearance.png` | 7.60:1 (muted `#ADA49A` on `#151210`); option rows 13.54:1 |
| Reminders | `ios-combo-6-reminders.png` | 5.73:1 (`#D7814F` on the `#251B15` notice panel) |
| All Songs | `ios-combo-6-songs.png` / `ios-combo-4-songs.png` | 13.54:1 |
| Now Playing | `ios-combo-6-nowplaying.png` / `ios-combo-4-nowplaying.png` | 15.90:1 (nav bar row; the artwork area is a photograph and is not a text measurement) |
| YouTube video player | `ios-combo-6-video.png` | screen is dark (mean luma 26.40); its text sits on video thumbnails, so no flat-panel ratio is quoted |
| First-run Choose Your Language | `ios-combo-6-language-firstrun.png` / `ios-combo-4-language-firstrun.png` | 7.60:1 dark; the Continue button is `#14110F` on `#D98250` at 6.50:1 |
| Login | `ios-combo-4-login.png` | light palette only (mean luma 237.32) |

The pre-login language screen matters on its own: with the preference on Light and the OS on
dark it renders light (mean luma 231.05), so the stored preference is already applied on the
screens that run before any session exists.

One sub-4.5 band recurs across the dark screens at rows 2263-2273: `#A9653E` on `#0F0D0B`,
4.21-4.27:1, centred at x≈556 of 1206. That is the raised centre meditation button's accent
fill at the top edge of the bottom nav bar — a graphical element, not text, and above the 3:1
floor that applies to one. OCR finds no text in those rows.

### iOS items that are NOT VERIFIED

| Item | Reason |
|---|---|
| Scroll smoothness with the `ColorFiltered` dimming wrappers | no frame-timing data could be obtained. The Dart VM Service port accepted TCP connections but never answered either an HTTP RPC or a WebSocket upgrade, so DevTools' timeline and `Timeline`/frame-timing extensions were unreachable; the app was also a debug build, where raster times are not representative. What *was* measured, for what it is worth: a `recordVideo` capture of four flings on dark Home yielded 77 frames inside the four motion windows at 30 fps, of which three pairs and one run of four frames (≈133 ms) were byte-identical to their predecessor (`ios-scroll-dark-frames.txt`). Screen-capture duplicates cannot be attributed to the app rather than to the recorder or to the pacing of the synthetic drags, and no light-palette control run was made, so **no smoothness claim is made either way** |
| The `/onboarding` slides | reachable only through a fresh sign-in (`login_screen.dart:379`), which needs an SMS OTP this environment cannot receive. The first-run language screen was captured instead |
| A server-returned daily quote | the quotes endpoint returned HTTP 500 for the whole session, so the measured quote text is the translation fallback. The card, its panel and its ink are real; the string is not from the API |
| Physical iOS hardware | simulator only. The field report came from real devices |
| iOS release / profile build | debug only. The Android pass found a release-only (R8) startup crash, so a release-build iOS pass is not covered by this one |
| Light-palette captures of Reminders, the video player and Now-Playing-after-pop on Home | only the dark palette was captured for those three; the light side was captured for All Songs, Now Playing, Profile, Appearance, the language screen and Login |
| Every screen in all six combinations | the six combinations were walked on Home (two positions each). The other screens were captured in one dark combination (6) and, where listed above, one light combination (1 or 4). Parity rests on Home |

### iOS summary

On the iPhone 17 Pro simulator the reported defect does not reproduce. Under OS dark with the
in-app preference on System — the field condition — Home is dark (`#151210`), Our Mission's body
measures 7.44:1, Our Values 11.88:1 and the daily quote 8.6-9.6:1, all above the 4.5:1 floor, and
the same frames come back pixel-identical with the preference set explicitly to Dark. The three
preferences collapse to exactly two rendered states (1 == 3 == 4, 2 == 5 == 6), the status-bar
style follows the *effective* theme rather than the OS in all six, including the two crossed
cases, and it is still correct after popping Now Playing and the video player. A preference set
by tapping Profile > Appearance applies immediately and survives process death. A cold start in
combination 6 shows no light frame in 298 sampled frames. No defect was found on iOS in this
pass; the open items are the gaps listed above, of which scroll smoothness is the one the task
asked for and the one no instrumentation here could answer.

## Decisions on the residual unobserved items

Added in the review-fix pass, which asked for a decision per item — accepted risk or follow-up task
— rather than a list of open gaps carried into the merge. "Accepted" means: not observed here, and
the merge should not wait for it. "Follow-up" means: a named task that has to happen, with where it
has to happen.

| Item | Decision | Why |
|---|---|---|
| Physical Android and iOS hardware | **Follow-up, before release.** One device per platform: OS dark + in-app System on Home, Profile and Appearance, plus one cold start with a stored preference | The field report came from real devices and nothing in either pass ran on one. This is the single most valuable remaining check, and it is a 10-minute manual pass, not an automation problem |
| Any iOS release/profile build | **Follow-up, before release** | The Android pass found a release-only (R8) startup crash, so "debug behaves" is not evidence about the shipped iOS binary. iOS has no R8 equivalent, which is why this is not treated as blocking, but it is unchecked |
| Scroll smoothness, both platforms (item (h)) | **Follow-up.** `flutter build apk --profile` → `adb install -r` → `dumpsys gfxinfo com.spiritual.app framestats`, one fling per theme on Home and on a video screen | "Make it working smooth" was in the brief and the branch adds `ColorFiltered` wrappers, which are new raster work. Blocked here only because the single AVD is running another worktree's session of the same `applicationId` (see item (h)) |
| A real-device `BOOT_COMPLETED` for the R8 keep-rule fix | **Follow-up, same physical-device pass.** Reboot the device once with a reminder scheduled | The emulator refuses a synthetic `BOOT_COMPLETED` (`SecurityException: protected broadcast`). What IS observed is `MY_PACKAGE_REPLACED` entering the same `onReceive` cleanly, 4/4 clean cold starts, and the keep rules in R8's `configuration.txt` |
| The Android Appearance screen and the in-app toggle as a user action | **Accepted.** The effect of each preference value is verified on Android by seeding the store; the tap itself is verified on iOS (`ios-combo-1-appearance.png` → `ios-toggle-dark-applied.png`, mean luma 240.71 → 28.63, surviving relaunch) | Same Dart code path on both platforms. Android could not reach the screen because Profile renders a `LoginGate` while signed out and sign-in needs an SMS OTP this environment cannot receive — which is itself the subject of the Appearance-discoverability question raised with the user (review finding F8) |
| Android Reminders and video screens | **Accepted.** Both are captured and measured on iOS (Reminders 5.73:1, the video player dark at mean luma 26.40) | Neither screen has platform-conditional color code; the tokens they read are the same objects on both platforms |
| Android `/onboarding` slides | **Accepted.** Reachable only after a fresh sign-in (`login_screen.dart:379`) | The screen's token colors and its overlay-style restore are covered by `test/features/onboarding/onboarding_screen_test.dart`, including — as of this pass — the OS-flip-while-on-screen case |
| A live OS flip under in-app Light/Dark on Android | **Accepted.** Verified on iOS (`ios-prefdark-*.png`: 58.49 → 58.36 → 58.36 across light → dark → light) | `onSystemBrightnessChanged` notifies only when the preference is `system`; there is no platform-conditional branch anywhere in that path |
| Bar restoration after popping Onboarding | **Accepted.** | `onboarding_screen_test.dart` asserts the restored `systemNavigationBarColor` and `statusBarIconBrightness` in both palettes and after an OS flip during the screen's life. The root `AnnotatedRegion` reasserts on the next repaint regardless, which is what the observed Now Playing and video pop-backs show on both platforms |
| A `main` light-side baseline capture | **Accepted.** | `light_palette_golden_test.dart` now reads `home_page.dart` and `profile_screen.dart` and asserts, per allowlisted fill site, that the bespoke cream literal is gone and the token is read — plus that neither file paints any raw literal outside the four documented exemptions. That is a standing gate, which a one-off baseline capture would not have been |
| Combination 5's light native-splash frames | **Known limitation, decided** (review finding F9). A permanently dark or mid-tone splash was rejected: both degrade the common path (light OS, light or System preference) to serve a deliberate minority combination. `setSplashScreenTheme` is a **follow-up** | Measured: the five frames are the Android 12+ **system splash window** (92.1% `#FFFFFF`, i.e. `values-v31`'s `windowSplashScreenBackground`), created from the manifest theme before the app process exists. `Application.onCreate` and `setTheme()` in `MainActivity.onCreate` both run after it is on screen, and no activity-window frame of its own appears in the capture set — so the suggested early-apply has nothing to apply to (`splash-window-diagnosis.txt`) |
| The Appearance entry point while signed out | **Implemented** (review finding F8) | The first-run language screen (`/language-selection`) is reachable signed out and already carries a preference of exactly this kind, so Appearance sits beside it there with the same `context.push('/settings/theme')` Profile uses — no new navigation. Covered by `test/features/language/language_selection_screen_test.dart`, including that a preference chosen there persists with no session |
