# Dark-theme overhaul: token contract, in-app System/Light/Dark setting, and the evidence behind it

Third review pass on `fix/dark-theme-overhaul` (diff vs `main` `7896dfc`). The branch replaces the
app's hand-mixed light palette with a two-palette semantic token contract, adds a user-facing
System / Light / Dark setting on `SharedPreferences`, and dims the opaque quick-action artwork that
the field report described as "very bright". The previous pass returned CHANGES_REQUESTED with two
blocking findings — iOS "Our Vision" never captured, and Kalpataru slide 7 never compared across
combinations — plus ten non-blocking ones. Both blocking findings are now closed with evidence I
re-checked independently; eight of the ten others were fixed or decided, scroll smoothness was
attempted and blocked again, and the capture corpus is only half-removed.

Watch for: the in-app Appearance entry still does not reach a returning signed-out user, because the
new entry point lives on the first-run language screen and the splash only routes there while no
language is stored (**confirmed**). The 164 MB capture corpus is untracked at HEAD but still sits in
this branch's commit history, so a merge carries it (**confirmed**). Scroll smoothness — part of the
original brief, and the branch adds `ColorFiltered` wrappers — remains unmeasured on both platforms
(**confirmed gap**), and no pass has run on physical hardware or on an iOS release build, which is
where the field report came from (**confirmed gap**). None of these block the reported defect, which
does not reproduce anywhere the evidence reaches.

**Verdict**: APPROVED

## High-level view

The reported defect is fixed and the fix is observed, not argued. On the Android **release** APK
under OS dark with no stored preference — the exact field condition — Our Vision, Our Mission and
Our Values render light-on-dark at 7.44:1, 7.44:1 and 11.88:1, and the daily quote at 7.62:1; on the
iOS simulator the same cards measure the same numbers from a capture the previous pass was missing.
I viewed three of those frames downscaled and the copy is plainly legible in all three.

Palette selection has one owner. `ThemeManager` holds the preference, `main.dart` is the only file
that reads platform brightness, and it only feeds that reading into the manager. That is what makes
the in-app override win: pixel-identical parity across {OS light, OS dark} × {System, Light, Dark}
collapses the six combinations to exactly two rendered states on both platforms, including the two
crossed cases where the OS and the preference disagree.

The previous pass's worst code-level finding — a stored preference silently dropped when the prefs
read overran a 300 ms budget — is fixed at the right boundary. The gate is now the first painted
frame rather than the clock, so a slow read is applied instead of discarded, and only a read landing
after the first frame defers to the next launch.

The enforcement gate is real. `dart run tool/audit/theme_token_scan.dart` reaches 0 blocking hits
over 150 files with 82 line-level suppressions that each state a reason and 19 allowlisted files;
re-running it myself reproduces those numbers, and every remaining `Colors.white`/`Colors.black` in
`lib/` is either inside a sealed media file, inside a comment, or carries a stated exemption.

Light-mode containment is now checked two ways: all 36 light token hexes are pinned by a golden test
that also asserts its map covers every token in the contract, and the eight allowlisted widget-fill
sites are checked against the actual source files rather than against the test's own data. The
source check is file-scoped — the old literal must be absent from the file and the token name must
appear in it — so it would not catch a fill moving between two allowlisted sites.

Kalpataru's seal is asserted where it can actually break. The one sealed screen that hosts a
theme-reading child now passes `fixedPalette: true`, and the widget test jumps the deck to the slide
that builds that child before comparing painted colors, with a separate case proving the guest
really is built there. The screenshot-level combination-1-vs-6 diff of that slide still does not
exist; the test replaces it.

What is still not observed is recorded with a decision per item rather than as a list of gaps:
physical hardware and an iOS release build as follow-ups before release, scroll smoothness as a
follow-up with the exact command, the combination-5 light splash as a measured known limitation
whose suggested fix has nothing to apply to. `FEAT-007` is correspondingly marked `blocked`, which
is honest but means the task's own closure gate is not closed and the caller is accepting it.

<details>
<summary>Issues (11)</summary>

1. **Appearance unreachable for a returning guest** — the new entry sits on the first-run language
   screen, which the splash only routes to while no language is stored, so a signed-out user past
   first run still cannot override the OS. Decide whether a guest-reachable Settings surface is in
   scope.
2. **164 MB of PNGs in branch history** — HEAD untracks them via `.gitignore` plus `git rm --cached`,
   but commits `acc4f18` and later still carry the blobs. Rewrite before merge or accept the size.
