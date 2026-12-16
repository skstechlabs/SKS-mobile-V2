# Meditation timer — audio cues, interruption handling and lifecycle continuity

Worktree: `/Users/srinath/SKS Techlabs/SKS-mobile-V2/.worktrees/meditation-fixes`
Branch: `meditation-fixes` (at `f2cf2f4`)
All paths below are relative to that worktree.

**Revision 3** — addresses all 21 findings of `design-review.json` (verdict `CHANGES_REQUESTED`).
Responses to each finding are in section 17. Changes of substance since revision 2:

- `ensurePrepared()` is reordered so the audio session and the cues are loaded before any snapshot
  restore can fire a cue, and a missed cue load is always retried (finding 1).
- An interruption **end** is always treated as resumable; `permanentAudioLoss` is now reserved for
  Android's begin-edge `AUDIOFOCUS_LOSS` and auto-resumes when the app is next foregrounded
  (finding 2). This is the fix that makes "the call rang out on iOS" actually recover.
- **The terminal Save/Discard dialog stays in the timer page.** `MainScaffold` is no longer touched;
  FR16 ("prompt on any tab") is deferred to a follow-up (finding 19), and the dialog is presented by
  one idempotent `_maybeShowDecision()` pull guarded by `ModalRoute.isCurrent` (finding 3).
- Cue players are never disposed; `releaseIfIdle()` only stops playback (finding 4).
- `_finish` keeps the silent keep-alive running underneath the end cue (finding 8), the wakelock goes
  back to page scope (finding 11), and `becomingNoisy` stops cues in any phase (finding 9).
- Global `setActive(false)` is suppressed while the bhajan player is playing (finding 10).
- A locked-phone interruption that outlasts 15 minutes ends the session at the elapsed it had
  instead of resuming it (finding 13).

---

## 1. Summary

The Daily Sadhana "Start Meditation" screen (`lib/features/meditation/meditation_timer_page.dart`)
keeps its entire session state — timer, two `AudioPlayer`s, audio-session focus, wakelock — inside a
`StatefulWidget`'s `State`. Elapsed time is a `Timer.periodic` tick counter, the cue assets are
hardcoded to the legacy language-neutral files, audio interruptions are handled on the "begin" edge
only, and the Save/Discard dialog is barrier-dismissible. The result is the seven defects the user
reported plus a further twenty-four found by audit (section 3).

This work replaces the ad-hoc state with an explicit, process-singleton session controller that owns
a wall-clock elapsed model, a five-state machine with an interruption-aware pause reason, a
language-resolved cue player, and a durable session snapshot. The timer page becomes a view over that
controller: it no longer owns the session, so navigating away leaves it running, but it remains the
only widget that presents the Save/Discard dialog. No new package dependencies, no change to
`main_scaffold.dart`, and no change to the app's other audio features.

---

## 2. Requirements

### 2.1 Functional requirements

**FR1 — Language-resolved start cue.** When the user taps Start on a fresh session, the app plays the
start cue for the currently selected app language: English → `Meditation_start_english.mp3`,
Telugu → `Meditation_start_telugu.mp3`. Any other language code resolves to English.

**FR2 — Language-resolved end cue.** The matching end cue (`Meditation_end_english.mp3` /
`Meditation_end_telugu.mp3`) plays when the countdown reaches zero **and** when the user ends the
session manually, under the same language resolution.

**FR3 — Single language source.** The language is read from
`LocalizationService().currentLocale.languageCode`, the same source the rest of the app uses. No
second notion of language is introduced. The `languageCode → cue-language` map is defined once and
shared with `ImagePreloaderService.preloadMeditationSounds()`
(`lib/core/services/image_preloader_service.dart:199`), which today keeps a private duplicate of it.
A language changed in Settings takes effect on the next session without an app restart (section 5.2).

**FR4 — Answered call pauses the session.** When the OS takes the audio session for a phone or VoIP
call that the user answers, the timer and any playing cue pause. Elapsed time stops accumulating for
the duration of the call. The user can resume and continue from the exact elapsed point.

**FR5 — Unanswered call does not strand the session.** When a call rings and is declined or ignored,
the session resumes automatically once the OS signals that the interruption has ended — whether or
not the OS attaches a resume hint — or, on iOS where that signal can be withheld while the app is
suspended, at the latest when the app returns to the foreground. No stuck pause. The one bounded
exception is section 6.6: an interruption pause longer than 15 minutes ends the session rather than
resuming it.

**FR6 — Permanent audio loss leaves a recoverable pause.** When another app takes audio focus
permanently (Android `AUDIOFOCUS_LOSS`), the session pauses. It resumes when the user returns to the
app or taps Resume. It is never silently abandoned and never stuck.

**FR7 — Transient ducking does not pause.** A notification chime or other duckable sound neither
pauses the timer nor pauses a playing cue.

**FR8 — Lock-screen continuity.** With the phone locked, the timer keeps advancing and audio cues
keep playing. A countdown session fires its end cue at the scheduled moment. Elapsed time is correct
after any lock/unlock cycle, regardless of how long the screen was off, and regardless of whether the
timer page is still mounted.

**FR9 — Elapsed time is wall-clock derived.** Elapsed is computed from a recorded start instant minus
accumulated paused spans, never from a count of timer ticks.

**FR10 — Session survives navigation.** Navigating away from the timer page (bottom-nav tap, back
button, deep link) does not destroy a running session. Returning to the page shows it still running
with correct elapsed time.

**FR11 — Terminal dialog is modal.** The Save/Discard dialog closes only via its Save or Discard
button. Tapping the scrim and pressing the Android system back button do not dismiss it. The same
holds for the guest Skip/Login variant and the journal dialog.

**FR12 — No session is silently lost.** A completed session that has not yet been saved or discarded
survives a process restart and is re-offered the next time the user opens the timer page (within the
48 h cap of section 8). A save that fails against the server leaves the session pending rather than
dropping it, so the user can retry or deliberately discard.

**FR13 — Session end is idempotent.** Timer completion, a manual End tap, and a double-tap of either
produce exactly one terminal dialog and at most one saved session.

**FR14 — Cue playback does not block the UI.** The end cue plays concurrently with the terminal
dialog; the user never waits for audio before being asked to save.

**FR15 — Headphone disconnect.** Unplugging headphones / disconnecting Bluetooth stops any cue that
is mid-playback, in any phase, so it is not blasted through the loudspeaker. It does not pause the
session and does not stop the silent keep-alive.

### 2.2 Non-functional requirements

**NFR1** — Both Android and iOS, with platform differences resolved explicitly rather than assumed.
**NFR2** — No new package dependencies. `workmanager` stays disabled.
**NFR3** — The existing bhajan / guided-meditation players (`EnhancedAudioPlayerService`,
`MyAudioHandler`, `AudioBootstrap`) must not regress. This covers both the process-wide
`AudioSession` *configuration* this feature installs and its `setActive(false)` *deactivations*
(section 6.4).
**NFR4** — Start-cue latency under ~100 ms from tap when the cues are loaded; the timer must never
wait on audio, even when they are not (section 6.7).
**NFR5** — The session state machine must be unit-testable without platform channels.

### 2.3 Acceptance criteria

1. With the app language set to English, tapping Start plays `Meditation_start_english.mp3`;
   completing or ending the session plays `Meditation_end_english.mp3`.
2. With the app language set to Telugu, the same two actions play the `_telugu` files. Changing the
   language in Settings and returning to the timer page switches the cues without an app restart.
3. Cue resolution walks the four-tier chain of section 5.2 — bundled language asset → preloaded
   remote copy → bundled English asset → legacy asset — and the session always starts with a running
   timer even when every tier fails. Tiers 1, 3 and 4 are observable by which file is heard; tier 2
   is not externally distinguishable from tier 1 and is asserted by unit test only.
4. Start a 10-minute countdown, answer an incoming call after 1 minute, talk for 2 minutes, hang up:
   the timer shows 09:00 remaining throughout the call and resumes from 09:00.
5. Start a session, let an incoming call ring out without answering: on **Android** the timer is
   running again within 2 s of the ringing stopping. On **iOS** it is running again within 2 s of the
   ringing stopping if iOS delivers the interruption-ended notification, and otherwise immediately on
   the next app foreground — including the case where iOS attaches no `shouldResume` option. With the
   phone **locked** throughout, iOS may withhold that notification for the whole locked period; the
   session then resumes on unlock if less than 15 minutes have passed, and otherwise is presented as
   a finished session with the elapsed it had when the call arrived (section 6.6). In no case does it
   stay paused with no way forward.
6. Start a session, trigger a notification chime: the timer does not pause and the chime is audible
   over the meditation audio.
7. Start a 5-minute countdown with the timer page on screen, lock the phone immediately, wait 5
   minutes: the end cue is audible while the phone is locked; unlocking shows the Save/Discard dialog
   with a 05:00 duration.
8. Start an open-ended session, lock the phone for 10 minutes, unlock: elapsed reads 10:0x, not a
   smaller value.
9. Start a session, tap a different bottom-nav tab, wait 30 seconds, return to the timer page: the
   session is still running and elapsed includes those 30 seconds.
10. With the Save/Discard dialog open, tap the scrim: the dialog stays open. Press Android back: the
    dialog stays open. Tap Discard: it closes and no session is recorded.
11. Double-tap Start: exactly one start cue plays and elapsed starts from zero once.
12. Double-tap End: exactly one terminal dialog appears.
13. Pause a session, then tap the Stop/square control: the terminal dialog appears (today the session
    is silently discarded).
14. Kill the app while the Save/Discard dialog is open, relaunch, open the timer page: the dialog is
    re-offered with the same duration.
15. Kill the app mid-session, relaunch, open the timer page: a countdown whose target had already
    passed is offered as a completed session with the scheduled duration; otherwise the session is
    restored paused with the elapsed it had when the process died — never with the time the app spent
    dead added on.
16. Complete a 10-minute session and answer the dialog: the timer view still shows 10:00 preloaded
    for the next session (D28). Tapping the square control from that state returns to the idle home
    view with the presets and the history button (finding 12).
17. Tap End three seconds after Start: the session is discarded silently with no dialog and no end
    cue, and the start cue stops (section 6.2, finding 18). Tap End sixty seconds after Start: the
    start cue stops and only the end cue is heard.
18. With the network off, complete a session and tap Save: the UI reports that saving failed, the
    session stays pending, and re-opening the dialog and tapping Save with the network back on
    records it in meditation history.
19. Leave the timer page while the end cue is playing and the dialog is answered: audio stops within
    one second of the session returning to idle; nothing keeps playing in the background.
20. Start a session while a bhajan is playing: the bhajan pauses. End the session and press play on
    the mini player: the bhajan plays. Start a session, resume the bhajan from the mini player, then
    let the countdown end: the bhajan keeps playing (finding 10).
21. `flutter analyze` is clean for the touched files, and the new controller's unit tests pass.

### 2.4 Out of scope

- The meditation history / journey / sessions pages beyond reading the sessions this screen records.
- The guided-meditation and bhajan players, except for the no-regression requirement.
- Re-enabling `workmanager`, adding a Flutter foreground-service plugin, or introducing an
  `audio_service` handler for the meditation cues.
- Server-side changes to `/api/meditation/sessions` or `/api/audios`.
- **An offline retry queue for failed saves** (cut in revision 2). A failed upload keeps the session
  in `awaitingDecision` with its snapshot on disk, so nothing is lost, but there is no background
  re-upload and no "will sync later" promise in the UI.
- **A back-confirm sheet** when leaving the page mid-session (cut in revision 2). The session is a
  singleton and survives the navigation, so the prompt protected nothing.
- **Presenting the terminal dialog outside the timer page** (cut in revision 3 — finding 19).
  Revision 2 moved the dialog into `MainScaffold` so a session completing on another tab would prompt
  there. That traded an app-wide widget edit, a root-navigator dialog that can appear over `/login`,
  and a second cross-feature coupling for a nicety no stated requirement asks for. The dialog
  therefore stays in `meditation_timer_page.dart`. The consequences, stated plainly:
  - A session that completes while the user is on another tab, or while the phone is locked with the
    page disposed, is **not** prompted immediately. It sits in `awaitingDecision` with its snapshot on
    disk and is offered the moment the user next opens the timer page, for up to 48 h. Nothing is
    lost; the prompt is late (V14, V24).
  - A guest who taps **Login** is sent to `/login`, which on success calls `context.go('/')`
    (`login_screen.dart:379`) and so destroys the timer page. The pending session stays on disk with
    `uid: null` and is re-offered as the logged-in Save/Discard dialog on the next timer-page entry —
    not on landing at Home. A guest who returns from `/login` **without** logging in is treated
    identically: the same pending session is re-offered, as the guest Skip/Login dialog, on the next
    timer-page entry (V25).
  - "Prompt on any tab" is recorded as a follow-up (FR16 of revision 2, now backlogged). If it is ever
    picked up, the host must be `MainScaffold` with the `ModalRoute.isCurrent` guard of section 9
    item 6, because `showDialog` from `_MainScaffoldState` resolves to the **root** navigator and
    would otherwise draw over `/login`.
- Visual redesign of the timer screen; the existing widgets, tokens and layout stay as they are.
- Removing the file's unrelated dead code (`_presets`, `_PresetSession`, `_buildGlassButton`,
  `_buildControlButton`, `_buildInfoCard`) beyond what the rewiring necessarily deletes.

### 2.5 Assumptions

- **A1** — The user wrote "English" twice in the original request; requirement 2 is Telugu, matching
  the file name `Meditation_start_telugu.mp3` they gave. `LocalizationService.supportedLocales` is
  `[en, te]` (`localization_service.dart:26-29`) and `changeLanguage` coerces anything else to `en`
  (`:90-95`) — but `initialize()` does **not** validate: it assigns
  `_currentLocale = Locale(saved)` straight from `SharedPreferences` (`:58-62`). A stale
  `selected_language` of `hi` or `kn` (the preloader's four-entry map at
  `image_preloader_service.dart:202-207` suggests they were once offered) therefore still reaches
  `currentLocale.languageCode`. The `?? 'english'` default in `meditationCueLanguage()` is load-
  bearing for those users, not belt-and-braces (finding 15).
