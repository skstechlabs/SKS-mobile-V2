# Implementation Plan — meditation audio cues, interruption handling, lock-screen continuity

Worktree (all paths below are relative to it, always quote it — it contains spaces):
`/Users/srinath/SKS Techlabs/SKS-mobile-V2/.worktrees/meditation-fixes`
Git: `git -C "/Users/srinath/SKS Techlabs/SKS-mobile-V2/.worktrees/meditation-fixes" …`. Branch
`meditation-fixes`, base `main` (HEAD `f2cf2f4`). Commit locally per item; never push.

Source of truth: `design.md` revision 3 **as amended by scope decisions D-A … D-G** in the step
prompt. Where they conflict, the scope decisions win. Pruned out of this plan and not to be built:
design §8 persistence / cross-process restore / 48 h window / uid attribution / `deferToLogin()`
(D-B), the `forTest` DI seam and the §13 unit-test plan (D-C), any UTC conversion on the API path
(D-D), read-before-write save de-duplication (D-E), the remote/CDN cue tier and every change to
`lib/core/services/image_preloader_service.dart` (D-A).

Build/test commands discovered in this repo (no AGENTS.md/CONTRIBUTING.md exist; `README.md:78-101`
is the only build doc; `.kiro/` holds specs only):

- `flutter pub get`
- `flutter analyze lib/features/meditation lib/core/services` — **baseline is 31 issues, zero
  errors** (warnings: unused `_presets`, `_buildGlassButton`, `_buildControlButton`, `_buildInfoCard`,
  `_totalPages`; the rest are `info` lints). No item may introduce an `error`.
- `flutter build bundle --debug` — fastest real proof that declared assets resolve; writes
  `build/flutter_assets/assets/audio/`.
- `flutter test test/...` — existing suite; nothing under `test/features/meditation/` today.
- `flutter build apk --debug` (Android SDK present at `~/Library/Android/sdk`) and
  `flutter build ios --simulator --debug` (Xcode 26.4, CocoaPods 1.16.2, `ios/Podfile.lock` present).

---

## Design decisions made here (not in design.md, or amended by the scope decisions)

- **Cue tier resolution lives in the cue player** (review finding 6, second reading). One concrete
  class `MeditationCuePlayer` owns the chain; there is no abstract interface and no separate resolver
  class, because D-C removes the only consumer of a seam (tests). Chain per D-A:
  `Meditation_{start|end}_{lang}.mp3` → `…_english.mp3` → legacy `Meditation_{start|end}.mp3` → no cue.
- **Platform branch uses `defaultTargetPlatform`, not `dart:io Platform`.** The app also builds for
  web (`README.md:87`), where `Platform` throws. `defaultTargetPlatform == TargetPlatform.android`
  from `package:flutter/foundation.dart` is web-safe and needs no import of `dart:io`.
- **Keep-alive source is a bundled silent WAV, not `SilenceAudioSource`.** `SilenceAudioSource` is
  documented Android-only (`just_audio-0.9.46/lib/just_audio.dart:2523-2526`), and iOS is the platform
  that needs the keep-alive.
- **Save failure keeps the one dialog open and retries in place** (D-E). The decision dialog owns the
  in-flight state: Save disabled + spinner while the request runs, inline retry message on failure.
  This is simpler than design §9 item 9's close-then-reopen loop and cannot drop the session.
- **No `MeditationSessionStore`, no `meditation_session_store.dart`.** The in-process singleton plus
  the non-dismissible dialog satisfy requirement 7 (D-B). `SessionResult` is a plain class declared in
  the controller file.
- **Guest "Login" needs no `deferToLogin()`.** The singleton simply stays in `awaitingDecision`; the
  page's idempotent pull re-offers the decision on the next timer-page entry, as the logged-in
  Save/Discard variant if authentication succeeded. Login's success path replaces the shell route
  (`login_screen.dart:375-380` goes to one of `/`, `/onboarding`, `/profile-setup`,
  `/language-selection`), so the page is destroyed either way — the session is not (review finding 12).

---