3. **Scroll smoothness unmeasured** — "make it working smooth" was in the brief and the branch adds
   `ColorFiltered` wrappers. Run `dumpsys gfxinfo … framestats` on a profile build, one fling per
   theme on Home and on a video screen.
4. **No physical-hardware or iOS-release pass** — the field report came from real devices; both
   platforms were only exercised on emulator/simulator debug builds, and only Android got a release
   build. Do the recorded 10-minute device pass before release.
5. **Combination 5 launches through light splash frames** — OS light with the preference on Dark
   shows five `#FFFFFF` system-splash frames. Measured and accepted as a known limitation;
   `setSplashScreenTheme` is the one untried lever.
6. **Light widget-fill gate is file-scoped** — `light_palette_golden_test.dart` asserts the old
   literal is absent from the file and the token name appears somewhere in it, not that the
   allowlisted line reads it. Pin the site, or capture a `main` light baseline.
7. **`design.md`'s rule-5 allowlist row is stale** — line 1819 still makes the overlay exemption
   conditional on both media screens replaying a style captured in `initState`;
   `now_playing_screen.dart` restores nothing and onboarding now computes at dispose instead.
   Restate the row.
8. **MSG91 OTP sheet is tokenized around an untokenizable WebView** — the sheet now paints
   `colors.surfaceElevated` with a themed header, while the embedded WebView keeps its platform
   default opaque background. The OTP flow was never captured in dark mode. Set the WebView
   background explicitly or confirm the seam is acceptable.
9. **`ios-contrast-quote.txt` worst case is harsher than the report's summary** — the dump has rows
   at 1.08:1 against the brightest ground pixel while `runtime-verification.md` characterises the
   worst case as 3.2–4.7:1. The wash alphas are unchanged from `main`, so this is pre-existing hero
   design; align the wording with the dump.
10. **FEAT-007 is `blocked`, so the task's own closure gate is open** — correctly marked, with a
    decision per residual item, but the caller is accepting an explicitly unclosed feature.
11. **Two unrelated changes bundled** — `test_translations.sh` drops its Hindi checks (`hi.json`
    never existed on `main`, so the script always exited 1) and `flex_color_scheme` is removed from
    `pubspec.yaml` (no imports anywhere). Both defensible; neither is dark-theme work.

</details>

<details>
<summary>Details</summary>

## The reported text is legible, and that is now observed on both platforms

This was the previous pass's first blocking finding: iOS item (a) was headlined VERIFIED for
"Vision / Mission / Values" while no iOS capture contained the Our Vision card at all. `ios_vision.sh`
closes it by walking to the self-normalising clamped end of Home and then dragging back up one screen
at a time until OCR finds the heading. `ios-combo-2-home-vision-card.png` is the result: OCR reads
the heading at y=814 and the body across rows 1062–1569, `textscan.py` measures all 20 glyph rows at
`#BFB4A8` on `#2A2521` — 7.44:1 — and the light sibling reads `#6E5A4A` on `#FFF3E8`, 5.97:1.

I viewed three frames downscaled rather than trusting the tables:

| Frame | What it shows |
|---|---|
| `android-release-combo-2-vision-mission.png` | release APK, OS dark, no stored preference: Our Vision and Our Mission headings in orange, both body paragraphs in warm grey on dark panels, fully readable |
| `ios-combo-2-home-vision-card.png` | the same two cards on iOS, same treatment, same legibility |
| `ios-combo-2-quote.png` | the daily quote in white italic over the Guruji photograph behind a parchment wash, readable across all four lines |

The release figures matter most, because the field report came from a release APK: Our Vision body
7.44:1 (rows 580–1054), Our Mission 7.44:1, Our Values 11.88:1, daily quote 7.62:1, each measured on
`android-release-combo-2-*.png` from an install whose `base.apk` md5 matches the host artefact and
whose `dumpsys package` reports no `DEBUGGABLE` flag.

One accuracy note on the quote. `ios-contrast-quote.txt` reports the ink at `#DFDAD3` on scrim
`#3F372E`–`#463C32`, 7.7–8.4:1, which is what the report now cites. But the same dump's
"brightest ground" column drops to 1.08:1 on some rows, where a lit pixel of the photograph shows
through the wash inside the text column — harsher than the report's "a minority of glyph pixels sit
on 3.2–4.7:1". The gradient alphas are unchanged from `main` (they are now built from
`colors.parchment` at 0.933 / 0.800 / 0.267 / 0 instead of `#F5EDE2` at the same alphas), so this is
pre-existing hero-image design rather than something the branch introduced, and the glyphs read
cleanly in the frame I viewed. The wording is what needs fixing, not the pixels.