- **A2** — The OS gives no way to distinguish "the call ended after the user talked" from "the call
  rang out". See section 6.3 for how FR4 and FR5 are reconciled.
- **A3** — Playing a silent asset at volume 0 is an acceptable way to hold the audio session open. It
  is the standard technique for interval and meditation timers on both platforms, and this app does
  ship real audio cues in the same session, so the `audio` background mode is not claimed under false
  pretences. The App Store guideline 2.5.4 exposure is real and is mitigated, not assumed away, in
  section 7.2.

---

## 3. Defect audit

Every defect below was read in the source at the cited line. "Fix" means this design addresses it;
"backlog" means it is recorded and deliberately deferred with a reason.

| # | Defect | Location | Verdict |
|---|--------|----------|---------|
| D1 | Start/end cues hardcoded to the language-neutral legacy assets; no language resolution at all. | `meditation_timer_page.dart:145`, `:149`, `:240` | Fix (FR1–FR3) |
| D2 | The four language cue files are declared nowhere in `pubspec.yaml` — the assets block lists only `Meditation_start.mp3` / `Meditation_end.mp3`. | `pubspec.yaml:241-242` | Fix (section 5) |
| D3 | **The four language cue files do not exist in `assets/audio/` at all.** `ls assets/audio/` shows only the two legacy files. Declaring them in `pubspec.yaml` without the files present fails the build. | `assets/audio/` | Fix via prerequisite P1 (section 16, a hard gate) + the fallback chain in section 5 |
| D4 | `ImagePreloaderService.preloadMeditationSounds()` downloads `meditation_start_$lang.mp3` into `<appDocs>/meditation_sounds/` and nothing ever reads it — a completely dead pipeline. | `image_preloader_service.dart:199-247`, called from `home_page.dart:342` | Fix: it becomes tier 2 of the cue resolution chain |
| D5 | That preloader keeps its own `languageCode → language` map, a second notion of language. | `image_preloader_service.dart:202-207` | Fix (FR3) |
| D6 | Elapsed is a `Timer.periodic` tick counter (`_seconds--` / `_seconds++`), which under-counts whenever the Dart isolate is throttled or suspended — exactly the locked-phone case. | `meditation_timer_page.dart:181-200` | Fix (FR9) |
| D7 | Nothing keeps the process alive while the screen is off, so on iOS the engine suspends and both the timer and the scheduled end cue stop. | whole file | Fix (section 7) |
| D8 | Interruptions are handled on the `begin` edge only; there is no `!event.begin` branch, so after an unanswered call the session is paused forever. | `meditation_timer_page.dart:103-118` | Fix (FR5) |
| D9 | `_pauseTimer()` calls `_releaseAudioSession()`, which on Android calls `abandonAudioFocus()`. The `onAudioFocusChanged` callback is registered *with* the focus request (`audio_session-0.1.25/lib/src/core.dart:252`), so abandoning focus destroys the only channel through which the `gain` event could arrive. Even if D8 were fixed, auto-resume could never fire on Android. | `:276-288` → `:130-137` | Fix (section 6.2) |
| D10 | The begin-edge filter `event.type != duck` treats iOS's `AudioInterruptionType.unknown` (which iOS *always* sends on `began`) and Android's permanent `loss` identically to a transient call, so a permanent focus loss and a call are indistinguishable downstream. | `:107` | Fix (section 6.3) |
| D11 | The controller does not own headphone-unplug policy. `just_audio` subscribes `becomingNoisyEventStream` per player and pauses it (`just_audio-0.9.46/lib/just_audio.dart:304-307`), so cue playback is handled today — but with `handleInterruptions: false` (section 6.1) that per-player behaviour goes away for all three players, including the keep-alive, which must *not* stop on an unplug. | `just_audio.dart:304-307` | Fix (FR15) — one controller-owned subscription that stops the cue players only, in any phase |
| D12 | When the session is **paused**, the square control is wired to `_resetTimer`, not `_stopTimer`, so pause-then-stop silently destroys the session with no save prompt. | `:446` | Fix (section 9) |
| D13 | `_completeTimer()` is invoked from *inside* the `setState` closure of the tick callback and itself calls `setState` and `await showDialog`. Dialog presentation from within a `setState` callback is a re-entrancy hazard. | `:188-194` | Fix (controller owns the tick; the page presents the dialog from a post-frame pull) |
| D14 | Nothing guards against `_completeTimer` and `_stopTimer` both running (timer hits zero while the user is tapping End), which yields two terminal dialogs and potentially two saved sessions. | `:290`, `:325` | Fix (FR13, `ending` phase guard) |
| D15 | `_stopTimer` and `_completeTimer` `await _playEndSound()`, which waits for the cue to complete or 15 s to elapse before the save dialog appears. The end cue is ~22 s of audio, so the screen looks frozen after End. | `:202-230`, `:290-309`, `:325-348` | Fix (FR14) |
| D16 | `_startTimer` is `async` and performs two awaits (`_endPlayer.stop()`, `setAsset`) before setting `_isRunning = true`. Those awaits sit inside `if (_endPlayer.playing)` (`:237-242`), so the `if (_isRunning) return` guard at `:233` does cover the common double tap; the hole opens only when the previous session's end cue is still playing. | `:232-243` | Fix (FR13, phase gate set synchronously regardless) |
| D17 | `_listenForAudioInterruptions()` assigns `_interruptionSub` after an `await`. If the page is disposed during that await, `dispose()` cancels a null field and the subscription leaks for the process lifetime. | `:103-118`, `:88` | Fix (controller is a singleton with a single subscription) |
| D18 | `_activateAudioSession()` is fire-and-forget on *every* start and resume. `audio_session` overwrites a single `onAudioFocusChanged` field rather than stacking callbacks (`audio_session-0.1.25/lib/src/android.dart:16, 74-77`), so nothing leaks; the cost is a redundant platform round-trip per start/resume plus a reset of the plugin's internal `ducked` flag. | `:121-128`, `:263` | Fix (focus acquired once per session) |
| D19 | `_startSoundState` / `_endSoundState` are mutated without `setState`, so a load failure never reaches the UI. | `:146`, `:150`, `:156-157`, `:241` | Fix (controller exposes `cueAvailability`; UI is informational only) |
| D20 | `_soundsLoading` is a `=> false` constant, so the spinner at `:1112` and both `_soundsLoading ? () {}` guards at `:1043` and `:1078` are dead branches. | `:63`, `:1043`, `:1078`, `:1112` | Fix (replaced by the deferred-start-cue mechanism of section 6.7) |
| D21 | The Save/Discard dialog is barrier-dismissible (no `barrierDismissible` argument → defaults to `true`) and has no `PopScope`; tapping the scrim or pressing back returns `null`, which is neither `true` nor `false`, so the session is dropped. | `:363-390`, Discard at `:382` | Fix (FR11) |
| D22 | The guest "Skip / Login" dialog has the same problem. The journal dialog at `:463-465` *is* already `barrierDismissible: false` — confirmed, that is not the dialog the user is reporting. | `:401-430`, `:465` | Fix for the guest dialog; `:465` verified correct |
| D23 | Back (`context.go('/')` at `:893`) during an active session destroys the page, and therefore the session, with no prompt. The page is inside the `ShellRoute` (`lib/core/router.dart:152`, route at `:188`), so the bottom nav is on screen and can do the same. | `:893`, `router.dart:188` | Fix (FR10 — a singleton session that outlives the page) |
| D24 | A failed `recordMeditationSession` shows a snackbar and drops the session; a null id token returns `{'success': false}` and the session is likewise lost. | `:454-550`, `api_service.dart:1085-1088` | Fix (FR12 — the session stays in `awaitingDecision` and is re-offered) |
| D25 | `WakelockPlus.disable()` in `dispose()` is unconditional and global; if another screen enabled it, this page turns it off. | `:91` | Backlog — pre-existing app-wide pattern (`native_hls_player.dart:80-178` does the same), no user-visible symptom reported. Revision 3 keeps the wakelock **page-scoped** precisely so this design does not widen the defect (finding 11, section 6.2). |
| D26 | Starting a meditation pauses the global bhajan player (`:255-261`) and never resumes it. | `:255-261` | Backlog — intentional per the existing code comment; resuming devotional music after a meditation is a product decision, not a defect. The pause itself is preserved (section 6.2), and section 6.4 ensures a bhajan the user restarts by hand is not cut off by the meditation's focus release. |
| D27 | The tick's `setState` rebuilds the whole page including `Image.asset` and the breathing `AnimatedBuilder` once per second. | `:188` | Fix: the ticker drives a `ValueListenable<Duration>` consumed only by the clock; the page's `ChangeNotifier` listener early-returns unless the phase changed (section 7.1). |
| D28 | `_handleSessionEnd` resets `_targetSeconds` to 0 (`:447`), discarding the duration the user picked, so a second session needs it re-picked. | `:445-449` | Fix — the chosen duration persists; section 9 item 2 defines how the user clears it. |
| D29 | The guest dialog's Skip and Login buttons leave no record of the session at all; Login pushes `/login` and the session data is gone by the time the user is authenticated. | `:429-433` | Fix (section 9 item 5) |
| D30 | The journal dialog creates a `TextEditingController` inside its `builder` and never disposes it. | `:465-470` | Fix — the journal dialog becomes a `StatefulWidget` that owns and disposes its own controller (finding 16, section 9 item 7) |
| D31 | `_showDurationPicker`'s preset chips pop the dialog with their own `{hours, minutes}` (`:840-842`) and bypass the ≥ 1 minute guard that lives on the Set button (`:785-797`). Harmless today — every preset is ≥ 5 min — but the guard is on the wrong side of the boundary. | `:785-803`, `:840-842` | Fix (section 11) |
| D32 | `showTimer` is `_hasStarted \|\| _isRunning \|\| _seconds > 0 \|\| _targetSeconds > 0` (`:865-866`); today only `_handleSessionEnd`'s zeroing of `_targetSeconds` returns the user to the idle home view. Retaining the target (D28) therefore strands the user in the timer view unless an explicit clear exists. | `:865-866`, `:447` | Fix (section 9 items 1–2, finding 12) |
| D33 | A session shorter than a few seconds is a mis-tap, and the existing `if (_seconds == 0 && _targetSeconds == 0) return` at `:326` only catches it for open-ended sessions. | `:326` | Fix — `end()` under 5 s discards silently (section 6.2, finding 18) |
| D34 | Releasing the process-wide audio session (`setActive(false)`) when a meditation ends would deactivate it underneath a bhajan the user restarted from the mini player, which is on screen on every tab (`main_scaffold.dart` bottom stack). | new, introduced by the controller's focus ownership | Fix (section 6.4, finding 10) |

---

## 4. Technology stack (locked)

| Concern | Choice | Note |
|---|---|---|
| Audio playback | `just_audio` ^0.9.36 (resolved 0.9.46) | already used by every other player in the app |
| Audio session / focus / interruptions | `audio_session` ^0.1.25 | already a direct dependency |
| Screen wakelock | `wakelock_plus` ^1.3.3 | already used by this page; stays page-scoped |
| Local persistence | `shared_preferences` | same mechanism as `ReminderStorageService` |
| State propagation to the view | `ChangeNotifier` + `ValueNotifier` + `ValueListenableBuilder` | same pattern as `EnhancedAudioPlayerService` / `LocalizationService` |
| Routing | `go_router` 12.1.3 (declared `^12.0.0`, `pubspec.yaml:24`) | unchanged; no `navigatorKey`, no `navigatorObservers` added |
| Background foreground service | **none added** | see section 7.3 |
| Local notifications for session end | **none added** | see section 7.4 |
| New dependencies | **none** | NFR2 |

`audio_service` stays reserved for the bhajan player's media notification. It supports exactly one
`BaseAudioHandler` per process (`AudioBootstrap._start`, `lib/core/services/audio_bootstrap.dart:47`),
and claiming it for meditation cues would evict the music handler. Rejected.

---

## 5. Cue asset resolution

### 5.1 Language map

One function, in a new file `lib/core/services/meditation_cue_assets.dart`, is the single definition:

```dart
/// Maps an app language code (LocalizationService.currentLocale.languageCode)
/// to the cue-language token used in meditation audio file names.
///
/// The `?? 'english'` default is required, not defensive: LocalizationService
/// .initialize() assigns Locale(saved) straight from SharedPreferences without
/// validating it against supportedLocales (localization_service.dart:58-62),
/// so a stale 'hi'/'kn' preference still reaches this function.
const Map<String, String> kMeditationCueLanguages = {
  'en': 'english',
  'te': 'telugu',
};

String meditationCueLanguage(String languageCode) =>
    kMeditationCueLanguages[languageCode] ?? 'english';
```

`ImagePreloaderService.preloadMeditationSounds()` is changed to call `meditationCueLanguage(...)`
instead of its private four-entry map (D5). The behavioural delta is that `hi`/`kn` now preload the
English cues instead of nonexistent `meditation_start_hindi.mp3` / `_kannada.mp3`, which is the
correct outcome for the same users A1 identifies.

The file lives in `lib/core/services/` rather than `lib/features/meditation/` because
`image_preloader_service.dart` is a core service and core must not import from features.

### 5.2 Resolution chain and when it is (re-)evaluated

For each cue (`start`, `end`) the controller resolves one playable source, trying in order:

1. **Bundled language asset** — `assets/audio/Meditation_{start|end}_{lang}.mp3`.
2. **Preloaded remote copy** — `<appDocumentsDirectory>/meditation_sounds/meditation_{start|end}_{lang}.mp3`,
   the file `ImagePreloaderService.preloadMeditationSounds()` already writes (D4). Used via
   `AudioPlayer.setFilePath`.
