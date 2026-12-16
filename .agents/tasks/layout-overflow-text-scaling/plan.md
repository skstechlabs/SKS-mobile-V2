# Layout overflow & OS text scaling — audit and implementation plan

Worktree: `/Users/srinath/SKS Techlabs/SKS-mobile-V2/.worktrees/layout-overflow-text-scaling`
Branch: `fix/layout-overflow-text-scaling` (base `739838a`, identical to `origin/main`)
Scope: one Flutter codebase, so every fix lands on Android and iOS together. No native changes.

---

## 0. What was measured, not assumed

Baselines taken in this worktree before planning:

- `flutter --version` → Flutter 3.38.5 / Dart 3.10.4. Devices available: `emulator-5554`
  (Android 17 / API 37) and `iPhone 17 Pro` simulator (iOS 26.2).
- `flutter test` → `+1852 ~1 -2`. The two failures are pre-existing and out of scope:
  `test/widget_test.dart`'s stock "Counter increments smoke test", and
  `test/audit/protected_asset_preservation_test.dart` failing to *load* because
  `docs/modernization/phase-2-icons/icon-mapping-report.json` is absent (`docs/` is
  gitignored). Saved: `test-baseline.txt`. **Gate: these two, and only these two, fail.**
- `flutter analyze` → 298 issues, of which exactly 1 is an error
  (`lib/test_audio_infrastructure.dart:103`, pre-existing `undefined_method`).
  Saved: `analyze-baseline.txt`. **Gate: no new analyzer issue in any touched file.**
- All 154 Dart files under `lib/` were swept with two paren-balanced scanners kept beside
  this plan (`scan.py`, `scan2.py`) — fixed-height boxes containing text, Rows with
  inflexible text, bottom-anchored `Positioned`, `maxLines`/`TextOverflow`, `SafeArea`,
  scroll views, fixed-aspect grids. Hits were then read by hand; the scanners are
  heuristics, not verdicts.
- **Defect 2 was reproduced, not inferred.** A throwaway widget test pumped
  `KundaliniSciencePage` (driven to its closing slide), `KalpataruPage` (all 9 slides) and
  `ChakraDetailPage` at text scales 1.0 / 1.5 / 2.0 on a 390×844 viewport. Clean at 1.0;
  overflowing from 1.5 up. Raw output: `repro-raw.txt`. Named culprits:
  - `lib/features/kundalini_science/kundalini_science_page.dart:787` — Row overflowed by
    **250px** at 1.5×. This is the attribution row *inside the Kundalini pull-quote card*,
    i.e. literally the box the user reported.
  - `lib/features/kalpataru/kalpataru_experiences_widget.dart:283` — Row overflowed by
    52px at 1.5× and 107px at 2.0×, three times per slide.
  - `ChakraDetailPage` — 8px at 1.5×, 99px at 2.0×.
  - `KalpataruPage` cover slide — 62px at 2.0×.
- **Defect 1 was reproduced too.** A widget test pumped `MainScaffold` with
  `FakeViewPadding(bottom: 34)` (iPhone home indicator) and a long `ListView`, then
  scrolled to the end. Measured: bottom chrome occupies **116lp** (82lp bar + 34lp inset)
  with its top edge at y=728, while the last button's bottom edge sits at y=738 — **10lp
  behind the footer, with the mini audio player hidden.**

---

## 1. Root causes

### Defect 1 — content hidden behind the footer

`lib/core/widgets/main_scaffold.dart:146` reserves a **hardcoded 72lp**:

```dart
body: Stack(children: [
  Padding(padding: const EdgeInsets.only(bottom: 72), child: OfflineBanner(child: widget.child)),
  Positioned(bottom: 0, left: 0, right: 0, child: Column(children: [MiniAudioPlayer(), _buildBottomNav(context)])),
])
```

The chrome that actually occupies that strip is three things, two of which the constant
cannot know:

| component | height | source |
| --- | --- | --- |
| bottom nav content box | 82lp | `main_scaffold.dart` `const double barHeight = 82` |
| device bottom inset | 0–34lp iOS, 24–52lp Android (3-button nav) | `SafeArea(top: false)` inside `_buildBottomNav` |
| `MiniAudioPlayer` | 64lp, **only when a song is loaded** | `mini_audio_player.dart:68` `Container(height: 64)` |