## Palette selection has exactly one input path

```
platformDispatcher.platformBrightness ──► themeManager.onSystemBrightnessChanged
  (main.dart only, 3 call sites)                      │
                                                      ▼
SharedPreferences['theme_preference'] ──► ThemeManager._preference
                                                      │
                            ┌─────────────────────────┴──────────────────────┐
                            ▼                                                ▼
              MaterialApp.themeMode                       overlayStyleFor(resolvedBrightness)
              (theme / darkTheme)                         ├─ pre-runApp SystemChrome call
                                                          └─ root AnnotatedRegion in main.dart
```

`grep -rn platformBrightness lib/` returns three hits, all in `main.dart`, all feeding
`onSystemBrightnessChanged`; there is no `MediaQuery.platformBrightnessOf` or `Brightness.of`
anywhere. The parity result is the real proof: `compare.py` reports combos 1 == 3 == 4 and 2 == 5 == 6
`IDENTICAL` below the status bar on Android (2 509 920 px) and on iOS (3 017 412 px), with a
combo-1-vs-2 control at 99.83% / 99.49% differing so the identities are not an artefact of comparing
a frame with itself. Combination 4 (OS dark, preference Light) and combination 5 (OS light,
preference Dark) are the two cases that can only come out right if the OS is being ignored, and both
do, including their status-bar glyph polarity.

The `main_scaffold.dart:220` regression — an `AppBar.systemOverlayStyle` hardcoding dark status-bar
icons — is deleted rather than themed, which is what keeps the file off the scan's rule-5 and rule-3
hit lists, and the root `AnnotatedRegion` already covered it.

## The preference is no longer lost to a slow read

The previous pass's F3: `loadFromPrefs` armed a 300 ms timer and, if the read landed after it,
recorded `hasStoredPreference` and returned without assigning — so a slow device paid the full read
latency and then rendered the entire launch as `system`, i.e. a user on Dark coming up light.

The fix moves the gate from the clock to the first painted frame. `_loadWindowClosed` becomes
`_budgetElapsed` (diagnostic only, logged through `debugPrint`, which reaches `logcat`/`oslog` in
release) plus `_firstFrameRendered`, set from a post-frame callback in `_SpiritualAppState.initState`.
Because `loadFromPrefs` is awaited before `runApp`, no frame has painted and no listener is attached
when the result arrives, so applying it late costs nothing visible:

```dart
if (_firstFrameRendered) {
  debugPrint('⚠️ theme_preference read landed after the first frame — applying next launch');
  return; // too late to apply without a visible flip
}
_preference = parsePreference(value);
notifyListeners();
```

`theme_manager_test.dart` pins both halves — a `budget: Duration.zero` read is applied and notifies,
a read after `markFirstFrameRendered()` is not applied, does not notify, and still records
`hasStoredPreference` so the one-time secure-storage migration cannot double-fire. I ran that file:
it passes. What is still unmeasured is the read latency on physical hardware; the recorded figures
(22–48 ms) are emulator-only.

Cold-start survival is observed on both platforms and on the release build:
`android-e-coldstart-os-light-pref-dark.png` and `android-release-coldstart-oslight-prefdark.png`
come back dark under a light OS after `am force-stop`, and on iOS `ios-persist-after-relaunch.png`
follows a real tap on **Dark** in Profile → Appearance (mean luma 240.71 → 28.63) through
`simctl terminate` + `launch`, with five consecutive cold starts landing on exactly 40.31.

## The zero-hit scan gate genuinely reaches zero

Re-ran it rather than reading the report: `150 file(s) under lib/, found 0 blocking hit(s) in 0
file(s), 31 warning(s), 82 suppression(s)`. The 31 warnings are all gradient/shadow geometry
constants (`AppTheme.softShadow`, `goldGradient`), which the design classifies as non-color. The 82
suppressions each carry a stated reason, and the shapes are the ones you would expect to survive a
tokenization: brand marks (WhatsApp green, YouTube red, the Google `G`), white glyphs over a measured
media scrim, video-player chrome that is neither light nor dark, and `Colors.transparent` at sites
where some other container paints the fill.