3. **Bundled English asset** — `assets/audio/Meditation_{start|end}_english.mp3`, when `lang` is not
   already English.
4. **Legacy bundled asset** — `assets/audio/Meditation_{start|end}.mp3`.

Tier 1 and 3 presence is tested with
`(await AssetManifest.loadFromAssetBundle(rootBundle)).listAssets()`, not with a `try`/`catch` around
`setAsset`. Loading an 800 KB asset just to discover it is missing is wasteful, and `setAsset`'s
failure mode leaves the player in an error state that then has to be reset. Tier 2 presence is a
`File.exists()` check.

**Preparation order (finding 1).** `ensurePrepared()` must configure the audio session and load the
cues *before* any snapshot restore runs, because a restore can call `_finish(completed: true)`
(section 8 step 5), which fires the end cue. Revision 2 had the restore first, so that cue played
against an unloaded player on an unconfigured session; worse, a restore that produced `paused` or
`awaitingDecision` then hit a `phase != idle` guard and returned with `_cuesLoaded == false` forever.
The corrected order is:

```dart
Future<void> ensurePrepared() async {
  _registerLifecycleObserver();                  // §7.5, idempotent, never removed
  await _configureAudioSession();                // §6.4, first call only, idempotent
  await _ensureCuesForCurrentLanguage();         // tiers 1→4 per cue
  await _restoreSnapshotOnce();                  // §8, first call only
  reconcile();                                   // §7.5
  if (!_cuesLoaded) {
    unawaited(_ensureCuesForCurrentLanguage());  // retry a load that failed above
  }
}

Future<void> _ensureCuesForCurrentLanguage() async {
  final lang = meditationCueLanguage(
      LocalizationService().currentLocale.languageCode);
  if (_preparedLanguage == lang && _cuesLoaded) return;
  // Never swap the source under a live cue. A paused or awaiting-decision
  // session has no live cue, so only these two phases block a refresh.
  if (phase == MeditationPhase.running || phase == MeditationPhase.ending) {
    return;
  }
  await _loadCues(lang);          // sets _preparedLanguage / _cuesLoaded on success
  _flushPendingStartCue();        // §6.7
}
```

The asset manifest is read at most once per process and cached; the resolved sources are cached per
prepared language. Because the language is read at preparation time and the page calls
`ensurePrepared()` in `initState`, switching to Telugu in Settings and returning to the timer page
reloads the Telugu cues (AC2). A language change *during* a live session does not take effect until
that session ends — the alternative, swapping the loaded source under a playing cue, is a guaranteed
audio glitch for a case nobody asks for.

### 5.3 Prerequisite P1 — obtaining the four recordings

`assets/audio/` contains only `Meditation_start.mp3` (848 KB) and `Meditation_end.mp3` (356 KB).
`Meditation_start_english.mp3`, `Meditation_end_english.mp3`, `Meditation_start_telugu.mp3` and
`Meditation_end_telugu.mp3` are not in the repository (D3). Implementation order:

1. Query `GET /api/audios?category=meditation_sound&language=english` and `…&language=telugu` — the
   endpoint `preloadMeditationSounds` already uses (`image_preloader_service.dart:209-212`). If it
   returns the four tracks, download them to `assets/audio/` under the capitalised names above.
2. If the endpoint does not have them, **stop and ask the user for the four files.** Do not
   substitute copies of the legacy file: English and Telugu cues would then be byte-identical and
   acceptance criteria 1 and 2 would pass vacuously. **This is a hard gate — the task is not reported
   complete until the four files are present.**
3. Only once the files are on disk, add these four lines to `pubspec.yaml` after line 242:

```yaml
    - assets/audio/Meditation_start_english.mp3
    - assets/audio/Meditation_end_english.mp3
    - assets/audio/Meditation_start_telugu.mp3
    - assets/audio/Meditation_end_telugu.mp3
```

The legacy `Meditation_start.mp3` / `Meditation_end.mp3` entries stay as tier 4. Once the four
language files are confirmed present they are unreachable for `en` and `te`, so they are 1.2 MB of
bundle the app cannot normally play. They are kept deliberately as a backstop for a corrupt or
truncated language asset (tier 1 and 3 presence is checked against the manifest, not by decoding),
and their removal is recorded as a follow-up for a future bundle-size pass, not this task.

The silent keep-alive asset from section 7.2 is added in the same block:

```yaml
    # 10s of PCM silence, looped at volume 0 to hold the audio session open so
    # the meditation timer and its cues survive a locked screen. Regenerate with:
    #   python3 -c "import wave; w=wave.open('assets/audio/silence_10s.wav','wb'); \
    #     w.setnchannels(1); w.setsampwidth(2); w.setframerate(8000); \
    #     w.writeframes(b'\x00' * (2 * 8000 * 10)); w.close()"
    - assets/audio/silence_10s.wav
```

16-bit mono PCM WAV at 8 kHz is 160 KB for ten seconds and is the most universally decodable PCM
format on both `MediaExtractor` and `AVFoundation`. `just_audio`'s `SilenceAudioSource` was the
obvious alternative and is rejected: its own doc comment at
`just_audio-0.9.46/lib/just_audio.dart:2524` reads "currently supported on Android only", so it would
leave iOS — the platform that actually suspends the engine — without keep-alive.

**Until P1 lands**, the resolver is validated by unit test only: the test stubs the asset manifest
with the four language paths and asserts tier selection for `en`, `te` and `hi` (section 13). A green
build with no language files proves nothing about FR1/FR2 and must not be mistaken for delivery.

---

## 6. Session state machine

### 6.1 Structure

A new singleton, `lib/features/meditation/meditation_session_controller.dart`:

```dart
enum MeditationPhase { idle, running, paused, ending, awaitingDecision }
enum PauseReason { user, interruption, permanentAudioLoss }
enum MeditationCue { start, end }

class MeditationSessionController extends ChangeNotifier
    with WidgetsBindingObserver {
  static final MeditationSessionController _instance =
      MeditationSessionController._();
  factory MeditationSessionController() => _instance;

  MeditationSessionController._()
      : _now = DateTime.now,
        _cues = JustAudioCuePlayer(),
        _store = SharedPrefsSessionStore();

  /// Test seam. Never touches the process singleton.
  @visibleForTesting
  MeditationSessionController.forTest({
    required DateTime Function() now,
    required MeditationCuePlayer cues,
    required MeditationSessionStore store,
  })  : _now = now, _cues = cues, _store = store;

  final DateTime Function() _now;
  final MeditationCuePlayer _cues;
  final MeditationSessionStore _store;
}
```

| Field | Meaning |
|---|---|
| `MeditationPhase phase` | current state |
| `PauseReason? pauseReason` | set only in `paused` |
| `DateTime? startedAt` | wall-clock instant of the first Start of this session |
| `Duration pausedTotal` | sum of all completed paused spans |
| `DateTime? pausedAt` | start of the current paused span |
| `int targetSeconds` | 0 = open-ended (count up), > 0 = countdown |
| `Duration _lastElapsed` | monotonic floor, written only by `_advanceElapsed()` (§7.1) |
| `SessionResult? pendingDecision` | populated in `awaitingDecision` |
| `String? _sessionUid` | `AuthState().uid` captured at `start()`, used for snapshot attribution (§8) |
| `bool _focusHeld` | whether `setActive(true)` currently holds focus (invariant I5) |
| `String? _preparedLanguage`, `bool _cuesLoaded` | cue-preparation cache keys (§5.2) |
| `bool _pendingStartCue` | a Start that happened before the cues finished loading (§6.7) |

The controller is a process singleton, matching `EnhancedAudioPlayerService`'s and `AuthState`'s
pattern. This is what fixes D23/FR10: the session is not owned by the page, so navigating away — by
back button, bottom-nav tap or deep link — leaves it running. The page calls `ensurePrepared()` in
`initState`, attaches a listener, and in `dispose` detaches the listener, disables the wakelock and
calls `releaseIfIdle()`; it never disposes the controller.

Making the controller page-owned was the alternative. It keeps the diff smaller, but then FR10 can
only be met by snapshotting to disk and rehydrating on every page entry, which means a running
session's audio is torn down and rebuilt on every nav tap and the elapsed clock visibly hiccups.
Singleton chosen.

**Player construction.** All three `AudioPlayer`s are constructed with `just_audio`'s automatic
behaviour switched off, because the controller owns interruption policy and session activation:

```dart
// just_audio's defaults (handleInterruptions: true, handleAudioSessionActivation: true)
// make every player pause on interruption-begin, auto-resume on interruption-end,
// pause on becoming-noisy, and call AudioSession.setActive(true) on every play()
// (just_audio-0.9.46/lib/just_audio.dart:302-348, :951-952). Left on, the start
// cue would resume itself minutes into a session after a call, an unplugged
// headphone would stop the keep-alive and kill iOS background continuity, and
// invariant I5 could not hold.
final _startCue  = AudioPlayer(handleInterruptions: false, handleAudioSessionActivation: false);
final _endCue    = AudioPlayer(handleInterruptions: false, handleAudioSessionActivation: false);
final _keepAlive = AudioPlayer(handleInterruptions: false, handleAudioSessionActivation: false);
```

The consequence is that *every* `play()` in this controller is preceded by the controller's own
`setActive(true)` (section 6.2), and the headphone-unplug behaviour that `just_audio` used to provide
per player is re-implemented once, for the cue players only (FR15/D11).

**The three players are constructed once and never disposed** (finding 4). `AudioPlayer.dispose()` is
terminal and silent: it sets `_disposed` (`just_audio.dart:108`) and every subsequent operation
early-returns (`:938`, `:981`, `:1017`, `:1029`, `:1037`, …) with no throw and no log. A
`releaseIfIdle()` that disposed them while leaving `_cuesLoaded == true` would make the second visit
to the page run against dead players — meditation audio silently stopping after visiting the page
twice, with nothing in the log. Rather than make the cache invalidation correct, the simpler and
cheaper choice is not to dispose: three idle `AudioPlayer`s cost a handful of KB of native handles,
against ~1.2 MB of decode work per re-prepare (NFR4). `releaseIfIdle()` therefore only **stops**
playback (section 6.5), and `MeditationCuePlayer.dispose()` exists for tests and documents that it is
terminal.

### 6.2 Transitions

| From | Event | To | Side effects |
|---|---|---|---|
| `idle` | `start()` | `running` | phase set **synchronously first** (D16); `startedAt = now`; `pausedTotal = 0`; `_lastElapsed = 0`; `_sessionUid = AuthState().uid`; pause `EnhancedAudioPlayerService()` if `isPlaying` (fire-and-forget; per D26 it is not resumed afterwards); `setActive(true)` → `_focusHeld = true`; start keep-alive; play the start cue, or set `_pendingStartCue` if the cues are not loaded yet (§6.7); start the 1 s ticker; persist snapshot |
| `running` | `pause(user)` | `paused` | `pausedAt = now`; `pauseReason = user`; cancel ticker; **stop** the start cue (not pause — it is never replayed, see the `resume()` row); pause keep-alive; **release focus** per §6.4; persist |
| `running` | interruption begin (any type but `duck`) | `paused` | `pausedAt = now`; `pauseReason = ` `permanentAudioLoss` when `Platform.isAndroid && event.type == unknown`, else `interruption` (§6.3); cancel ticker; stop the cues; pause keep-alive; **keep focus** (D9); persist |
| `running` | tick or `reconcile()` with `target > 0 && elapsed >= target` | `ending` | `_finish(completed: true)` |
| `running` | `end()` with `elapsed >= 5 s` | `ending` | `_finish(completed: false)` |
| `running` | `end()` with `elapsed < 5 s` | `idle` | **discard silently** (finding 18): stop the cues, stop the keep-alive, cancel the ticker, release focus, clear the snapshot, keep `targetSeconds`. No end cue, no dialog, no history row. A session the user ends within five seconds of starting it is a mis-tap, and the existing code already refuses to prompt in the analogous case (`:326`). |
| `paused` | `resume()` | `running` | `pausedTotal += now - pausedAt`; `pausedAt = null`; `pauseReason = null`; `setActive(true)` if `!_focusHeld`; restart keep-alive; restart ticker; **do not replay the start cue**; persist |
| `paused(interruption)` | interruption **end**, any type but `duck` | `running` | same as `resume()`, automatically (FR5) — see §6.3 for why the end edge no longer discriminates on `type` |
| `paused(interruption)` or `paused(permanentAudioLoss)` | app lifecycle `resumed`, paused span < 15 min | `running` | same as `resume()`, automatically; idempotent because the `pauseReason` test fails once resumed |
| `paused(interruption)` or `paused(permanentAudioLoss)` | app lifecycle `resumed`, paused span ≥ 15 min | `ending` | `_finish(completed: false)` with the elapsed the session had when the interruption began (§6.6) |
| `paused(user)` | interruption begin/end | `paused(user)` | ignored — a user pause outranks the OS |
| `paused` | `end()` | `ending` | `pausedTotal += now - pausedAt` first, then `_finish(completed: false)`. The 5-second discard rule applies here too, measured on `elapsed`, not on wall time. |
| `ending` | `start()` / `end()` / tick / interruption | `ending` | **ignored** (D14/FR13) |
| `ending` | `_finish` completes | `awaitingDecision` | |
| `awaitingDecision` | `save({notes})` | `idle` on success, stays `awaitingDecision` on failure | upload; on success `stopAll()` (including the keep-alive), release focus, clear snapshot (§10) |
| `awaitingDecision` | `discard()` | `idle` | `stopAll()`, release focus, clear snapshot |
| `awaitingDecision` | `deferToLogin()` | `awaitingDecision` | keep the snapshot with `uid: null`; `stopAll()`; release focus; the caller pushes `/login`; re-offered on the next timer-page entry (§2.4) |
| `awaitingDecision` | `start()` | `awaitingDecision` | **ignored** — a pending decision must be answered first |
| any | `setTarget(n)` while `phase != idle` | unchanged | ignored |
| **any** | `becomingNoisy` | unchanged | `_cues.stopCues()` — see below |

