# Implementation Plan — Dark theme overhaul

Source of truth for *what* to build: `design.md` (revision 4, commit `0f22c3d`). This file is
sequencing and batching only; where a value, a hex, a ratio or a token name is needed, read it out of
`design.md` rather than re-deriving it. Nothing here re-decides the design.

All paths are absolute under the worktree
`/Users/srinath/SKS Techlabs/SKS-mobile-V2/.worktrees/dark-theme` (branch `fix/dark-theme-overhaul`).
Relative paths resolve into the parent workspace — always `cd` into the worktree or use `git -C`.

## Ground truth measured in this worktree before planning (not from the design)

These three facts change what "green" means and are the reason several Verify lines below are stated
as *deltas* rather than as absolutes:

1. **`flutter analyze` is not clean at baseline.** `flutter analyze` reports **387 issues: 1 error,
   25 warnings, 361 info**. The error is pre-existing and unrelated:
   `lib/test_audio_infrastructure.dart:103` calls an undefined `isAudioCached`. The design's gate
   "`flutter analyze` — clean" is therefore unachievable as written. The gate used below is
   **no new analyzer issue in any file this change touches**, measured against a baseline file
   captured in item 1.
2. **`flutter test` has two pre-existing failures** (`+1343 ~1 -2` on a full run), both unrelated to
   theming, both reproducible on `7896dfc`:
   * `test/audit/protected_asset_preservation_test.dart` fails to load — it reads
     `docs/modernization/phase-2-icons/icon-mapping-report.json`, which is absent and whose whole
     directory is gitignored (`.gitignore:93: docs/`).
   * `test/widget_test.dart` "Counter increments smoke test" — the stock Flutter counter template
     test, stale since the app has no counter.
   Both are **out of scope**; do not fix them and do not let them be read as a regression. The gate is
   "these two and only these two fail".
3. **Runtime verification is possible on this machine and is mandatory.** `emulator-5554`
   (Android 17 / API 37) is already booted, `adb` is on PATH at `/opt/homebrew/bin/adb`, and
   `xcrun simctl` lists iPhone 17 Pro / iPhone 17 / iPhone 16e simulators (shutdown). See item 30.

## Three sequencing decisions I made (design was silent or wrong)

* **Env file for device runs: `.env.classes-service.json`, not `.env.local.json`.** The design names
  `.env.local.json`, but its `API_BASE_URL` is `http://localhost:3000`, which on an emulator resolves
  to the emulator itself — every screen would render empty and the field-reported cards (quotes,
  vision/mission/values, events) would not populate, so the six-combination check could not see the
  defect it exists to catch. `.env.classes-service.json` carries the same `GOOGLE_CLIENT_ID` and
  `ONESIGNAL_APP_ID` and points `API_BASE_URL` at `https://app.sivakundalini.org`. Both files lack
  the three `COMETCHAT_*` keys, so chat degrades either way — acceptable, as the design states.
* **Baseline-delta gates instead of absolute green**, for the two reasons above. Item 1 captures the
  baseline so every later gate is a diff, not a judgement call.
* **Batching of the ~45-file mechanical migration into two batches by literal count** (items 22 and
  25), highest-count first. The design gives a queue but no batch boundaries; the boundary is drawn
  so the first batch contains every file with ≥16 literals (where a missed site is visible on a
  screen a user actually opens) and the second sweeps the long tail to the scan's zero-hit gate.

Measured scope confirmed in the worktree (all design counts reproduce exactly): 1,220 literals in
73 files, 728 fixed-light `AppTheme.*` references outside `lib/core/theme/`, 55
`Theme.of(context).brightness` occurrences, 119 `DesignTokens.of(` call sites, six `AppTheme.tagBg`
sites in `home_page.dart` at `:641 :1318 :1566 :1677 :1885 :1966`, and six files carrying the
"intentional fixed-palette exception" comment.

---

## Phase 1 — Foundation: the token contract and the theme builder (FEAT-001)

