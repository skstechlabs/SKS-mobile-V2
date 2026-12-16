# Meditation session lifted out of the timer page into a wall-clock state machine

The daily-sadhana meditation screen used to own its own players, ticker, interruption subscription
and save flow, which is why a locked screen stopped the clock, a phone call left the session wedged,
and a stray tap on the scrim threw away a finished session. This branch moves all of it into a
process-wide `MeditationSessionController` plus a `MeditationCuePlayer`, derives elapsed time from a
wall-clock start timestamp instead of counting ticks, resolves per-language start/end cues through a
fallback chain (`_telugu` → `_english` → legacy), and makes the post-session dialogs dismissible only
by Save or Discard. The timer page keeps its layout and design tokens and is now pure presentation.
This is the third pass; all three blocking findings and one non-blocking finding from pass 2 are
fixed in `8fc5ce4`.

**Watch for:** Discard pops the dialog *after* an async `discard()` completes with no in-flight guard,
so a double tap pops the route underneath it (confirmed); an incoming call during the ~22 s end cue
no longer pauses that cue, because the players run with `handleInterruptions: false` and the
controller ignores interruptions outside `running` (likely); a Pause landing inside the Start path's
await window leaves the start cue playing over a paused session (likely). None of these loses a
session or breaks a stated requirement. The 24-row device checklist that requirements 3, 4 and 6 are
really about remains unexecuted — no phone was available in this environment.

**Verdict**: APPROVED

## High-level view

The session is now a singleton `ChangeNotifier` with an explicit phase machine
(`idle → running → paused → ending → awaitingDecision`), deliberately outliving the page so that
navigating away, a rebuild or a lock cannot destroy it. Elapsed time is recomputed from
`startedAt` + accumulated pause intervals on every tick and on every app resume, so a sleeping device
no longer costs the user minutes; the 1 Hz ticker only repaints. The page's `dispose` quietens the
players only when nothing is in flight and never disposes them — `AudioPlayer.dispose()` is terminal,
which is what used to silence the cues on a second visit to the screen.

Cue language resolution has exactly one home, `meditationCueLanguage()` in
`meditation_cue_assets.dart`, reading `LocalizationService().currentLocale`. The cue player queries
the runtime asset manifest and walks `Meditation_{start,end}_{lang}.mp3` → `…_english.mp3` → the
legacy unsuffixed pair, so an unsupported language gets English rather than silence and the two
legacy files stay bundled as the last tier. The language is re-resolved at Start, not only at page
entry, which is what pass 2's blocking finding 1 was about.

Interruption policy lives entirely in the controller: the players are built with
`handleInterruptions: false` and `handleAudioSessionActivation: false`, duck events are ignored so a
notification chime cannot pause a session, and any interruption *end* resumes a non-user pause
regardless of the event's `shouldResume`, since iOS routinely omits it after a declined call. An
interruption keeps the Android focus request alive (abandoning it destroys the channel the regain
event arrives on) but clears `_focusHeld`, so every recovery path re-issues `setActive(true)` — the
fix for pass 2's blocking finding 2. A pause longer than 15 minutes ends the session instead of
resuming a meditation the user walked away from, and that bound is applied on both the event edge and
the app-resume path.

Background continuity rests on three things that are each individually weak: a held audio session, a
silent looping WAV played at volume 0, and a page-scoped wakelock. `ios/Runner/Info.plist` already
declared the `audio` background mode and the Android manifest already declared `WAKE_LOCK` /
`FOREGROUND_SERVICE` / `FOREGROUND_SERVICE_MEDIA_PLAYBACK`, so neither was touched and no new
dependency was added. The keep-alive is what keeps the end cue punctual behind a locked screen; if it
fails or is dropped, elapsed time and the ability to save still survive through wall-clock
reconciliation.

All three post-session dialogs carry `barrierDismissible: false` *and* `PopScope(canPop: false)`, so
neither the scrim nor the Android back gesture can discard a finished session. Save keeps the one
dialog open across a failure: the button disables with a spinner while the POST is in flight and a
failure shows an inline retry line with the session still pending. The wire format is untouched —
local naive ISO-8601, the same four fields.

Presentation of a pending decision is gated on `mounted`, on the page's route being current in its own
navigator, and on the root navigator having nothing above the shell. Those gates are what stop the
non-dismissible dialog being drawn over the login screen, but they also mean the dialog waits for the
page's next rebuild when the session finishes while another route sits on top, and the controller's
own notifications cannot trigger it.

<details>
<summary>Issues (6)</summary>

1. **Discard pops after an await** — `_onDiscard` and the guest dialog's Skip await an async
   `discard()` before popping, with the button still enabled, so a double tap pops the route beneath
   the dialog. Guard both with the in-flight flag the Save path already uses.
2. **End cue plays through an incoming call** — `_onInterruptionBegan` returns early outside
   `running` and the players have `handleInterruptions: false`, so nothing stops the end cue during a
   call. Call `_cues.stopCues()` before the phase gate, the way the becoming-noisy handler already
   does.