**`becomingNoisy` is phase-independent** (finding 9). FR15 is about a cue that is mid-playback, and
the end cue (~22 s, D15) plays in `ending` and `awaitingDecision`, not in `running`. Confining the
rule to `running`, as revision 2 did, meant unplugging headphones during the end cue blasted it
through the loudspeaker — exactly what FR15 exists to prevent. The rule is therefore: **on
`becomingNoisyEventStream`, call `_cues.stopCues()` in any phase; the keep-alive is never stopped.**
This single subscription is the controller's replacement for the per-player subscriptions that
`handleInterruptions: false` removes (`just_audio.dart:304-307`).

`_finish({required bool completed})`, in order (finding 8):

1. Set `phase = ending` **synchronously** (the idempotency gate — it closes before the first `await`).
2. Cancel the ticker and `_advanceElapsed()` to freeze the duration. The page's listener disables the
   wakelock when it observes the phase change (section 6.2 wakelock note).
3. **Stop the start cue unconditionally** (`_cues.stopStart()`), before the end cue is triggered — a
   manual End a minute after Start must not play both cues at once (I9).
4. `setActive(true)` if `!_focusHeld` (an interruption pause may have released nothing, but a user
   pause did).
5. Compute `endedAt = startedAt + _lastElapsed + pausedTotal` — the true wall-clock instant the
   session ended, so two consecutive sessions can never overlap in history. Note this means
   `endedAt - startedAt == durationSeconds` only when the session was never paused; `durationSeconds`
   (meditated time) is the authoritative field and the one every history/journey view reads
   (`meditation_history_page.dart:950`, `:1092`, `meditation_sessions_page.dart:372`,
   `meditation_journey_page.dart:724`). The API accepts both timestamps and the duration explicitly
   (`api_service.dart:1092-1105`), so no server-side derivation is affected.
6. Build `SessionResult(startedAt, endedAt, durationSeconds, completed, uid: _sessionUid)`, clamped
   per section 11.
7. `unawaited(_cues.playEnd())` — **not awaited** (D15/FR14) — **with the keep-alive still playing
   underneath it.**
8. Set `pendingDecision`, `phase = awaitingDecision`, persist the snapshot, `notifyListeners()`.

Step 7's ordering matters and is the revision-3 correction. Revision 2 stopped the keep-alive at step
4, which on a locked iPhone left the audio session with nothing playing during the two awaits before
`playEnd()` — the precise condition that makes iOS suspend the engine (section 7.2). If it suspended
there, the end cue never played and AC7 failed, which is the single most visible thing the user asked
for. Overlapping the keep-alive with the end cue costs nothing: it is 8 kHz silence at volume 0. The
keep-alive is stopped on the `awaitingDecision → idle` transition, by the `stopAll()` in `save()`,
`discard()` and `deferToLogin()`.

**Wakelock is page-scoped** (finding 11). `WakelockPlus.enable()` / `disable()` are **not** called by
the controller. The controller outlives the page by design (FR10), so a controller-owned
`WakelockPlus.disable()` firing when a countdown ends would switch off a wakelock an unrelated screen
had enabled — turning D25 from a pre-existing page-local wart into a new symptom (a lesson video going
dark mid-playback). Instead the timer page's controller listener does
`controller.phase == MeditationPhase.running ? WakelockPlus.enable() : WakelockPlus.disable()`, and
`dispose()` calls `WakelockPlus.disable()` unconditionally, as today (`:91`). The screen only needs to
stay awake while the user is looking at the timer; background continuity comes from the audio session
(section 7.2), not from the wakelock.

### 6.3 Interruption semantics, per platform

Read from `audio_session-0.1.25/lib/src/core.dart`. The two platforms emit genuinely different
`(begin, type)` pairs and the code must be written against both:

**iOS** (`core.dart:65-80`, from `AVAudioSessionInterruptionNotification`)

| AVAudioSession notification | Emitted event |
|---|---|
| `began` (and `wasSuspended != true`) | `(begin: true, type: unknown)` — **iOS never emits `pause` or `duck` on begin** |
| `ended` with the `shouldResume` option | `(begin: false, type: pause)` |
| `ended` without `shouldResume` | `(begin: false, type: unknown)` |

**Android** (`core.dart:252-285`, from `AudioManager.OnAudioFocusChangeListener`)

| Focus change | Emitted event |
|---|---|
| `AUDIOFOCUS_LOSS` | `(true, unknown)` — permanent; no `gain` ever follows, because the listener is registered with the focus request that was just taken away (`core.dart:252`) |
| `AUDIOFOCUS_LOSS_TRANSIENT` | `(true, pause)` — the ringing/active call case |
| `AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK` | `(true, duck)` when `androidWillPauseWhenDucked` is false |
| `AUDIOFOCUS_GAIN` after a non-duck loss | `(false, pause)` |
| `AUDIOFOCUS_GAIN` after a duck | `(false, duck)` |

The unified handler is:

```dart
_interruptionSub = session.interruptionEventStream.listen((event) {
  if (event.type == AudioInterruptionType.duck) return;      // FR7, both platforms
  if (event.begin) {
    // iOS always sends `unknown` on began, so `unknown` only means
    // "permanent focus loss" on Android.
    _onInterruptionBegan(
      permanent: Platform.isAndroid &&
          event.type == AudioInterruptionType.unknown,       // FR6
    );
  } else {
    _onInterruptionEnded();                                  // FR4, FR5
  }
});
```

**Why the end edge no longer branches on `type`** (finding 2). Revision 2 routed an `ended` event
without `shouldResume` to a permanent, never-auto-resumed pause. On iOS that is the *common* case:
`shouldResume` is advisory and iOS omits it routinely, including after a declined or ignored call.
The result was the D8 symptom the user reported — a session stuck paused after an unanswered call —
reintroduced through a different door, and an inverted attribution in which Android's genuine
`AUDIOFOCUS_LOSS` auto-resumed while iOS's "the call is over" did not. Any interruption end therefore
resumes a `paused(interruption)` session, and `permanentAudioLoss` is reserved for the one event that
really is permanent: Android's begin-edge `AUDIOFOCUS_LOSS`.

**`permanentAudioLoss` is Android-only**, and it too recovers. No OS event will ever arrive for it, so
its only exit is the user — either by tapping Resume, or by returning to the app, which is step 1 of
`reconcile()`. Returning to a meditation after Spotify stole focus is an unambiguous signal that the
user wants to keep meditating, and leaving them to find the Resume button buys nothing. The pause
reason is still distinct from `interruption` because it must not be resumed by an interruption-end
event belonging to some *other* app's focus churn.

**Transient ducking on iOS** (finding 21). The `duck` filter is an Android-only code path: iOS never
emits `duck` on either edge. FR7 holds on iOS for a different reason — with category `playback` and
an active session, iOS plays a notification chime *over* our audio and raises no interruption at all.
Some alarm and Siri paths do raise a real interruption; if one occurs the begin branch pauses the
session and the ended notification (or the next app foreground) resumes it within ~2 s. V9 is split
per platform to record that these are two mechanisms, not one.