- [x] 1. Capture the pre-change baselines the later gates diff against.
      Run `flutter analyze` and a full `flutter test` on the untouched worktree and save both
      outputs; they are the reference for "no new issues" and "the same two failures".
      Files: `.agents/tasks/dark-theme-overhaul/analyze-baseline.txt`,
      `.agents/tasks/dark-theme-overhaul/test-baseline.txt` (both under the artifact dir, never
      committed into `lib/`)
      Verify: `flutter analyze > .agents/tasks/dark-theme-overhaul/analyze-baseline.txt 2>&1; tail -1`
      of it reads `387 issues found.`; the test baseline's last progress line ends `~1 -2: Some tests
      failed.` and names only `protected_asset_preservation_test.dart` and `widget_test.dart`.

- [x] 2. Extend `AppColorTokens` with the 26 new fields and both value sets.
      Add the fields from design.md "Field signatures (all additions)" (36 fields total) to the
      `const` constructor and fill `AppColorTokens.light` / `.dark` with the exact hexes from the
      five token tables (Surfaces, Content, Parchment, Accent, Lines/icons/status, Scrim and media).
      Keep every existing field and its current light value except the eight rows in "Exactly what
      changes in the light theme — token values".
      Files: `lib/core/theme/design_tokens.dart`
      Verify: `flutter test test/core/theme/design_tokens_test.dart` — compiles and the existing
      light-value assertions still pass except the two noted in item 5.

- [x] 3. Make `DesignTokens.of(context)` read the `ThemeExtension` with an asserting brightness
      fallback, exactly as the snippet in design.md "Architecture" rule 1.
      Files: `lib/core/theme/design_tokens.dart`
      Verify: `flutter test test/core/theme/atomic_theme_application_test.dart` — passes (it is the
      existing atomic-switch proof, 104 theme tests pass today and must still pass).

- [x] 4. Create `overlayStyleFor(Brightness)` as the single `SystemUiOverlayStyle` producer.
      Move the body of `_SpiritualAppState._overlayStyleFor` (`lib/main.dart:499`) into a new public
      top-level function; take the nav-bar color from `colors.background` and fold in
      `systemNavigationBarContrastEnforced: false` from `main.dart`'s step-6 literal (`:364`).
      Files: `lib/core/theme/system_overlay.dart` (new)
      Verify: `flutter test test/core/theme/` — a new unit test asserts, for both brightnesses, that
      the icon brightness is the inverse of the background and `systemNavigationBarColor` equals the
      matching `colors.background`.

- [x] 5. Rebuild `ThemeManager`'s `ColorScheme` by hand from tokens and retarget the sub-themes.
      Delete `_buildColorScheme`'s `FlexColorScheme` call and write every field in the
      "`ColorScheme` field → token" table (not just the nine the constructor requires); retarget the
      nine existing sub-themes; add `dialogTheme` and `snackBarTheme`; fix the six fixed-light sites
      inside the builder (`appBarTheme.iconTheme` `:363`, `chipTheme.backgroundColor` `:509`,
      `chipTheme.side`, `textTheme.labelLarge`'s white `:353`, the two on-color patches `:226-227`);
      move `bottomNavigationBarTheme.backgroundColor` (`:478`) to `surfaceElevated`.
      Files: `lib/core/theme/theme_manager.dart`
      Verify: `flutter test test/core/theme` — green, including a new per-theme `ColorScheme` case
      asserting `outline == colors.outline` (not `onBackground`) and `surfaceTint == transparent`.

- [x] 6. Remove `flex_color_scheme` and delete `AppTheme.lightTheme`.
      Drop the dependency at `pubspec.yaml:141` with its pin comment (`:137-140`), the import at
      `theme_manager.dart:38`, and the unused second `ThemeData` at `app_theme.dart:158`; leave the
      two inert `tool/audit/dependency_catalog.dart` entries alone (nothing reads them against
      `pubspec.yaml`). Add the one-line "superseded by `.agents/tasks/dark-theme-overhaul`" note to
      `.kiro/specs/ui-modernization-production-readiness/{requirements.md:123,design.md:256,tasks.md:191}`.
      Files: `pubspec.yaml`, `lib/core/theme/theme_manager.dart`, `lib/core/theme/app_theme.dart`,
      the three `.kiro/specs/...` files
      Verify: `flutter pub get && flutter analyze lib` — no new issue versus item 1's baseline, and
      `grep -rn flex_color_scheme lib pubspec.yaml` returns nothing outside `tool/audit/`.

- [x] 7. Rewrite the theme tests the new palette invalidates, per design.md "Tests that change".
      `design_tokens_test.dart:86-102`'s "success/badge are shared" assertions become per-theme value
      + contrast assertions; `theme_manager_test.dart`'s `onSurface`/`onPrimary` literals become
      token expectations and its `AppTheme.lightTheme` shape-parity group (`:105-106`) inlines its
      constants; `text_contrast_test.dart:90-93`'s legacy group is deleted.
      Files: `test/core/theme/design_tokens_test.dart`, `test/core/theme/theme_manager_test.dart`,
      `test/core/theme/text_contrast_test.dart`
      Verify: `flutter test test/core/theme` — all green, no skipped tests.

- [x] 8. Add the contrast matrix test and its dump artifact.
      Assert every row of the four contrast tables plus the three elevation steps, six scrim rows,
      five `mediaDim` rows, two media-control rows, the two accent-tint cap rows (flat and
      tint-over-tint) and the two `ColorScheme`-named rows, computing with `contrast_ratio.dart`; the
      test writes the full matrix *and the row count* to the dump.
      Files: `test/core/theme/token_contrast_matrix_test.dart` (new),
      `.agents/tasks/dark-theme-overhaul/contrast-dump.md` (generated)
      Verify: `flutter test test/core/theme/token_contrast_matrix_test.dart` — green, and the dump
      exists with every row marked pass.

- [x] 9. Extend the two existing contrast test files with the new pairs, generating the pair table
      from the token list so a new token cannot be added without a row.
      Files: `test/core/theme/dark_mode_contrast_test.dart`,
      `test/core/theme/design_tokens_contrast_property_test.dart`
      Verify: `flutter test test/core/theme` — green.

- [x] 10. Add the light-palette golden-value test whose allowlist is exactly the two "Exactly what
      changes in the light theme" tables (8 token rows + 8 widget-fill rows, including the
      `profile_screen.dart:311` teal→`success` text row on its own line).
      Files: `test/core/theme/light_palette_golden_test.dart` (new)
      Verify: `flutter test test/core/theme/light_palette_golden_test.dart` — green; flipping any
      non-allowlisted light token hex makes it fail.

## Phase 2 — Native window and splash (FEAT-002)

- [ ] 11. Add the window-background color resources and harden all four `NormalTheme` blocks.
      Add `window_background` `#FEFAF4` to `values/colors.xml` and create `values-night/colors.xml`
      with `#151210`; add `android:colorBackground` → `@color/window_background` and
      `android:forceDarkAllowed` → `false` to the `NormalTheme` block in **all four** styles files
      (verified today: none of the four has either item; `forceDarkAllowed` is on `LaunchTheme` only).
      Files: `android/app/src/main/res/values/colors.xml`,
      `android/app/src/main/res/values-night/colors.xml` (new),
      `android/app/src/main/res/{values,values-night,values-v31,values-night-v31}/styles.xml`
      Verify: item 13's test; plus `flutter build apk --debug --dart-define-from-file=.env.classes-service.json`
      completes (resource references resolve).