`lib/` still contains 361 `Colors.white`/`Colors.black` occurrences, so I checked where they live
rather than trusting the count: 64 in `kalpataru_page.dart`, 38 in `native_hls_player.dart`, 33 in
`guru_journey_page.dart` and so on — every one of the high-count files is on the 19-file allowlist as
a sealed immersive screen, a sealed media screen or video chrome. The handful in files that are
neither allowlisted nor suppressed (`reminders_screen.dart`, `ringtone_settings_page.dart`,
`meditation_history_page.dart`, `language_selection_screen.dart`) are all inside the header comments
that document what those files migrated *from*.

The scan's own test file carries positive fixtures per rule — a raw `Color(0x…)`, a named
`Colors.*`, a fixed `AppTheme` palette constant, `Theme.of(context).brightness` in a feature file, an
applied overlay style outside its owner, a theme read inside a sealed screen, a sealed host
instantiating a theme-reading guest without `fixedPalette: true` — plus negative controls (a literal
named inside a comment, a sibling of a parchment panel, `parchmentBorder` as a border rather than a
fill) and the case that an empty `// token-exempt:` reason does **not** suppress.

## Light mode: what is pinned, and the half that is only file-scoped

`light_palette_golden_test.dart` pins all 36 light token hexes and, importantly, asserts that its
golden map covers every key in `AppColorTokens.light.tokenMap` — so adding a token or changing one
outside the allowlist fails rather than slipping past. The eight allowlisted token moves are each
checked against the value `design.md` states, and the decorative gold rule is asserted to keep
`#D4A017` so the "gold as text" fix cannot bleed into it.

The widget-fill half was the previous pass's F4 — the test compared its own `_FillChange.newValue`
constants to its own declared data. It now reads the source:

```dart
for (final Color old in change.oldValues) {
  expect(literals.contains(_hexLiteral(old)), isFalse,
      reason: '${_hexLiteral(old)} is back in ${change.fileName}. …');
}
expect(RegExp(r'colors\.' '${change.tokenMember}' r'\b').hasMatch(source), isTrue, …);
```

plus a case asserting neither `home_page.dart` nor `profile_screen.dart` paints any `Color(0x…)`
literal outside the four documented experience-card exemptions. The negative control is recorded too
— re-introducing `0xFFFFF8F0` in `home_page.dart`, watching the test fail, reverting.

The residual weakness: both halves are file-scoped. "The bespoke cream is absent from the file" and
"the token name appears in the file" together do not pin the allowlisted line, so a fill migrating
from one allowlisted site to another, or a token read moving to a different widget in the same file,
passes. A `main` light baseline capture was listed as missing in the first pass and is now formally
accepted on the strength of this test, so that scope limit is the whole of the light-side guard.

## Kalpataru's seal, asserted where it can break

`kalpataru_page.dart` is a sealed fixed-palette screen whose slide 7 hosts `YouTubePlaylistSection`,
which does read the theme — the one sealed host in the app with a theme-reading child. The design's
resolution keeps `PlaylistConfig.accentColor`/`bgColor` and adds `fixedPalette`, default `false`,
passed as `true` at the single sealed call site (`kalpataru_page.dart:1950`, three lines, the only
edit to that file). The guest's fixed branch pins white/`AppTheme.textPrimary`/`textSecondary` with
per-line exemptions, and the four `PlaylistConfig` literals in `home_page.dart` are suppressed as
data unread on the `false` path.

The previous pass's F2 was that nothing compared slide 7 across combinations: the only invariance
case pumped slide 1, where the guest is never built, and the test's own comment conceded it "would
still pass today … while the shipped screen flipped". The fix jumps the deck:

```dart
tester.widget<PageView>(find.byType(PageView)).controller!.jumpToPage(slide);
```

with `proofSlideIndex = 8` (cover 0, closing CTA 1, chapters 0–6 at 2–8), a case comparing every
painted color under `themeManager.light` and `.dark` there, and a third case asserting
`YouTubePlaylistSection` is `findsNothing` on slide 1 and `findsOneWidget` on slide 8 — which is what
makes the comparison non-vacuous and what would catch the slide index drifting. A source-level case
walks every `PlaylistConfig(` in the file and requires `fixedPalette: true` inside its matching
parens. I ran the file: all cases pass, including the non-vacuity guard, so the guest provably is
built at the index being compared. The screenshot-level combination-1-vs-6 diff of that slide is
still absent and the report says so.

