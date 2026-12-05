# Standard Material icons for meditation timer controls

Replaces the five custom PNG icon buttons on the meditation timer (`play-icon.png`, `pause-icon.png`, `stop-icon.png`, `timer-icon.png`, `stats-icon.png`) with standard Material icons rendered inside themed circle buttons, matching the saffron/white styling used by the Sivoham audio player controls. The bottom control bar's layout, positioning, and sizing logic are untouched — only the button widgets inside it changed. The orphaned image assets and the now-unused `_buildImgBtn` helper were removed. **Watch for:** the main play/pause button uses inverted colors (saffron circle, white icon) versus the audio player's now-playing screen (white circle, saffron icon) — a minor stylistic divergence, not a functional issue (confirmed).

**Verdict**: APPROVED

## High-level view

The change is a pure icon-swap: five `Image.asset` calls become `Icon` widgets drawn inside a single shared `_buildRoundBtn` helper, with the same callbacks wired to the same buttons. No new widget tree structure, no new state, no new routes.

Layout was already correct before this change — the footer is a `Positioned` panel pinned to `bottom: 0`, wrapped in `SafeArea(top: false)`, with button and icon sizes derived from `MediaQuery` screen width rather than fixed pixels, and padding that shrinks on short screens. This diff doesn't touch any of that, so the "pinned to bottom, no overlap, responsive" requirement was already satisfied and remains satisfied.

Icon-to-action mapping is unchanged: play/pause toggles `_startTimer`/`_pauseTimer`, the secondary button still routes to `_stopTimer` or `_resetTimer` depending on run state, the timer icon still opens the duration picker, and the chart icon still navigates to `/meditation/history`. Styling borrows the saffron/white circle-with-shadow language from the audio player, though the color assignment is inverted on the main button relative to `now_playing_screen.dart`.

Cleanup was thorough: the asset files are deleted, the dead helper that rendered them is removed, and a repo-wide grep confirms no remaining references. `pubspec.yaml` declares the whole `assets/images/icons/` directory rather than individual files, so no pubspec edit was needed, and that's correctly left alone.

The verification evidence substitutes `flutter analyze` plus a manual callback trace for a full build, because the environment has no attached device and ran out of disk space attempting a release-mode APK build. That gap is disclosed rather than hidden.

<details>
<summary>Issues (2)</summary>

1. **Play/pause button color inversion vs. audio player** — the meditation timer's main button is a saffron-filled circle with a white icon, the inverse of `now_playing_screen.dart`'s white-filled circle with a saffron icon. Secondary buttons (stop, timer, history) do match the reference pairing. Cosmetic only; worth a decision on whether exact parity with the audio player is wanted, otherwise no action needed.
2. **No visual/on-device confirmation** — verification relied on `flutter analyze` and a manual callback trace, not a running build or screenshot, because the environment ran out of disk space during `flutter build apk --debug`. Pre-existing environment limitation, not introduced by this diff; do a quick visual check on a device or emulator when one is available, before or shortly after shipping.

</details>

<details><summary>Details</summary>

### Icon swap and shared button helper

The five `_buildImgBtn(iconPath, ...)` call sites become `_buildRoundBtn(icon, ...)` calls. `_buildRoundBtn` already existed (used elsewhere for dialog buttons); the diff adds an optional `size` parameter so it can serve both the large play/pause button and the smaller secondary buttons, and changes the icon size from a fixed `24` to `size * 0.46` so the icon scales with the circle instead of looking undersized on the larger button.

### Style match against the audio player

`now_playing_screen.dart`'s play/pause button is a white circle with a saffron `Icons.play_arrow_rounded`/`Icons.pause_rounded` icon and a drop shadow; `mini_audio_player.dart`'s is a smaller translucent-white circle with a white icon, same icon set. The new `_buildRoundBtn` matches the icon set and the circle-with-shadow shape across both reference screens, but inverts the fill/icon colors on the main button (saffron fill, white icon) — see issue 1.

### Dead code and asset cleanup

A repo-wide grep for `play-icon.png`, `pause-icon.png`, `stop-icon.png`, `timer-icon.png`, `stats-icon.png` turns up nothing outside this diff (the only remaining `play-icon`/`pause-icon` hits are unrelated DOM element IDs inside `hls_video_player.dart`'s embedded HTML/JS). `pubspec.yaml` declares the icons directory as a whole rather than individual files, so no pubspec edit was needed. The pre-existing unused members flagged by `flutter analyze` (`_presets`, `_buildGlassButton`, `_buildControlButton`, `_buildInfoCard`) were checked against the pre-change file and confirmed to already exist there, unrelated to this diff.

Diff is isolated to `lib/features/meditation/meditation_timer_page.dart` and the five deleted icon assets. The working tree's other pending changes (`pubspec.lock`, `Guruji_Meditation.PNG` resize, stray `Guruji_Meditation1.PNG`) predate this task and are correctly excluded from it.

</details>

---

<details>
<summary>File map</summary>

- `lib/features/meditation/meditation_timer_page.dart` — replaced `_buildImgBtn` PNG-icon calls with `_buildRoundBtn` Material-icon calls across both the timer view and home view button rows; removed the now-unused `_buildImgBtn` helper; extended `_buildRoundBtn` with a `size` parameter and proportional icon sizing.
- `assets/images/icons/play-icon.png`, `pause-icon.png`, `stop-icon.png`, `timer-icon.png`, `stats-icon.png` — deleted, no longer referenced anywhere in `lib/`.
- `.agents/tasks/meditation-timer-buttons/verification.md` — added, documents the coder's verification process.

Full diff: `git -C "/Users/srinath/SKS Techlabs/SKS-mobile-V2" diff 0c145de..d17e6d5 -- lib/features/meditation/meditation_timer_page.dart assets/images/icons/`

</details>