- [ ] 12. Move the splash dark color to `#151210` and regenerate.
      Edit both `color_dark` keys (`flutter_native_splash.yaml:24` and `:38`), leave `color`
      `#FFFFFF`, then run the generator and commit the regenerated artifacts — including iOS, where
      `LaunchBackground.imageset/darkbackground.png` is the dark-appearance pixel (its `Contents.json`
      already declares a `luminosity: dark` variant).
      Files: `flutter_native_splash.yaml`,
      `android/app/src/main/res/drawable-night*/background.png`,
      `android/app/src/main/res/values-night-v31/styles.xml`,
      `ios/Runner/Assets.xcassets/LaunchBackground.imageset/darkbackground.png`
      Verify: `dart run flutter_native_splash:create` exits 0 and
      `git -C . status --short` shows only the expected regenerated files.

- [ ] 13. Add the native-config test from design.md "Testability", asserting per `<style
      name="NormalTheme">` block (not per file, so `LaunchTheme`'s copy cannot satisfy it), the two
      `window_background` values, the absence of `UIUserInterfaceStyle` in `ios/Runner/Info.plist`
      (verified absent today), the 1×1 `drawable-night/background.png` pixel and
      `values-night-v31`'s `windowSplashScreenBackground`.
      Files: `test/platform/native_theme_config_test.dart` (new)
      Verify: `flutter test test/platform/native_theme_config_test.dart` — green; reverting any one
      edit from items 11-12 makes exactly one assertion fail.

## Phase 3 — Preference, wiring, and the Settings UI (FEAT-003)

- [ ] 14. Move the preference to `SharedPreferences` and reshape `ThemeManager`'s API.
      Add `loadFromPrefs({budget})` with the 300 ms `Timer`-owned window (late result sets
      `hasStoredPreference` but neither assigns `_preference` nor notifies), `migrateFromSecureStorage()`
      (secure read → prefs write → **conditional** secure delete, unbounded), `hasStoredPreference`,
      and the single `parsePreference` entry point; remove `loadPersistedPreference()`; retarget the
      three stale doc comments at `:8-10`, `:50-51`, `:120-121`. Add `delete(String)` to
      `SecureStorageService` (it has only `write`/`read`/`clearAll`; `clearAll` would wipe auth
      tokens).
      Files: `lib/core/theme/theme_manager.dart`, `lib/core/services/secure_storage_service.dart`
      Verify: `flutter test test/core/theme/theme_manager_test.dart test/core/theme/theme_preference_persistence_property_test.dart`
      — green after moving the five `loadPersistedPreference` call sites
      (`theme_manager_test.dart:306,317,326,343`, `theme_preference_persistence_property_test.dart:45`)
      to `loadFromPrefs` with `SharedPreferences.setMockInitialValues`, plus one retained case that
      seeds `fake_secure_storage_channel.dart` and drives `migrateFromSecureStorage()`.

- [ ] 15. Wire `main.dart`: top-level `themeManager`, step 4b, and the one-shot migration.
      Promote the `_SpiritualAppState` field (`:405`) to a top-level `final themeManager =
      ThemeManager();`; insert step 4b (seed `onSystemBrightnessChanged` from `platformBrightness`,
      then `await _safe('ThemePreference', () => themeManager.loadFromPrefs())`, no caller-side
      `.timeout`) between steps 2 and 5; make step 6 (`:350-356`) call the imported
      `overlayStyleFor(themeManager.resolvedBrightness)`; delete the unawaited
      `loadPersistedPreference()` at `:425` and add the `hasStoredPreference`-guarded post-frame
      `migrateFromSecureStorage()`.
      Files: `lib/main.dart`
      Verify: `flutter test test/core/theme test/widget_test.dart` — the theme suites stay green and
      `widget_test.dart` still fails only on its pre-existing counter assertion (item 1 baseline);
      `flutter run -d emulator-5554 --debug --dart-define-from-file=.env.classes-service.json` reaches
      first frame with a `[startup] ThemePreference` trace line.

- [ ] 16. Add the ten localization keys and repair the translation gates.
      Append the nine `appearance`/`theme_*` keys plus the missing `onb_slide1_subtitle` to both
      locales, strip the UTF-8 BOM from `en.json` (confirmed present: `ef bb bf`; `te.json` has none),
      and make the five `hi.json` deletions in `test_translations.sh` (lines 23-28, 48-53, 59, 63 and
      the line-65 condition).
      Files: `assets/translations/en.json`, `assets/translations/te.json`, `test_translations.sh`
      Verify: `node verify_translations.js` exits 0 (today it dies on the BOM; with the BOM stripped
      alone it still exits 1 at 803 vs 802 keys — both edits are required).

- [ ] 17. Build `ThemeSettingsPage`, route it, and link it from Profile.
      Three option rows modelled on `language_selection_screen.dart`'s selection cards inside a
      `ListenableBuilder(listenable: themeManager, …)`, `AppBar(title: Text(context.tr('theme_mode')))`,
      trailing `Icons.check_circle` in `colors.accentText` on the selected row,
      `Semantics(button: true, selected: …)`, and the System-option explainer in `onSurfaceMuted`.
      Add `GoRoute(path: '/settings/theme', …)` beside the three existing `/settings/*` routes
      (`router.dart:354,358,362`) and a fourth `_MenuItem` directly above `Change Language`
      (`profile_screen.dart:339`).
      Files: `lib/features/settings/theme_settings_page.dart` (new), `lib/core/router.dart`,
      `lib/features/profile/profile_screen.dart`
      Verify: `flutter test test/features/settings/theme_settings_page_test.dart` (new) — asserts
      three options with the current one marked, the app-bar title key, and that tapping an option
      calls `setPreference` and repaints the page's own colors in the same pump.

## Phase 4 — The shared layer that produced the defect (FEAT-004)

- [ ] 18. Reimplement the four theme-helper files as pure token lookups and add the three parchment
      helpers. Same function names (~200 call sites keep compiling); delete their 18 brightness
      branches.
      Files: `lib/core/theme/content_screens_theme_helpers.dart`,
      `lib/features/auth/auth_theme_helpers.dart`, `lib/features/profile/profile_theme_helpers.dart`,
      `lib/features/chat/theme/chat_theme.dart`
      Verify: `flutter test test/chat test/features/auth test/features/profile` — green;
      `grep -c 'Theme.of(context).brightness'` in those four files returns 0.

- [ ] 19. Add `dimmedInDark` and `mediaScrim` to `app_image.dart`, and convert `icon_registry`'s
      resolver to `resolveIconColorFrom(AppColorTokens, bool?)` keeping the `selected == null → null`
      fall-through, with `resolveIconColor(Brightness, bool?)` retained as a delegating adapter and
      the `:294-295` call site switched to the token form.
      Files: `lib/core/widgets/app_image.dart`, `lib/core/icons/icon_registry.dart`
      Verify: `flutter test test/core/icons test/core/widgets/app_image_test.dart` — green, plus new
      cases that `dimmedInDark` inserts a `ColorFiltered` with the artwork multiplier by default, the
      photo multiplier under `photo: true`, and nothing in light.

- [ ] 20. Tokenize the shared chrome and delete the overlay override.
      `main_scaffold.dart`: the two app-bar discs → `parchment`/`parchmentBorder` with explicit
      `color: …onParchment` on both `AppIcon`s (dropping their `const`), badge → `badge`/`onBadge`,
      the two nav-bar `Container`s (`:368`, `:380`) → `surfaceElevated`, and the
      `AppBar.systemOverlayStyle` at `:220-223` **deleted outright**. Then `offline_banner.dart` →
      `inverseSurface`/`onInverseSurface` + `accentFill`/`onAccent` Retry chip (not a `warning` bar),
      `login_gate.dart`, and `spiritual_background.dart`'s whole-screen `AppTheme.cream` sheet (which
      has zero raw literals and so is invisible to a literals-only scan).
      Files: `lib/core/widgets/main_scaffold.dart`, `lib/core/widgets/offline_banner.dart`,
      `lib/core/widgets/login_gate.dart`, `lib/core/widgets/spiritual_background.dart`
      Verify: `flutter test test/core/widgets/main_scaffold_test.dart` — green, extended with a case
      asserting the `AppBar` carries no `systemOverlayStyle` and the discs' icons resolve to
      `onParchment`.

