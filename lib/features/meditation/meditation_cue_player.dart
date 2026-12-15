import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show AssetManifest, rootBundle;
import 'package:just_audio/just_audio.dart';

import '../../core/services/meditation_cue_assets.dart';

/// The two spoken cues of a meditation session.
enum MeditationCue { start, end }

/// Owns every [AudioPlayer] the meditation session needs: the start cue, the
/// end cue and a silent looping keep-alive that stops the OS from suspending
/// the session while the screen is locked.
///
/// The players are built once and **never disposed in production**:
/// `AudioPlayer.dispose()` is terminal and every later call silently no-ops,
/// which is exactly the bug that made a second visit to the timer page play no
/// sound. [MeditationSessionController] owns this object for the process
/// lifetime.
///
/// Nothing here throws. A missing asset, a failed load or a rejected `play()`
/// is logged and recorded in [availability]; the timer must run regardless.
class MeditationCuePlayer {
  MeditationCuePlayer();

  // handleInterruptions: false — the controller owns interruption policy, so
  // just_audio must not pause/resume these players behind its back.
  // handleAudioSessionActivation: false — the controller owns setActive().
  final AudioPlayer _start = AudioPlayer(
    handleInterruptions: false,
    handleAudioSessionActivation: false,
  );
  final AudioPlayer _end = AudioPlayer(
    handleInterruptions: false,
    handleAudioSessionActivation: false,
  );
  final AudioPlayer _keepAlive = AudioPlayer(
    handleInterruptions: false,
    handleAudioSessionActivation: false,
  );

  static const String _keepAliveAsset = 'assets/audio/silence_10s.wav';

  AssetManifest? _manifest;
  String? _preparedLanguage;
  bool _keepAliveLoaded = false;

  // A load in flight, and what language it is loading. Two concurrent
  // setAsset() calls on the same player make the loser throw, which would
  // record the cue as unavailable even though the winner loaded it — so a
  // second prepare() either joins the first or queues behind it.
  Future<void>? _inFlight;
  String? _inFlightLanguage;

  final Map<MeditationCue, bool> _availability = {
    MeditationCue.start: false,
    MeditationCue.end: false,
  };

  /// Which cues resolved to a real asset on the last [prepare].
  Map<MeditationCue, bool> get availability => Map.unmodifiable(_availability);

  /// True when both cues are loaded and ready to play.
  bool get ready =>
      _availability[MeditationCue.start] == true &&
      _availability[MeditationCue.end] == true;

  /// The cue language the players are currently loaded for, or null.
  String? get preparedLanguage => _preparedLanguage;

  bool get keepAlivePlaying => _keepAlive.playing;

  /// Resolves and loads both cues for [language] (a cue token such as
  /// `english`, see [meditationCueLanguage]) plus the keep-alive.
  ///
  /// Tier chain per cue: `Meditation_{cue}_{language}.mp3` →
  /// `Meditation_{cue}_english.mp3` → legacy `Meditation_{cue}.mp3` → no cue.
  Future<void> prepare(String language) {
    if (_preparedLanguage == language && ready) return Future<void>.value();
    final inFlight = _inFlight;
    if (inFlight != null) {
      // Same language: join it. Different language: run after it, so the two
      // loads never touch the same player at once.
      return _inFlightLanguage == language
          ? inFlight
          : inFlight.then((_) => prepare(language));
    }
    _inFlightLanguage = language;
    final load = _prepare(language).whenComplete(() {
      _inFlight = null;
      _inFlightLanguage = null;
    });
    _inFlight = load;
    return load;
  }

  Future<void> _prepare(String language) async {
    await _loadManifest();
    await Future.wait([
      _prepareCue(MeditationCue.start, _start, language),
      _prepareCue(MeditationCue.end, _end, language),
      _prepareKeepAlive(),
    ]);
    _preparedLanguage = language;
  }

  Future<void> _loadManifest() async {
    if (_manifest != null) return;
    try {
      _manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    } catch (e) {
      debugPrint('⚠️ Meditation cues: asset manifest unavailable: $e');
    }
  }