3. **Start cue can outlive an immediate Pause** — a Pause interleaving inside `playStart()`'s awaits
   leaves the greeting playing over a paused clock, because `stopStart()` ran before the cue began.
   Re-check the phase inside `MeditationCuePlayer._play`.
4. **Fixed 400 ms delay after the login round trip** — `_goToLogin` sleeps to outlast a route exit
   transition it does not own; a slower transition re-checks too early and drops the decision
   re-offer. Use a `RouteObserver`'s `didPopNext` or a router location listener instead.
5. **A pending decision can sit unpresented** — `_onControllerChanged` early-returns when the
   phase/pause/target triple is unchanged, so only a page rebuild re-offers a dialog that was gated
   out. Call `_maybeShowDecision()` before that early return.
6. **Device checklist unexecuted** — requirements 3, 4 and 6 (answered call, declined call, locked
   screen, headphone unplug, bhajan hand-off) have no hardware evidence. Run the 24 rows in
   `plan.md` on an Android phone and an iPhone in profile/release mode before shipping.

</details>

<details>
<summary>Details</summary>

### Discard pops after an await, with nothing guarding the second tap

`_onDiscard` awaits `controller.discard()` — which stops three players and calls `setActive(false)`
across a platform channel — and only then pops:

```dart
Future<void> _onDiscard() async {
  await _controller.discard();
  if (mounted) Navigator.pop(context);
}
```

`onPressed: _saving ? null : _onDiscard` disables the button only while a *save* is in flight, so
during the discard the button stays live. Two taps inside that window run `_onDiscard` twice; the
second `Navigator.pop(context)` fires while the dialog route is already popping, and `Navigator.pop`
targets the topmost *present* entry, which by then is the route below — the timer page itself. The
user lands on whatever is underneath instead of the idle meditation screen. The same shape appears in
the guest dialog's Skip handler.

### An incoming call no longer pauses the end cue

`_onInterruptionBegan` returns immediately unless the phase is `running`:

```dart
void _onInterruptionBegan({required bool permanent}) {
  if (_phase != MeditationPhase.running) return;
```

The end cue plays in `awaitingDecision`, and the players were built with
`handleInterruptions: false`, so just_audio will not pause them either. On main the end player used
just_audio's default interruption handling and was paused by the platform event. The result is that a
call arriving during the roughly 22-second end cue now talks over the ringtone on Android (iOS mutes
the hardware itself, so the cue is silently consumed rather than heard). The headphone-unplug path was
deliberately made phase-independent for exactly this reason — `becomingNoisyEventStream` calls
`stopCues()` in any phase — so the asymmetry looks like an oversight rather than a decision.

### Start cue can outlive an immediate Pause

`start()` returns synchronously and hands the audio to `_beginAudioForStart()`, which awaits focus,
a possible cue re-resolution and the keep-alive before checking the phase again:

```dart
await _requestFocus();
await _ensureCuesForCurrentLanguage(atSessionStart: true);
await _cues.startKeepAlive();
if (_phase != MeditationPhase.running) return;
if (_cues.availability[MeditationCue.start] == true) {
  unawaited(_cues.playStart());
```

`pause()` can still interleave after that check, inside `playStart()`'s own `seek`/`play` awaits.
`pause()` calls `stopStart()`, which short-circuits on `if (!player.playing) return` because the cue
has not begun yet, and the `play()` that follows is unconditional — leaving the greeting playing over
a paused clock with no further stop. The window is a few milliseconds on a warm path but widens on a
cold start, where `_requestFocus` and `prepare()` are both inside it.

### The login round trip leans on a fixed delay

```dart
await context.push('/login');
await Future<void>.delayed(const Duration(milliseconds: 400));
if (!mounted) return;
_maybeShowDecision();
```

The comment is honest about why — the push future resolves as the route starts popping, so the
navigator still reports it for the length of the exit transition — but 400 ms is a guess against a
transition duration the framework owns, and a slower device re-checks too early and silently drops
the re-offer. The session survives (it stays in `awaitingDecision` and the next page entry re-offers
it), so this is a reliability nick rather than a data risk.

### Elapsed, end timestamps and the API payload

`_computeElapsed()` is `now - startedAt - pausedTotal`, floored at the last observed value so the
clock cannot run backwards and clamped to the target so a countdown cannot overshoot. `_finish`
derives `endedAt = startedAt + elapsed + pausedTotal`, so a session interrupted by a 25-minute call
reports a start and end 25 minutes apart with a much smaller duration; that mismatch already existed
on main, so the server sees nothing new. The countdown floor the old `_seconds = 0` reset provided
survives as `(target - elapsed.inSeconds).clamp(0, target)` in both the controller's
`remainingOrElapsedSeconds` and the page's `ValueListenableBuilder`.

### Why the end cue's completion is trustworthy