- [ ] 1. **Bundle the four language cues and a silent keep-alive asset.**
      Generate the silence file, force-add all five (`.gitignore:103` ignores `assets/audio/`), and
      declare them in the `assets:` block immediately after `- assets/audio/Meditation_end.mp3`
      (`pubspec.yaml:241`), one line per file in the existing style; keep the two legacy entries
      (`:240-241`).
      Generate with:
      `python3 -c "import wave;w=wave.open('assets/audio/silence_10s.wav','wb');w.setnchannels(1);w.setsampwidth(2);w.setframerate(8000);w.writeframes(b'\x00'*160000);w.close()"`
      (10 s, 8 kHz, mono, 16-bit, ~160 KB).
      Then: `git -C "<worktree>" add -f assets/audio/Meditation_start_english.mp3 assets/audio/Meditation_end_english.mp3 assets/audio/Meditation_start_telugu.mp3 assets/audio/Meditation_end_telugu.mp3 assets/audio/silence_10s.wav`
      Files: `pubspec.yaml` (assets block, after `:241`), `assets/audio/silence_10s.wav` (new).
      Verify: `flutter pub get && flutter build bundle --debug`, then
      `ls build/flutter_assets/assets/audio/` lists `Meditation_start_english.mp3`,
      `Meditation_end_english.mp3`, `Meditation_start_telugu.mp3`, `Meditation_end_telugu.mp3` and
      `silence_10s.wav`. `git status --short` shows the five files staged.

- [ ] 2. **Add the single language→cue-token map.**
      New file `lib/core/services/meditation_cue_assets.dart` with
      `const Map<String,String> kMeditationCueLanguages = {'en':'english','te':'telugu'}` and
      `String meditationCueLanguage(String languageCode) => kMeditationCueLanguages[languageCode] ?? 'english';`.
      The `?? 'english'` default is load-bearing, not defensive: `LocalizationService.initialize()`
      assigns `Locale(saved)` straight from `SharedPreferences` with no check against
      `supportedLocales` (`lib/core/services/localization_service.dart:59-63`, `supportedLocales` at
      `:29-32`), so a stale `hi`/`kn` preference still reaches this function. This is the **only**
      notion of cue language (requirement 2); nothing else may re-derive it.
      Do **not** touch `image_preloader_service.dart` (D-A); its private map at `:202-207` stays.
      Files: `lib/core/services/meditation_cue_assets.dart`
      Verify: `flutter analyze lib/core/services` — no new errors.