- [ ] 21. Make `YouTubePlaylistSection` dual-palette and seal its sealed host properly.
      Add `fixedPalette = false` to `PlaylistConfig`, map all 17 accent uses to role tokens on the
      `false` path per the 15-row table (including the 0.10 tint cap, `mediaControlPlate`/
      `onMediaControl` play disc, `shadowColor`, `thumbnailPlaceholderBase`, `scrim` vignette and the
      line-level `token-exempt` suppression on the YouTube brand badge), delete the file's three
      helpers and both brightness branches, and pass `fixedPalette: true` at the one sealed call site
      `kalpataru_page.dart:1941` — its only edit, so the seal holds. Add the same
      "intentional fixed-palette exception" comment block to `chakra_detail_page.dart` (the seventh
      sealed screen; the other six already carry it).
      Files: `lib/features/home/widgets/youtube_playlist_section.dart`,
      `lib/features/kalpataru/kalpataru_page.dart`, `lib/features/chakras/chakra_detail_page.dart`
      Verify: `flutter test test/features/home/widgets/youtube_playlist_section_test.dart` (new) and
      `test/features/kalpataru/kalpataru_page_test.dart` — the widget yields role tokens under
      `fixedPalette: false` in both themes and today's literals under `true`, and slide 7 renders
      identically in both themes.