**iOS auto-resume path.** The iOS interruption-ended notification cannot be relied on while the app
is backgrounded behind a call screen. Section 7.2 pauses the keep-alive during an interruption (iOS
deactivates our session for the call's duration anyway), which means iOS may suspend the engine and
withhold the `ended` notification until the app is next foregrounded. Auto-resume is therefore
**"interruption-end OR app-resumed, whichever arrives first"**, made idempotent by the
`phase == paused && pauseReason != user` test: whichever trigger runs first clears `pauseReason`, so
the second is a no-op. Section 6.6 bounds the "app-resumed" arm.

**Reconciling FR4 and FR5 (assumption A2).** Neither platform distinguishes "the user answered and
hung up" from "the call rang out". Three options:

- *Auto-resume on any interruption end.* FR5 is met exactly. FR4's "user can resume and continue" is
  met in substance — the session was paused for the call's duration, the call's seconds are excluded
  from elapsed, and the user continues meditating.
- *Never auto-resume.* FR4 is met literally; FR5 is impossible. Rejected.
- *Heuristic on interruption duration* (auto-resume only if the pause was shorter than ~45 s).
  Rejected: it guesses, it is untestable on device without timing a real call, and it makes two
  physically identical events behave differently for reasons the user cannot predict.

**Chosen: auto-resume on any interruption end, or on app resumption, whichever is first.** Both FR4
and FR5 are satisfied by the same path and the behaviour is one rule the user can learn. The recorded
duration is correct either way because elapsed excludes the paused span.

### 6.4 Audio session configuration and focus release

Configured once, inside `ensurePrepared()`, before the first `setActive`:

```dart
await session.configure(const AudioSessionConfiguration(
  avAudioSessionCategory: AVAudioSessionCategory.playback,
  avAudioSessionMode: AVAudioSessionMode.defaultMode,
  avAudioSessionSetActiveOptions:
      AVAudioSessionSetActiveOptions.notifyOthersOnDeactivation,
  androidAudioAttributes: AndroidAudioAttributes(
    contentType: AndroidAudioContentType.music,
    usage: AndroidAudioUsage.media,
  ),
  androidAudioFocusGainType: AndroidAudioFocusGainType.gain,
  androidWillPauseWhenDucked: false,
));
```

Why each value:

- `playback` is the only iOS category that keeps audio alive with the screen locked and the app
  backgrounded. It is also what the app already gets implicitly: nothing in `lib/` calls
  `session.configure()` today, so `setActive` falls through to its
  `fallbackConfiguration: AudioSessionConfiguration.music()` default (`core.dart:229-235`), whose
  category is `playback` (`core.dart:546-557`). Installing this configuration explicitly is therefore
  a behavioural no-op for the bhajan player. The only addition is `notifyOthersOnDeactivation`, which
  only affects *our* deactivation and lets other apps resume.
- `androidWillPauseWhenDucked: false` is what makes `LOSS_TRANSIENT_CAN_DUCK` surface as `duck`
  rather than `pause` (`core.dart:274-282`). Note that the `androidWillPauseWhenDucked` argument on
  `setActive` does **not** affect this mapping — the mapping reads
  `configuration.androidWillPauseWhenDucked` (`core.dart:243-244`). The existing code passes it to
  `setActive` only (`:124`), which is why it must move into `configure`.
- `AndroidAudioFocusGainType.gain` (not `gainTransient`): a meditation owns the audio for its whole
  duration and other apps should be stopped, not merely paused. In-process players do not receive our
  own focus loss, which is why the bhajan player is paused explicitly in `start()`.

**Focus release is guarded against the in-process bhajan player** (finding 10, D34). `AudioSession` is
a process singleton shared with `EnhancedAudioPlayerService` and `MyAudioHandler`, and the mini player
is on screen on every tab. "Start a meditation, restart the bhajan by hand from the mini player, let
the countdown end" would otherwise call `setActive(false)` underneath a playing bhajan. Every release
site therefore goes through one helper:

```dart
Future<void> _releaseFocus() async {
  _focusHeld = false;
  // The session is process-wide. Never deactivate it under another in-process
  // player — the mini player is reachable from every tab (D34).
  if (EnhancedAudioPlayerService().isPlaying) return;
  try {
    await (await AudioSession.instance).setActive(false);
  } catch (e) {
    debugPrint('⚠️ meditation: setActive(false) failed: $e');
  }
}
```

Setting `_focusHeld = false` regardless keeps invariant I5 honest: the controller no longer claims
ownership, and the next `start()` / `resume()` re-requests focus. Abandoning an already-active session
is harmless — `setActive(true)` is idempotent on both platforms.

The chosen alternative was deliberate: the other option was to declare that the meditation owns the
session outright and have `start()`/`resume()` re-pause the bhajan every time. That is more
aggressive, surprises a user who deliberately layered music under their timer, and still needs this
guard for the `awaitingDecision → idle` release. Rejected.

Focus is released on every transition to `idle`, and only there (invariant I5): from `save()` success,
`discard()`, `deferToLogin()`, the 5-second discard path, and `pause(user)`. The `pause(user)` release
is intentional — the user has stopped, other apps should get the audio back — and an interruption pause
deliberately *keeps* focus so Android's `gain` callback can still reach us (D9).

### 6.5 Public surface

```dart
class SessionResult {
  final DateTime startedAt;
  final DateTime endedAt;
  final int durationSeconds;   // meditated time, excludes paused spans
  final bool completed;        // true = countdown reached zero
  final String? uid;           // AuthState().uid at start(), null for guests
  final String? notes;         // journal text, set by save()

  Map<String, dynamic> toJson() => {
        'startedAt': startedAt.toUtc().toIso8601String(),
        'endedAt': endedAt.toUtc().toIso8601String(),
        'durationSeconds': durationSeconds,
        'completed': completed,
        'uid': uid,
        'notes': notes,
      };

  static SessionResult? tryFromJson(Map<String, dynamic> j); // null if invalid (§11)
}

/// Test seam.
///
/// dispose() is TERMINAL: just_audio's AudioPlayer.dispose() sets a private
/// _disposed flag (just_audio.dart:108) after which every operation silently
/// early-returns. An implementation must either never dispose (the production
/// one does not — see §6.1) or construct fresh AudioPlayers in prepare().
abstract class MeditationCuePlayer {
  Future<void> prepare(String language);
  Future<void> playStart();
  Future<void> playEnd();
  Future<void> stopStart();
  Future<void> stopCues();        // start + end; the keep-alive is untouched (FR15)
  Future<void> stopAll();         // cues + keep-alive
  Future<void> startKeepAlive();
  Future<void> pauseKeepAlive();
  bool get keepAlivePlaying;
  bool get anyCuePlaying;
  Stream<void> get cueCompleted;  // fires when a cue reaches ProcessingState.completed
  Map<MeditationCue, bool> get availability;
  bool get backgroundContinuityDegraded;   // keep-alive failed to load/play
  Future<void> dispose();                  // terminal; tests only
}

abstract class MeditationSessionStore {    // test seam
  Future<Map<String, dynamic>?> readSnapshot();
  Future<void> writeSnapshot(Map<String, dynamic> json);
  Future<void> clearSnapshot();
}

class MeditationSessionController extends ChangeNotifier with WidgetsBindingObserver {
  // lifecycle
  Future<void> ensurePrepared();    // §5.2 — idempotent with language refresh
  Future<void> releaseIfIdle();     // stops playback while phase == idle; never disposes
  void reconcile();                 // §7.5

  // session control
  void setTarget(int seconds);      // only while phase == idle; 0 = open-ended
  void start();                     // no-op unless phase == idle
  void pause();                     // no-op unless phase == running
  void resume();                    // no-op unless phase == paused
  void end();                       // no-op unless phase ∈ {running, paused}
  Future<bool> save({String? notes});  // true on upload success; stays pending on failure
  Future<void> discard();
  Future<void> deferToLogin();      // guest "Login" path

  // observation
  MeditationPhase get phase;
  PauseReason? get pauseReason;
  int get targetSeconds;
  SessionResult? get pendingDecision;
  Map<MeditationCue, bool> get cueAvailability;    // D19, informational
  bool get backgroundContinuityDegraded;           // §10
  int get remainingOrElapsedSeconds;  // target > 0 ? target - elapsed.inSeconds : elapsed.inSeconds
  ValueListenable<Duration> get elapsedListenable; // ticker-driven, clock only
  Duration get elapsed;                            // == _lastElapsed, never recomputes
}
```

`cuesReady` is **removed** from the surface (finding 7). Revision 2 exposed it and nothing consumed
it, while simultaneously removing the old `_startSoundState != 'ready'` guard — a Start during the
load awaits would have run a timer with no cue and no error. Section 6.7 replaces both.

`start()`, `pause()`, `resume()` and `end()` are **void and synchronous** by design: each sets `phase`
before doing anything awaitable, which is what makes the double-tap guards real (D16/I3). All audio
and persistence work is kicked off from inside them as unawaited futures with their own error
handling (section 10).

`releaseIfIdle()` is `if (phase != MeditationPhase.idle) return; await _cues.stopAll();`. It does not
dispose players (section 6.1) and does not remove the lifecycle observer — the observer is registered
once in `ensurePrepared()` and kept for the process lifetime, since every step of `reconcile()` is
phase-gated and a no-op when idle, and unregistering it is what would break the headline scenario of
a session completing while the page is away.

### 6.6 Bounded interruption pause

A locked iPhone whose call rings out may never deliver the interruption-ended notification; the app
only learns about it on the next foreground, which is the next unlock (finding 13). Since elapsed
excludes the whole paused span (section 7.1), a 20-minute session interrupted at minute 2 by a call
that rang out would otherwise report ~2 minutes of meditation after an hour in the user's pocket, and
then carry on counting as if nothing had happened.

`reconcile()` therefore bounds it: **`kMaxInterruptionPause = Duration(minutes: 15)`.** On
`AppLifecycleState.resumed`, with `phase == paused` and `pauseReason != user`:

- paused span **< 15 min** → resume automatically (the FR4/FR5 path).
- paused span **≥ 15 min** → `_finish(completed: false)`. The session is presented for saving with the
  elapsed it had when the interruption began. The user gets the minutes they actually meditated and an
  explicit choice, instead of a timer silently resuming an hour later.

Fifteen minutes is longer than any plausible call or focus steal and shorter than any plausible
"I meant to keep meditating" gap. The threshold is a named constant so it can be tuned without
hunting for a literal, and the behaviour is asserted by unit test (section 13) rather than by waiting
out a real call.

### 6.7 Start before the cues are loaded

`ensurePrepared()` awaits a `SharedPreferences` read, an asset-manifest load, and two `setAsset`
calls over ~848 KB and ~356 KB. A Start tap inside that window must not produce a silent session
(finding 7), and must not block the timer either (NFR4). Both are satisfied by deferring the cue, not
the start:

```dart
// in start(), after the phase is set
if (_cuesLoaded) {
  unawaited(_cues.playStart());
} else {
  _pendingStartCue = true;      // flushed by _ensureCuesForCurrentLanguage()
}

void _flushPendingStartCue() {
  if (!_pendingStartCue) return;
  _pendingStartCue = false;
  if (phase == MeditationPhase.running &&
      elapsed < const Duration(seconds: 5)) {
    unawaited(_cues.playStart());
  }
}
```

The 5-second window is what keeps a late load from firing the start cue into the middle of a session.
`_pendingStartCue` is cleared on every transition to `idle` and in `_finish`. The Start button is
therefore never disabled for audio reasons; it is disabled only while `phase == ending`, which is
sub-second.

---

## 7. Elapsed-time model and background continuity

### 7.1 Elapsed

Elapsed is computed in exactly one place and cached in `_lastElapsed`; the UI only ever reads the
cache:

```dart
Duration _lastElapsed = Duration.zero;

Duration _computeElapsed() {
  final started = startedAt;
  if (started == null) return Duration.zero;
  final paused = pausedTotal +
      (pausedAt == null ? Duration.zero : _now().difference(pausedAt!));
  final raw = _now().difference(started) - paused;
  final floored = raw < _lastElapsed ? _lastElapsed : raw;   // never goes backwards
  return targetSeconds > 0 && floored > Duration(seconds: targetSeconds)
      ? Duration(seconds: targetSeconds)
      : floored;
}

/// The only writer. Call sites: the 1 s ticker, reconcile(), _finish(),
/// and the snapshot writer. Never the UI.
Duration _advanceElapsed() {
  _lastElapsed = _computeElapsed();
  _elapsedNotifier.value = _lastElapsed;        // drives the clock only
  return _lastElapsed;
}

/// UI-safe, read-only.
Duration get elapsed => _lastElapsed;
```

`_lastElapsed` is reset to `Duration.zero` on every transition to `idle` (including `discard()`,
successful `save()`, the 5-second discard and snapshot rejection), so a new session cannot inherit the
previous session's floor.

`_now()` is an injectable `DateTime Function()` defaulting to `DateTime.now`, which is what makes the
whole model unit-testable (section 13).

**Wall clock, not `Stopwatch`.** `Stopwatch` is monotonic, which is attractive, but on Darwin Dart's
monotonic clock does not advance while the device is asleep, so a `Stopwatch` would *under-count*
across a screen lock — the precise failure FR8 exists to prevent. `DateTime.now()` advances across
sleep. Its weakness is a wall-clock jump (manual clock change, NTP step) mid-session; this is guarded
only by the never-decrease floor above, and the residual risk is a wrong duration which the user sees
in the Save dialog before committing it. Accepted and documented rather than engineered around.

The 1 s `Timer.periodic` remains, but purely as a **repaint and completion-check trigger**: it calls
`_advanceElapsed()` and, for a countdown, tests `elapsed >= target`. It never mutates a counter (D6).
If the ticker is throttled to one tick per minute while backgrounded, the displayed value is stale
between ticks but never wrong, and the completion check fires on the first tick after the fact.

**Two listenables.** The ticker updates `_elapsedNotifier` (a `ValueNotifier<Duration>`) and does
**not** call `notifyListeners()`. `notifyListeners()` is reserved for phase / pauseReason / cue
availability changes. The clock `Text` subscribes to `elapsedListenable` via
`ValueListenableBuilder`; the page's `ChangeNotifier` listener early-returns unless `phase` or
`pauseReason` differs from what it last saw, so the background `Image.asset` and the breathing
animation are not rebuilt once a second (D27).

### 7.2 Keeping the process alive while locked

A third `AudioPlayer`, `_keepAlive`, is prepared with `assets/audio/silence_10s.wav`,
`setLoopMode(LoopMode.one)`, `setVolume(0)`. It plays for the whole of `running` **and through
`ending`/`awaitingDecision` until the terminal transition to `idle`** (section 6.2 `_finish` step 7);
it is paused in `paused` and stopped in `idle`. Because it is constructed with
`handleInterruptions: false`, a headphone unplug does not stop it (FR15) and `just_audio` does not
auto-resume it behind the controller's back.

- **iOS**: `UIBackgroundModes` already contains `audio` (`ios/Runner/Info.plist:60-64`) — verified, no
  edit needed. With category `playback` and an actively playing `AVAudioSession`, iOS keeps the app
  running with the screen locked. The keep-alive is what makes "actively playing" true in the gaps
  between the start and end cues; without it iOS suspends the engine within seconds of the start cue
  finishing, and the end cue never fires.
- **Android**: an active `AudioTrack` plus held audio focus raises the process to a perceptible
  importance that the platform does not routinely kill, and the Dart isolate keeps ticking. This is
  OEM-dependent and is backed by the fallback in section 7.3 rather than trusted.

**App Store guideline 2.5.4 (A3).** Playing silence to hold the session open is the most common cause
of 2.5.4 rejections. Mitigation, in order: the app genuinely plays audio in the same session (the two
cues), the silence is scoped to a user-initiated session and stops at `idle`, and the `audio`
background mode predates this change. **If review flags 2.5.4, the fallback is to drop the keep-alive
entirely and rely on section 7.3's wall-clock reconciliation** — the recorded duration stays correct
and nothing is lost; only the end cue's punctuality while locked is sacrificed, and it then plays on
the next foreground. No other part of this design depends on the keep-alive.

Note for the implementer: the new controller file must not import
`lib/core/services/enhanced_audio_player_service.dart` unprefixed — that file declares its own
`enum LoopMode { off, all, one }` which would shadow `just_audio`'s. Import it `as bhajan` and call
`bhajan.EnhancedAudioPlayerService()`.

### 7.3 Why no foreground service on Android

Aggressive OEM ROMs can still kill a backgrounded process despite active audio. The textbook fix is a
`mediaPlayback` foreground service. The manifest is already provisioned for one — `WAKE_LOCK`,
`FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_MEDIA_PLAYBACK` and the
`com.ryanheise.audioservice.AudioService` declaration are all present
(`android/app/src/main/AndroidManifest.xml:35-37`, `:103`) — but that service is bound to
`MyAudioHandler`, and `audio_service` permits one handler per process. Starting a second one means
either evicting the bhajan player's media notification or adding a dependency; both are excluded by
NFR2/NFR3.

The residual risk is handled rather than ignored: because elapsed is wall-clock derived and the
session is snapshotted to disk (section 8), a killed process still produces a correct duration. On
the next launch the restore path finishes a countdown whose target has passed and offers it for
saving. The user loses the cue's punctuality on those devices, never the session.

### 7.4 Why no scheduled local notification

A `flutter_local_notifications` alarm at the planned end time was considered as a second safety net.
Rejected: it needs its own channel and Android 13 permission interplay, it must be rescheduled on
every pause and resume, and in the only scenario where it helps (the process was killed) it cannot
play the cue anyway — it would merely say "your session ended". The snapshot already preserves the
session data in that scenario, which is what the user actually asked not to lose. Recorded as a
backlog item.

### 7.5 Lifecycle reconciliation

**The controller, not the page, observes the app lifecycle.** The session outlives the page, so a
page-owned `WidgetsBindingObserver` would miss exactly the headline scenario: start a countdown,
switch to the Home tab (page disposed), lock the phone — on unlock nothing would recompute elapsed,
nothing would complete the countdown, nothing would restart a keep-alive iOS had stopped.

```dart
class MeditationSessionController extends ChangeNotifier with WidgetsBindingObserver {
  // Registered in ensurePrepared() (idempotent), never removed.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) reconcile();
  }
}
```

`reconcile()` runs, in order:

1. If `phase == paused && pauseReason != user`: if the current paused span is shorter than
   `kMaxInterruptionPause`, resume the session (the iOS fallback auto-resume path; idempotent via the
   `pauseReason` test). Otherwise `_finish(completed: false)` and return (section 6.6).
2. `_advanceElapsed()`.
3. If `phase == running && targetSeconds > 0 && elapsed >= targetSeconds`, run
   `_finish(completed: true)` and return.
4. If `phase == running` and `!_cues.keepAlivePlaying`, restart the keep-alive (iOS can stop it on an
   interruption the app never saw).
5. If `phase == running` and `!_focusHeld`, re-request focus.
6. `notifyListeners()`.

`reconcile()` is also called at the end of `ensurePrepared()`, so entering the page refreshes a
session that completed or drifted while the page was gone. It is safe to call at any time and from
any phase — every step is phase-gated.

---

## 8. Persistence

New file `lib/features/meditation/meditation_session_store.dart`, backed by `SharedPreferences`,
following `ReminderStorageService`'s local-first pattern. **One key only.**

**Key `meditation_active_session`** — a JSON object written on every phase transition and cleared on
`idle`:

```json
{"v": 1,
 "phase": "running",
 "startedAt": "2025-01-14T07:12:03.000Z",
 "targetSeconds": 600,
 "pausedAt": null,
 "elapsedMs": 180000,
 "snapshotAt": "2025-01-14T07:15:15.000Z",
 "uid": "abc123",
 "result": null}
```

`elapsedMs` and `snapshotAt` exist because the inputs alone cannot reconstruct elapsed after a
process death: `now - startedAt - pausedTotal` would count every minute the app was dead as
meditation. `uid` is `AuthState().uid` captured at `start()` and is what prevents one person's session
being written into another's history on a shared device. `result` is a `SessionResult` JSON object,
present only in `awaitingDecision`.

`pausedMs` is **not** in the schema (finding 17). Revision 2 wrote and validated it but no restore
path read it — step 5 recomputes `pausedTotal` from `elapsedMs` and `snapshotAt`, and the
`awaitingDecision` path reads `result`. A field that is validated but never read invites a second,
divergent restore path.

**Restore policy** — run once per process, inside the first `ensurePrepared()`, *after* the audio
session is configured and the cues are loaded (section 5.2):

1. Parse and validate per section 11. Any failure → clear the key, `debugPrint`, treat as no snapshot.
2. **uid check.** If `snapshot.uid != null && snapshot.uid != AuthState().uid` → discard the snapshot
   silently. A session recorded under another account is never offered to the current one. If
   `snapshot.uid == null` (recorded by a guest) it *is* offered, and saving it attributes it to
   whoever is now signed in — which is precisely the intent of the guest "Login to save" flow.
3. **Age check.** If `snapshotAt` is older than 48 h → discard. Beyond that the user has no memory of
   the session and silently re-opening a two-day-old Save dialog is worse than losing it. Within 48 h
   it is re-offered regardless of how many times the app was opened (AC14).
4. `phase == awaitingDecision` → restore `pendingDecision` from `result`, set
   `phase = awaitingDecision`; the timer page presents the dialog on its first frame (section 9
   item 6). No end cue is replayed — the session already ended in a previous process.
5. `phase == running` or `paused` → **rebase elapsed first**:
   `pausedTotal = now.difference(startedAt) - Duration(milliseconds: elapsedMs)`, `pausedAt = now`,
   `_lastElapsed = Duration(milliseconds: elapsedMs)`. Then:
   - if `targetSeconds > 0 && elapsedMs >= targetSeconds * 1000` → run `_finish(completed: true)`
     immediately, which produces `awaitingDecision` and plays the end cue. This is the path that
     requires the cues to be loaded before the restore runs (finding 1).
   - otherwise restore as `paused(user)`, so the user explicitly chooses to resume or end.
     Auto-resuming a session the process died during would accrue time the user was not meditating.
     `paused(user)` specifically, so `reconcile()`'s auto-resume does not claim it.
6. `phase == ending` → treat as `running` for step 5; `ending` is a sub-second transient and a
   snapshot in that phase means the process died mid-finish.

**Why no retry queue.** A failed upload keeps `phase == awaitingDecision` and the snapshot on disk, so
the session is re-offered — immediately via the dialog's error state, on the next page entry, or on
the next app launch. That satisfies "if by mistake also users should not loose saving sessions"
without a second store, without per-entry attempt counters, and without the cross-account upload
hazard a background flush carries.

---

## 9. UI changes

`lib/features/meditation/meditation_timer_page.dart` is rewired onto the controller. The widget tree,
design tokens, layout maths and `_buildRoundBtn` / `_buildPresetChip` bodies are untouched except
where they read state. **`lib/core/widgets/main_scaffold.dart` is not modified** (finding 19,
section 2.4).

1. **State reads and the view switch.** `_isRunning` → `controller.phase == running`, `_hasStarted` →
   `controller.phase != idle`, `_seconds` → `controller.remainingOrElapsedSeconds`. The view switch at
   `:865-866` becomes, in full (finding 12):

   ```dart
   final showTimer = controller.phase != MeditationPhase.idle ||
       controller.targetSeconds > 0;
   ```

   The clock `Text` at `:962` becomes a `ValueListenableBuilder<Duration>` over
   `controller.elapsedListenable` so the once-a-second update repaints only the clock, not the
   background `Image.asset` (D27). The page's `ChangeNotifier` listener early-returns unless the
   phase or pause reason changed, and otherwise calls `setState`, drives the wakelock (section 6.2)
   and calls `_maybeShowDecision()` (item 6).

2. **Square control** (`:446`) — `_isRunning ? _stopTimer : _resetTimer` becomes
   `controller.phase == MeditationPhase.idle ? _resetTarget : controller.end`, so pause-then-stop
   reaches the terminal dialog (D12). `_resetTarget` is new and is the escape hatch D28/D32 requires
   (finding 12):

   ```dart
   // Only reachable while phase == idle, where setTarget is accepted.
   void _resetTarget() => MeditationSessionController().setTarget(0);
   ```

   With it, the idle home view (presets, history button) is reachable again after a session ends with
   its duration retained: the square control reads "Reset" in idle, clears the target, and
   `showTimer` goes false (AC16).

3. **Primary control** (`:1043`) — the dead `_soundsLoading` guards go (D20); the button is disabled
   only while `controller.phase == ending`. Its action is `start` / `pause` / `resume` by phase. A
   Start before the cues have loaded is handled by section 6.7, not by disabling the button.

4. **Duration picker** (`:619`) — stays dismissible (cancelling is non-destructive). Its `≥ 1 minute`
   guard moves from the Set button to the result handler (section 11, D31), and the chosen value goes
   to `controller.setTarget(...)` instead of page state.

5. **Guest dialog** (`:401-430`) — `barrierDismissible: false` plus
   `PopScope(canPop: false, onPopInvokedWithResult: (_, __) {})` (D22/FR11), and both buttons now have
   defined transitions (D29):
   - **Skip** → `controller.discard()`. The session is gone deliberately, and the dialog does not
     come back.
   - **Login** → `controller.deferToLogin()` then `context.push('/login')`. The snapshot stays on disk
     with `uid: null` and `phase == awaitingDecision`. Login's success path calls `context.go('/')`
     (`login_screen.dart:379`), which destroys this page, so the dialog is **not** re-presented on
     landing at Home; it is re-offered — as the logged-in Save/Discard variant if authentication
     succeeded, otherwise as the same guest dialog — on the next timer-page entry, bounded by the 48 h
     age cap (section 2.4, V25).

6. **Save/Discard dialog** — stays in the timer page, gains `barrierDismissible: false` +
   `PopScope(canPop: false, onPopInvokedWithResult: (_, __) {})` (D21/FR11), and is presented by **one
   idempotent pull** rather than by an edge-triggered listener (finding 3):

   ```dart
   void _maybeShowDecision() {
     if (!mounted || _decisionDialogOpen) return;
     final c = MeditationSessionController();
     if (c.phase != MeditationPhase.awaitingDecision) return;
     if (c.pendingDecision == null) return;
     // Do not draw over a route this page pushed (history, duration picker).
     if (ModalRoute.of(context)?.isCurrent != true) return;
     _decisionDialogOpen = true;
     showDialog(...).whenComplete(() => _decisionDialogOpen = false);
   }
   ```

   It is called from three places, all of which are allowed to be redundant: the controller listener
   (item 1), a `WidgetsBinding.instance.addPostFrameCallback` at the end of `build`, and the end of
   `initState`'s `ensurePrepared()` future. The post-frame call is what covers a snapshot restored in
   `awaitingDecision` (section 8 step 4) and a return to the page from a pushed route; the
   `ModalRoute.isCurrent` test is what actually implements the deferral, because `showDialog` from
   this page's context resolves to the shell's navigator and would otherwise stack under or over a
   pushed route.

   `PopScope` rather than the deprecated `WillPopScope`: it is the current framework API on this
   Flutter version and is what `main_scaffold.dart:130` already uses (finding 14). `PopScope` is a
   Flutter framework widget, not a `go_router` one; the project resolves `go_router` 12.1.3
   (`pubspec.lock:775`) and nothing about this choice depends on the router version.

7. **Journal dialog** (`:463-465`) — already `barrierDismissible: false`; add the same `PopScope`. It
   becomes a `StatefulWidget` in `meditation_decision_dialog.dart` that **owns and disposes its own
   `TextEditingController`** (D30, finding 16). It is not a field of the page state: the controller's
   lifetime is exactly the dialog's, and a journal text controller hanging off the page (or, as
   revision 2 had it, off the app-wide shell) is misplaced ownership.