So the reserved 72lp is short by 10lp at minimum and by **108lp** once the mini player
appears. Every bottom-most control on the six `MainScaffold` routes lands partly or wholly
under the footer, and scrolling cannot rescue it because the scroll extent ends where the
padded viewport ends. Per-screen trailing spacers (`home_page.dart` `SizedBox(height: 40)`,
`events_page.dart` bottom padding 20, `learnings_page.dart` padding 20,
`all_songs_page.dart` bottom 16) are each an independent guess at the same unknown, and
all four guess low.

`MainScaffold` also never listens to `nowPlayingVisible`, so the inset would not react to
the mini player hiding even if it were computed.

The six affected routes (`router.dart`'s `ShellRoute`): `/`, `/learnings`,
`/meditation/timer`, `/all-songs`, `/events`, `/kalpataru`. Every other route is top-level
and carries no footer.

### Defect 2 — text leaves its box when the OS font size is raised

Three distinct mechanisms, all confirmed by the reproduction above:

1. **A `Row` whose text children are inflexible.** The text takes its full intrinsic width
   before any `Spacer`/`Expanded` sibling gets a share, so the Row overflows horizontally.
   65 sites found repo-wide; `kundalini_science_page.dart:787` is the worst at 250px.
2. **A box with a literal `height:` wrapping text**, so the box cannot grow when the text
   does: fixed-height buttons (`SizedBox(height: 52)` around an `ElevatedButton`), cards
   (`events_page.dart:247` `height: 180`), grid tiles
   (`kalpataru_page.dart:1784` `childAspectRatio: 0.87`).
3. **A non-scrollable `Column` anchored by `Positioned(bottom: N)` inside a
   `Stack(fit: StackFit.expand)`.** `RenderStack` gives such a child `maxHeight` equal to
   the stack height but pins only its bottom edge, so growing content overflows off the top
   and is clipped by the stack. This is the shape of every immersive slide page's cover and
   closing slide — including the Kundalini quote card at
   `kundalini_science_page.dart:726`.

The mini player's own `Container(height: 64)` is a fourth instance, but its contents
measure 51lp at 2.0× so it does not actually overflow; it is covered by a regression test
rather than a change.

### Defect 3 — repo-wide

Same three mechanisms, spread across ~30 screens. Inventory in §3.

---

## 2. The central fixes

### 2a. Bottom-inset contract (one place, not scattered spacers)

New file `lib/core/widgets/bottom_chrome.dart` holding the single source of truth:

- `const double kMiniAudioPlayerHeight = 64;`
- `double bottomNavContentHeight(BuildContext context)` — derives the bar's own height from
  its contents (44lp icon box + spacers + a two-line label measured with
  `MediaQuery.textScalerOf(context).scale(11) * 1.25 * 2`), with 82lp as the floor so
  nothing moves at 1.0×. This mirrors the pattern `home_page.dart:694` already uses for its
  quick-action labels, rather than inventing a magic multiplier.
- `double bottomChromeHeight(BuildContext context)` — `bottomNavContentHeight(context) +
  MediaQuery.paddingOf(context).bottom + (MiniAudioPlayer.isVisible ? kMiniAudioPlayerHeight : 0)`.
- `class BottomChromeInset extends InheritedWidget` exposing that value to descendants, so a
  screen that pins its own control to the bottom reads the contract instead of re-guessing.

`MainScaffold` then: computes the inset inside a `Builder` placed under the `Scaffold`
(so `MediaQuery.paddingOf` resolves to the same value the nav's own `SafeArea` sees),
uses it as the body's bottom padding, publishes it via `BottomChromeInset`, consumes
`bottomNavContentHeight(context)` for `barHeight` so the padding and the bar can never
drift, and subscribes to `nowPlayingVisible` alongside the audio service so the inset
recomputes the moment the mini player appears or disappears.

**Why not move the chrome into `Scaffold.bottomNavigationBar`**, which would make Flutter
compute all of this for free: the meditation button is drawn at `Positioned(top: -riseAbove)`
with `clipBehavior: Clip.none` so it rises above the bar, and hit-testing a `RenderBox`
outside its own bounds does not work. Relocating it risks making the app's primary action
untappable. The Stack-in-body shape stays; only the padding becomes correct.

**Why not `extendBody: true`**: that would let content scroll *under* a translucent footer,
which is a visual redesign. The footer is opaque and the brief forbids restyling.

Mini-player visibility moves to one predicate, `MiniAudioPlayer.isVisible`, read by both the
widget's own `build` and the inset computation, so the two cannot disagree.

### 2b. The shared quote container

There is **no** shared quote widget to fix once — this was checked rather than assumed.
`content_screens_theme_helpers.dart` supplies `parchmentPanel`/`onParchmentText` *colors*
only; the geometry is written out per screen. The quote boxes are:

| screen | widget | grows today? |
| --- | --- | --- |
| Kundalini | `kundalini_science_page.dart:726` pull-quote card | **no** — `Positioned(bottom: 100)` + non-scrollable Column; attribution Row overflows 250px at 1.5× |
| Kalpataru | `_highlightBox` (`kalpataru_page.dart:2378`), used 7× | yes — inside `CustomScrollView`; keep in scope for runtime verification |
| Kalpataru | `kalpataru_hero_sub` italic box (`:1151`) | yes |
| Guru journey | `_buildPullQuote` (`guru_journey_page.dart:890`) | needs reading; same slide-page shape |
| Home | daily-quote card (`home_page.dart:746`) | **no** — text sits in `Positioned(left:18, top:18, bottom:18, right:160)` over a `BoxFit.fitWidth` image, with `maxLines: 6, overflow: ellipsis` on the quote body (`:2785`) |
| Onboarding | gurudev quote (`onboarding_screen.dart:922`) | yes — `Expanded` |
| Chakras | no quote box; the clipping there is `_metaCard`'s `maxLines: 2` + ellipsis | — |

Rather than invent a new shared widget (a redesign risk, and the three slide pages are
sealed fixed-palette screens by an earlier approved design), the fix is **one shared
constraint applied to every quote site**: the quote body never carries `maxLines`,
`TextOverflow` or a shrink-to-fit wrapper, and its container is always inside a scroll view
or a `Flexible`/`Expanded` that can grow. Where a slide page pins a quote with
`Positioned(bottom: N)`, that `Positioned` becomes a bottom-anchored **scroll view** so the
card grows upward and the slide scrolls rather than clips. Concretely, the repeated
bottom-anchored-slide shape

```dart
Positioned(bottom: 100, left: 24, right: 24, child: Column(...))
```

becomes

```dart
Positioned(
  top: 0, bottom: 0, left: 0, right: 0,
  child: SingleChildScrollView(
    reverse: true,                                     // keeps the content bottom-anchored
    padding: const EdgeInsets.fromLTRB(24, 24, 24, 100),
    child: Column(...),
  ),
)
```

which is visually identical whenever the content fits (the whole point of `reverse: true`)
and becomes scrollable, with nothing clipped, when it does not.

### 2c. Text-scale clamp decision — **no change needed**

A clamp already exists, at `lib/main.dart:604`, inside `MaterialApp.router`'s `builder`:
`textScaler.clamp(minScaleFactor: 0.85, maxScaleFactor: 2.0)`. It covers every route and
every dialog, because the override wraps the `Navigator`.

- It is **not** tightened. 2.0× is WCAG 1.4.4's 200% requirement, it is the upper bound the
  existing property tests are written against (Requirement 7.3), and lowering it would take
  larger text away from exactly the users who asked the OS for it. iOS Accessibility Larger
  Text can request ~3.1×; clamping that to 2.0 is the correct backstop and the only thing
  the clamp is for.
- It is **not** the mechanism keeping text in its box. Every overflow reproduced above
  happens at or below 2.0×, i.e. with the clamp already active. The layouts are simply
  wrong and must be correct on their own.
- No clamp is added anywhere else, and no `FittedBox` shrink-to-fit or
  `fontSize / textScaleFactor` divisor is introduced.

### 2d. Buttons grow instead of clipping

`theme_manager.dart`'s `elevatedButtonTheme`/`outlinedButtonTheme` set `padding: vertical 14`
and `textStyle: fontSize 15` but no size floor, so screens wrap buttons in
`SizedBox(height: 52)` to get a consistent resting height — and that fixed box is what clips
the label at 2.0× (15px × 2 × 1.2 + 28px padding ≈ 64lp > 52lp). The fix is to move the
floor into the theme (`minimumSize: const Size(0, 52)`) and delete the local fixed heights,
keeping `SizedBox(width: double.infinity)` for the stretch. Resting appearance is unchanged;
the button now grows with its label.

### 2e. Ellipsis — the complete keep-list

The user's constraint is absolute for content: no clipping, no cut-off, no ellipsis on body
copy, at any OS font size. `TextOverflow.ellipsis` is retained at exactly these sites, and
nowhere else. Every other one of the 60 occurrences found by the sweep is removed, with the
container made able to grow.

| site | why it stays |
| --- | --- |
| `main_scaffold.dart:239` — app-bar title | App chrome, single-line by design, identical on every screen. See the deferred item in §5 about its `fontSize / textScaleFactor` divisor. |
| `main_scaffold.dart:595`, `:669` — bottom-nav tab labels | Chrome, 5 repeated one-word labels, each with a `Semantics` label. They now get `maxLines: 2` and the bar grows (§2a), so ellipsis only ever fires past two lines. |
| `mini_audio_player.dart:134`, `:144` — song title / artist | Repeated metadata in a collapsed 64lp bar whose full text is one tap away on `NowPlayingScreen`. Measured to fit at 2.0× (51lp of 64lp); covered by a regression test rather than a change. |
| `app_image_fallback.dart:94` — image placeholder label | Decorative fallback for a failed image, not content. |
| `native_hls_player.dart:613` — player error message | Transient diagnostic inside a fixed 16:9 video frame; the frame's aspect ratio is a hard platform constraint. |
| `enhanced_profile_setup_screen.dart:358` — "Step N of M" row title | Already-documented Requirement 12.1 fix; the same string is the screen's `AppBar` title, so nothing is lost. |

Any site the implementer finds a reason to keep beyond this table must be recorded in that
feature's `findings` with the reason — the default is "fix it".

---

## 3. Prioritized inventory

### P0 — functional blocker (Defect 1)

| # | file | what |
| --- | --- | --- |
| 1 | `lib/core/widgets/main_scaffold.dart:146` | hardcoded `bottom: 72` vs 116–180lp of real chrome; `barHeight` const 82; no `nowPlayingVisible` subscription |
| 2 | `lib/core/widgets/mini_audio_player.dart:68` | 64lp height duplicated as a magic number at the padding site; visibility predicate not shared |
| 3 | `lib/core/widgets/bottom_chrome.dart` *(new)* | the contract itself |

### P1 — user-named screens (Defect 2, reproduced)

| # | file:line | what |
| --- | --- | --- |
| 4 | `kundalini_science_page.dart:787` | attribution Row in the pull-quote card — **250px overflow at 1.5×** |
| 5 | `kundalini_science_page.dart:726` | pull-quote card pinned by `Positioned(bottom: 100)`, non-scrollable Column |
| 6 | `kundalini_science_page.dart:585`, `:629`, `:877` | swipe-hint Row (icon + label, `mainAxisSize.min`) — 62px at 2.0×; same pattern in all four slide pages |
| 7 | `kalpataru_experiences_widget.dart:283` | "Tap to read" Row — 52px at 1.5×, 107px at 2.0×, 3× per slide |
| 8 | `kalpataru_page.dart:1784` | benefits `GridView` `childAspectRatio: 0.87` → fixed tile height; title `maxLines:2`+ellipsis (`:1829`), desc `maxLines:3`+ellipsis (`:1841`) |
| 9 | `kalpataru_page.dart:862` | cover slide `Positioned(bottom: 0)` + Column — 62px at 2.0× |
| 10 | `kalpataru_page.dart:2378` `_highlightBox`, `:1151` hero-sub box | grows in static reading; **needs runtime verification at max font size** (user named this box) |
| 11 | `chakra_detail_page.dart:422` | `_metaCard` value `maxLines: 2` + ellipsis — chakra location/element/deity get cut |
| 12 | `chakra_detail_page.dart:426` | `_metaCardWide` Row, text beside emoji, `mainAxisAlignment.center` |
| 13 | `chakra_detail_page.dart:236` | `_buildHeader` Row: 40lp back button + `Spacer` + title + `Spacer` + 40lp — title is inflexible |
| 14 | `chakra_landing_page.dart:709`, `:775` | swipe-hint / dot-nav Rows with inflexible text |
| 15 | `guru_journey_page.dart:741`, `:679`, `:724`, `:325` | same slide-page shapes + `_coverStat` label |
| 16 | `home_page.dart:746` + `:2785` | daily-quote card: quote body `maxLines: 6` + ellipsis inside a `Positioned(top/bottom)` over a fixed-aspect image |

### P2 — the remaining shell routes and high-traffic screens

| # | file | what |
| --- | --- | --- |
| 17 | `home_page.dart` | 40 literal `height:` boxes containing text and 19 ellipsis sites — triage against §2e; the pill badges at `:1511`, `:1522`, `:1546`, `:1624`, `:1635`, `:1658`, `:1735`, `:1746`, `:1769` and the three `height: 120` cards (`:1456`, `:1569`, `:1681`) are the dense cluster |
| 18 | `events_page.dart:247` | event card `Container(height: 180)` + title/description both `maxLines: 2` + ellipsis; Rows at `:363`, `:412`, `:442` |
| 19 | `learnings_page.dart:340`, `:602`, `:820` | section-header and footer Rows with inflexible text |
| 20 | `all_songs_page.dart:407`, `:415` | song title / subtitle ellipsis in tiles |
| 21 | `meditation_timer_page.dart:263` | Row with inflexible text |
| 22 | `youtube_playlist_section.dart:532`, `:798`, `:601`, `:620`, `:782` | carousel tiles with fixed 112/120lp heights + 3 ellipsis sites |

### P3 — repo-wide sweep (same three mechanisms)

Fixed-height boxes wrapping text, ≥36lp, outside P1/P2:
`login_screen.dart:615`, `:735`, `:808`, `:415`; `notification_permission_screen.dart:431`,
`:304`, `:497`; `all_permissions_screen.dart:434`, `:307`, `:357`;
`permission_screen.dart:213`, `:167`, `:245`; `profile_setup_screen.dart:301`, `:186`;
`enhanced_profile_setup_screen.dart:401`; `group_create_screen.dart:184`;
`language_selection_screen.dart:346`; `profile_edit_screen.dart:479`, `:205`, `:221`;
`profiles_list_screen.dart:218`, `:233`; `profile_selection_screen.dart:331`, `:353`,
`:431`, `:259`; `preset_reminder_card.dart:28`; `ringtone_settings_page.dart:847`, `:564`;
`wallpaper_settings_page.dart:373`; `meditation_history_page.dart:470`, `:479`, `:965`,
`:973`; `meditation_journey_page.dart:474`, `:563`, `:732`;
`meditation_sessions_page.dart:381`; `guruji_connect_page.dart:67`, `:82`;
`now_playing_screen.dart:508`, `:524`; `auth_guard.dart:156`; `login_gate.dart:141`;
`class_days_list_screen.dart:711`.

Rows with inflexible text, outside P1/P2 (65 total from the sweep; these are the remainder):
`app_submit_button.dart:281`; `section_header.dart:17`; `now_playing_screen.dart:349`;
`login_screen.dart:769`; `msg91_otp_service.dart:234`;
`notification_permission_screen.dart:190`, `:240`; `guruji_connect_page.dart:439`;
`class_days_list_screen.dart:1125`; `day_video_screen.dart:158`, `:1056`, `:1156`, `:1210`,
`:1267`; `native_hls_player.dart:454`; `meditation_history_page.dart:627`, `:1002`, `:1026`,
`:1180`; `meditation_journey_page.dart:414`, `:677`; `meditation_sessions_page.dart:439`,
`:467`; `notifications_page.dart:374`; `onboarding_screen.dart:573`, `:817`;
`profile_edit_screen.dart:82`, `:503`, `:540`; `profile_screen.dart:384`;
`reminder_form_screen.dart:308`; `reminders_screen.dart:485`, `:496`, `:506`;
`ringtone_settings_page.dart:216`, `:360`, `:463`, `:972`, `:1020`;
`wallpaper_settings_page.dart:65`, `:274`, `:553`.

Fixed-aspect grids containing text: `kalpataru_page.dart:1784` (P1),
`wallpaper_settings_page.dart:462`, `meditation_journey_page.dart:986`,
`profile_selection_screen.dart:301`.

Safe-area gaps on non-shell screens with a bottom-pinned control:
`enhanced_profile_setup_screen.dart:378` pads a hardcoded `28` where the iPhone home
indicator is 34 and Android 3-button nav is ~52. Same check needed for
`reminder_form_screen.dart:237`, `profile_edit_screen.dart:158`,
`profile_screen.dart`, `notifications_page.dart`, `reminders_screen.dart` and the three
`settings/` pages, none of which wrap their body in a bottom `SafeArea`.

---

## 4. Verification plan

Three layers; the first two are automated gates, the third is the acceptance evidence the
user asked for.

### Layer 1 — automated, per feature

- `flutter analyze` → no new issue in any touched file vs `analyze-baseline.txt`.
- `flutter test` → `+N ~1 -2` with the same two pre-existing failures and no others.
- Targeted: `flutter test test/core/widgets test/features/<feature>`.

### Layer 2 — regression harness (extends what already exists)

`test/core/widgets/text_scaling_property_test.dart` already pumps arbitrary scales across
[0.85, 2.0] but covers only `MainScaffold`, `HomePage` and `RingtoneSettingsPage`, and
`tester.takeException()` catches a `RenderFlex` overflow as a real failure — so this harness
*is* verification, not a grep. It is extended to every screen that has a widget test, plus:

- **The slide pages must be driven past their cover slide.** `PageView.builder` only builds
  the visible page, which is why the existing
  `test/features/kundalini_science/kundalini_science_page_test.dart` never saw the
  250px overflow at `:787`. Each slide page's test drags through every slide and asserts
  `takeException()` is null after each one. This is the exact shape the planning
  reproduction used (`repro-raw.txt`).
- **A `MainScaffold` inset test**: with `FakeViewPadding(bottom: 34)`, assert the body's
  reserved bottom padding equals the measured height of the chrome `Column`, both with the
  mini player visible and hidden. That measurement-based assertion is what makes the
  82/64 constants unable to drift from the padding.
- `text_truncation_property_test.dart` reproduces three call sites as *harness widgets* and
  asserts they carry `TextOverflow.ellipsis` (`chakra_detail`'s `_metaCard`, `kalpataru`'s
  benefit tile title/description, `native_hls_player`'s error message). Two of those three
  real sites lose their ellipsis in this change, so that file's harness and its header
  comment must be updated in the same feature, or the test silently stops describing
  reality.

### Layer 3 — on-device, both platforms

Run on `emulator-5554` and the `iPhone 17 Pro` simulator with
`--dart-define-from-file=.env.classes-service.json` (the only env file pointing at a
reachable API — `.env.local.json` points at `localhost`, which on a device is the device).

Font-size settings to exercise:
- Android: Settings → Display → Font size at maximum, **and** Display size at maximum.
  `adb shell settings put system font_scale 2.0` sets it directly.
- iOS: Settings → Display & Brightness → Text Size at maximum, **then** Accessibility →
  Display & Text Size → Larger Text → Larger Accessibility Sizes at maximum (this goes far
  beyond the normal slider and is where the app's 2.0× clamp engages).

Screens to capture, at default and at maximum font size, each **with the mini audio player
visible and with it hidden** (start a song from `/all-songs`, then stop it with the ×):

1. Home `/` — daily-quote card, quick actions, every card down to the last; scroll to the
   very bottom and confirm the final control is fully tappable.
2. `/kalpataru` — all 9 slides, especially the benefits grid and every `_highlightBox`.
   **First-class acceptance criterion: screenshot at max font size.**
3. `/chakras` → `/chakra-detail` — all 7 chakras, meta grid and description.
   **First-class acceptance criterion: screenshot at max font size.**
4. `/kundalini-science` — all 7 slides, especially the closing pull-quote card.
   **First-class acceptance criterion: screenshot at max font size.**
5. `/guru-journey`, `/benefits`, `/guruji-connect` — all slides/sections.
6. `/learnings`, `/all-songs`, `/events`, `/meditation/timer` — bottom-most control reachable.
7. `/login` and `/profile-setup` — with the keyboard open, confirm the submit button is
   reachable and its label is not clipped.
8. `/profile`, `/reminders`, `/notifications`, `/settings/*` — bottom-pinned controls clear
   of the iOS home indicator and Android 3-button nav.

Android bottom-chrome check, both navigation modes (the `footer-flush-bottom` task showed
3-button nav behaves differently):
`adb shell cmd overlay enable com.android.internal.systemui.navbar.threebutton`, re-check,
then restore with `...navbar.gestural`.

Evidence goes in `runtime-verification.md` beside this plan, with screenshots named
`<platform>-<screen>-<fontsize>-<miniplayer>.png`.

---

## 5. Explicitly deferred, with reasons

| item | reason |
| --- | --- |
| `main_scaffold.dart:231` app-bar title `fontSize / textScaleFactor.clamp(1.0, 2.0)` | A shrink-to-fit divisor that cancels the user's larger text for the app name. Removing it means the title wraps or ellipsizes on narrow phones, which is a visible change to chrome on every screen — a separate decision from "content must not overflow". Left as-is, recorded here so it is not mistaken for an oversight. |
| `lib/core/widgets/section_header.dart:17` | Dead code — `grep` finds no usage; `learnings_page.dart` and `profile_edit_screen.dart` each define their own private `_buildSectionHeader`. Fixing an unused widget adds risk with no user-visible benefit. |
| Double app bar on `/kalpataru` (MainScaffold's plus the page's own) | Pre-existing, cosmetic, and fixing it is a layout redesign the brief forbids. |
| `lib/test_audio_api.dart`, `lib/test_audio_infrastructure.dart` | Developer scratch files, not reachable from any route. `test_audio_infrastructure.dart:103` is the one pre-existing analyzer error. |
| Video-player chrome (`learnings/widgets/*hls*`, `cloudflare_video_player.dart`) | A 16:9 `AspectRatio` is a hard constraint of the medium; its overlay controls are fixed-size by platform convention. Only `native_hls_player.dart:613`'s error text is in scope, and it keeps its ellipsis per §2e. |
| `features/chat/**` | CometChat UI-kit screens; the layout is inside the vendored package, not this repo. The three local wrappers that do own layout (`group_create_screen.dart:184`, `chat_error_view.dart`) are in scope; the rest is not fixable here. |
| Landscape orientation | Not reported, and the app is portrait-locked in practice. Out of scope. |

---

## 6. Ordered implementation steps

Each step leaves the tree buildable and is verified by a real command.

- [ ] 1. Create the bottom-chrome contract: `kMiniAudioPlayerHeight`,
      `bottomNavContentHeight(context)`, `bottomChromeHeight(context)` and the
      `BottomChromeInset` inherited widget, plus `MiniAudioPlayer.isVisible` as the single
      visibility predicate.
      Files: `lib/core/widgets/bottom_chrome.dart` (new),
      `lib/core/widgets/mini_audio_player.dart`.
      Verify: `flutter test test/core/widgets` — existing suites still pass.

- [ ] 2. Rewire `MainScaffold` onto the contract: body padding from
      `bottomChromeHeight`, `barHeight` from `bottomNavContentHeight`, nav labels to
      `maxLines: 2`, `BottomChromeInset` published to the child, `nowPlayingVisible`
      subscribed alongside the audio service.
      Files: `lib/core/widgets/main_scaffold.dart`.
      Verify: `flutter test test/core/widgets/main_scaffold_test.dart` plus the new
      inset test — reserved padding equals the measured chrome height with the mini player
      both visible and hidden, at `FakeViewPadding(bottom: 34)` and `bottom: 0`.

- [ ] 3. Add the button size floor to the theme and delete the local fixed heights that
      clip labels.
      Files: `lib/core/theme/theme_manager.dart`, `lib/features/auth/login_screen.dart`,
      `lib/features/auth/notification_permission_screen.dart`,
      `lib/features/auth/all_permissions_screen.dart`,
      `lib/features/auth/permission_screen.dart`,
      `lib/features/auth/profile_setup_screen.dart`,
      `lib/features/auth/enhanced_profile_setup_screen.dart`,
      `lib/features/chat/screens/group_create_screen.dart`,
      `lib/features/language/language_selection_screen.dart`,
      `lib/features/profile/profile_edit_screen.dart`.
      Verify: `flutter test test/features/auth test/features/language test/features/profile`.

- [ ] 4. Extend the text-scaling harness so later steps have a failing test to fix: pump
      every slide of each slide page at 1.0/1.5/2.0×, and add the slide pages plus the
      remaining tested screens to `text_scaling_property_test.dart`.
      Files: `test/core/widgets/text_scaling_property_test.dart`,
      `test/features/kundalini_science/kundalini_science_page_test.dart`,
      `test/features/kalpataru/kalpataru_page_test.dart`,
      `test/features/chakras/chakra_landing_page_test.dart`,
      `test/features/guru_journey/guru_journey_page_test.dart`,
      `test/features/chakras/chakra_detail_page_test.dart` (new).
      Verify: `flutter test test/features` — the new cases **fail**, reproducing
      §0's findings. That failure is the step's success criterion.

- [ ] 5. Fix the Kundalini, Kalpataru, Chakra and Guru-journey slide pages: quote card and
      bottom-anchored content to the `reverse: true` scroll shape, every icon+text Row to
      `Flexible`/`Wrap`, benefits grid to a growable 2-column layout, `_metaCard` /
      `_metaCardWide` / `_buildHeader` to flexible text.
      Files: `lib/features/kundalini_science/kundalini_science_page.dart`,
      `lib/features/kalpataru/kalpataru_page.dart`,
      `lib/features/kalpataru/kalpataru_experiences_widget.dart`,
      `lib/features/chakras/chakra_detail_page.dart`,
      `lib/features/chakras/chakra_landing_page.dart`,
      `lib/features/guru_journey/guru_journey_page.dart`.
      Verify: `flutter test test/features` — step 4's cases now pass.

- [ ] 6. Update `text_truncation_property_test.dart`'s harness and header for the two sites
      that no longer ellipsize.
      Files: `test/core/widgets/text_truncation_property_test.dart`.
      Verify: `flutter test test/core/widgets/text_truncation_property_test.dart`.

- [ ] 7. Fix the home page: daily-quote card grows and loses its `maxLines`/ellipsis, pill
      badges and the three fixed-height cards grow, Rows made flexible.
      Files: `lib/features/home/home_page.dart`,
      `lib/features/home/widgets/youtube_playlist_section.dart`.
      Verify: `flutter test test/features/home` at 1.0/1.5/2.0×.

- [ ] 8. Fix the remaining shell routes.
      Files: `lib/features/events/events_page.dart`,
      `lib/features/learnings/learnings_page.dart`,
      `lib/features/songs/all_songs_page.dart`,
      `lib/features/meditation/meditation_timer_page.dart`.
      Verify: `flutter test test/features` + `flutter analyze` delta clean.

- [ ] 9. Sweep P3: auth, profile, settings, meditation, learnings, notifications,
      reminders, now-playing, onboarding — flexible Rows, growable boxes, growable grids,
      and a bottom `SafeArea` (or `BottomChromeInset`) on every screen with a bottom-pinned
      control.
      Files: the P3 list in §3.
      Verify: `flutter test` → `+N ~1 -2`, same two pre-existing failures only.

- [ ] 10. Runtime verification on both platforms per §4 Layer 3; record evidence.
      Files: `.agents/tasks/layout-overflow-text-scaling/runtime-verification.md` + screenshots.
      Verify: screenshots at maximum font size for Kalpataru, Chakras and Kundalini Science
      show no clipped, cut-off or ellipsized content, and every bottom-most control on the
      six shell routes is fully visible and tappable with the mini player both visible and
      hidden.

---

## 7. Constraints held throughout

No restyle, no redesign, no new features, no colour or theme changes. Sizes and spacing come
from `DesignTokens.of(context).spacing/radius` or are derived from the content they hold
(the `MediaQuery.textScalerOf(context).scale(fontSize) * lineHeight * lines` pattern
`home_page.dart:694` established); no new magic numbers. The seven sealed fixed-palette
screens stay sealed — these are geometry changes only, and
`kundalini_science_page_test.dart`'s "identical pixels in both palettes" assertion must keep
passing.