- [ ] 3. **Create `MeditationCuePlayer` — three players, tier resolution, keep-alive.**
      New file `lib/features/meditation/meditation_cue_player.dart`, one concrete class, no abstract
      interface (D-C). Three `AudioPlayer`s built as
      `AudioPlayer(handleInterruptions: false, handleAudioSessionActivation: false)` — start cue, end
      cue, keep-alive — so the controller owns interruption policy and session activation
      (`just_audio.dart:302-348`, `:951-952`). **Constructed once, never disposed in production**:
      `AudioPlayer.dispose()` is terminal and silently no-ops afterwards (`just_audio.dart:108`,
      `:938`). Members:
      - `Future<void> prepare(String language)` — the only tier-resolving entry point. Loads the asset
        manifest once per process (`AssetManifest.loadFromAssetBundle(rootBundle)`, result cached) and
        for each cue picks the first existing of
        `assets/audio/Meditation_{start|end}_{lang}.mp3` → `…_english.mp3` → `assets/audio/Meditation_{start|end}.mp3`;
        `setAsset` it, or record `availability[cue] = false` when every tier is absent. Throws nothing.
        Also `setAsset('assets/audio/silence_10s.wav')`, `setLoopMode(LoopMode.one)`, `setVolume(0)` on
        the keep-alive. Caches resolved sources per `(cue, language)`.
      - `bool get ready` — true when both cues resolved (the controller's `_cuesLoaded`).
      - `playStart()`, `playEnd()` (both `seek(Duration.zero)` then `play()`), `stopStart()`,
        `stopCues()` (both cues; keep-alive untouched), `stopAll()`.
      - `startKeepAlive()`, `pauseKeepAlive()`, `bool get keepAlivePlaying`.
      - `Stream<void> get cueCompleted` — fires when the end-cue player reaches
        `ProcessingState.completed`.
      - `Map<MeditationCue,bool> get availability`.
      Every method wraps its awaits in `try/catch` + `debugPrint`; none throws (design §10). A
      keep-alive load/play failure is logged with `debugPrint` only — **no `backgroundContinuityDegraded`
      on the public surface** (review finding 14).
      Files: `lib/features/meditation/meditation_cue_player.dart`
      Verify: `flutter analyze lib/features/meditation` — no new errors.

- [ ] 4. **Create `MeditationSessionController` — the singleton state machine.** Depends on items 2-3.
      New file `lib/features/meditation/meditation_session_controller.dart`:
      `enum MeditationPhase { idle, running, paused, ending, awaitingDecision }`,
      `enum PauseReason { user, interruption, permanentAudioLoss }`, `enum MeditationCue { start, end }`
      (declare `MeditationCue` in `meditation_cue_player.dart` and export/import it — one declaration
      only), `class SessionResult { startedAt, endedAt, durationSeconds, completed, notes }`, and
      `class MeditationSessionController extends ChangeNotifier with WidgetsBindingObserver`
      (`factory` + private constructor singleton, matching `EnhancedAudioPlayerService` /
      `AuthState`). No `forTest` constructor, no `now` injection, no store (D-B, D-C).
      Import `enhanced_audio_player_service.dart` **prefixed** (`as bhajan`) — it declares its own
      `enum LoopMode` which would shadow `just_audio`'s.
      - **Elapsed (requirement 6, D6):** `startedAt` wall clock + `pausedTotal` + `pausedAt`;
        `_computeElapsed()` = `now - startedAt - paused`, floored at `_lastElapsed` so it never
        decreases, clamped to `targetSeconds` when `targetSeconds > 0`. `_advanceElapsed()` is the only
        writer of `_lastElapsed` and of `_elapsedNotifier` (`ValueNotifier<Duration>`); call sites are
        the 1 s ticker, `reconcile()` and `_finish()`. `Duration get elapsed => _lastElapsed`. The
        ticker never mutates a counter. `_lastElapsed = Duration.zero` on every transition to `idle`.
        Rationale: `Stopwatch` does not advance while a Darwin device sleeps, which is the exact
        failure requirement 6 is about; wall clock does.
      - **Two listenables (D27):** the ticker updates `_elapsedNotifier` only; `notifyListeners()` is
        reserved for `phase` / `pauseReason` / `availability` changes, via a `_safeNotify()` that
        checks a `_disposed` flag (I4).
      - **Single ticker (I2):** one `Timer? _ticker` field, `cancel()` immediately before every
        assignment.
      - **`ensurePrepared()`** in this order (review finding 1): register the lifecycle observer
        (idempotent, never removed) → `_configureAudioSession()` (first call only) →
        `_ensureCuesForCurrentLanguage()` → `reconcile()` → `if (!_cues.ready) unawaited(_ensureCuesForCurrentLanguage())`.
        No snapshot restore step (D-B).
      - **`_ensureCuesForCurrentLanguage()`:** resolves `meditationCueLanguage(LocalizationService().currentLocale.languageCode)`;
        returns early if already prepared for that language, or if `phase` is `running`/`ending` (never
        swap a source under a live cue); otherwise `await _cues.prepare(lang)` then
        `_flushPendingStartCue()`.
      - **`_configureAudioSession()`** (requirement 6): `AudioSession.instance.configure(...)` with
        `avAudioSessionCategory: playback`, `mode: defaultMode`,
        `avAudioSessionSetActiveOptions: notifyOthersOnDeactivation`,
        `androidAudioAttributes: (music, media)`, `androidAudioFocusGainType: gain`,
        `androidWillPauseWhenDucked: false`. Nothing in `lib/` configures the session today (verified:
        the only `AudioSession` references are in `meditation_timer_page.dart`; `audio_service` 0.18.18
        never calls `configure`), so `setActive` currently falls through to
        `AudioSessionConfiguration.music()` (`audio_session-0.1.25/lib/src/core.dart:229-234`,
        `:546-556`) whose category is already `playback` — installing this explicitly is a no-op for
        the bhajan player. `androidWillPauseWhenDucked` **must** be in `configure`, not on `setActive`:
        the duck mapping reads `configuration.androidWillPauseWhenDucked` (`core.dart:243-244`,
        `:276-282`); today's code passes it to `setActive` only
        (`meditation_timer_page.dart:124`), which is why ringtone ducking is mishandled.
        Comment `notifyOthersOnDeactivation` honestly: it applies to **every** `setActive(false)` in the
        process, including `audio_service`'s (`audio_service.dart:1721-1727`); the effect — other apps
        may resume — is correct for the bhajan player too (review finding 11).
      - **Focus (`_focusHeld`, `_releaseFocus()`):** held in `running`, `paused(interruption)`,
        `paused(permanentAudioLoss)`, `ending`, and in `awaitingDecision` **only while the end cue is
        still playing** (D-B amends I5). `_releaseFocus()` sets `_focusHeld = false` unconditionally,
        then returns early if `bhajan.EnhancedAudioPlayerService().isPlaying`
        (`enhanced_audio_player_service.dart:327-333`) so the process-wide session is never deactivated
        under the mini player (D34/I10), else `setActive(false)` in a `try/catch`.
      - **Transitions** (design §6.2 minus the cut rows): `start()` sets `phase = running`
        **synchronously first** (D16), then `startedAt = now`, `pausedTotal = 0`, `_lastElapsed = 0`,
        pauses the bhajan if playing (fire-and-forget, not resumed afterwards — D26 stays backlogged),
        `setActive(true)`, `startKeepAlive()`, start cue or `_pendingStartCue`, start the ticker.
        `pause()` (user) → stop the start cue, pause keep-alive, release focus. Interruption begin →
        pause, **keep focus** (D9: abandoning it destroys the channel the Android `gain` edge arrives
        on, `core.dart:252`), stop cues, pause keep-alive. `resume()` → re-`setActive(true)` if
        `!_focusHeld`, restart keep-alive and ticker, **never replay the start cue**. Tick or
        `reconcile()` with `target > 0 && elapsed >= target` → `_finish(completed: true)`. `end()` with
        `elapsed >= 5 s` → `_finish(completed: false)`; with `elapsed < 5 s` → silent discard back to
        `idle`, target retained, no cue and no dialog (D33). Every event in `ending` is ignored (D14).
        `start()` in `awaitingDecision` is ignored. `setTarget(n)` only while `idle`, clamped to
        `[0, 86400]`.
      - **`_finish({required bool completed})`:** `phase = ending` synchronously (the idempotency gate,
        closed before the first `await`); cancel ticker; `_advanceElapsed()`; `_cues.stopStart()` (I9 —
        a manual End must never overlap both cues); `setActive(true)` if `!_focusHeld`;
        `endedAt = startedAt + _lastElapsed + pausedTotal`; build `SessionResult` with
        `durationSeconds` clamped to `[1, 86400]` and `endedAt > startedAt` enforced;
        `unawaited(_cues.playEnd())` **not awaited** (D15/requirement for an instant dialog) **with the
        keep-alive still playing underneath**; set `pendingDecision`, `phase = awaitingDecision`,
        `_safeNotify()`. Then arm the settle path (D-B):
        `_endCueDone = _cues.cueCompleted.listen((_) => _settleAfterEndCue())` and
        `_endCueWatchdog = Timer(kEndCueWatchdog /* 40 s */, _settleAfterEndCue)`.
        `_settleAfterEndCue()` cancels both, returns unless `phase == awaitingDecision`, then
        `pauseKeepAlive()` + `_releaseFocus()` (idempotent). **Nothing loops silence or holds focus
        while merely waiting for the user's decision.**
      - **Interruptions (requirements 3 and 4):** one subscription to `interruptionEventStream`
        created in `_configureAudioSession()` and kept for the process lifetime (fixes the D17 leak):
        `if (event.type == AudioInterruptionType.duck) return;` then
        `event.begin ? _onInterruptionBegan(permanent: isAndroid && event.type == unknown) : _resumeFromInterruption()`.
        iOS always emits `(begin: true, type: unknown)` (`core.dart:64-80`), so `unknown` means
        "permanent focus loss" on Android only (D10). The end edge does **not** branch on type: any
        interruption end resumes a `paused(interruption)` session, because iOS routinely omits
        `shouldResume` after a declined call. `permanentAudioLoss` (Android `AUDIOFOCUS_LOSS`) also
        recovers, via `reconcile()` or a manual Resume.
      - **`_resumeFromInterruption()` is the single bounded path** (review finding 3): return unless
        `phase == paused && pauseReason != user`; if `now - pausedAt >= kMaxInterruptionPause`
        (`Duration(minutes: 15)`) then `_finish(completed: false)`, else `resume()`. Called from the
        interruption-end edge **and** from `reconcile()` — design applied the bound only on app-resume,
        which let a 40-minute answered call resume a 2-minute session on Android.
      - **`becomingNoisy` is phase-independent** (D11, requirement 5 headphone unplug): one
        subscription calling `_cues.stopCues()` in **any** phase; the keep-alive is never stopped. This
        replaces the per-player behaviour that `handleInterruptions: false` removes
        (`just_audio.dart:304-307`), and it covers an unplug during the ~22 s end cue.
      - **`reconcile()`** (requirement 6), in order: `_resumeFromInterruption()` →
        `_advanceElapsed()` → if `running && target > 0 && elapsed >= target` then
        `_finish(completed: true)` and return → if `running && !_cues.keepAlivePlaying` restart it → if
        `running && !_focusHeld` re-request focus → `_safeNotify()`. Called from
        `didChangeAppLifecycleState(resumed)` and from the tail of `ensurePrepared()`. Every step is
        phase-gated, so it is safe from any phase.
      - **`_flushPendingStartCue()`** (review finding 7 — a start cue must not be lost after a failed
        then retried load): `if (!_pendingStartCue) return; if (!_cues.ready) return;` (do **not**
        consume the flag yet) `if (phase != running || elapsed >= 5 s) { _pendingStartCue = false; return; }`
        then `_pendingStartCue = false; unawaited(_cues.playStart());`. Cleared on every transition to
        `idle` and in `_finish`.
      - **`Future<bool> save({String? notes})`:** `POST` via
        `ApiService().recordMeditationSession(startTime: r.startedAt.toIso8601String(), endTime: r.endedAt.toIso8601String(), durationSeconds: r.durationSeconds, notes: …)`
        — **LOCAL naive ISO-8601, byte-identical to today's payload** (`meditation_timer_page.dart:534-536`,
        `api_service.dart:1099-1106`). **No `toUtc()` anywhere on the API path** (D-D). On
        `response['success'] == true`: `stopAll()`, `_releaseFocus()`, reset to `idle`, return `true`.
        On anything else (including the null-id-token `{'success': false}` at
        `api_service.dart:1086-1088`) or on throw: stay in `awaitingDecision` with `pendingDecision`
        intact, `debugPrint` the server message or exception type, return `false` (D24). No
        read-before-write de-duplication (D-E). Add a comment that `completed` is for the dialog copy
        only — the endpoint takes four fields (`api_service.dart:1078-1083`).
      - **`Future<void> discard()`:** `stopAll()`, `_releaseFocus()`, reset to `idle`.
      - **`releaseIfIdle()`:** `if (phase != idle) return; await _cues.stopAll();` — never disposes the
        players and never removes the observer (I7).
      - **Public getters:** `phase`, `pauseReason`, `targetSeconds`, `pendingDecision`,
        `Map<MeditationCue,bool> get cueAvailability`, `ValueListenable<Duration> get elapsedListenable`,
        `Duration get elapsed`, `int get remainingOrElapsedSeconds`. Nothing else.
      Files: `lib/features/meditation/meditation_session_controller.dart`
      Verify: `flutter analyze lib/features/meditation lib/core/services` — no new errors (unused-symbol
      warnings are expected until item 6 wires the page and must be gone after it).