8. **Save → journal → upload ordering.** The Save tap does **not** call `save()` directly. The page
   shows the journal dialog while `phase` stays `awaitingDecision`; its result (`''` when the user
   skips the journal) is then passed to `controller.save(notes: …)`, which is the only call that can
   leave `awaitingDecision`. The `_decisionDialogOpen` guard spans both dialogs, so
   `_maybeShowDecision()` cannot re-trigger while the journal is open.

9. **Save failure** — `save()` returning `false` keeps `phase == awaitingDecision`; the page shows a
   snackbar with the key `meditation_save_failed` and `_maybeShowDecision()` re-opens the Save/Discard
   dialog, whose title line then reads `meditation_save_retry`. Nothing is discarded without an
   explicit Discard tap (FR12/D24).

10. **Duration retention** — ending a session no longer zeroes `targetSeconds` (D28); the controller
    keeps it until `setTarget` changes it or `_resetTarget` clears it (item 2).

11. **Dialog extraction.** The Save/Discard, guest and journal dialog bodies move to a new widget file,
    `lib/features/meditation/meditation_decision_dialog.dart`, so the page keeps presentation logic
    and not 120 lines of markup, and so they are widget-testable in isolation (section 13).

12. **New strings.** The app ships `en`/`te` translations with flat keys and this file already uses
    `context.tr` (`:656`). The three new strings are added to `assets/translations/en.json` and
    `te.json` and referenced through `context.tr`: `meditation_save_failed` ("Couldn't save your
    session — check your connection and try again."), `meditation_save_retry` ("Try saving again?"),
    `meditation_session_restored` ("We found an unsaved session."). Existing hardcoded English in the
    file is left as is — translating the whole screen is not this task.

---

## 10. Error handling

| Operation | Failure condition | Severity | Caller receives | Logging |
|---|---|---|---|---|
| `AssetManifest.loadFromAssetBundle` | Bundle unreadable | Recoverable | Resolution skips tiers 1 and 3, lands on tier 4 | `debugPrint` warning, once |
| `getApplicationDocumentsDirectory` | Platform channel failure | Recoverable | Tier 2 skipped | `debugPrint` warning, once |
| Cue `setAsset` / `setFilePath` | Missing/corrupt file, decoder error | Recoverable | That cue is marked unavailable in `cueAvailability`; `_cuesLoaded` stays false so `ensurePrepared()`'s tail retries it (§5.2); the session still starts and the timer still runs | `debugPrint` error with the path |
| Cue `play()` | Focus denied, player in error state | Recoverable | Silent; the session is unaffected | `debugPrint` warning |
| `session.configure()` | Channel error | Recoverable | Interruption handling degrades to none; timer and cues still work | `debugPrint` error |
| `session.setActive(true)` | Android focus request denied (phone already in a call), iOS activation error | Recoverable | `start()` proceeds; `_focusHeld = false` so `reconcile()` retries on the next foreground; cues may be inaudible until focus is granted | `debugPrint` warning with the returned bool |
| `session.setActive(false)` | Channel error | Recoverable | Ignored; `_focusHeld` is already false | `debugPrint` warning |
| Keep-alive `setAsset` / `play` | Asset missing, decoder error | Recoverable | `backgroundContinuityDegraded = true`; the session runs and `reconcile()` still yields a correct duration after unlock | `debugPrint` error |
| `EnhancedAudioPlayerService.pause()` / `.isPlaying` | Player in a bad state | Recoverable | Ignored; the meditation starts anyway. `isPlaying` already swallows its own errors and returns false (`enhanced_audio_player_service.dart:326-332`), so the §6.4 guard fails open to releasing focus | `debugPrint` warning |
| `WakelockPlus.enable/disable` | Channel error | Recoverable | Ignored; the screen may sleep | `debugPrint` warning |
| `SharedPreferences` read | Corrupt/absent value | Recoverable | Snapshot treated as absent | `debugPrint` warning |
| `SharedPreferences` write | Channel error, disk full | Recoverable | In-memory state remains authoritative for this process; continuity across a kill is lost for this session | `debugPrint` warning |
| Snapshot JSON parse | Malformed, wrong `v`, failed validation | Recoverable | Key cleared, snapshot discarded | `debugPrint` warning with the reason |
| Snapshot uid mismatch | Another account's session | Recoverable | Key cleared, snapshot discarded, no dialog | `debugPrint` info |
| `recordMeditationSession` returns `success != true` | Server rejection, no id token (`api_service.dart:1085-1088`) | Recoverable | `save()` returns `false`; `phase` stays `awaitingDecision`; snapshot retained; snackbar `meditation_save_failed` and the dialog re-opens | `debugPrint` error with the server message |
| `recordMeditationSession` throws | Network, timeout, TLS | Recoverable | Same as above | `debugPrint` error with the exception type |
| `_maybeShowDecision` finds the page unmounted or a pushed route on top | User is on another tab, on `/login`, or in the history page | Recoverable | Deferred; `phase` stays `awaitingDecision` and the snapshot stays on disk; re-offered on the next pull (§9 item 6) | `debugPrint` info, once per phase entry |
| Double `_finish` | Timer completion races a manual End | Prevented | Second call returns immediately on the `ending` guard | `debugPrint` info |
| `notifyListeners` after dispose | Controller is a singleton — cannot happen in the app; possible in tests | Prevented | `_safeNotify()` checks a `_disposed` flag | none |

No failure in this feature is fatal. The timer is the product; it must keep running even when every
piece of audio and persistence around it has failed.

---

## 11. Input validation

| Input | Rules | On failure |
|---|---|---|
| Duration picker hours | int, 0–23 (already enforced by the `% 24` wrap at `:674`) | n/a |
| Duration picker minutes | int, 0–59 (already enforced by `% 60`) | n/a |
| Duration picker total | required, ≥ 60 s, ≤ 86 400 s. **The guard moves from the Set button (`:785-797`) into the `if (result != null)` handler at `:800`**, so the preset chips (`:840-842`) pass through it too (D31) | < 60 s → the existing "Please select at least 1 minute" snackbar and the target is left unchanged |
| `setTarget(seconds)` | int ≥ 0, ≤ 86 400; accepted only while `phase == idle` | out-of-range clamped, `debugPrint`; wrong phase → ignored |
| Journal notes | optional; trimmed; `maxLength: 500` already on the `TextField` at `:494`; empty → `null` | over-length is prevented by the field, not validated again |
| `durationSeconds` sent to the API | required, int, clamped to `[1, 86400]`. Sessions under 5 s never reach here — `end()` discards them (§6.2, finding 18) — so the lower clamp now only guards a clock jump | a computed value outside that range is clamped and `debugPrint`ed |
| `startedAt` / `endedAt` sent to the API | required ISO-8601 UTC; `endedAt > startedAt` | if the ordering is violated (clock jump), `endedAt = startedAt + durationSeconds` |
| Snapshot `v` | must equal `1` | snapshot discarded |
| Snapshot `phase` | must be a known `MeditationPhase` name | snapshot discarded |
| Snapshot `startedAt`, `snapshotAt` | required ISO-8601, parseable, not in the future by more than 60 s, `snapshotAt >= startedAt` | snapshot discarded |
| Snapshot `pausedAt` | optional ISO-8601, parseable | snapshot discarded |
| Snapshot `targetSeconds` | int ≥ 0, ≤ 86 400 | snapshot discarded |
| Snapshot `elapsedMs` | int ≥ 0 and ≤ `snapshotAt - startedAt` + 60 s slack | snapshot discarded |
| Snapshot `uid` | string or null; must equal `AuthState().uid` when non-null | snapshot discarded (§8 step 2) |
| Snapshot age | `now - snapshotAt` ≤ 48 h | snapshot discarded |
| Snapshot `result` | required when `phase == awaitingDecision`; must parse via `SessionResult.tryFromJson` with `durationSeconds` in `[1, 86400]` and `endedAt > startedAt` | snapshot discarded |
| `/api/audios` entry `audio_url` (in the preloader) | non-empty, scheme `http`/`https` | entry skipped |
| `/api/audios` entry `title` | non-empty string containing `start` or `end` | entry skipped (already the case at `image_preloader_service.dart:224-230`) |
| Downloaded cue body | HTTP 200 and body ≤ 10 MB | not written to disk; `debugPrint` warning. The size cap is new — today `image_preloader_service.dart:236-238` writes whatever the server returns |

---

## 12. Invariants

| # | Invariant | Enforcing layer | Why there |
|---|---|---|---|
| I1 | Displayed elapsed is non-decreasing and never exceeds `targetSeconds`. | `_computeElapsed()` / `_advanceElapsed()` in the controller | One computed function is the only place elapsed is derived; the UI reads a cached value and cannot drift. |
| I2 | At most one `Timer` is live per process. | Controller (`_ticker` field, `cancel()` before every assignment) | The ticker is created in three transitions; centralising the field is the only way to make "cancel before create" unconditional. |
| I3 | Exactly one terminal dialog and at most one recorded session per started session. | Controller's `ending` phase gate (set synchronously before any `await`) + the page's single `_decisionDialogOpen` guard, with `_maybeShowDecision()` as the only presentation path | The gate must close before the first suspension point, which only the controller can guarantee; and one idempotent pull with one open-flag is what prevents a second dialog when three triggers fire for the same phase entry. |
| I4 | No `notifyListeners` or `setState` after disposal. | Controller's `_disposed` flag in `_safeNotify`; the page's `mounted` checks | The controller outlives its host, so the host cannot own this. |
| I5 | Audio focus is held exactly while `phase ∈ {running, paused(interruption), paused(permanentAudioLoss), ending, awaitingDecision}`, and is released on the transition to `idle` and only there. | Controller's `_releaseFocus()` (§6.4), achievable only because all three players are built with `handleAudioSessionActivation: false` | The end cue plays during `awaitingDecision` (`_finish` sets the phase immediately after firing it), so an invariant that released focus on entering `awaitingDecision` would cut the cue off — revision 2's I5 said exactly that and contradicted §6.2 (finding 6). Deferring the release to `idle` costs nothing: the session is over, and `discard()`/`save()`/`deferToLogin()` all run within seconds. `pause(user)` is the one non-`idle` release, and it is deliberate (§6.4). |
| I6 | A finished session is either recorded on the server or still pending in `awaitingDecision` with its snapshot on disk. | Controller: snapshot written in `_finish` before any upload; cleared only on `success == true` | The write-before-upload ordering is what makes the invariant survive a crash during the request. |
| I7 | Cue players are prepared before the first Start and are never disposed in production. | Controller `ensurePrepared()`; `releaseIfIdle()` stops but does not dispose | `AudioPlayer.dispose()` is terminal and silent (`just_audio.dart:108`, `:938`…), so a disposal paired with a stale `_cuesLoaded` cache fails without a trace (finding 4). Not disposing removes the failure mode entirely. |
| I8 | A restored session is never attributed to an account other than the one that created it. | `MeditationSessionStore` snapshot `uid` + the restore-time check | Attribution must be decided where the snapshot is read, before any UI offers to save it. |
| I9 | The start cue is never audible at the same time as the end cue. | Controller `_finish` step 3 | Only `_finish` knows both players' state; the page cannot sequence them. |
| I10 | The process-wide `AudioSession` is never deactivated while another in-process player is playing. | Controller's `_releaseFocus()` (§6.4) | The session is a singleton shared with `EnhancedAudioPlayerService`; the check has to live at the single release site, because that is the only place that knows a release is about to happen (finding 10, D34). |

---

## 13. Testability

**Unit-testable** (`test/features/meditation/meditation_session_controller_test.dart`, pure Dart, no
platform channels). Tests construct `MeditationSessionController.forTest(now:, cues:, store:)` and
never touch the process singleton. A fake clock, a fake `MeditationCuePlayer` recording its calls, and
an in-memory `MeditationSessionStore` make the whole state machine deterministic:

- elapsed across a simulated 10-minute lock (advance the fake clock, assert elapsed, assert no tick
  dependence) and that `elapsed` never decreases when the clock steps backwards;
- pause/resume accounting over several spans, including resume-then-end;
- the interruption matrix: begin-`unknown` on iOS → `paused(interruption)`; begin-`unknown` on
  Android → `paused(permanentAudioLoss)`; begin-`pause` → `paused(interruption)`; begin-`duck` → no
  pause; **end-`pause` → running; end-`unknown` → running** (finding 2 — the regression this test
  exists to catch); an end event arriving while `paused(user)` → still `paused(user)`;
- `reconcile()` resuming both `paused(interruption)` and `paused(permanentAudioLoss)` but never
  `paused(user)`, and `reconcile()` with a paused span of 16 minutes ending the session with the
  elapsed it had at the interruption (§6.6, finding 13);
- double `start()` and double `end()` producing one start cue, one end cue and one `SessionResult`;
- `_finish` stops the start cue before the end cue plays, and does **not** stop the keep-alive before
  `playEnd()` is issued (finding 8 — asserted on the fake player's recorded call order);
- `end()` at 3 s → `idle`, no end cue, no `pendingDecision`, snapshot cleared; `end()` at 6 s →
  `awaitingDecision` (finding 18);
- `becomingNoisy` in `running`, `ending` and `awaitingDecision` each calls `stopCues()` and never
  `pauseKeepAlive()` (finding 9);
- `start()` while `!_cuesLoaded` sets `_pendingStartCue`, and the cue fires once the load completes
  within the 5 s window and not after it (§6.7, finding 7);
- a `releaseIfIdle()` followed by `ensurePrepared()` still plays the start cue — i.e. the players are
  usable after a page visit with no session (finding 4);
- countdown completion when the first tick after resume is already past the target, and that
  `durationSeconds == targetSeconds` with `endedAt == startedAt + elapsed + pausedTotal`;
- `save()` failure leaving `phase == awaitingDecision` with the snapshot intact, and a second `save()`
  succeeding;
- guest flow: `discard()` from `awaitingDecision` clears the snapshot; `deferToLogin()` keeps it with
  `uid == null`; `start()` from `awaitingDecision` is ignored;
- snapshot round-trip plus every rejection rule in section 11, specifically the rebase: a snapshot
  with `elapsedMs: 180000` and `snapshotAt` two hours ago restores as 3:00 elapsed, not 2:03:00, and a
  countdown whose target had passed restores straight into `awaitingDecision`;
- snapshot `uid` mismatch is discarded, `uid == null` is offered (I8);
- `meditationCueLanguage` for `en`, `te`, `hi`, `''`;
- cue tier selection with a stubbed asset manifest containing the four language paths: `en` → tier 1
  English, `te` → tier 1 Telugu, `hi` → tier 3 English; and with an empty manifest, all → tier 4
  (the only check of FR1/FR2 available until P1 lands).

**Widget-testable** (`test/features/meditation/meditation_decision_dialog_test.dart`): the dialog
survives `tester.tapAt(const Offset(10, 10))` and a `SystemChannels.navigation` `popRoute` message,
tapping Discard pops with the discard result (FR11/AC10), and the journal dialog disposes its
`TextEditingController` (pumped twice with `tester.pumpWidget(const SizedBox())` and asserted via a
debug-mode `ChangeNotifier` reuse error).

These are the cheapest verification available for the state machine — a phone call cannot be simulated
in CI and a 10-minute lock cannot be waited out by hand for every change.

**Integration/manual only**: real audio output, real audio focus, real screen lock, real calls, real
Bluetooth, real App Store review. Section 14.

**Hard to test, and what was done about it**: the `_maybeShowDecision()` pull depends on
`ModalRoute.isCurrent`, which needs a real navigator. It is covered by the on-device rows V14/V24
rather than by a widget test with a mock route, because a mock would assert the guard's shape and not
its effect.

---

## 14. On-device verification

Run on one Android device (ideally one with an aggressive OEM battery manager — Xiaomi/Oppo/Vivo) and
one iPhone, in release or profile mode. Debug mode's engine behaves differently when backgrounded.

| # | Scenario | Expected |
|---|---|---|
| V1 | Language = English, Start | English start cue plays within ~100 ms |
| V2 | Switch to Telugu in Settings, return to the timer page, Start | Telugu start cue, no app restart needed |
| V3 | 1-minute countdown runs to zero with the app foregrounded | End cue plays; Save/Discard appears immediately, not after the cue |
| V4 | Tap End 60 s into a session | End cue starts **and** the dialog appears at once |
| V5 | Call from a second phone, **answer**, talk 60 s, hang up | Timer freezes on answer; resumes automatically on hang-up; remaining time lost ≈ 0 |
| V6 | Call from a second phone, **do not answer**, let it ring out, phone unlocked | Android: running again within ~2 s of the ringing stopping. iOS: running again within ~2 s, whether or not iOS attached `shouldResume`; if it withheld the ended event entirely, running again immediately on the next foreground. Never stuck |
| V7 | Call from a second phone, **decline** | Same as V6 |
| V7b | iOS only: 20-minute countdown, lock the phone, let a call ring out at minute 2, leave the phone locked for 20 minutes, unlock | The session is presented as finished with ~2 minutes, not resumed and not reporting 20 (§6.6). Repeat with a 5-minute lock → the session resumes and keeps counting |
| V8 | Start playback in Spotify/YouTube mid-session | Session pauses. It resumes when the user returns to the app, or on an explicit Resume tap |
| V9a | Android: receive a WhatsApp notification mid-session | Timer does not pause; the chime is audible over the meditation audio (the `duck` filter) |
| V9b | iOS: receive a WhatsApp notification mid-session | Timer does not pause; the chime is audible (iOS raises no interruption against a `playback` session). If a pause does occur — some alarm/Siri paths do interrupt — it clears within ~2 s |
| V10 | 3-minute countdown with the page on screen, lock with the power button immediately | End cue audible through the locked screen at ~3:00; unlocking shows the dialog with 03:00 |
| V11 | Open-ended session, lock for 10 minutes, unlock | Elapsed reads 10:0x |
| V12 | As V10 but force-stop the app from the task switcher before the end; relaunch and open the page | Target had passed → Save/Discard with the scheduled duration. Target not reached → paused session with the elapsed it had at the kill, **not** including the time the app was dead |
| V13 | Mid-session, tap the Home tab, wait 30 s, return | Still running, elapsed includes the 30 s |
| V14 | Mid-session, tap the page's back arrow, then lock the phone for the rest of a 3-minute countdown; unlock, then open the timer page | No prompt on back (by design); the end cue is audible at ~3:00 while locked; on unlock the user is on Home with **no** dialog; opening the timer page presents the Save/Discard dialog with 03:00 (accepted deferral, §2.4) |
| V15 | Unplug wired headphones mid start-cue | The cue stops; nothing comes out of the loudspeaker; the timer keeps running; a subsequent lock still keeps the session alive (the keep-alive was not stopped) |
| V15b | Unplug wired headphones while the **end** cue is playing | The cue stops; nothing comes out of the loudspeaker; the Save/Discard dialog is unaffected (finding 9) |
| V16 | Disconnect Bluetooth headphones mid-session | Same as V15 |
| V17 | Save/Discard dialog open: tap the scrim; press Android back; on iOS swipe up to the App Switcher and return | The dialog stays open in all three and the pending duration is unchanged (finding 20 — a `showDialog` route is a `DialogRoute`, so there is no interactive back-swipe to test) |
| V18 | Airplane mode, complete and Save | Failure snackbar, dialog re-opens, session not lost; disable airplane mode, tap Save → it appears in meditation history |
| V19 | Double-tap Start, then double-tap End (after 60 s) | One cue each, one dialog, one history row |
| V20 | Start a bhajan from the mini player, then start a meditation | The bhajan pauses; the meditation cue plays alone |
| V21 | After a meditation ends and the dialog is answered, play a bhajan | It plays normally — the meditation did not leave the audio session deactivated |
| V21b | Start a meditation, resume the bhajan from the mini player, let the countdown end and answer the dialog | The bhajan keeps playing throughout; the meditation's focus release does not cut it off (finding 10, D34) |
| V22 | Leave the page while the end cue plays, after answering the dialog | Audio stops; nothing continues in the background |
| V23 | Tap End three seconds after Start | No dialog, no end cue, the start cue stops, the screen returns to the timer view with the target retained (finding 18). Tap End sixty seconds after Start → start cue stops, only the end cue is heard |
| V24 | Complete a session while on the Home tab; then repeat while on `/login` | Neither prompts where you are; both prompt on the next timer-page entry with the correct duration (§2.4) |
| V25 | Guest (logged out): complete a session, tap Login, log in, land on Home, open the timer page | The Save/Discard dialog is re-offered and Save records the session under the new account. Repeat without completing the login → the guest Skip/Login dialog is re-offered on the next timer-page entry |
| V26 | Log in as A, complete a session, leave it pending, log out, log in as B, open the timer page | No dialog; A's session is not offered to B (I8) |
| V27 | Complete a 10-minute session, answer the dialog, then tap the square control | After answering, the timer view still shows 10:00 preloaded; the square control returns to the idle home view with presets and the history button (finding 12, AC16) |
| V28 | Open the timer page, leave without starting anything, return, Start | The start cue plays — the players survived `releaseIfIdle()` (finding 4) |

---

## 15. Files touched

**New**

- `lib/core/services/meditation_cue_assets.dart` — the language map and `meditationCueLanguage()`.
- `lib/features/meditation/meditation_session_controller.dart` — the singleton state machine, elapsed
  model, audio-session and interruption handling, keep-alive, cue playback, lifecycle observer.
- `lib/features/meditation/meditation_session_store.dart` — `MeditationSessionStore` interface and its
  `SharedPreferences` implementation, plus `SessionResult`.
- `lib/features/meditation/meditation_decision_dialog.dart` — the Save/Discard, guest and journal
  dialogs as widgets; the journal one is a `StatefulWidget` owning its `TextEditingController`.
- `test/features/meditation/meditation_session_controller_test.dart`
- `test/features/meditation/meditation_decision_dialog_test.dart`
- `assets/audio/silence_10s.wav` — generated (section 5.3).
- `assets/audio/Meditation_{start,end}_{english,telugu}.mp3` — prerequisite P1.

**Modified**

- `lib/features/meditation/meditation_timer_page.dart` — rewired onto the controller; hosts
  `_maybeShowDecision()`; square-control and `_resetTarget` fix; duration-picker guard moved; dead
  `_soundsLoading` branches removed; all session logic (lines 44–348) moves out, the dialog bodies
  move to `meditation_decision_dialog.dart`.
- `lib/core/services/image_preloader_service.dart` — use `meditationCueLanguage()` (D5); validate the
  URL and cap the download size (section 11).
- `assets/translations/en.json`, `assets/translations/te.json` — three new keys (section 9 item 12).
- `pubspec.yaml` — five new asset entries. No dependency changes.

**Verified, no change needed**

- `lib/core/widgets/main_scaffold.dart` — **not touched** (finding 19). Revision 2 planned to host the
  terminal dialog here; revision 3 keeps it in the timer page.
- `ios/Runner/Info.plist` — `UIBackgroundModes` already contains `audio` (line 63).
- `android/app/src/main/AndroidManifest.xml` — `WAKE_LOCK` (`:35`), `FOREGROUND_SERVICE` (`:36`) and
  `FOREGROUND_SERVICE_MEDIA_PLAYBACK` (`:37`) already declared; no new permission or service.
- `lib/core/router.dart` — the `/meditation/timer` route (line 188) stays inside the `ShellRoute`; no
  `navigatorKey` and no `navigatorObservers` are added.
- `lib/core/services/api_service.dart` — `recordMeditationSession` is used as is.

---

## 16. Open prerequisite

**P1 is a hard gate on acceptance criteria 1 and 2.** The four language cue recordings are not in the
repository. The implementation must first try
`GET /api/audios?category=meditation_sound&language={english,telugu}` and, if the four tracks are not
there, **stop and ask the user for the files; the task is not reported complete until they are
present.** Everything else in this design can be built and verified before they arrive — the
resolution chain in section 5.2 degrades to the legacy cues without a build break, and the resolver
itself is covered by the stubbed-manifest unit test (section 13) — but a build in that state does not
satisfy the user's requirements 1 and 2 and must not be presented as doing so.

---

## 17. Responses to the design review (revision 3)

`design-review.json`, verdict `CHANGES_REQUESTED` (4 HIGH, 9 MEDIUM, 8 NIT). Every claim the review
makes about package internals and app sources was re-verified against the worktree and `~/.pub-cache`
before revising. All 21 hold, including the two the previous revision had got wrong in the opposite
direction (findings 2 and 4), and the line-number corrections the review supplies (`showTimer` is at
`:865-866`, not `:1030`; the square control is at `:446`, not `:1031`; `AudioService` is declared at
AndroidManifest `:103`, not `:104`).

| # | Severity | Disposition | Where addressed |
|---|---|---|---|
| 1 | HIGH | **Fixed as proposed.** `ensurePrepared()` is reordered to observer → `_configureAudioSession()` → `_ensureCuesForCurrentLanguage()` → `_restoreSnapshotOnce()` → `reconcile()`, with a trailing `if (!_cuesLoaded) unawaited(_ensureCuesForCurrentLanguage())`. The language refresh is extracted into `_ensureCuesForCurrentLanguage()` and blocks only on `phase ∈ {running, ending}`, since a restored `paused`/`awaitingDecision` session has no live cue. | §5.2 (new pseudocode), §8 restore preamble, §10 (cue `setAsset` row now names the retry) |
| 2 | HIGH | **Fixed as proposed.** The end edge no longer splits on `pause` vs `unknown` — any interruption end resumes a `paused(interruption)` session. `permanentAudioLoss` is now set only for `Platform.isAndroid && event.type == unknown` on the begin edge, and it auto-resumes on `AppLifecycleState.resumed` like `paused(interruption)`. The §6.2 table, §6.3, FR5, FR6, AC5, V6/V7/V8 and the unit-test list are all rewritten; the list now includes an explicit `end-unknown → running` assertion. | §6.2, §6.3, FR5/FR6, AC5, V6–V8, §13 |
| 3 | HIGH | **Fixed, via finding 19's staged option.** The dialog stays in the timer page, so the root-navigator-over-`/login` problem disappears with the host. The review's idempotent-pull mechanism is adopted at page level: `_maybeShowDecision()` is called from the controller listener, a post-frame callback in `build`, and the tail of `initState`, guarded by `mounted`, `_decisionDialogOpen`, the phase, and `ModalRoute.of(context)?.isCurrent != true`. The guest re-offer question is answered explicitly: login's `context.go('/')` destroys the page, so the session is re-offered on the next timer-page entry — in the logged-in variant if authentication succeeded, in the guest variant if not. The contradictory build-driven sentence in §10 is replaced by a row describing the deferral. | §9 item 6, §2.4, §10, V24/V25 |
| 4 | HIGH | **Fixed, taking the review's preferred option.** `releaseIfIdle()` no longer disposes: it is `if (phase != idle) return; await _cues.stopAll();`. The players live for the process lifetime (~1.2 MB of decode work saved per page visit, NFR4), and `MeditationCuePlayer.dispose()` is documented in the interface as terminal with the `just_audio.dart:108`/`:938` citation. I7 is restated and V28 plus a unit test cover re-entering the page. | §6.1 (new paragraph), §6.5, I7, §13, V28 |
| 5 | MEDIUM | **Fixed as proposed.** `stopCues()`, `anyCuePlaying` and `cueCompleted` are added to `MeditationCuePlayer`; `pause(user)`'s side effect is changed from "pause start cue" to "stop start cue", which now agrees with the resume row's "do not replay the start cue". | §6.5, §6.2 |
| 6 | MEDIUM | **Fixed, taking the simpler half.** I5 is restated as focus held through `awaitingDecision` and released on the transition to `idle` and only there, with the end-cue reason spelled out. `cueCompleted` exists (finding 5) but is deliberately **not** used as an early-release trigger: the session is over, the release happens within seconds anyway, and one release site is easier to keep correct than two. | I5, §6.4 |
| 7 | MEDIUM | **Fixed as proposed.** `cuesReady` is removed from the public surface. Start stays enabled (NFR4) and sets `_pendingStartCue` when the cues are not loaded; `_flushPendingStartCue()` fires it at the end of the load if the session is still running and under 5 s old. | §6.5, §6.7, §9 item 3, §13 |
| 8 | MEDIUM | **Fixed as proposed.** `_finish` is reordered so the keep-alive is still playing under `playEnd()`, and is stopped by the `stopAll()` on the `awaitingDecision → idle` transition. §7.2 is updated to say the keep-alive runs through `ending`/`awaitingDecision`. The unit test asserts the call order. | §6.2 `_finish`, §7.2, §13 |
| 9 | MEDIUM | **Fixed as proposed.** `becomingNoisy` moves out of the transition table into a phase-independent rule — `stopCues()` in any phase, keep-alive untouched — with the `just_audio.dart:304-307` citation. V15b verifies an unplug during the end cue. | §6.2 (new paragraph + `any` row), D11, FR15, V15b, §13 |
| 10 | MEDIUM | **Fixed with the guard option.** All focus releases go through `_releaseFocus()`, which returns early when `EnhancedAudioPlayerService().isPlaying`. `_focusHeld` is cleared regardless so I5 stays honest and the next start/resume re-requests. The "meditation owns the session" alternative is stated and rejected with a reason. Recorded as D34 and invariant I10; V21b covers the interleaved case. | §6.4, D34, I10, AC20, V21b |
| 11 | MEDIUM | **Fixed as proposed.** The wakelock stays page-scoped: the page's controller listener enables it while `phase == running` and disables it otherwise, with an unconditional `disable()` in `dispose()`. The controller never calls `WakelockPlus`. D25's backlog note now records why. | §6.2 (wakelock paragraph), §6.1, D25, §9 item 1 |
| 12 | MEDIUM | **Fixed as proposed.** `showTimer` and `_resetTarget` are both written out, the square control's idle action is `_resetTarget`, and AC16/V27 assert the retained-duration-then-reset path. Recorded as D32. | §9 items 1–2, D32, AC16, V27 |
| 13 | MEDIUM | **Fixed as proposed.** `kMaxInterruptionPause = 15 min`: on app resume, an interruption pause at or beyond it ends the session with the elapsed it had at the interruption instead of resuming. AC5 and V6 now describe the locked-phone case explicitly, V7b tests it, and the unit-test list covers the 16-minute path. | §6.6, §7.5 step 1, §6.2, AC5, V6/V7b, §13 |
| 14 | NIT | **Fixed as proposed.** The `go_router` 14 claim is gone; the justification now says `PopScope` is the current framework API and is what `main_scaffold.dart:130` already uses, and notes that the project resolves `go_router` 12.1.3 (`pubspec.lock:775`) and that nothing here depends on it. | §9 item 6, §4 |
| 15 | NIT | **Fixed as proposed.** A1 now states that `initialize()` assigns `Locale(saved)` from `SharedPreferences` without validation (`localization_service.dart:58-62`), so the `?? 'english'` default is load-bearing. §5.1's code comment says the same, and §5.1 records the behavioural delta for `hi`/`kn` in the preloader. | A1, §5.1 |
| 16 | NIT | **Fixed as proposed.** The journal dialog is a `StatefulWidget` in `meditation_decision_dialog.dart` owning and disposing its own `TextEditingController`. Nothing about it touches the page state, and `main_scaffold.dart` is not involved at all. | §9 item 7, §15, §13 |
| 17 | NIT | **Fixed as proposed.** `pausedMs` is dropped from the schema and from the validation table; the restore recomputes `pausedTotal` from `elapsedMs` and `snapshotAt`, which is stated where the field used to be. | §8, §11 |
| 18 | NIT | **Fixed as proposed.** `running \| end() with elapsed < 5 s \| idle` discards silently — no dialog, no end cue, snapshot cleared, target retained. Noted beside the `durationSeconds` clamp in §11 and recorded as D33. AC17 and V23 are rewritten around it. | §6.2, §11, D33, AC17, V23, §13 |
| 19 | NIT | **Accepted — staged, as the review's second option.** `MainScaffold` is no longer touched. The dialog ships in the timer page with `barrierDismissible: false` + `PopScope`, which is user requirement 7 in full, and the controller singleton plus the snapshot mean nothing is lost while the page is away. FR16 is withdrawn from the requirements and backlogged, with §2.4 stating the two concrete consequences (late prompt on another tab; guest-login re-offer on next page entry) and the note that a future FR16 must use `MainScaffold` with the `ModalRoute.isCurrent` guard. This is also what retires finding 3's root-navigator hazard. | §2.4, FR12, §9 items 6 and 11, §15, V14/V24 |
| 20 | NIT | **Fixed as proposed.** V17's third clause is now "swipe up to the App Switcher and return → the dialog is still open and the pending duration is unchanged", with a note that a `showDialog` route is a `DialogRoute` and has no interactive back-swipe. | V17 |
| 21 | NIT | **Fixed as proposed.** §6.3 gains a paragraph stating that the `duck` filter is an Android-only path and that FR7 holds on iOS because a `playback` session is not interrupted by a notification chime, with the alarm/Siri caveat. V9 is split into V9a (Android) and V9b (iOS). | §6.3, FR7, AC6, V9a/V9b |

No finding is backlogged or rejected. Three are addressed in a form that differs from the review's
first suggestion, each stated above: finding 6 takes the single-release-site option rather than wiring
`cueCompleted` into an early release; finding 10 takes the guard rather than declaring the meditation
the session's owner; and finding 19 takes the staging option, which is what makes finding 3's fix a
page-local change instead of an app-wide one.