Focus and the keep-alive are held past `_finish` until the end cue actually finishes —
`_playEndCue()` awaits `playEnd()`, with a 40 s watchdog, both funnelling into an idempotent
`_settleAfterEndCue()` — and never merely while the user decides. That the future means "cue
finished" rests on a non-obvious detail: `MeditationCuePlayer._play` pauses before seeking, because
just_audio's `play()` returns immediately when `playing` is already true, which it stays after a cue
completes. The earlier stream-based version replayed a stale `completed` value from a
`BehaviorSubject` and would have torn the audio down mid-cue from the second session onward.

### Dialog gating and the route stack

```
root navigator ── ShellRoute page ── shell navigator ── /meditation/timer
                                                     └─ /profile, /login, … (pushed)
       └─ showDialog(useRootNavigator: true) → decision dialog
```

Every `GoRoute` in `router.dart` leaves `parentNavigatorKey` unset, so pushes from inside the shell
land in the shell's navigator while `showDialog` targets the root navigator. `_maybeShowDecision`
gates on both `ModalRoute.of(context)?.isCurrent` (catches a route pushed above the page in the shell
navigator, which is where `/login` and `/profile` actually go) and
`Navigator.of(context, rootNavigator: true).canPop()` (catches the same situation if a route is ever
given a root parent key), which makes the behaviour independent of which navigator a future route
attaches to.

The cost is that a session finishing while another route is on top defers the dialog to the page's
next rebuild. go_router rebuilds the entire route tree on every navigation event, so popping the route
above normally produces that rebuild and the `build`-time post-frame callback fires the dialog. If it
ever does not, the user is left on a timer view frozen in `awaitingDecision` with inert Start/Stop
controls, recoverable only by leaving and re-entering the page so `initState` re-offers the decision:
the controller's `notifyListeners` path cannot rescue it, because `_onControllerChanged` early-returns
when the phase/pause/target triple is unchanged.

### Device behaviour is still unverified

`verification-notes.md` is a real gate as far as it goes: analyzer output identical to the 31-issue
baseline with zero errors and nothing attributed to the four new files, all four MP3s plus the
keep-alive present in both the runtime asset manifest and the debug APK, `en.json`/`te.json` key
parity, the theme-token scan passing 49/49 after the paused-state shadow moved to `colors.scrim`, and
successful Android and iOS simulator builds. The two failing suite tests are pre-existing and
unrelated.

What none of it touches is the 24-row device checklist in `plan.md`. The three blocking fixes from
pass 2 live precisely there — whether `setActive(true)` after an iOS interruption really does restore
the keep-alive and the end cue can only be settled on hardware, in profile or release mode. This is an
evidence gap rather than a defect, but it is the gap that matters most for requirements 3, 4 and 6.

### Carried over from pass 2, accepted

Three earlier items were consciously declined with reasons that hold. The retained target duration
after Save/Discard matches `plan.md`'s device-checklist row 22 and agrees with the sub-5 s discard
path. `recordMeditationSession` has no idempotency key, so an ambiguous failure followed by a retry
can double-post; the wire format is out of scope and the in-flight disable covers the double tap. The
volume-0 keep-alive is a known App Store guideline 2.5.4 risk with a documented fallback that costs
only the end cue's punctuality while locked.

### Scope

`pubspec.yaml` gains only asset lines and comments, no dependency, and no unrelated file rides along.
The `audio_session` configuration installed process-wide matches `AudioSessionConfiguration.music()`
(`audio_session-0.1.25/lib/src/core.dart:548-557`) field for field, adding only
`notifyOthersOnDeactivation` and an explicit `androidWillPauseWhenDucked: false` that the fallback
already resolved to, so the bhajan player's session is unchanged; `_releaseFocus()` additionally
refuses to deactivate the shared session while `EnhancedAudioPlayerService` is playing, which main did
not check. The three unused `_build*` helpers and `_presets` are pre-existing dead code left in place.

</details>

<details>
<summary>File map</summary>

- `lib/features/meditation/meditation_session_controller.dart` (new) — the phase machine: wall-clock
  elapsed, focus policy, interruption handling, reconciliation, save/discard.
- `lib/features/meditation/meditation_cue_player.dart` (new) — three never-disposed players, manifest
  tier resolution, silent keep-alive; nothing throws.
- `lib/features/meditation/meditation_decision_dialog.dart` (new) — Save/Discard, guest and journal
  dialogs, all non-dismissible in both directions.
- `lib/core/services/meditation_cue_assets.dart` (new) — the single language → cue-token map.
- `lib/features/meditation/meditation_timer_page.dart` — session engine deleted, now renders the
  controller and forwards taps; page-scoped wakelock; decision presentation gates.
- `assets/translations/{en,te}.json` — three new `meditation_*` keys.
- `pubspec.yaml` — four cue MP3s and the keep-alive WAV declared.
- `assets/audio/Meditation_{start,end}_{english,telugu}.mp3`, `assets/audio/silence_10s.wav` —
  force-added past `.gitignore:103`.

Full diff: `git -C ".worktrees/meditation-fixes" diff main...HEAD`

</details>