- [ ] 5. **Create the non-dismissible decision dialogs (requirement 7).** Depends on item 4.
      New file `lib/features/meditation/meditation_decision_dialog.dart` holding the three dialog
      bodies moved out of the page, each with `barrierDismissible: false` on the `showDialog` call
      **and** `PopScope(canPop: false, onPopInvokedWithResult: (_, __) {})` around the `AlertDialog`
      so Android back cannot dismiss them either. `PopScope` is the current framework API on Flutter
      3.38.5 and is what `lib/core/widgets/main_scaffold.dart:131` already uses.
      - `MeditationDecisionDialog` (`StatefulWidget`) — replaces the Save/Discard body at
        `meditation_timer_page.dart:361-392` (Discard at `:382`). Shows the duration copy, **Discard**
        → `controller.discard()` then pop, and **Save** → push `MeditationJournalDialog`, then set
        `_saving = true` (button disabled, `CircularProgressIndicator` in place of the label — this is
        the double-submit guard of D-E), `await controller.save(notes: …)`; on `true` pop, on `false`
        set `_saving = false` and show an inline retry line (`meditation_save_retry`) — the dialog
        **stays open with the session intact** and Save can be tapped again.
      - `MeditationGuestDialog` (`StatelessWidget`) — replaces `:401-433` (the `context.push('/login')`
        handler is at `:434-436`). **Skip** →
        `controller.discard()` then pop; **Login** → pop then `context.push('/login')`, leaving the
        controller in `awaitingDecision` so the decision is re-offered on the next timer-page entry (no
        `deferToLogin()`, D-B).
      - `MeditationJournalDialog` (`StatefulWidget`) — replaces the body at `:463-529`; it **owns and
        disposes its own `TextEditingController`** (D30: today one is created inside the `builder` at
        `:466` and never disposed). Keeps `maxLength: 500`, `maxLines: 4`, Skip → `''`, Save →
        `controller.text.trim()`. The existing `barrierDismissible: false` at `:465` is this dialog —
        **not** the save/discard dialog the user reported (D22 verified).
      Files: `lib/features/meditation/meditation_decision_dialog.dart`
      Verify: `flutter analyze lib/features/meditation` — no new errors.

