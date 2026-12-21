import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../core/services/api_service.dart';
import '../../core/services/enhanced_audio_player_service.dart' as bhajan;
import '../../core/services/localization_service.dart';
import '../../core/services/meditation_cue_assets.dart';
import 'meditation_cue_player.dart';

/// Where a meditation session is in its lifecycle.
enum MeditationPhase {
  /// No session; the page may still hold a chosen target duration.
  idle,

  /// The clock is advancing.
  running,

  /// The clock is held — see [MeditationSessionController.pauseReason].
  paused,

  /// Wrapping up. Every incoming event is ignored in this phase; it is the
  /// idempotency gate that stops a double-tapped End from ending twice.
  ending,

  /// Finished, waiting for the user to Save or Discard.
  awaitingDecision,
}

/// Why a session is paused.
enum PauseReason {
  /// The user tapped Pause.
  user,

  /// A call/alarm took audio focus; the session resumes when it ends.
  interruption,

  /// Android reported a permanent focus loss; recovers on app resume or a
  /// manual Resume.
  permanentAudioLoss,
}

/// A finished session awaiting the user's Save/Discard decision.
class SessionResult {
  final DateTime startedAt;
  final DateTime endedAt;
  final int durationSeconds;

  /// True when the countdown ran to zero, false when the user ended early.
  /// Used for the dialog copy only — the API takes four fields and has no
  /// notion of completion.
  final bool completed;

  const SessionResult({
    required this.startedAt,
    required this.endedAt,
    required this.durationSeconds,
    required this.completed,
  });
}