- [ ] 22. Tokenize `home_page.dart` — the primary defect site — row by row from the design's
      30-row table. Every one of the six `AppTheme.tagBg` sites gets its stated destination, the two
      local helpers at `:46-49` are deleted, the quote wash/gradient lose their dark branch, the 36px
      quote glyph goes to full-alpha `accentText`, the quick-action artwork gets `dimmedInDark`, the
      days-left chip drops to the 0.10 tint cap, and `_parseColor` gains the 6-hex-digit validation.
      Files: `lib/features/home/home_page.dart`
      Verify: `flutter test test/features/home/home_page_test.dart` — extended with the pumped-twice
      regression cases that read the *rendered* pair (`_buildInfoCard`, `_buildOurValues`,
      `_QuoteRotatorWidget`, quick-action label and disc) and assert the live `contrastRatio()`
      clears its floor in both themes. These are the tests that would have caught the field report.

- [ ] 23. Tokenize `profile_screen.dart`: cream scaffold, `tagBg` avatar ring, `cardSurface` cards,
      the three stat-chip literals at `:299,308,311` (including the teal `valueColor` → `success`
      row that is on the light allowlist), and the logout row's `Colors.red` → `error`.
      Files: `lib/features/profile/profile_screen.dart`
      Verify: `flutter test test/features/profile/profile_screen_test.dart` — green with its literal
      expectations replaced by token expectations.