- [ ] 6. **Rewire `meditation_timer_page.dart` onto the controller.** Depends on items 2-5. One item:
      partial edits here do not compile. Keep the widget tree, design tokens, layout maths,
      `_buildRoundBtn`, `_buildPresetChip`, `_snackContent` and `_formatDuration` as they are.
      - **Delete** the page's whole session engine: fields `:39-66` (`_startPlayer`, `_endPlayer`,
        `_timer`, `_seconds`, `_targetSeconds`, `_isRunning`, `_hasStarted`, `_startTime`,
        `_interruptionSub`, `_startSoundState`, `_endSoundState`, `_soundsLoading`) and the methods
        `_listenForAudioInterruptions` (`:103-119`), `_activateAudioSession` (`:121-128`),
        `_releaseAudioSession` (`:130-140`), `_loadSoundsFromAssets` (`:142-160`),
        `_playStartSoundAndBeginTimer` (`:162-179`), `_beginTimerTick` (`:181-200`), `_playEndSound`
        (`:202-230`), `_startTimer` (`:232-274`), `_pauseTimer` (`:276-288`), `_completeTimer`
        (`:290-309`), `_resetTimer` (`:311-323`), `_stopTimer` (`:325-348`), `_handleSessionEnd`
        (`:350-452`) and `_saveMeditationSession` (`:454-580`). Keep `_apiService` only if still
        referenced after the move (it should not be — drop the field and the import if unused).
      - **`initState` (`:70-84`)**: keep the breathing animation; add
        `_controller.addListener(_onControllerChanged)` and
        `_controller.ensurePrepared().then((_) { if (mounted) _maybeShowDecision(); })`.
      - **`dispose` (`:87-97`)**: remove the listener, `WakelockPlus.disable()` (unchanged, `:91`),
        dispose the breathing controller, `unawaited(_controller.releaseIfIdle())`. **Never** dispose
        the controller or its players, and never cancel its subscriptions — it outlives the page (D23,
        requirement 5 "navigating away mid-session").
      - **`_onControllerChanged`**: early-return unless `phase` or `pauseReason` differs from the last
        observed pair (D27); otherwise `setState`, drive the page-scoped wakelock
        (`phase == running ? WakelockPlus.enable() : WakelockPlus.disable()` — the controller must not
        touch `WakelockPlus`, so a countdown ending can never switch off a wakelock another screen
        enabled, D25), and call `_maybeShowDecision()`.
      - **`_maybeShowDecision()`** — the single presentation path (I3): return if `!mounted`, if
        `_decisionDialogOpen`, if `phase != awaitingDecision`, if `pendingDecision == null`, or if
        `ModalRoute.of(context)?.isCurrent != true` (do not draw over the history page or the duration
        picker); else set `_decisionDialogOpen = true` and show `MeditationDecisionDialog` (logged in,
        `AuthState().isAuthenticated`, `:57`) or `MeditationGuestDialog`, with
        `.whenComplete(() => _decisionDialogOpen = false)`. Called from three places, all allowed to be
        redundant: `_onControllerChanged`, an `addPostFrameCallback` at the end of `build`, and the
        `ensurePrepared()` tail. The post-frame call is what shows the dialog after an unlock or after
        returning from a pushed route (requirement 6: "even after locking the mobile … able to save").
      - **View switch (`:865-866`)**: `final showTimer = c.phase != MeditationPhase.idle || c.targetSeconds > 0;`
        (D32).
      - **Clock (`:961-966`)**: wrap in `ValueListenableBuilder<Duration>(valueListenable: c.elapsedListenable)`
        and compute, inside the builder (review finding 4 — a blind `_seconds → elapsed` substitution
        makes a countdown count **up**):
        `final shown = c.targetSeconds > 0 ? (c.targetSeconds - elapsed.inSeconds).clamp(0, c.targetSeconds) : elapsed.inSeconds;`
        then `Text(_formatDuration(shown))`.
      - **Breathing opacity (`:939`)**: `_isRunning` → `c.phase == MeditationPhase.running`.
      - **Stop/Reset visibility (`:1026-1028`)**: `c.phase != MeditationPhase.idle || c.targetSeconds > 0`.
      - **Square control (`:1031` — NOT `:446`, which is `_seconds = 0;` inside the old reset block;
        review finding 5)**: `c.phase == MeditationPhase.idle ? _resetTarget : c.end`, label
        `c.phase == MeditationPhase.idle ? 'Reset' : 'Stop'`, where
        `void _resetTarget() => _controller.setTarget(0);`. This is what fixes pause-then-stop silently
        destroying the session (D12) and what returns the user to the idle home view now that the
        target is retained (D28/D32).
      - **Primary control (`:1040-1048`)**: drop the dead `_soundsLoading` guard (D20); action is
        `start` / `pause` / `resume` by phase; disabled only while `phase == ending`. A Start before
        the cues load is handled by `_pendingStartCue`, not by disabling the button.
      - **Duration-picker visibility (`:1051`)**: `c.phase == MeditationPhase.idle` (review finding 4 —
        `_seconds == 0` would otherwise hide the picker in the idle-with-retained-target state).
      - **Home-view Start (`:1078`)** and the dead spinner block (`:1112-1122`): drop `_soundsLoading`
        from both; delete the spinner (D20).
      - **Duration picker (`:610-821`)**: move the `≥ 1 minute` guard off the Set button (`:784-797`)
        into the `if (result != null)` handler (`:816-820`) so the preset chips (`:847-850`) pass through
        it too (D31), and send the value to `_controller.setTarget(seconds)` instead of page state.
        Keep the picker barrier-dismissible — cancelling it is non-destructive.
      - **Paused copy (requirement 3, D-F)**: when `phase == paused && pauseReason != user`, show
        `context.tr('meditation_paused_interruption')` near the clock; the primary control is a working
        manual **Resume** in that state, alongside the automatic resume on the interruption end.
      Files: `lib/features/meditation/meditation_timer_page.dart`
      Verify: `flutter analyze lib/features/meditation lib/core/services` — zero errors and no more
      than the 31 baseline issues minus the ones removed (`_buildGlassButton` etc. may remain);
      `flutter build bundle --debug` succeeds.