`overlayStyleFor(Brightness)` is implemented as the design specifies: one top-level producer in
`lib/core/theme/system_overlay.dart`, nav-bar color from `colors.background`, absorbing
`systemNavigationBarContrastEnforced: false`, consumed by both the pre-`runApp` chrome call and the
root `AnnotatedRegion`. Onboarding's restore now computes at dispose rather than capturing at entry,
so an OS flip while the slides are on screen under a `system` preference no longer restores the
pre-flip chrome — better than the design text, and covered by a test case that flips brightness
mid-life and asserts the restored nav-bar color. `now_playing_screen.dart` still sets
`SystemUiOverlayStyle.light` from `build()` and restores nothing; it is outside the branch's diff,
the asymmetry is now recorded in `design.md`'s "System chrome" correction, and the observed
pop-backs are correct on both platforms because the root `AnnotatedRegion` reasserts. What was missed
in that correction is the scan allowlist row at `design.md:1819`, which still grants the rule-5
exemption "only on the condition that `dispose()` replays the … value captured in `initState`" — a
condition one of the two named files does not meet and the other no longer implements that way.

## Gates: analyze and tests

I did not re-run either suite; I diffed the recorded ones. Normalising `analyze-baseline.txt` and
`analyze-after-review-fixes.txt` to (severity, file, rule) triples gives **zero** pairs present in
the after-run but not the baseline and **zero** pairs whose count increased: 387 issues → 298, with
the single error in both being the pre-existing `lib/test_audio_infrastructure.dart` `undefined_method`.
The test tally moves from the baseline's `+1343 ~1 -2` to `+1852 ~1 -2`, and the two `[E]` lines are
the same two files in both runs — `protected_asset_preservation_test.dart` failing to load and
`widget_test.dart`'s stock counter smoke test.

## Discoverability: the toggle a returning guest cannot reach

The previous pass's F8 was that `/settings/theme` had one entry point, `profile_screen.dart:348`,
behind Profile's `LoginGate`. The orchestrator's decision was to mirror an existing pre-login
surface, and the branch adds a `TextButton.icon` to the language screen under
`if (!widget.isFromSettings)`, reusing the same `context.push('/settings/theme')`, the same icon and
the same `appearance` key, with four new test cases including one proving a preference chosen there
persists with no session.

That closes first run, not the general case. `/language-selection` is pushed from exactly two places:
`splash_screen.dart:210`, guarded by `if (!isLanguageSelected)`, and `login_screen.dart:374` after a
successful sign-in. Once a language is stored, a signed-out user never sees that screen again, and
Profile still renders the `LoginGate` — so a guest who tapped "Skip for now" on first run, chose a
language, and came back later has no path to Appearance in either direction. The app clearly supports
indefinite guest use; the entire Android verification pass ran signed out. Whether that population
needs a Settings surface is a product call, and the decision that produced this change reads as
though the language screen were generally reachable.

## Residual evidence gaps, now carrying decisions

The previous pass's F11 asked for a decision per unobserved item instead of a list, and
`runtime-verification.md` now has one — "Accepted" where another platform or a standing test covers
the same Dart path, "Follow-up" with the command where it does not. Three deserve restating because
they are not closed by anything:

Scroll smoothness is still NOT VERIFIED on both platforms. The attempt this pass was blocked by the
single AVD running another worktree's session of the same `applicationId`, which is a real blocker
for installing a profile build, but it is an environment problem rather than an answer. The brief
asked for smooth, and `dimmedInDark` inserts a `ColorFiltered` per dimmed image on Home and a
`mediaScrim` gradient — five call sites, all in `home_page.dart`, none in a sealed screen.

No pass ran on physical hardware on either platform, and no iOS release or profile build exists at
all. The Android release build is the one that found the `flutter_local_notifications` R8 crash,
which is precisely the class of defect a debug build cannot show; iOS has no R8 equivalent, which is
why this is a follow-up rather than a blocker, but it is unchecked.

Combination 5's five light splash frames are now diagnosed rather than guessed: 92.1% `#FFFFFF` over
a 7px grid with the splash icon at centre, matching `values-v31/styles.xml`'s
`windowSplashScreenBackground` verbatim, i.e. the Android 12+ system splash window created from the
manifest theme before the process exists. The decision's suggested fix — apply night mode in
`Application.onCreate` or `setTheme()` before `super` — has nothing to repaint, since no
activity-window frame of its own appears in the capture trace. `setSplashScreenTheme` (next-launch
only, API 31+) is the remaining lever and is recorded as a follow-up rather than shipped unverified.

