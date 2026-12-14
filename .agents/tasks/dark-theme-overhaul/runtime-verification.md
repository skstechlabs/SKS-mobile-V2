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

**NOT VERIFIED — the "Our Vision" panel specifically.** Only two scroll positions were captured
per combination: Home top and Home + 8 swipes. "Our Vision" sits in the gap between them and
appears in no Android capture. The first content band in `*-home-vision.png` is the "Our Mission"
heading at row 366. Mission and Values are verified; Vision is not, and the fact that its two
siblings pass is not evidence about it.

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

#### (h) Smoothness — the ColorFiltered dimming wrappers introduce no visible jank — NOT VERIFIED

Static screenshots cannot show jank. No frame timings were captured: there is no
`flutter run --trace-skia` output, no `--profile` timeline, no `dumpsys gfxinfo` sample, and no
screen recording of a Home or video-screen scroll in either theme. Nothing in this evidence set
speaks to the question, in either direction.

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

### Further Android items that could not be observed

| Item | Status | Reason |
|---|---|---|
| Settings > Appearance screen | **NOT VERIFIED** | `android-combo-2-appearance.png` is misnamed: below the status bar it is pixel-identical to `launch-02.png`, the dark splash frame. No Android capture shows the Appearance screen under any combination |
| The in-app toggle as a user action | **NOT VERIFIED** | The preference was injected into `FlutterSharedPreferences.xml` and the app cold-started. `set_theme_pref.sh` documents why: Profile > Appearance renders the LoginGate while signed out, and sign-in needs an SMS OTP this environment cannot receive. The *effect* of each preference value is verified; tapping System/Light/Dark in the UI is not |
| Signed-in Profile screen | **NOT VERIFIED** | `android-combo-2-profile.png` is dark and legible (canvas `#151210`, ink `#E8E3DC`, 14.61:1, dark status and nav bars) but the session is signed out, so this is the LoginGate rather than the populated Profile screen |
| Reminders screen | **NOT VERIFIED** | never captured in any combination |
| Video screen | **NOT VERIFIED** | never captured; `android-combo-6-nowplaying.png` is audio Now Playing |
| Onboarding | **NOT VERIFIED** | not captured beyond the single Kalpataru slide discussed under (i) |
| Release-shaped APK, combos 2 and 6 re-walked | **NOT VERIFIED** | every capture in this set comes from the **debug** build. The field report came from a release APK, where tree shaking and asset handling differ. No `flutter build apk --release` artefact was captured |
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

## iOS

Not covered by this pass. To be written by the iOS verification step.