- [ ] 7. **Add the new translation keys.**
      `meditation_save_failed` ("Couldn't save your session — check your connection and try again."),
      `meditation_save_retry` ("Try saving again?"), `meditation_paused_interruption`
      ("Paused — resumes when the call ends"). Flat keys beside the existing `meditation_*` block
      (`assets/translations/en.json:191-195`); add the Telugu equivalents at the matching place in
      `te.json`. Existing hardcoded English in the page stays as is — translating the screen is not
      this task.
      Files: `assets/translations/en.json`, `assets/translations/te.json`
      Verify: `python3 -c "import json;a=json.load(open('assets/translations/en.json'));b=json.load(open('assets/translations/te.json'));print(sorted(set(a)^set(b)))"`
      prints `[]`, and `flutter build bundle --debug` succeeds.

- [ ] 8. **Confirm the platform configuration, change nothing unless a gap is found.**
      Read both files before touching them. `ios/Runner/Info.plist:60-64` already lists `audio` in
      `UIBackgroundModes` — **no edit needed**. `android/app/src/main/AndroidManifest.xml` already
      declares `WAKE_LOCK` (`:35`), `FOREGROUND_SERVICE` (`:36`),
      `FOREGROUND_SERVICE_MEDIA_PLAYBACK` (`:37`) and `com.ryanheise.audioservice.AudioService`
      (`:102-110`) — **no edit needed**, and no second `audio_service` handler is started (one
      `BaseAudioHandler` per process; `lib/core/services/audio_bootstrap.dart:42-57` owns it for the
      bhajan player). Android background continuity therefore comes from the held focus + the playing
      keep-alive + the page-scoped wakelock, and a killed process still yields a correct duration
      because elapsed is wall-clock derived. Record this in `report.md` rather than adding a
      dependency; `workmanager` stays commented out.
      Files: none expected (`ios/Runner/Info.plist`, `android/app/src/main/AndroidManifest.xml` read-only)
      Verify: `grep -n -A4 UIBackgroundModes ios/Runner/Info.plist` shows `audio`;
      `git diff --stat` shows no change to either file.

