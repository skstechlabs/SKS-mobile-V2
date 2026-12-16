# Design review — Meditation timer: audio cues, interruption handling, lifecycle continuity

**Design reviewed:** `.agents/tasks/meditation-audio-lifecycle-fixes/design.md` (Revision 3)
**Codebase:** `/Users/srinath/SKS Techlabs/SKS-mobile-V2/.worktrees/meditation-fixes` @ `f2cf2f4`
**Verdict:** CHANGES_REQUESTED — 2 HIGH, 7 MEDIUM, 9 NIT

Revision 3 is a large improvement over revision 2. The interruption matrix, the wall-clock elapsed
model, the `becomingNoisy` rule and the focus-release guard were all re-verified against
`audio_session-0.1.25` and `just_audio-0.9.46` and are correct as written. The findings below are
what is left: one lifecycle hole that holds the audio session open indefinitely, one architectural
claim (`NFR5`) that the stated test seam cannot deliver, a handful of under-specified UI rewiring
details, and a wire-format change nobody flagged.

---

## Findings

### 1. HIGH — The silent keep-alive and the audio focus are held for the whole of `awaitingDecision`, which §2.4 allows to last 48 hours

**Where:** §6.2 (`_finish` step 7 and the "keep-alive is stopped on the `awaitingDecision → idle`
transition" paragraph), invariant I5, §2.4 (deferred prompt), §7.2 (App Store 2.5.4 mitigation).

**Problem.** Three statements in the design are each defensible alone and incompatible together:

- §2.4 accepts that a session completing while the user is on another tab, or with the phone locked
  and the page disposed, is **not** prompted. It "sits in `awaitingDecision` with its snapshot on
  disk and is offered the moment the user next opens the timer page, for up to 48 h."
- §6.2 `_finish` step 7 and §7.2 say the keep-alive (`silence_10s.wav`, `LoopMode.one`, volume 0)
  keeps playing through `ending` **and** `awaitingDecision`, and is stopped only by the `stopAll()`
  in `save()` / `discard()` / `deferToLogin()`. I5 says focus is released "on the transition to
  `idle` and only there".
- §7.2's guideline-2.5.4 mitigation claims "the silence is scoped to a user-initiated session and
  stops at `idle`".

So a countdown that completes while the user is on the Home tab leaves the app looping silence and
holding `AndroidAudioFocusGainType.gain` / an active `AVAudioSession` **until the user next opens the
timer page** — possibly never in this launch. Consequences that are not stated anywhere:

- On Android the app holds `AUDIOFOCUS_GAIN`, which tells other media apps to stop, not duck, for
  that whole period. Because all three players are constructed `handleInterruptions: false`
  (§6.1 — verified against `just_audio.dart:302-348`, where the per-player subscriptions live inside
  `if (handleInterruptions)`), nothing stops the keep-alive when another app subsequently takes
  focus either: the controller's own begin-edge handler is phase-gated on `running`.
- On iOS the app stays alive in the background playing silence indefinitely. This is precisely the
  2.5.4 pattern §7.2 claims to have scoped away.
- Battery drain and an occupied audio route with no audible output and no way for the user to tell
  why.

**Fix.** Stop the keep-alive and release focus when the end cue finishes, not on the transition to
`idle`. `MeditationCuePlayer.cueCompleted` already exists in §6.5 for exactly this. In `_finish`,
replace step 7's bare `unawaited(_cues.playEnd())` with:

```dart
// step 7
unawaited(_cues.playEnd());
_endCueWatchdog?.cancel();
_endCueDone?.cancel();
// Whichever fires first; both are idempotent.
_endCueDone = _cues.cueCompleted.listen((_) => _settleAfterEndCue());
_endCueWatchdog = Timer(const Duration(seconds: 40), _settleAfterEndCue);

Future<void> _settleAfterEndCue() async {
  _endCueWatchdog?.cancel();
  await _endCueDone?.cancel();
  if (phase != MeditationPhase.awaitingDecision) return;  // already idle
  await _cues.pauseKeepAlive();
  await _releaseFocus();
}
```

40 s is the ~22 s end cue plus headroom; make it a named constant beside `kMaxInterruptionPause`.
Then restate I5 as:

> Audio focus is held while `phase ∈ {running, paused(interruption), paused(permanentAudioLoss),
> ending}`, and in `awaitingDecision` only while the end cue is still playing. It is released by
> `_settleAfterEndCue()`, by the transition to `idle`, and by `pause(user)`.

Also add to §8 step 4 that a snapshot restored directly into `awaitingDecision` starts **no**
keep-alive and requests **no** focus (today I5 silently claims otherwise, see NIT 16), and update
§7.2's 2.5.4 paragraph so it no longer claims the silence stops at `idle`.

---

### 2. HIGH — §13's unit-test plan and NFR5 are not achievable with the `forTest` seam the design defines

**Where:** §6.1 (`MeditationSessionController.forTest`), NFR5, §13, AC21.

**Problem.** `forTest` injects exactly three collaborators: `now`, `cues`, `store`. The controller as
specified also reaches, un-injected, for:

| Call | Where in the design | Why it breaks a pure-Dart test |
|---|---|---|
| `AudioSession.instance` + `setActive` | `start()`, `resume()`, `_releaseFocus()`, `_configureAudioSession()` | `MethodChannel('com.ryanheise.audio_session')` → `MissingPluginException` in `flutter_test` unless every channel is hand-mocked |
| `Platform.isAndroid` | §6.3 interruption handler | In `flutter_test` this reports the **host** OS (macOS here), so it is always `false`. §13's "begin-`unknown` on Android → `paused(permanentAudioLoss)`" assertion cannot be written at all, and "begin-`unknown` on iOS → `paused(interruption)`" passes for the wrong reason |
| `AuthState().uid` | `start()` (§6.2), I8 | Singleton reading Firebase auth state |
| `EnhancedAudioPlayerService().isPlaying` / `.pause()` | `start()`, `_releaseFocus()` (§6.4) | Singleton that lazily constructs a `just_audio` `AudioPlayer` |
| `WidgetsBinding.instance.addObserver(this)` | `ensurePrepared()` (§7.5) | Needs a binding; and §13 wants `reconcile()` driven directly, which is fine, but the registration is not |

§13 is explicitly the *only* verification for the interruption matrix ("a phone call cannot be
simulated in CI"), and the `end-unknown → running` assertion is named as "the regression this test
exists to catch" — i.e. the bug revision 3 just fixed. With the seam as specified, that test cannot
be written, so the regression guard does not exist. NFR5 ("unit-testable without platform channels")
is asserted but not met, and AC21 ("the new controller's unit tests pass") is unsatisfiable for the
rows that matter.

**Fix.** Widen the seam. Add three injectable collaborators and one flag to both constructors:

```dart
abstract class MeditationAudioFocus {           // test seam
  Future<void> configure();
  Future<bool> setActive(bool active);
  Stream<AudioInterruptionEvent> get interruptionEvents;
  Stream<void> get becomingNoisyEvents;
}

MeditationSessionController._()
    : _now = DateTime.now,
      _cues = JustAudioCuePlayer(),
      _store = SharedPrefsSessionStore(),
      _focus = AudioSessionFocus(),
      _isAndroid = !kIsWeb && Platform.isAndroid,
      _currentUid = (() => AuthState().uid),
      _otherPlayerIsPlaying = (() => bhajan.EnhancedAudioPlayerService().isPlaying),
      _pauseOtherPlayer = (() => bhajan.EnhancedAudioPlayerService().pause());

@visibleForTesting
MeditationSessionController.forTest({
  required DateTime Function() now,
  required MeditationCuePlayer cues,
  required MeditationSessionStore store,
  required MeditationAudioFocus focus,
  bool isAndroid = true,
  String? Function()? currentUid,
  bool Function()? otherPlayerIsPlaying,
  Future<void> Function()? pauseOtherPlayer,
});
```

and move `_registerLifecycleObserver()` behind a `bool registerLifecycleObserver = true` parameter so
`forTest` skips it and §13 drives `reconcile()` directly. Add a §13 row asserting that `start()` on a
`forTest` controller performs no platform-channel call.

---

### 3. MEDIUM — The 15-minute interruption bound is applied only on app-resume, not on the interruption-end path, contradicting FR5 and §6.6

**Where:** §6.2 transition table (`paused(interruption)` | interruption **end** | `running`), §6.6,
§7.5 step 1, FR5.

**Problem.** FR5 states the bound as a general rule ("The one bounded exception is section 6.6: an
interruption pause longer than 15 minutes ends the session rather than resuming it") and §6.6 frames
it as a property of interruption pauses. But the bound is implemented in exactly one place —
`reconcile()` step 1, reached only from `AppLifecycleState.resumed`. The transition-table row for an
interruption **end** event has no bound at all.

That gap is reachable on Android, which is the platform that *does* reliably deliver the end edge.
`AUDIOFOCUS_LOSS_TRANSIENT` → `(true, pause)` on answer, `AUDIOFOCUS_GAIN` → `(false, pause)` on
hang-up (verified, `core.dart:254-285`). A 40-minute call delivers `gain` while our process is still
alive and never backgrounded long enough to matter, so the session resumes after 40 minutes with 2
minutes of elapsed — the exact outcome §6.6 exists to prevent, and §6.6's own justification ("longer
than any plausible call") is what the case violates.

**Fix.** Route both triggers through one helper and bound both:

```dart
void _resumeFromInterruption() {
  if (phase != MeditationPhase.paused) return;
  if (pauseReason == PauseReason.user) return;
  final span = _now().difference(pausedAt!);
  if (span >= kMaxInterruptionPause) {
    _finish(completed: false);   // §6.6 — elapsed as of the interruption
    return;
  }
  resume();
}
```

Call it from `_onInterruptionEnded()` and from `reconcile()` step 1, and update the §6.2 table row to
read `paused(interruption) | interruption end | running or ending | _resumeFromInterruption()`.
Add a §13 row: an interruption-end event arriving after a 16-minute simulated pause ends the session
rather than resuming it.

---

### 4. MEDIUM — §9 item 1's `_seconds → remainingOrElapsedSeconds` substitution is wrong at three of its call sites

**Where:** §9 item 1, against `meditation_timer_page.dart:961-966`, `:1026-1028`, `:1051`.

**Problem.** The blanket rule "`_seconds` → `controller.remainingOrElapsedSeconds`" plus "the clock
`Text` at `:962` becomes a `ValueListenableBuilder<Duration>` over `controller.elapsedListenable`"
does not survive contact with the three places `_seconds` is actually read:

1. **The clock (`:961-966`)** reads
   `_isRunning || _seconds > 0 ? _formatDuration(_seconds) : _targetSeconds > 0 ? _formatDuration(_targetSeconds) : _formatDuration(0)`.
   `elapsedListenable` carries **elapsed**, not remaining. An implementer following §9 item 1
   literally writes `Text(_formatDuration(elapsed.inSeconds))` and a countdown counts **up**. The
   design never says how to derive the displayed value inside the builder.
2. **The stop-button visibility guard (`:1026-1028`)**, `if (_isRunning || _seconds > 0 || _targetSeconds > 0)`,
   is not mentioned at all; §9 item 2 only redefines the button's *action*.
3. **The duration-picker button guard (`:1051`)**, `if (!_isRunning && _seconds == 0)`. Today, in the
   "duration set, not yet started" state, `_seconds == 0` so the picker **is** shown. Under the
   substitution, `remainingOrElapsedSeconds == targetSeconds == 600 ≠ 0`, so the picker
   **disappears** — both in that pre-start state and in the new D28 "duration retained after a
   session" state that AC16/V27 require. The user can then only Reset, never re-pick, which is a
   regression this design introduces.

**Fix.** Replace the blanket rule with the three explicit expressions:

```dart
// clock, inside ValueListenableBuilder<Duration>(valueListenable: c.elapsedListenable)
final shownSeconds = c.targetSeconds > 0
    ? (c.targetSeconds - elapsed.inSeconds).clamp(0, c.targetSeconds)
    : elapsed.inSeconds;
Text(_formatDuration(shownSeconds));

// stop / reset button visibility (:1026)
final showStopOrReset = c.phase != MeditationPhase.idle || c.targetSeconds > 0;

// duration-picker button visibility (:1051)
final showDurationPicker = c.phase == MeditationPhase.idle;
```

and add an AC/V row: in the idle-with-retained-target state both the Reset control and the Set-duration
control are present.

---

### 5. MEDIUM — The square control is cited at `:446`; it is at `:1031`, and §17 records the correction backwards

**Where:** D3 table row D12 ("`:446`"), §9 item 2 ("**Square control** (`:446`)"), §17 preamble.

**Problem.** `_isRunning ? _stopTimer : _resetTimer` is at `meditation_timer_page.dart:1031`, inside
`_buildFooterPanel`. Line `446` is `_seconds = 0;` inside `_handleSessionEnd`'s reset block
(`:440-450`). Verified by grep: `_isRunning ? _stopTimer` occurs exactly once in the file, at 1031.

§17 compounds it: it lists "the square control is at `:446`, not `:1031`" among the line-number
corrections it claims to have adopted from the previous review — the correction is inverted, and §3
opens with "Every defect below was read in the source at the cited line", so the citation reads as
verified when it is not. An implementer opening `:446` to apply §9 item 2 edits the session-reset
block instead of the control.

**Fix.** Change D12 and §9 item 2 to cite `:1031`, and drop the inverted sentence from §17. While
there: the visibility guard that wraps that control is at `:1026-1028` (see finding 4).

---

### 6. MEDIUM — Who resolves the cue tier chain is undefined: `_loadCues(lang)` on the controller vs `MeditationCuePlayer.prepare(language)`

**Where:** §5.2 (`_ensureCuesForCurrentLanguage` calls `await _loadCues(lang)`), §6.5
(`abstract class MeditationCuePlayer { Future<void> prepare(String language); ... Map<MeditationCue, bool> get availability; }`),
§10 (the `setAsset`/`setFilePath` error row).

**Problem.** `_loadCues(lang)` is referenced in pseudocode and never defined, and the interface
exposes a separate `prepare(String language)`. Two readings are equally supported:

- the controller reads the asset manifest, does `File.exists()`, picks a tier and hands the player a
  resolved source — but then `MeditationCuePlayer` has no method that accepts a source, only
  `prepare(language)`; or
- `JustAudioCuePlayer.prepare()` owns the whole four-tier chain — but then the §13 test "cue tier
  selection with a stubbed asset manifest" has to stub the manifest inside the *production* player,
  not inside the injected fake, and the fake player in every other test needs its own tier logic.

The design also never states which component owns `availability`'s per-cue booleans, nor whether a
tier-2 `File.exists()` result is cached across language switches.

**Fix.** Pick the second reading and say so, with the resolver split out so it is testable without a
player:

```dart
/// Pure; no AudioPlayer. Unit-tested with a stubbed manifest + a fake file probe.
class MeditationCueResolver {
  MeditationCueResolver({AssetManifest? manifest, FileProbe? probe});
  /// Tier 1→4 of §5.2. Returns null only when every tier is absent.
  Future<CueSource?> resolve(MeditationCue cue, String language);
}

// JustAudioCuePlayer.prepare(language) is then:
//   for each cue: source = await _resolver.resolve(cue, language);
//                 source == null ? availability[cue] = false
//                                : await player.setAsset/setFilePath(source);
//   prepare() throws nothing; it records per-cue availability and returns.
```

State that `prepare()` is the only tier-resolving entry point, that `_loadCues(lang)` in §5.2's
pseudocode is literally `await _cues.prepare(lang)` followed by reading `_cues.availability`, and that
`_cuesLoaded` means "every cue in `availability` is true". Cache the manifest once per process and
the resolved sources per `(cue, language)`.

---

### 7. MEDIUM — `_flushPendingStartCue()` runs after a *failed* cue load and consumes `_pendingStartCue`, so the start cue is lost for good

**Where:** §5.2 (`_ensureCuesForCurrentLanguage` ends with `_flushPendingStartCue();` unconditionally),
§6.7, §10 (cue `setAsset` error row).

**Problem.** §5.2's pseudocode calls `_flushPendingStartCue()` immediately after `await _loadCues(lang)`
with no success test, and §6.7's `_flushPendingStartCue()` clears `_pendingStartCue = false` before it
checks anything about the player. §10 says a failed `setAsset` leaves `_cuesLoaded == false` so
"`ensurePrepared()`'s tail retries it". But the first (failed) load has already consumed the pending
flag, so when the retry succeeds, nothing fires the cue — the user who tapped Start inside the load
window gets a silent session even though the retry worked. This is requirement 1 failing silently,
with only a `debugPrint` to show for it.

**Fix.** Guard the flush and only consume the flag when a cue is actually issued:

```dart
void _flushPendingStartCue() {
  if (!_pendingStartCue) return;
  if (!_cuesLoaded) return;                 // keep the flag for the retry
  if (phase != MeditationPhase.running) { _pendingStartCue = false; return; }
  if (elapsed >= const Duration(seconds: 5)) { _pendingStartCue = false; return; }
  _pendingStartCue = false;
  unawaited(_cues.playStart());
}
```

Add the §13 row: a first `prepare()` that fails followed by a successful retry inside the 5 s window
plays the start cue exactly once.

---

### 8. MEDIUM — The design silently changes the `/api/meditation/sessions` timestamp wire format from local-naive to UTC

**Where:** §6.5 (`SessionResult.toJson` → `startedAt.toUtc().toIso8601String()`), §11 ("`startedAt` /
`endedAt` sent to the API | required ISO-8601 UTC"), §2.4 ("Server-side changes to
`/api/meditation/sessions` ... out of scope").

**Problem.** Today the page sends local wall-clock with no offset:
`startTime.toIso8601String()` on a `DateTime.now()` (`meditation_timer_page.dart:534-536`), e.g.
`2025-01-14T07:12:03.000`. The design mandates UTC, e.g. `2025-01-14T01:42:03.000Z`. Nothing in §9
item 8 or §10 says where the conversion happens in `save()`, and §11's rule applies it to the API
call, not just the snapshot.

For IST (+05:30) this moves any session started between 00:00 and 05:30 local onto the **previous
calendar day** in UTC. The meditation service computes streaks and the history/journey day buckets
server-side; `sks-meditation-service` is not in this repository, so whether it parses the offset and
buckets in the user's timezone or naively slices `started_at[0:10]` is **unverified**. If it is
naive, early-morning sadhana sessions — the most likely time for this feature's users — land on the
wrong day and break streaks, and §2.4 forbids fixing it server-side.

**Fix.** Keep the wire format unchanged and confine UTC to the snapshot. In §6.5 add a second
serializer and say which one each caller uses:

```dart
/// On-disk snapshot: always UTC, so a restore is timezone-independent.
Map<String, dynamic> toJson() => { 'startedAt': startedAt.toUtc().toIso8601String(), ... };

/// Wire format for recordMeditationSession — unchanged from the current page
/// (local wall clock, no offset). Do not switch this to UTC without first
/// confirming how sks-meditation-service buckets started_at by day.
String get apiStartTime => startedAt.toLocal().toIso8601String();
String get apiEndTime   => endedAt.toLocal().toIso8601String();
```

and change §11's row to "`startedAt`/`endedAt` sent to the API: ISO-8601 **local**, matching the
current payload; `endedAt > startedAt`". If UTC is genuinely wanted, make confirming the server's
bucketing a prerequisite alongside P1.

---

### 9. MEDIUM — FR12's save-retry can duplicate a session the server already committed

**Where:** FR12, §6.2 (`awaitingDecision | save()` row), §9 item 9, §10 (the two
`recordMeditationSession` rows), I6.

**Problem.** The design converts a failed save from "dropped" to "retryable", which is the right call
for requirement 7. But every failure mode is treated as "the server did not record it". A Dio
timeout, a TLS reset after the request was accepted, or a 5xx behind a proxy that already committed
all leave `phase == awaitingDecision` with the snapshot intact; the user taps Save again and a
**second** row appears in meditation history for the same session. `recordMeditationSession`
(`api_service.dart:1080-1106`) sends no idempotency key or client-side id, and AC/V18 ("tap Save with
the network back on → it appears in meditation history") would pass while silently double-counting.
This conflicts with FR13's "at most one saved session" and with I6's "either recorded on the server or
still pending".

**Fix.** Distinguish "definitely not recorded" from "unknown", and dedupe before retrying:

- Treat `{'success': false}` with a server message (including the null-token case at `:1086-1088`) and
  a connection-refused/DNS failure as *not recorded* → straight retry.
- Treat a timeout or a 5xx as *unknown* → before re-posting, `GET /api/meditation/sessions` for the
  session's day and skip the upload if a row with the same `duration_seconds` and a `started_at`
  within ±60 s already exists; only then post.
- Record the decision in §10 as two separate rows and assert it in §13 with a store/API fake.

If a read-before-write is judged too costly, the alternative is explicit: state in §10 that a
timeout-then-retry may duplicate, and add a V-row that checks history for duplicates after V18.
Silently inheriting the risk is what this finding blocks.

---

### 10. NIT — Android's ringtone path probably never pauses the session, which contradicts how AC5/V6 describe it

**Where:** §6.3, AC5, V6, V7.

AC5 and V6 read "on **Android** the timer is running again within 2 s of the ringing stopping", which
implies it paused while ringing. But Android telephony requests `AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK`
for the ringtone on most OEMs; with `androidWillPauseWhenDucked: false` that maps to
`AudioInterruptionType.duck` (verified, `core.dart:274-282`), which §6.3 filters out. So the session
most likely keeps running through the ringing and pauses only if the user answers
(`GAIN_TRANSIENT` → `pause`). That is the desired behaviour for FR4/FR5, but the acceptance criteria
describe a resume that never happens because no pause happened.

**Fix.** Reword AC5/V6/V7 for Android to "the timer does not pause while the phone rings; if the call
is answered it pauses on answer and resumes within ~2 s of hang-up; if it rings out the timer never
stopped", and keep the "running again within 2 s" wording for the `lossTransient` case only.

---

### 11. NIT — `avAudioSessionSetActiveOptions: notifyOthersOnDeactivation` is process-wide, not "only affects *our* deactivation"

**Where:** §6.4, first bullet.

`AudioSession.configure()` installs one `_configuration` for the process, and `setActive` reads
`configuration.avAudioSessionSetActiveOptions` for **every** caller (`core.dart:232-240`). The bhajan
stack also deactivates (`audio_service-0.18.18/lib/audio_service.dart:1721-1727`). The option is
benign — arguably an improvement — but the justification as written is wrong, and NFR3 is the
requirement it is defending.

**Fix.** Reword to "it applies to every `setActive(false)` in the process, including
`audio_service`'s; the effect is that other apps are told they may resume, which is correct for the
bhajan player too."

---

### 12. NIT — `login_screen.dart:379` is not `context.go('/')`

**Where:** §2.4 (guest-login consequence), §9 item 5.

Line 379 is `context.go(done ? '/' : '/onboarding');`, and the branch above it
(`:375`) goes to `/profile-setup` or `/language-selection`. The design's conclusion — the timer page
is destroyed and the pending session is re-offered on the next page entry — holds for all four
destinations, but the citation states one of them as if it were the only path.

**Fix.** "Login's success path calls `context.go(...)` to one of `/`, `/onboarding`,
`/profile-setup` or `/language-selection` (`login_screen.dart:375-380`); all four replace the shell
route and destroy the timer page."

---

### 13. NIT — `SessionResult.completed` and `.uid` are never sent to the API and the design does not say so

**Where:** §6.5, §9 item 8.

`recordMeditationSession` accepts only `startTime`, `endTime`, `durationSeconds`, `notes`
(`api_service.dart:1080-1085`). `completed` and `uid` are snapshot-only fields. A reader of §6.5 can
reasonably expect them on the wire, and §2.4 rules out server changes.

**Fix.** Add one line to §6.5: "`completed` and `uid` exist for the snapshot and for the dialog's
copy; neither is sent to `/api/meditation/sessions`, which accepts only the four fields at
`api_service.dart:1081-1085`."

---

### 14. NIT — `backgroundContinuityDegraded` is exposed with no consumer, the same defect that got `cuesReady` removed

**Where:** §6.5 (`bool get backgroundContinuityDegraded; // §10`), §10 (keep-alive row).

Revision 3 removed `cuesReady` because nothing consumed it (prior finding 7). `backgroundContinuityDegraded`
is in the same position: §10 sets it, §6.5 exposes it under "observation" with a pointer to §10, and
no UI, log or test reads it. §13 does not assert it either.

**Fix.** Either drop it from the public surface and keep the `debugPrint`, or give it one consumer —
e.g. §9 shows a one-time snackbar `meditation_background_degraded` on the first `running` frame when
it is true, and §13 asserts it is set when the keep-alive `setAsset` fails.

---

### 15. NIT — Cross-process snapshot restore, uid attribution and `deferToLogin()` exceed any stated requirement

**Where:** §8, I8, §6.2 (`deferToLogin()`), D29.

The user's seven fixes are language cues, call handling, lock-screen continuity and a non-dismissible
dialog. The controller singleton (FR10) plus a non-dismissible dialog already satisfies "users should
not loose saving sessions" for every in-process case. The 48-hour cross-launch restore, the
per-account `uid` attribution (I8, V26) and the guest `deferToLogin()` re-offer path add a persistence
schema, eleven validation rules in §11, and roughly a third of §13's test list for a kill-the-app case
no requirement mentions, against a request that asked for the fix "a bit faster".

Not wrong, and §8 is coherent — but worth an explicit decision rather than absorbing it silently.

**Fix.** Either state in §2.5 that cross-process restore is a deliberate addition beyond the stated
requirements and why it is worth the cost, or split §8 (and its §11 rows, §13 rows, V12/V25/V26) into
a follow-up task and ship revision 3 without the store — the dialog and the singleton cover
requirement 7 on their own.

---

### 16. NIT — After a snapshot restore into `awaitingDecision`, I5 is false and nothing re-establishes it

**Where:** §8 step 4, §7.5 `reconcile()` steps 4-5, I5.

A restore into `awaitingDecision` sets the phase without requesting focus (`reconcile()` steps 4 and
5 are gated on `phase == running`) and without starting the keep-alive. I5 as written claims focus is
held throughout `awaitingDecision`, so the invariant is violated on every restored pending session.
Harmless in practice — `save()`'s `_releaseFocus()` tolerates `_focusHeld == false` — but an
invariant that is routinely false is not an invariant.

**Fix.** Folded into finding 1's restatement of I5; additionally add to §8 step 4: "no focus request
and no keep-alive — the session already ended in a previous process and there is no cue to play."

---

### 17. NIT — Line-number drift in several citations

**Where:** throughout §3 and §5.1.

Verified against the worktree; each is off by one to three lines. None changes the substance, but §3
claims every line was read.

| Design says | Actual |
|---|---|
| `localization_service.dart:26-29` (`supportedLocales`) | `:29-32` |
| `localization_service.dart:58-62` (`_currentLocale = Locale(saved)`) | `:59-63` |
| `localization_service.dart:90-95` (`changeLanguage` coercion) | `:89-93` |
| `meditation_timer_page.dart:107` (the `duck` filter) | `:106` |
| `enhanced_audio_player_service.dart:326-332` (`isPlaying`) | `:327-333` |
| `just_audio.dart:2524` (`SilenceAudioSource` "Android only") | `:2525` |
| `audio_session/core.dart:65-80` (iOS mapping) | `:64-80` |
| `api_service.dart:1092-1105` (payload) | `:1098-1106` |
| `main_scaffold.dart:130` (`PopScope`) | `:131` |

**Fix.** Correct them, or drop the per-line precision in §3's preamble to "read in the source" without
the line claim.

---

### 18. NIT — Requirement 3 asks for a manual resume after an answered call; the design auto-resumes

**Where:** §6.3 ("Reconciling FR4 and FR5"), FR4, original request item 3.

The user wrote "meditation should be paused and user can resume and continue the meditation". §6.3
chooses auto-resume on any interruption end, reasoning that the OS cannot distinguish answered from
ignored (A2 — verified: `core.dart:64-80` and `:254-285` emit the same end edge for both). The
reasoning is sound and the alternatives are correctly rejected, but the chosen behaviour is a
deliberate departure from the literal request and the user has not seen it stated.

**Fix.** Add one line to FR4 making the departure explicit and checkable: "The session resumes
automatically when the call ends; it does **not** wait for a Resume tap, because the OS reports an
answered and an unanswered call identically (A2). Surface it in the UI with the paused state showing
'Paused — resumes when the call ends'." Flag it to the user before implementation so it is a decision
rather than a surprise.

---

## Verified assumptions

Read in the sources named, all confirmed:

| Claim | Evidence |
|---|---|
| D3 — the four language cue files do not exist | `ls assets/audio/` shows only `Meditation_start.mp3`, `Meditation_end.mp3` plus bhajans/guided tracks |
| D2 — only the two legacy cues are declared | `pubspec.yaml:241-242` |
| iOS `UIBackgroundModes` already contains `audio`, no edit needed | `ios/Runner/Info.plist:60-64`, `audio` at `:63` |
| Android permissions and the `AudioService` declaration already present | `AndroidManifest.xml:35`, `:36`, `:37`, service at `:103` |
| iOS interruption mapping: `began` → `(true, unknown)` when `wasSuspended != true`; `ended` → `(false, pause)` with `shouldResume`, `(false, unknown)` without | `audio_session-0.1.25/lib/src/core.dart:64-80` |
| Android focus mapping: `loss` → `(true, unknown)`, `lossTransient` → `(true, pause)`, `lossTransientCanDuck` → `(true, duck)` when not pause-when-ducked, `gain` → `(false, pause\|duck)` | `core.dart:254-285` |
| The duck/pause mapping reads `configuration.androidWillPauseWhenDucked`, **not** `setActive`'s argument — so it must move into `configure()` (the current page passes it to `setActive` at `:124`) | `core.dart:243-244` |
| D9 — `onAudioFocusChanged` is registered *with* the focus request, so `abandonAudioFocus()` kills the channel the `gain` event would arrive on | `core.dart:248-287`, `android.dart:71-74` |
| D18 — `audio_session` overwrites a single `_onAudioFocusChanged` field rather than stacking callbacks | `android.dart:16`, `:71-74` |
| Installing `configure()` is a no-op for the existing players: nothing in `lib/` calls `configure()`, `setActive` falls back to `AudioSessionConfiguration.music()`, whose category is already `playback` | `grep AudioSession lib/` → only `meditation_timer_page.dart`; `core.dart:229-234`; `.music()` at `core.dart:546-557`; `audio_service-0.18.18` never calls `configure()` |
| `handleInterruptions: false` removes the per-player `becomingNoisy` pause and the auto-resume | `just_audio-0.9.46/lib/just_audio.dart:302-348` (both subscriptions inside `if (handleInterruptions)`) |
| `AudioPlayer.dispose()` is terminal and silent | `just_audio.dart:108` (`_disposed`), `:938` (`play()` early-return) |
| `handleAudioSessionActivation: false` is what stops `play()` activating the session | `just_audio.dart:950-951` |
| `SilenceAudioSource` is Android-only, so it cannot serve as the keep-alive | `just_audio.dart:2525` doc comment |
| FR15 is feasible on **both** platforms through one `becomingNoisyEventStream` subscription | iOS: `core.dart:83-93` (route change `oldDeviceUnavailable`); Android: `core.dart:129-130` |
| A1 — a stale `hi`/`kn` preference really does reach `currentLocale.languageCode`: `_loadLanguage` swallows its own failure and falls back internally **without rethrowing**, so `initialize()` still assigns `Locale(saved)` verbatim | `localization_service.dart:121-137`, `:59-63`; `supportedLocales` is `[en, te]` at `:29-32` |
| D4 — the preloaded `<appDocs>/meditation_sounds/` files are read by nothing | `grep -rn meditation_sounds lib` → only `image_preloader_service.dart` writes them; `data_cache_service.dart:164` is an unrelated cache-key constant |
| D5 — the preloader keeps a private four-entry language map | `image_preloader_service.dart:202-207`; called from `home_page.dart:342` |
| §7.2's import-shadowing warning is real | `enhanced_audio_player_service.dart:11` declares `enum LoopMode { off, all, one }` |
| §6.4's `EnhancedAudioPlayerService().isPlaying` guard really does cover the mini player / bhajan: the service adopts `MyAudioHandler().player` when the service is running, so there is one shared `AudioPlayer`, and `MiniAudioPlayer` drives the service | `enhanced_audio_player_service.dart:112-114`, `mini_audio_player.dart:15`, `audio_handler.dart:54`, `:119` |
| `isPlaying` swallows errors and returns false, so the §6.4 guard fails open to releasing focus | `enhanced_audio_player_service.dart:327-333` |
| `audio_service` permits one handler per process | `audio_bootstrap.dart:41-47` (`AudioService.init`) |
| `AssetManifest.loadFromAssetBundle(...).listAssets()` exists on this toolchain | Flutter 3.38.5 stable; `packages/flutter/lib/src/services/asset_manifest.dart:27`, `:61` |
| `go_router` resolves to 12.1.3; `PopScope` is already the project's idiom | `pubspec.lock:768-775`, `main_scaffold.dart:131` |
| D12 substance — pause-then-stop silently destroys the session | `meditation_timer_page.dart:1031` (`_isRunning ? _stopTimer : _resetTimer`), guard at `:1026-1028` — *location corrected, see finding 5* |
| D20 — `_soundsLoading` is a `=> false` constant and all three branches are dead | `:63`, `:1043`, `:1078`, `:1112` (exact) |
| D21/D22 — Save/Discard and guest dialogs are barrier-dismissible with no `PopScope`; the journal dialog already has `barrierDismissible: false` | `:363-393`, `:401-436`, `:465` |
| D23 — back is `context.go('/')` and destroys the page | `:893`; route inside `ShellRoute` at `router.dart:152`, `/meditation/timer` at `:187-192` |
| D24 — a null id token returns `{'success': false}` and the session is dropped | `api_service.dart:1086-1088`; `:533-560` snackbar-and-forget |
| D28 — `_handleSessionEnd` zeroes `_targetSeconds` | `:447` |
| D30 — the journal `TextEditingController` is created in the builder and never disposed | `:467` |
| D31 — the ≥1-minute guard is on the Set button and the preset chips bypass it | guard `:777-797`, chip pop `:845` |
| D32/D33 — `showTimer` expression and the open-ended-only short-session guard | `:865-866`, `:326` |
| D13/D6/D27 — completion called from inside the tick's `setState`, tick-counter elapsed, whole-page rebuild once a second | `:181-196`, `setState` at `:187` |
| D17 — `_interruptionSub` is assigned after an `await` | `:105-106` |
| The history/journey/sessions views read `duration_seconds`, so `durationSeconds` is the authoritative field | `meditation_history_page.dart:950`, `:1092`; `meditation_sessions_page.dart:372`; `meditation_journey_page.dart:724` |
| `assets/translations/{en,te}.json` exist for the three new keys | `ls assets/translations/` |
| The silence asset arithmetic is right | 2 bytes × 8000 Hz × 10 s = 160 000 B; the `wave` snippet produces exactly that |

## Unverified / wrong assumptions

| Claim | Status |
|---|---|
| "**Square control** (`:446`)" (D12, §9 item 2) and §17's "the square control is at `:446`, not `:1031`" | **Wrong.** It is at `:1031`; `:446` is `_seconds = 0;` inside `_handleSessionEnd`. §17 states the correction backwards. Finding 5 |
| "§6.4's `notifyOthersOnDeactivation` only affects *our* deactivation" | **Wrong.** `configure()` installs one process-wide configuration that every `setActive` reads (`core.dart:232-240`), including `audio_service`'s. Finding 11 |
| "Login's success path calls `context.go('/')` (`login_screen.dart:379`)" | **Partly wrong.** `:379` is `context.go(done ? '/' : '/onboarding')`, and `:375` branches to `/profile-setup` / `/language-selection`. The conclusion (page destroyed) holds. Finding 12 |
| "NFR5 — the session state machine must be unit-testable without platform channels", satisfied by `forTest(now:, cues:, store:)` | **Wrong as specified.** `AudioSession`, `Platform.isAndroid`, `AuthState`, `EnhancedAudioPlayerService` and the lifecycle registration are all reached directly. Finding 2 |
| "§7.2 — the silence is scoped to a user-initiated session and stops at `idle`" (the 2.5.4 mitigation) | **Contradicted by §2.4 + §6.2.** `awaitingDecision` may persist for up to 48 h with the keep-alive and focus held. Finding 1 |
| FR5/§6.6's 15-minute bound applies to interruption pauses generally | **Not as specified.** Only `reconcile()` applies it; the interruption-end transition does not. Finding 3 |
| `sks-meditation-service` accepts UTC `started_at`/`ended_at` and buckets history/streak days in the user's timezone | **Unverified** — the service is not in this repository, and the current payload is local-naive (`:534-536`). Finding 8 |
| `recordMeditationSession` is safe to retry after a timeout | **Unverified.** No idempotency key in the request (`api_service.dart:1098-1106`) and no server contract to read. Finding 9 |
| `GET /api/audios?category=meditation_sound&language={english,telugu}` holds the four cue recordings (P1 step 1) | **Unverified** — requires a live backend call; §16 correctly makes it a hard gate |
| "An active `AudioTrack` plus held focus raises the process to a perceptible importance that the platform does not routinely kill" (Android, §7.2) | **Unverified and acknowledged as OEM-dependent** by the design; mitigated by §7.3's wall-clock reconciliation. Accepted |
| App Store guideline 2.5.4 will tolerate the keep-alive (A3, §7.2) | **Inherently unverifiable before review.** The stated fallback (drop the keep-alive, rely on §7.3) is sound — but the mitigation's premise needs finding 1's fix to be true |
| "iOS may withhold the interruption-ended notification while the app is suspended" (§6.3) | **Plausible and consistent with `core.dart:64-80`, but not provable from source** — it is platform runtime behaviour. The design's "interruption-end OR app-resumed, whichever is first" makes correctness independent of it, which is the right call |