## Phase 5 — Scan tooling and the mechanical migration (FEAT-005, FEAT-006)

- [ ] 24. Lift `_balancedSpans`/`_Span` out of `a11y_scan.dart` into `tool/audit/source_spans.dart`
      as public `balancedSpans`/`Span`, with `a11y_scan.dart` importing them. Pure move.
      Files: `tool/audit/source_spans.dart` (new), `tool/audit/a11y_scan.dart`
      Verify: `flutter test test/tool/audit/a11y_scan_test.dart` — unchanged and green, which is the
      proof the move changed no behavior.

- [ ] 25. Write `theme_token_scan.dart` with rules 1-6, the `// token-exempt:` line suppression
      parser, the file allowlist and `renderThemeTokenReport`, following `a11y_scan.dart`'s shape
      (pure `scanThemeTokens(String)` → hits with 1-indexed lines, plus a `main()` that walks
      `lib/**/*.dart`). Unit-test every rule on inline fixtures, including **both** of rule 4's forms
      and rule 6's two clauses with and without the fixed-palette argument. Do **not** add the live
      zero-hit assertion yet — it cannot pass until item 27.
      Files: `tool/audit/theme_token_scan.dart` (new),
      `test/tool/audit/theme_token_scan_test.dart` (new)
      Verify: `flutter test test/tool/audit/theme_token_scan_test.dart` — green; running
      `dart run tool/audit/theme_token_scan.dart` prints a report whose remaining hits are exactly
      the files items 26-27 still have to migrate.

- [ ] 26. Migration batch A — every remaining migrating file with ≥16 literals, same mechanical
      substitution in each (fills → `surface`/`surfaceElevated`/`parchment`, text → `onSurface`/
      `onSurfaceMuted`/`onParchment*`, accents → `accentFill`/`accentText`/`primary` by role, status
      → `success`/`warning`/`error`, borders → `outline`/`divider`, snackbars drop
      `backgroundColor: Colors.orange` and carry severity in a leading `warning` icon). Player chrome
      inside `day_video_screen.dart` keeps its fullscreen literals under line-level
      `token-exempt` suppressions. `onboarding_screen.dart` additionally gets the capture-in-`initState`
      / replay-in-`dispose()` overlay-style treatment and loses its hand-built `SystemUiOverlayStyle`.
      Files: `lib/features/learnings/day_video_screen.dart`,
      `lib/features/settings/ringtone_settings_page.dart`,
      `lib/features/notifications/notifications_page.dart`,
      `lib/features/meditation/meditation_timer_page.dart`,
      `lib/features/meditation/meditation_history_page.dart`,
      `lib/features/onboarding/onboarding_screen.dart`,
      `lib/features/guruji_connect/guruji_connect_page.dart`,
      `lib/features/meditation/meditation_journey_page.dart`,
      `lib/features/reminders/reminders_screen.dart`,
      `lib/features/learnings/class_days_list_screen.dart`,
      `lib/features/settings/wallpaper_settings_page.dart`,
      `lib/features/learnings/learnings_page.dart`
      Verify: `flutter test test/features/settings test/features/reminders` and a new
      `test/features/onboarding/onboarding_screen_test.dart` (both themes, token colors, overlay
      style restored after `dispose()`) — green; `dart run tool/audit/theme_token_scan.dart` shows
      zero hits in all twelve files.