- [ ] 9. **Full-project integration verification.** Depends on items 1-8.
      Run, in order, and fix anything that fails:
      `flutter pub get` → `flutter analyze` (project-wide; compare against the pre-change baseline and
      confirm zero new errors) → `flutter test` (the existing suite; nothing under
      `test/features/meditation/` is added, per D-C) → `flutter build apk --debug` →
      `flutter build ios --simulator --debug`. Both platform builds must succeed; the iOS build is the
      only check that the asset additions and the new imports survive the CocoaPods path.
      Files: none (fixes land in the files above)
      Verify: all five commands exit 0; `unzip -l build/app/outputs/flutter-apk/app-debug.apk | grep Meditation_`
      lists the four language MP3s.

- [ ] 10. **Write `report.md` with the known limitations.**
      In `/Users/srinath/SKS Techlabs/SKS-mobile-V2/.agents/tasks/meditation-audio-lifecycle-fixes/report.md`,
      record: (a) **duplicate-save risk** — a timeout or 5xx that the server already committed can be
      re-posted by the user's retry, because `recordMeditationSession` carries no idempotency key and
      D-E rules out a read-before-write check; mitigated only by the in-flight disable; (b) no
      cross-process restore — a force-stop or crash while a decision is pending loses that session
      (D-B); (c) `ImagePreloaderService.preloadMeditationSounds()` remains a dead pipeline with its own
      language map (D4/D5), deliberately untouched (D-A); (d) the bhajan player is still not resumed
      after a meditation (D26, pre-existing and intentional); (e) App Store guideline 2.5.4 — the
      volume-0 keep-alive; if review flags it, drop the keep-alive and rely on wall-clock
      reconciliation, which costs only the end cue's punctuality while locked.
      Files: `.agents/tasks/meditation-audio-lifecycle-fixes/report.md`
      Verify: the file exists and names all five limitations; `git status --short` shows nothing new
      inside the worktree from this item (the task dir is outside it).