/// The meditation session state machine.
///
/// A process-wide singleton deliberately decoupled from the timer page: the
/// session must survive navigating away, the page being rebuilt, and the
/// screen being locked. The page observes it and renders; it never owns timer
/// or audio state itself.
///
/// Elapsed time is derived from a wall-clock start timestamp rather than
/// counted by the ticker, because a `Timer` does not fire while a locked
/// device sleeps — which is precisely the lock-screen case this has to get
/// right. The ticker only repaints.
class MeditationSessionController extends ChangeNotifier
    with WidgetsBindingObserver {
  static final MeditationSessionController _instance =
      MeditationSessionController._internal();

  factory MeditationSessionController() => _instance;

  MeditationSessionController._internal();

  /// A session paused by an interruption for longer than this is ended rather
  /// than resumed — a 40-minute phone call is not meditation time.
  static const Duration kMaxInterruptionPause = Duration(minutes: 15);

  /// Upper bound on how long focus is held waiting for the end cue to finish.
  static const Duration kEndCueWatchdog = Duration(seconds: 40);

  /// Sessions shorter than this are discarded silently: an accidental
  /// Start-then-End should not open a save dialog.
  static const int kMinimumSessionSeconds = 5;

  /// How late into a session a start cue may still be played when the asset
  /// was not loaded yet at Start. Wider than [kMinimumSessionSeconds] so a
  /// first-ever session on a slow device still gets its cue instead of
  /// silence, but bounded so a greeting never lands mid-meditation.
  static const int kStartCueGraceSeconds = 15;

  static const int _maxSessionSeconds = 86400;

  final MeditationCuePlayer _cues = MeditationCuePlayer();
  final ApiService _apiService = ApiService();

  MeditationPhase _phase = MeditationPhase.idle;
  PauseReason? _pauseReason;
  int _targetSeconds = 0;
  SessionResult? _pendingDecision;

  DateTime? _startedAt;
  Duration _pausedTotal = Duration.zero;
  DateTime? _pausedAt;
  Duration _lastElapsed = Duration.zero;
  final ValueNotifier<Duration> _elapsedNotifier =
      ValueNotifier<Duration>(Duration.zero);

  Timer? _ticker;
  Timer? _endCueWatchdog;
  StreamSubscription<AudioInterruptionEvent>? _interruptionSub;
  StreamSubscription<void>? _becomingNoisySub;

  bool _observerRegistered = false;
  bool _sessionConfigured = false;
  bool _focusHeld = false;
  bool _pendingStartCue = false;
  bool _disposed = false;

  // ── Public surface ────────────────────────────────────────────────────────

  MeditationPhase get phase => _phase;
  PauseReason? get pauseReason => _pauseReason;
  int get targetSeconds => _targetSeconds;
  SessionResult? get pendingDecision => _pendingDecision;
  Map<MeditationCue, bool> get cueAvailability => _cues.availability;

  /// Repaints at 1 Hz while a session runs. Separate from [notifyListeners] so
  /// the clock does not rebuild the whole page's control tree every second.
  ValueListenable<Duration> get elapsedListenable => _elapsedNotifier;

  Duration get elapsed => _lastElapsed;

  /// Seconds to show on the clock: counts down for a targeted session, up for
  /// an open-ended one.
  int get remainingOrElapsedSeconds => _targetSeconds > 0
      ? (_targetSeconds - _lastElapsed.inSeconds).clamp(0, _targetSeconds)
      : _lastElapsed.inSeconds;

  // ── Setup ─────────────────────────────────────────────────────────────────

  /// Called by the page on every entry. Idempotent.
  Future<void> ensurePrepared() async {
    if (!_observerRegistered) {
      WidgetsBinding.instance.addObserver(this);
      _observerRegistered = true;
    }
    await _configureAudioSession();
    await _ensureCuesForCurrentLanguage();
    reconcile();
    if (!_cues.ready) {
      // One retry in the background; a Start before it lands is covered by
      // _pendingStartCue.
      unawaited(_ensureCuesForCurrentLanguage());
    }
  }

  /// Loads the cues for the current app language.
  ///
  /// [atSessionStart] is the Start path, where the phase is already `running`
  /// but no cue has played yet: the language must be re-resolved there because
  /// the timer page is not rebuilt from scratch when the user returns from the
  /// pushed `/settings/language` route, so `ensurePrepared()` alone would keep
  /// playing the language that was current when the page was first opened.
  Future<void> _ensureCuesForCurrentLanguage({
    bool atSessionStart = false,
  }) async {
    final language = meditationCueLanguage(
        LocalizationService().currentLocale.languageCode);
    if (_cues.preparedLanguage == language && _cues.ready) return;
    // Never swap an asset out from under a live session — but do load when
    // there is nothing usable yet, which is the retry path for a Start that
    // happened before the cues finished loading, and at session start, where
    // nothing is playing yet.
    if (_cues.ready && _phase != MeditationPhase.idle && !atSessionStart) {
      return;
    }
    await _cues.prepare(language);
    _flushPendingStartCue();
    _safeNotify();
  }

  /// Installs the process-wide audio session configuration and the
  /// interruption / becoming-noisy subscriptions. First call only.
  Future<void> _configureAudioSession() async {
    if (_sessionConfigured) return;
    _sessionConfigured = true;
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration(
        avAudioSessionCategory: AVAudioSessionCategory.playback,
        avAudioSessionMode: AVAudioSessionMode.defaultMode,
        // Applies to every setActive(false) in this process, including the
        // bhajan player's via audio_service. That is the behaviour we want
        // there too: other apps may resume when we let go of the session.
        avAudioSessionSetActiveOptions:
            AVAudioSessionSetActiveOptions.notifyOthersOnDeactivation,
        androidAudioAttributes: AndroidAudioAttributes(
          contentType: AndroidAudioContentType.music,
          usage: AndroidAudioUsage.media,
        ),
        androidAudioFocusGainType: AndroidAudioFocusGainType.gain,
        // Must live in configure(), not setActive(): the duck mapping reads
        // it off the configuration. Passing it to setActive() only (as this
        // page used to) is why a ringtone was mishandled as a full
        // interruption instead of a duck.
        androidWillPauseWhenDucked: false,
      ));

      _interruptionSub ??= session.interruptionEventStream.listen((event) {
        // A notification chime ducks us; it must never pause the session.
        if (event.type == AudioInterruptionType.duck) return;
        if (event.begin) {
          _onInterruptionBegan(
            permanent: defaultTargetPlatform == TargetPlatform.android &&
                event.type == AudioInterruptionType.unknown,
          );
        } else {
          // Deliberately not branched on type: iOS routinely omits
          // `shouldResume` after a declined call, and a session that stays
          // stuck paused is requirement 4's exact failure.
          _resumeFromInterruption();
        }
      });

      // Phase-independent: unplugging headphones must not blast a cue out of
      // the loudspeaker, in any phase — including during the end cue. This
      // replaces what handleInterruptions: false removes from the players.
      _becomingNoisySub ??= session.becomingNoisyEventStream.listen((_) {
        unawaited(_cues.stopCues());
      });
    } catch (e) {
      debugPrint('⚠️ Meditation: could not configure the audio session: $e');
    }
  }

  // ── Elapsed time ──────────────────────────────────────────────────────────

  Duration _computeElapsed() {
    final startedAt = _startedAt;
    if (startedAt == null) return _lastElapsed;
    var paused = _pausedTotal;
    final pausedAt = _pausedAt;
    if (pausedAt != null) paused += DateTime.now().difference(pausedAt);
    var value = DateTime.now().difference(startedAt) - paused;
    if (value < _lastElapsed) value = _lastElapsed; // never run backwards
    if (_targetSeconds > 0 && value.inSeconds > _targetSeconds) {
      value = Duration(seconds: _targetSeconds);
    }
    return value;
  }

  /// The only writer of [_lastElapsed] and the clock notifier.
  void _advanceElapsed() {
    _lastElapsed = _computeElapsed();
    if (!_disposed) _elapsedNotifier.value = _lastElapsed;
  }

  void _startTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      _advanceElapsed();
      if (_phase == MeditationPhase.running &&
          _targetSeconds > 0 &&
          _lastElapsed.inSeconds >= _targetSeconds) {
        _finish(completed: true);
      }
    });
  }

  void _safeNotify() {
    if (_disposed) return;
    notifyListeners();
  }

  // ── Transitions ───────────────────────────────────────────────────────────

  /// Sets the target duration. Only meaningful while idle; 0 means open-ended.
  void setTarget(int seconds) {
    if (_phase != MeditationPhase.idle) return;
    final clamped = seconds.clamp(0, _maxSessionSeconds);
    if (clamped == _targetSeconds) return;
    _targetSeconds = clamped;
    _safeNotify();
  }

  void start() {
    if (_phase != MeditationPhase.idle) return;

    // Synchronous first, before any await, so a double tap cannot start twice.
    _phase = MeditationPhase.running;
    _pauseReason = null;
    _startedAt = DateTime.now();
    _pausedTotal = Duration.zero;
    _pausedAt = null;
    _lastElapsed = Duration.zero;
    _elapsedNotifier.value = Duration.zero;
    _pendingDecision = null;

    final globalPlayer = bhajan.EnhancedAudioPlayerService();
    if (globalPlayer.isPlaying) {
      globalPlayer.pause().catchError(
          (e) => debugPrint('⚠️ Could not pause the bhajan player: $e'));
    }

    // The timer is never delayed by audio: the ticker starts now and the
    // audio is brought up behind it.
    _startTicker();
    unawaited(_beginAudioForStart());
    _safeNotify();
  }

  /// Takes focus, re-resolves the cue language, starts the keep-alive, then
  /// plays the start cue — in that order, because iOS wants an active session
  /// before playback.
  Future<void> _beginAudioForStart() async {
    await _requestFocus();
    // Re-resolve the language before anything plays: the loaded cues may be
    // from before an in-app language change. A no-op when they already match.
    await _ensureCuesForCurrentLanguage(atSessionStart: true);
    await _cues.startKeepAlive();
    if (_phase != MeditationPhase.running) {
      // Ended (e.g. abandoned with Back) while the audio was still coming up:
      // the keep-alive just started must not be left playing.
      if (_phase == MeditationPhase.idle) unawaited(_cues.stopAll());
      return;
    }
    if (_cues.availability[MeditationCue.start] == true) {
      unawaited(_cues.playStart());
      return;
    }
    // Cues are still loading — play as soon as they land, provided the
    // session is still young enough for a start cue to make sense.
    _pendingStartCue = true;
    await _ensureCuesForCurrentLanguage(atSessionStart: true);
  }

  void pause() {
    if (_phase != MeditationPhase.running) return;
    _phase = MeditationPhase.paused;
    _pauseReason = PauseReason.user;
    _pausedAt = DateTime.now();
    _ticker?.cancel();
    _ticker = null;
    _advanceElapsed();
    unawaited(_cues.stopStart());
    unawaited(_cues.pauseKeepAlive());
    unawaited(_releaseFocus());
    _safeNotify();
  }

  void resume() {
    if (_phase != MeditationPhase.paused) return;
    final pausedAt = _pausedAt;
    if (pausedAt != null) {
      _pausedTotal += DateTime.now().difference(pausedAt);
      _pausedAt = null;
    }
    _phase = MeditationPhase.running;
    _pauseReason = null;
    unawaited(_resumeAudio());
    _advanceElapsed();
    if (_targetSeconds > 0 && _lastElapsed.inSeconds >= _targetSeconds) {
      _finish(completed: true);
      return;
    }
    _startTicker();
    _safeNotify();
  }

  /// The user tapped End/Stop.
  void end() {
    if (_phase != MeditationPhase.running && _phase != MeditationPhase.paused) {
      return;
    }
    _advanceElapsed();
    if (_lastElapsed.inSeconds < kMinimumSessionSeconds) {
      // Too short to be a session: no cue, no dialog, discard silently and
      // keep the chosen target. The audio still has to be put away.
      unawaited(_cues.stopAll());
      unawaited(_releaseFocus());
      _resetToIdle();
      return;
    }
    _finish(completed: false);
  }

  void _onInterruptionBegan({required bool permanent}) {
    if (_phase != MeditationPhase.running) return;
    _phase = MeditationPhase.paused;
    _pauseReason =
        permanent ? PauseReason.permanentAudioLoss : PauseReason.interruption;
    _pausedAt = DateTime.now();
    _ticker?.cancel();
    _ticker = null;
    _advanceElapsed();
    unawaited(_cues.stopCues());
    unawaited(_cues.pauseKeepAlive());
    // The focus request is deliberately NOT abandoned — on Android that
    // destroys the channel the "focus regained" event would arrive on — but
    // the session is no longer ours to play into: iOS deactivates the
    // AVAudioSession for the duration of an interruption and expects the app
    // to re-activate it, and the players cannot (handleAudioSessionActivation:
    // false). Clearing the flag without calling setActive(false) is what makes
    // every recovery path below re-issue setActive(true).
    _focusHeld = false;
    _safeNotify();
  }

  /// The single bounded resume path, used by the interruption-end edge and by
  /// [reconcile] on app resume.
  void _resumeFromInterruption() {
    if (_phase != MeditationPhase.paused) return;
    if (_pauseReason == PauseReason.user) return;
    final pausedAt = _pausedAt;
    if (pausedAt != null &&
        DateTime.now().difference(pausedAt) >= kMaxInterruptionPause) {
      // A call that outlasted the bound ends the session instead of resuming
      // one the user has long since walked away from.
      _pausedTotal += DateTime.now().difference(pausedAt);
      _pausedAt = null;
      _finish(completed: false);
      return;
    }
    resume();
  }

  void _finish({required bool completed}) {
    if (_phase == MeditationPhase.ending ||
        _phase == MeditationPhase.awaitingDecision ||
        _phase == MeditationPhase.idle) {
      return;
    }
    // Closed before the first await: this is the idempotency gate.
    _phase = MeditationPhase.ending;
    _pauseReason = null;
    _ticker?.cancel();
    _ticker = null;
    final pausedAt = _pausedAt;
    if (pausedAt != null) {
      _pausedTotal += DateTime.now().difference(pausedAt);
      _pausedAt = null;
    }
    _advanceElapsed();
    _pendingStartCue = false;

    // A manual End must never leave both cues playing at once.
    unawaited(_cues.stopStart());

    final startedAt = _startedAt ?? DateTime.now().subtract(_lastElapsed);
    var endedAt = startedAt.add(_lastElapsed + _pausedTotal);
    if (!endedAt.isAfter(startedAt)) {
      endedAt = startedAt.add(const Duration(seconds: 1));
    }
    final duration = _lastElapsed.inSeconds.clamp(1, _maxSessionSeconds);

    _pendingDecision = SessionResult(
      startedAt: startedAt,
      endedAt: endedAt,
      durationSeconds: duration,
      completed: completed,
    );

    // Not awaited: the decision dialog must appear immediately, with the cue
    // playing underneath it. Focus and the keep-alive are held until the cue
    // is actually finished — never merely while the user thinks about it.
    unawaited(_playEndCue());

    _phase = MeditationPhase.awaitingDecision;
    _safeNotify();

    // Backstop in case the platform never reports the cue as finished.
    _endCueWatchdog?.cancel();
    _endCueWatchdog = Timer(kEndCueWatchdog, _settleAfterEndCue);
  }

  /// Takes focus first, then plays the end cue — the same ordering as
  /// [_beginAudioForStart], because a `play()` that lands before
  /// `setActive(true)` is silent on iOS. Ending from a paused state always
  /// needs this: the user's Pause released focus.
  Future<void> _playEndCue() async {
    if (!_focusHeld) await _requestFocus();
    await _cues.playEnd();
    _settleAfterEndCue();
  }

  void _settleAfterEndCue() {
    _endCueWatchdog?.cancel();
    _endCueWatchdog = null;
    if (_phase != MeditationPhase.awaitingDecision) return;
    unawaited(_cues.pauseKeepAlive());
    unawaited(_releaseFocus());
  }

  // ── Audio focus ───────────────────────────────────────────────────────────

  /// Brings the audio back up for a running session: focus first, keep-alive
  /// second. Used by [resume] and [reconcile], which is how a session that was
  /// paused by a call gets an active session again — iOS deactivated ours when
  /// the call began.
  Future<void> _resumeAudio() async {
    if (!_focusHeld) await _requestFocus();
    await _cues.startKeepAlive();
  }

  Future<void> _requestFocus() async {
    try {
      final session = await AudioSession.instance;
      await session.setActive(true);
      _focusHeld = true;
    } catch (e) {
      debugPrint('⚠️ Meditation: could not take audio focus: $e');
    }
  }

  Future<void> _releaseFocus() async {
    _focusHeld = false;
    // Never deactivate the process-wide session under the mini player.
    if (bhajan.EnhancedAudioPlayerService().isPlaying) return;
    try {
      final session = await AudioSession.instance;
      await session.setActive(false);
    } catch (e) {
      debugPrint('⚠️ Meditation: could not release audio focus: $e');
    }
  }

  // ── Lifecycle / reconciliation ────────────────────────────────────────────

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) reconcile();
  }

  /// Re-derives everything from the wall clock. Safe from any phase — every
  /// step is phase-gated. Called on app resume and on page entry, which is how
  /// a session that completed behind a locked screen gets its dialog.
  void reconcile() {
    _resumeFromInterruption();
    _advanceElapsed();
    if (_phase == MeditationPhase.running &&
        _targetSeconds > 0 &&
        _lastElapsed.inSeconds >= _targetSeconds) {
      _finish(completed: true);
      return;
    }
    if (_phase == MeditationPhase.running) {
      if (!_focusHeld || !_cues.keepAlivePlaying) unawaited(_resumeAudio());
      if (_ticker == null) _startTicker();
    }
    _safeNotify();
  }

  void _flushPendingStartCue() {
    if (!_pendingStartCue) return;
    if (_cues.availability[MeditationCue.start] != true) return;
    if (_phase != MeditationPhase.running ||
        _lastElapsed.inSeconds >= kStartCueGraceSeconds) {
      _pendingStartCue = false;
      return;
    }
    _pendingStartCue = false;
    unawaited(_cues.playStart());
  }

  // ── Decision ──────────────────────────────────────────────────────────────

  /// Posts the pending session. Returns false and keeps the session intact on
  /// any failure, so the dialog can retry in place and nothing is ever lost.
  Future<bool> save({String? notes}) async {
    final result = _pendingDecision;
    if (result == null) return false;
    try {
      final response = await _apiService.recordMeditationSession(
        // Local naive ISO-8601, byte-identical to what this screen has always
        // sent. The server's contract is unchanged by this work.
        startTime: result.startedAt.toIso8601String(),
        endTime: result.endedAt.toIso8601String(),
        durationSeconds: result.durationSeconds,
        notes: (notes != null && notes.isNotEmpty) ? notes : null,
      );
      if (response['success'] == true) {
        await _cues.stopAll();
        await _releaseFocus();
        _resetToIdle();
        return true;
      }
      debugPrint('❌ Meditation save failed: ${response['message']}');
      return false;
    } catch (e) {
      debugPrint('❌ Meditation save threw: ${e.runtimeType}');
      return false;
    }
  }

  /// The user left the screen with Back mid-session: ends the session from
  /// any phase, silences the audio and clears the chosen duration. Nothing is
  /// recorded — there is no pending result and no API call. Synchronous on
  /// purpose so the screen can navigate away in the same tap.
  void abandon() {
    unawaited(_cues.stopAll());
    unawaited(_releaseFocus());
    _resetToIdle();
    setTarget(0);
  }

  Future<void> discard() async {
    await _cues.stopAll();
    await _releaseFocus();
    _resetToIdle();
  }

  void _resetToIdle() {
    _ticker?.cancel();
    _ticker = null;
    _endCueWatchdog?.cancel();
    _endCueWatchdog = null;
    _phase = MeditationPhase.idle;
    _pauseReason = null;
    _pendingDecision = null;
    _startedAt = null;
    _pausedAt = null;
    _pausedTotal = Duration.zero;
    _lastElapsed = Duration.zero;
    _pendingStartCue = false;
    if (!_disposed) _elapsedNotifier.value = Duration.zero;
    _safeNotify();
  }

  /// Called when the timer page is disposed. Quietens the players if nothing
  /// is in flight; it never disposes them and never drops the observer,
  /// because the session outlives the page.
  Future<void> releaseIfIdle() async {
    if (_phase != MeditationPhase.idle) return;
    await _cues.stopAll();
  }

  /// Not called in production — the singleton lives for the whole process.
  /// Overridden so that a stray `dispose()` can never leave timers running or
  /// a disposed notifier being written to.
  @override
  void dispose() {
    _disposed = true;
    _ticker?.cancel();
    _endCueWatchdog?.cancel();
    _elapsedNotifier.dispose();
    super.dispose();
  }
}