- [ ] 27. Migration batch B — the remaining ~33 files (≤14 literals each) plus every file that has
      only fixed-light `AppTheme.*` references, swept until the scan is clean. Then turn on the live
      zero-hit assertion and the suppression-count assertion.
      Files: `lib/features/profile/profile_edit_screen.dart`, `lib/features/events/events_page.dart`,
      `lib/features/auth/{all_permissions_screen,notification_permission_screen,permission_screen,login_screen,enhanced_profile_setup_screen,profile_setup_screen}.dart`,
      `lib/features/songs/all_songs_page.dart`,
      `lib/features/meditation/meditation_sessions_page.dart`,
      `lib/features/reminders/{reminder_form_screen.dart,widgets/preset_reminder_card.dart}`,
      `lib/features/notifications/notification_detail_screen.dart`,
      `lib/features/language/language_selection_screen.dart`,
      `lib/features/audio/playlist_screen.dart`,
      `lib/features/profile/{profiles_list_screen,profile_selection_screen}.dart`,
      `lib/features/chat/{screens/group_create_screen,screens/chat_screen,screens/blocked_users_screen,widgets/chat_error_view}.dart`,
      `lib/features/benefits/benefits_page.dart`, `lib/features/auth/msg91_otp_service.dart`,
      `lib/core/widgets/{mini_audio_player,auth_guard,shimmer_loading,permission_screen,otp_input_widget,state/data_state_view,state/success_feedback}.dart`,
      `lib/core/utils/{permission_checker,audio_navigation}.dart`, `lib/core/router.dart`,
      `lib/features/learnings/widgets/secure_screen_wrapper.dart`,
      `test/tool/audit/theme_token_scan_test.dart`
      Verify: `flutter test test/tool/audit/theme_token_scan_test.dart` — the live scan of `lib/`
      returns **zero** non-allowlisted, non-suppressed hits across rules 1-6, and the suppression
      count matches the committed expected number. This is the gate that closes the defect class.

- [ ] 28. Add the sealed-screen invariance assertions to the four existing sealed-screen test files
      (same painted colors under `themeManager.light` and `themeManager.dark`), with
      `kalpataru_page_test.dart`'s stated against `fixedPalette: true` plus a narrower case asserting
      that argument is actually passed at `:1941`.
      Files: `test/features/chakras/chakra_landing_page_test.dart`,
      `test/features/kalpataru/kalpataru_page_test.dart`,
      `test/features/kundalini_science/kundalini_science_page_test.dart`,
      `test/features/guru_journey/guru_journey_page_test.dart`
      Verify: `flutter test test/features/chakras test/features/kalpataru test/features/kundalini_science test/features/guru_journey`
      — green.

- [ ] 29. Run the whole static gate set and reconcile against item 1's baselines.
      Verify, in this order: (a) `flutter analyze` — no new issue in any touched file versus
      `analyze-baseline.txt`; (b) `flutter test` — the only failures are the two baseline ones;
      (c) `node verify_translations.js` — exit 0; (d) `./test_translations.sh` **last**, because its
      lines 82-85 run `flutter clean` + `flutter pub get` and mutate the build. If (d) is skipped,
      say so explicitly rather than claiming it passed.
      Files: none (gate only)
      Verify: all four outcomes recorded in the FEAT `findings` field.

## Phase 6 — Runtime verification on real devices (FEAT-007)

Nothing in this phase may be substituted with a reading of the code. The field report came from real
devices; every symptom below is checked on a running app.