  List<String> _tiersFor(MeditationCue cue, String language) {
    final name = cue == MeditationCue.start ? 'start' : 'end';
    return <String>[
      'assets/audio/Meditation_${name}_$language.mp3',
      'assets/audio/Meditation_${name}_english.mp3',
      'assets/audio/Meditation_$name.mp3',
    ];
  }

  bool _exists(String asset) {
    final manifest = _manifest;
    if (manifest == null) return true; // no manifest → let setAsset decide
    return manifest.listAssets().contains(asset);
  }

  Future<void> _prepareCue(
      MeditationCue cue, AudioPlayer player, String language) async {
    for (final asset in _tiersFor(cue, language)) {
      if (!_exists(asset)) continue;
      try {
        await player.setAsset(asset);
        _availability[cue] = true;
        debugPrint('✅ Meditation cue ${cue.name} ← $asset');
        return;
      } catch (e) {
        debugPrint('⚠️ Meditation cue ${cue.name}: $asset failed to load: $e');
      }
    }
    _availability[cue] = false;
    debugPrint('❌ Meditation cue ${cue.name}: no asset available '
        '(language=$language) — the session runs without it');
  }

  Future<void> _prepareKeepAlive() async {
    if (_keepAliveLoaded) return;
    try {
      await _keepAlive.setAsset(_keepAliveAsset);
      await _keepAlive.setLoopMode(LoopMode.one);
      await _keepAlive.setVolume(0);
      _keepAliveLoaded = true;
    } catch (e) {
      // Only background punctuality suffers; wall-clock elapsed still works.
      debugPrint('⚠️ Meditation keep-alive unavailable: $e');
    }
  }

  /// Plays the start cue from the top. The future resolves when the cue has
  /// finished (or was stopped).
  Future<void> playStart() => _play(_start, MeditationCue.start);

  /// Plays the end cue from the top. The future resolves when the cue has
  /// finished (or was stopped), which is the controller's signal that it can
  /// let go of audio focus.
  Future<void> playEnd() => _play(_end, MeditationCue.end);

  Future<void> _play(AudioPlayer player, MeditationCue cue) async {
    if (_availability[cue] != true) {
      debugPrint('⚠️ Meditation cue ${cue.name} not available — skipping');
      return;
    }
    try {
      // `playing` stays true after a cue completes, and just_audio's `play()`
      // returns immediately when it is already true. Pausing first is what
      // makes the returned future mean "this cue finished" on every session,
      // not just the first.
      if (player.playing) await player.pause();
      await player.seek(Duration.zero);
      await player.play();
    } catch (e) {
      debugPrint('⚠️ Meditation cue ${cue.name} play failed: $e');
    }
    // Leave the player paused at the top, loaded and ready for the next
    // session. Never dispose it.
    try {
      if (player.playing) await player.pause();
      await player.seek(Duration.zero);
    } catch (_) {}
  }

  Future<void> stopStart() => _stop(_start, 'start cue');

  /// Stops both cues; the keep-alive keeps running.
  Future<void> stopCues() async {
    await _stop(_start, 'start cue');
    await _stop(_end, 'end cue');
  }

  Future<void> stopAll() async {
    await stopCues();
    await pauseKeepAlive();
  }

  Future<void> startKeepAlive() async {
    if (!_keepAliveLoaded) {
      await _prepareKeepAlive();
      if (!_keepAliveLoaded) return;
    }
    if (_keepAlive.playing) return;
    // Not awaited: it loops, so its play() future never completes.
    unawaited(_keepAlive
        .play()
        .catchError((Object e) => debugPrint('⚠️ Keep-alive play failed: $e')));
  }

  Future<void> pauseKeepAlive() async {
    if (!_keepAlive.playing) return;
    try {
      await _keepAlive.pause();
    } catch (e) {
      debugPrint('⚠️ Meditation keep-alive pause failed: $e');
    }
  }

  Future<void> _stop(AudioPlayer player, String what) async {
    // stop() unloads on some platforms; pause()+seek keeps the buffered source
    // so the next session plays instantly.
    if (!player.playing) return;
    try {
      await player.pause();
      await player.seek(Duration.zero);
    } catch (e) {
      debugPrint('⚠️ Meditation $what stop failed: $e');
    }
  }
}