`FEAT-007` is now `"status": "blocked"` with a reason naming each residual item and where its
decision lives, which resolves the previous pass's F6 contradiction. It also means the task's own
stated closure gate is open by design, and approving this branch is accepting that.

## Capture corpus and bundled changes

`.agents/tasks/dark-theme-overhaul/.gitignore` now ignores `*.png` and the two compiled Swift
helpers, and `git ls-files` confirms zero tracked PNGs at HEAD against 60 tracked files in that
directory. The blobs themselves are still in the branch's commits — `acc4f18` added them — so
`git count-objects` reports 212 MiB and a merge carries that into the repository's history. The
fix-notes call `filter-repo` the caller's decision at merge time, which is the right place for it,
but the finding is not resolved by untracking alone.

Two changes in the diff are not dark-theme work. `test_translations.sh` drops its `hi.json`
existence, syntax and key-count checks; `git ls-tree 7896dfc assets/translations/` shows only
`en.json` and `te.json`, so the script exited 1 on every run before this — a fix, bundled.
`flex_color_scheme: ^8.4.0` is removed from `pubspec.yaml`; `grep -rn flex_color_scheme lib/ test/`
returns nothing, so the package was unused and the new token contract makes it moot. Both are
defensible; both widen the diff.

The new `theme_settings_page.dart` drives its checkmark from a `ListenableBuilder` on `themeManager`
rather than local `setState`, so the selection and the palette move on the same frame. Its eight new
translation keys exist in both `en.json` and `te.json` with real Telugu strings, and the two files
remain at 812 keys each.

One screen the tokenization touched and the evidence never reached: the MSG91 OTP sheet. Its
container moves from `Colors.white` to `colors.surfaceElevated` and its handle from `Colors.grey[300]`
to `colors.divider`, with the header `Text` inheriting the themed default ink — correct as far as the
Flutter side goes. The `WebViewController` sets no background color, so the embedded OTP widget keeps
the platform's opaque default behind whatever the remote page paints, which in dark mode leaves a
light web panel inside a dark sheet. The flow needs an SMS OTP this environment cannot receive, so no
capture exists in either palette.

</details>

<details>
<summary>File map</summary>

Theme core — `lib/core/theme/design_tokens.dart` (semantic token contract, both palettes),
`theme_manager.dart` (preference, persistence, first-frame gate, `ThemeData` builders),
`system_overlay.dart` (new; the single `SystemUiOverlayStyle` producer), `app_theme.dart` (raw
palette, trimmed), `content_screens_theme_helpers.dart`.

Entry point — `lib/main.dart` (pre-`runApp` seed + preference load, `markFirstFrameRendered`
post-frame callback, root `AnnotatedRegion`, `themeMode` mapping).

Shared widgets — `lib/core/widgets/app_image.dart` (new `dimmedInDark` / `mediaScrim` helpers),
`main_scaffold.dart` (hardcoded overlay style deleted), `login_gate.dart`, `auth_guard.dart`,
`offline_banner.dart`, `mini_audio_player.dart`, `shimmer_loading.dart`, `data_state_view.dart`,
and eleven others — all token migrations.

New setting — `lib/features/settings/theme_settings_page.dart`,
`lib/features/language/language_selection_screen.dart` (signed-out Appearance entry),
`lib/features/profile/profile_screen.dart:348` (the original entry).

Feature screens — ~45 files under `lib/features/**` migrated to tokens; `kalpataru_page.dart` edited
only to pass `fixedPalette: true`; `youtube_playlist_section.dart` gains the `fixedPalette` branch.

Android — `android/app/proguard-rules.pro` (Gson/`TypeToken` keep rules for the release boot-receiver
crash), `values-night-v31/styles.xml` and window/splash surfaces.

Audit tooling — `tool/audit/theme_token_scan.dart` (new, 971 lines), `tool/audit/source_spans.dart`
(new; `balancedSpans`/`Span` lifted out of `a11y_scan.dart`), `a11y_scan.dart`.

Tests — `test/core/theme/**` (token contrast matrix, light palette golden, theme manager, system
overlay, rendered contrast), `test/tool/audit/theme_token_scan_test.dart` (863 lines),
and new widget tests for Home, Kalpataru, onboarding, profile, language selection and the theme
settings page.

Bundled — `pubspec.yaml`/`pubspec.lock` (`flex_color_scheme` removed), `test_translations.sh`
(Hindi checks dropped).

Full diff: `git -C "/Users/srinath/SKS Techlabs/SKS-mobile-V2/.worktrees/dark-theme" diff 7896dfc`

</details>