---

## Device verification checklist (requirement 5 — run on one Android phone and one iPhone, release or profile mode)

Debug-mode engines behave differently when backgrounded; do not sign the checklist off from a debug run.

| # | Scenario | Expected |
|---|---|---|
| 1 | Language = English, tap Start | `Meditation_start_english.mp3` within ~100 ms; timer starts immediately |
| 2 | Timer runs to zero (English) | `Meditation_end_english.mp3` plays **and** the Save/Discard dialog appears at once, not after the cue |
| 3 | Tap End 60 s into an English session | Start cue stops, `Meditation_end_english.mp3` plays, dialog appears immediately |
| 4 | Switch to Telugu in Settings, return to the timer page, repeat 1-3 | The `_telugu` pair in all three cases, no app restart |
| 5 | Any other language preference (stale `hi`/`kn` in prefs) | The English pair; never silence |
| 6 | Call from a second phone, **answer**, talk 60 s, hang up | Timer and audio freeze on answer; paused copy reads "resumes when the call ends"; resumes automatically within ~2 s of hang-up; elapsed excludes the call |
| 7 | While paused by that call, tap Resume manually | Resumes immediately from the exact elapsed point (D-F: both paths work) |
| 8 | Call from a second phone, **do not answer**, let it ring out | Android: the timer does **not** pause while ringing (the ringtone ducks), so nothing to resume. iOS: either never pauses, or resumes within ~2 s of the ringing stopping / on the next foreground. Never stuck paused |
| 9 | Decline the call instead | Same as 8 |
| 10 | 3-minute countdown, lock the phone immediately with the power button | End cue audible through the locked screen at ~3:00; on unlock the Save/Discard dialog shows 03:00 and saving succeeds |
| 11 | Open-ended session, lock for 60+ s, unlock | Elapsed reads the true wall-clock time, not an under-counted tick total |
| 12 | Lock for 60+ s, unlock, tap End, Save | Session saves successfully and appears in meditation history with the right duration |
| 13 | Save/Discard dialog open: tap the scrim; press Android back; background and foreground the app | The dialog stays open in all three and the pending duration is unchanged |
| 14 | Double-tap Save with a slow network | Save disables with a spinner; exactly one history row |
| 15 | Airplane mode, complete and Save | Inline retry message, dialog stays open, session intact; re-enable the network, tap Save → one row in history |
| 16 | Double-tap Start, then double-tap End after 60 s | One start cue, one end cue, one dialog, one history row |
| 17 | Mid-session: tap the Home tab, wait 30 s, return; then the page's back arrow, wait, reopen the page | Session still running, elapsed includes the away time; the decision dialog appears on the next page entry if the session finished while away |
| 18 | Unplug wired headphones mid start-cue, and again mid end-cue | The cue stops, nothing comes out of the loudspeaker, the timer keeps running, and a subsequent lock still keeps the session alive |
| 19 | Start a bhajan from the mini player, then start a meditation; after the dialog is answered, play a bhajan again | The bhajan pauses for the meditation; afterwards it plays normally. Also: restart the bhajan by hand mid-meditation and let the countdown end — the bhajan is not cut off |
| 20 | Receive a WhatsApp notification mid-session (both platforms) | The timer does not pause; the chime is audible over the meditation audio |
| 21 | Tap End three seconds after Start | No cue, no dialog; back to the timer view with the chosen duration retained |
| 22 | Complete a 10-minute session, answer the dialog, then tap the square control | The timer view still shows 10:00 preloaded; the square control reads "Reset" and returns to the idle home view with presets, the duration picker and the history button |
| 23 | Open the timer page, leave without starting, return, Start | The start cue plays — the players survived `releaseIfIdle()` |
| 24 | Guest (logged out): complete a session, tap Login, authenticate, reopen the timer page | The Save/Discard dialog is re-offered and Save records the session; tapping Skip instead discards it and the dialog does not come back |