- [ ] 30. Verify the six combinations on the Android emulator, then on an iOS simulator.
      Launch with `flutter run -d emulator-5554 --debug --dart-define-from-file=.env.classes-service.json`
      (and `xcrun simctl boot "iPhone 17 Pro"` + `flutter run -d <id> …` for iOS). Toggle the OS with
      `adb shell "cmd uimode night yes|no"` and `xcrun simctl ui booted appearance dark|light`, and
      the in-app preference under Profile → Appearance. Check each of {OS light, OS dark} ×
      {System, Light, Dark} on Home (quote card, quick actions, Our Vision, Our Mission, Our Values),
      Profile, Settings → Appearance, Reminders, All Songs, one video screen and Onboarding.
      Capture `adb exec-out screencap -p` / `xcrun simctl io booted screenshot` at the same scroll
      position **after the app settles** and prove 1≡3≡4 and 2≡5≡6.
      Files: screenshots under `.agents/tasks/dark-theme-overhaul/`
      Verify: all six combinations match the expected column of the design's table; parity pairs are
      pixel-identical away from the launch frame.

- [ ] 31. Verify the items that are only observable at runtime — each one a reported symptom or a
      behavior no widget test can prove. **Needs runtime verification during implementation; do not
      mark any of these from code reading:**
      * the Our Vision / Our Mission / Our Values body text and the quote card are legible in dark
        (the reported defect) on a real dark device, not just in the contrast table;
      * the four quick-action discs no longer read as bright white rings in dark (the three
        no-alpha PNGs are dimmed by `mediaDimArtwork`);
      * status-bar and navigation-bar icons are correct on a `MainScaffold` screen in both OS modes
        and all three preferences (the `main_scaffold.dart:220` regression), and are restored
        correctly after popping Now Playing and Onboarding;
      * the preference survives a cold start (`adb shell am force-stop` then relaunch; `simctl
        terminate`/`launch`);
      * flipping the OS theme changes nothing under in-app Light/Dark, and repaints within one frame
        under System;
      * no light flash on launch in combination 6 (OS dark + in-app Dark);
      * "smooth on Android and iOS": scrolling Home and the video screens shows no jank introduced by
        the `ColorFiltered` dimming wrappers;
      * the seven sealed screens render exactly as on `main` in combinations 1 and 6, Kalpataru
        slide 7 called out by name.
      Files: `.agents/tasks/dark-theme-overhaul/runtime-verification.md` (new — one line per item
      with the observed result and the screenshot name)
      Verify: every bullet recorded as observed-pass, or recorded as a defect with a follow-up item.
      A bullet left unobserved blocks the feature; it is not evidence of absence.

- [ ] 32. Release-shaped sanity check: `flutter build apk --release --dart-define-from-file=.env.classes-service.json`
      then `adb install -r build/app/outputs/flutter-apk/app-release.apk`, and re-check combinations
      2 and 6 on the installed release build (the field report came from a release APK, where tree
      shaking and `--release` asset handling differ from `--debug`).
      Files: none
      Verify: the release APK builds, installs, and shows the dark palette with legible
      vision/mission/values text under OS dark.

---

## Known gaps and assumptions

* **Design gate wording vs. reality.** The design states `flutter analyze` is "clean" and
  `flutter test` is "green". Neither is true at baseline; items 1 and 29 replace both with
  baseline-delta gates. Flagged rather than silently reinterpreted.
* **`.env.local.json` → `.env.classes-service.json`** for device runs, for the reason in the
  decisions section. If the production API is unreachable during verification, fall back to
  `.env.local.json` and state in `runtime-verification.md` that the content-bearing cards were
  checked with placeholder/empty data, which weakens items 30-31 and must be said rather than
  glossed.
* **`./test_translations.sh` mutates the build** (`flutter clean`), so it runs last in item 29 and
  never between two code items.
* **Splash regeneration touches generated binary assets** in both `android/` and `ios/`; item 12
  expects them in the diff. Do not hand-edit the PNGs.
* **Two approver-gated scope decisions** carried from the design: removing `flex_color_scheme` and
  deleting `AppTheme.lightTheme` (both revert parts of approved task 19/Requirement 6.5), and the
  seventh sealed screen `chakra_detail_page.dart`. The plan implements the design's choice; if an
  approver declines, the design names the fallback for each and nothing else depends on it.
