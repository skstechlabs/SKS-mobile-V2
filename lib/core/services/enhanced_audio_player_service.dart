import 'package:just_audio/just_audio.dart' as just_audio;
import 'package:just_audio/just_audio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'dart:async';
import 'dart:developer' as developer;
import '../models/audio_model.dart';
import '../utils/audio_duration.dart';
import 'audio_bootstrap.dart';
import 'audio_cache_service.dart';
import 'audio_handler.dart';
import 'localization_service.dart';

enum LoopMode { off, all, one }

/// The loop mode to forward to the native player for an app-level [mode].
///
/// The player only ever holds a single source; the queue lives in this
/// service. Native repeat-all on a single source restarts the current track
/// and never reports `ProcessingState.completed`, so the auto-advance listener
/// would never advance the queue. Repeat-all is therefore handled by the
/// service (see [nextIndexOnCompletion], which wraps around) and only
/// repeat-one is delegated to the native player.
just_audio.LoopMode nativeLoopModeFor(LoopMode mode) =>
    mode == LoopMode.one ? just_audio.LoopMode.one : just_audio.LoopMode.off;

/// The queue index to play when the current track completes, or `null` when
/// the queue is finished and playback must stop.
///
/// `off` advances and stops after the last song, `all` wraps to the first
/// song, `one` repeats the current song. An empty queue or an out-of-range
/// [currentIndex] (for example `-1` after `stop()`) also returns `null`.
int? nextIndexOnCompletion({
  required int currentIndex,
  required int length,
  required LoopMode mode,
}) {
  if (length <= 0 || currentIndex < 0 || currentIndex >= length) return null;
  switch (mode) {
    case LoopMode.one:
      return currentIndex;
    case LoopMode.all:
      return (currentIndex + 1) % length;
    case LoopMode.off:
      return currentIndex + 1 < length ? currentIndex + 1 : null;
  }
}

class EnhancedAudioPlayerService extends ChangeNotifier {
  static final EnhancedAudioPlayerService _instance =
      EnhancedAudioPlayerService._internal();
  factory EnhancedAudioPlayerService() => _instance;
  EnhancedAudioPlayerService._internal() {
    // Keep the lock-screen / notification title (Android media notification,
    // iOS Control Center) in sync with the selected app language.
    LocalizationService().addListener(_refreshMediaItemTitle);
  }

  void _refreshMediaItemTitle() {
    final h = _audioHandler;
    final song = currentSong;
    if (h == null || song == null) return;
    h.setMediaItem(song.displayTitle, song.artist ?? song.description ?? '',
        duration: _mediaItemDuration(song));
  }

  // Nullable instead of late final — prevents LateInitializationError on
  // warm restart where the Dart singleton survives but initialize() is called
  // a second time (or where the previous AudioPlayer was disposed).
  AudioPlayer? _audioPlayer;
  MyAudioHandler? _audioHandler;
  final AudioCacheService _cacheService = AudioCacheService();

  List<AudioModel> _playlist = [];
  int _currentIndex = 0;
  bool _isInitialized = false;

  /// The in-flight (or completed) [initialize] call, so concurrent callers
  /// share one initialization instead of each attaching its own listeners.
  /// Cleared only when the player is found disposed and has to be rebuilt.
  Future<void>? _initFuture;

  /// The player stream listeners attached by [_initialize], held so a
  /// re-initialization can cancel them instead of leaving a second copy
  /// attached to the same player.
  final List<StreamSubscription<dynamic>> _playerSubscriptions =
      <StreamSubscription<dynamic>>[];
  bool _isLooping = false;
  LoopMode _loopMode = LoopMode.off;
  bool _isLoadingAudio = false;
  double _downloadProgress = 0.0;

  // ── Safe accessor — auto-initializes if called before initialize() ─────────
  AudioPlayer get player {
    if (_audioPlayer == null) {
      developer.log('⚠️ EnhancedAudioPlayerService: player accessed before initialize(), creating fallback');
      _audioPlayer = AudioPlayer();
    }
    return _audioPlayer!;
  }

  // Getters
  List<AudioModel> get playlist => _playlist;
  int get currentIndex => _currentIndex;
  bool get isInitialized => _isInitialized;
  bool get isLooping => _isLooping;
  LoopMode get loopMode => _loopMode;
  bool get isLoadingAudio => _isLoadingAudio;
  double get downloadProgress => _downloadProgress;

  AudioModel? get currentSong {
    if (_playlist.isEmpty ||
        _currentIndex < 0 ||
        _currentIndex >= _playlist.length) {
      return null;
    }
    return _playlist[_currentIndex];
  }

  /// Creates the player and attaches its stream listeners, at most once.
  ///
  /// SINGLE-FLIGHT, and it has to be: five widgets call this from `initState`
  /// without awaiting it (`main_scaffold`, `home_page`, `mini_audio_player`,
  /// `all_songs_page`, `playlist_screen`). While `main()` still awaited this
  /// before `runApp()`, every one of those calls hit the already-initialized
  /// fast path below. Now that the audio stack starts after the first frame
  /// (see [AudioBootstrap]), they race that bootstrap instead — and because
  /// `_isInitialized` is only set part-way through, each racer used to get
  /// past the guard and attach its OWN copy of the stream listeners. Three
  /// copies of the `processingStateStream` listener meant three `nextSong()`
  /// calls per track completion, so auto-advance jumped three tracks instead
  /// of one (measured on emulator-5554). Sharing one future fixes that for
  /// every caller, awaited or not.
  Future<void> initialize() {
    // On warm restart the singleton survives but the underlying AudioPlayer
    // platform channel may be torn down. Re-initialize if the player is gone
    // or if we have never initialized.
    if (_isInitialized && _audioPlayer != null) {
      // Quick sanity check: if the player's processing state is not accessible,
      // it has been disposed — force a fresh initialization.
      try {
        _audioPlayer!.processingState; // access getter — throws if player is disposed
        return Future<void>.value(); // still healthy — nothing to do
      } catch (_) {
        developer.log('⚠️ EnhancedAudioPlayerService: existing player is disposed, re-initializing');
        _audioPlayer = null;
        _audioHandler = null;
        _isInitialized = false;
        _initFuture = null; // the next call must really rebuild the player
      }
    }

    return _initFuture ??= _initialize();
  }

  Future<void> _initialize() async {
    try {
      await _cacheService.initialize();

      if (MyAudioHandler.isServiceRunning) {
        _audioHandler = MyAudioHandler();
        _audioPlayer = _audioHandler!.player;
        developer.log('✅ EnhancedAudioPlayerService using AudioHandler player');
      } else {
        _audioPlayer = AudioPlayer();
        developer.log('✅ EnhancedAudioPlayerService using standalone AudioPlayer');
      }
    } catch (e) {
      _audioPlayer = AudioPlayer();
      developer.log('⚠️ EnhancedAudioPlayerService fallback player: $e');
    }

    _isInitialized = true;

    // Stream subscriptions — re-attached on (re-)initialization, which means
    // the previous set must go first. The handler's AudioPlayer is a
    // singleton that outlives a re-initialization, so leaving the old
    // subscriptions attached would duplicate the auto-advance listener.
    await _cancelPlayerSubscriptions();
    _playerSubscriptions.addAll(<StreamSubscription<dynamic>>[
      _audioPlayer!.playerStateStream.listen((_) => notifyListeners()),
      _audioPlayer!.positionStream.listen((_) => notifyListeners()),
      _audioPlayer!.durationStream.listen((_) => notifyListeners()),
      _audioPlayer!.processingStateStream.listen((state) {
        if (state == ProcessingState.completed) {
          _onTrackCompleted();
        }
      }),
    ]);
  }

  /// Auto-advance when the current track completes, per [_loopMode].
  Future<void> _onTrackCompleted() async {
    final next = nextIndexOnCompletion(
      currentIndex: _currentIndex,
      length: _playlist.length,
      mode: _loopMode,
    );
    if (next == null) {
      await _finishQueue();
    } else if (next == _currentIndex) {
      // Repeat-one fallback (native loop-one normally never completes) or
      // repeat-all on a one-song queue.
      await player.seek(Duration.zero);
      await play();
    } else {
      await _goToIndex(next);
    }
  }

  /// Loop is off and the last song ended: stop playing but keep the queue, so
  /// the mini player, Now Playing screen and notification stay in a paused
  /// state on the last song. (`stop()` would clear the queue and pop the UI.)
  Future<void> _finishQueue() async {
    await pause();
    await seekTo(Duration.zero);
    notifyListeners();
  }

  Future<void> _cancelPlayerSubscriptions() async {
    if (_playerSubscriptions.isEmpty) return;
    for (final StreamSubscription<dynamic> sub in _playerSubscriptions) {
      try {
        await sub.cancel();
      } catch (_) {}
    }
    _playerSubscriptions.clear();
  }

  Future<void> setPlaylist(List<AudioModel> songs, {int startIndex = 0}) async {
    // initialize() moved out of main()'s pre-runApp chain into
    // AudioBootstrap, which runs after the first frame — and initialize() is
    // what attaches the processingStateStream listener that auto-advances to
    // the next track. Every playback entry point therefore waits for it.
    await AudioBootstrap.ensureStarted();
    _playlist = songs;
    _currentIndex = startIndex;
    await _loadCurrentSong();
    notifyListeners();
  }

  Future<void> _loadCurrentSong() async {
    if (_playlist.isEmpty) return;

    final song = _playlist[_currentIndex];
    final url = song.audioUrl;
    if (url.isEmpty) return;

    try {
      _isLoadingAudio = true;
      _downloadProgress = 0.0;
      notifyListeners();

      final h = _audioHandler;
      final meta = song.artist ?? song.description ?? '';

      Future<void> playFile(String path) async {
        _downloadProgress = 1.0;
        if (h != null) {
          await h.player.setFilePath(path);
          h.setMediaItem(song.displayTitle, meta,
              duration: _mediaItemDuration(song));
        } else {
          await player.setFilePath(path);
        }
      }

      Future<void> streamOnly() async {
        if (h != null) {
          await h.setUrl(url);
          h.setMediaItem(song.displayTitle, meta,
              duration: _mediaItemDuration(song));
        } else {
          await player.setUrl(url);
        }
      }

      var cached = await _cacheService.getCachedFilePath(url);

      // The preload of the next track may already be downloading this URL.
      // Wait briefly for it instead of starting a second transfer.
      if (cached == null) {
        final inFlight = _cacheService.inFlightDownload(url);
        if (inFlight != null) {
          await inFlight.timeout(const Duration(seconds: 3), onTimeout: () => null);
          cached = await _cacheService.getCachedFilePath(url);
        }
      }

      if (cached != null) {
        developer.log('Using cached audio: ${song.title}');
        await playFile(cached);
      } else if (_cacheService.inFlightDownload(url) != null) {
        // Preload still running: play from the network, the preload will
        // finish the cache file. No second download.
        developer.log('Streaming audio (preload in flight): ${song.title}');
        await streamOnly();
      } else if (kIsWeb) {
        developer.log('Streaming audio: ${song.title}');
        await streamOnly();
      } else {
        // One transfer: just_audio plays while writing the same cache file
        // AudioCacheService reads, so no separate download is started.
        developer.log('Streaming audio and caching: ${song.title}');
        final source = await _cacheService.streamingSourceFor(url);
        await (h?.player ?? player).setAudioSource(source, preload: true);
        h?.setMediaItem(song.displayTitle, meta,
              duration: _mediaItemDuration(song));
      }
    } catch (e) {
      developer.log('Error loading audio: $e');
      debugPrint('[AudioPlayer] fallback=plain-setUrl title=${song.title} error=$e');
      try {
        await player.setUrl(url);
      } catch (fe) {
        developer.log('Fallback streaming failed: $fe');
      }
    } finally {
      _isLoadingAudio = false;
      notifyListeners();
    }
  }

  Future<void> playSong(List<AudioModel> songs, int index,
      {bool resetLoopMode = true}) async {
    await AudioBootstrap.ensureStarted();
    if (resetLoopMode && _loopMode != LoopMode.off) {
      await setLoopMode(LoopMode.off);
    }
    await setPlaylist(songs, startIndex: index);
    await play();
  }

  Future<void> play() async {
    try {
      final h = _audioHandler;
      if (h != null) {
        await h.play();
      } else {
        await player.play();
      }
      preloadNextSong();
    } catch (e) {
      developer.log('Error playing audio: $e');
    } finally {
      notifyListeners();
    }
  }

  Future<void> pause() async {
    try {
      final h = _audioHandler;
      if (h != null) {
        await h.pause();
      } else {
        await player.pause();
      }
    } catch (e) {
      developer.log('Error pausing audio: $e');
    } finally {
      notifyListeners();
    }
  }

  Future<void> stop() async {
    try {
      final h = _audioHandler;
      if (h != null) {
        await h.stop();
      } else {
        await player.stop();
      }
    } catch (e) {
      developer.log('Error stopping audio: $e');
    } finally {
      _playlist = [];
      _currentIndex = -1;
      notifyListeners();
    }
  }

  Future<void> nextSong() async {
    if (_playlist.isEmpty || _currentIndex < 0) return;
    await _goToIndex((_currentIndex + 1) % _playlist.length);
  }

  Future<void> _goToIndex(int index) async {
    try {
      _currentIndex = index;
      await _loadCurrentSong();
      await play();
    } catch (e) {
      developer.log('Error playing next song: $e');
    } finally {
      notifyListeners();
    }
  }

  Future<void> previousSong() async {
    if (_playlist.isEmpty || _currentIndex < 0) return;
    try {
      _currentIndex = (_currentIndex - 1 + _playlist.length) % _playlist.length;
      await _loadCurrentSong();
      await play();
    } catch (e) {
      developer.log('Error playing previous song: $e');
    } finally {
      notifyListeners();
    }
  }

  Future<void> seekTo(Duration position) async {
    try {
      await player.seek(position);
    } catch (e) {
      developer.log('seekTo error: $e');
    }
  }

  Future<void> seek(Duration position) => seekTo(position);

  Future<void> setVolume(double volume) async {
    try {
      await player.setVolume(volume.clamp(0.0, 1.0));
    } catch (e) {
      developer.log('setVolume error: $e');
    }
  }

  bool get isPlaying {
    try {
      return _audioPlayer?.playing ?? false;
    } catch (_) {
      return false;
    }
  }

  bool get isLoading {
    try {
      return (_audioPlayer?.processingState == ProcessingState.loading) ||
          _isLoadingAudio;
    } catch (_) {
      return _isLoadingAudio;
    }
  }

  Duration get duration {
    try {
      return _audioPlayer?.duration ?? Duration.zero;
    } catch (_) {
      return Duration.zero;
    }
  }

  /// Total duration to show in the UI and lock screen. Prefers the backend
  /// duration when the player's estimate is clearly wrong (see
  /// [resolveDisplayDuration]). Not used for completion or seeking.
  Duration get displayDuration => _displayDurationFor(currentSong);

  Duration _displayDurationFor(AudioModel? song) => resolveDisplayDuration(
        playerDuration: duration,
        modelSeconds: song?.durationSeconds,
      );

  /// Lock-screen / notification duration; null (unknown) when neither the
  /// player nor the backend has one, as before.
  Duration? _mediaItemDuration(AudioModel? song) {
    final d = _displayDurationFor(song);
    return d > Duration.zero ? d : null;
  }

  Duration get position {
    try {
      return _audioPlayer?.position ?? Duration.zero;
    } catch (_) {
      return Duration.zero;
    }
  }

  Future<void> preloadNextSong() async {
    if (_playlist.isEmpty || _currentIndex < 0) return;
    final nextIndex = (_currentIndex + 1) % _playlist.length;
    final next = _playlist[nextIndex];
    final isCached = await _cacheService.isCached(next.audioUrl);
    if (!isCached) {
      _cacheService.downloadAndCache(next.audioUrl);
    }
  }

  Future<void> preloadPlaylist({int maxCount = 5}) async {
    if (_playlist.isEmpty) return;
    for (var song in _playlist.take(maxCount)) {
      final isCached = await _cacheService.isCached(song.audioUrl);
      if (!isCached) {
        _cacheService.downloadAndCache(song.audioUrl).then((p) {
          if (p != null) developer.log('Preloaded: ${song.title}');
        }).catchError((e) { developer.log('Preload failed for ${song.title}: $e'); });
        await Future.delayed(const Duration(milliseconds: 500));
      }
    }
  }

  Future<void> clearSongCache(AudioModel song) async {
    await _cacheService.clearCache(song.audioUrl);
  }

  Future<void> clearAllCache() async {
    await _cacheService.clearAllCache();
  }

  Future<String> getCacheSize() async {
    final size = await _cacheService.getCacheSize();
    return _cacheService.formatCacheSize(size);
  }

  Future<void> toggleLoopMode() async {
    switch (_loopMode) {
      case LoopMode.off:
        await setLoopMode(LoopMode.all);
        break;
      case LoopMode.all:
        await setLoopMode(LoopMode.one);
        break;
      case LoopMode.one:
        await setLoopMode(LoopMode.off);
        break;
    }
  }

  Future<void> setLoopMode(LoopMode mode) async {
    _loopMode = mode;
    _isLooping = mode != LoopMode.off;
    try {
      await player.setLoopMode(nativeLoopModeFor(mode));
    } catch (e) {
      developer.log('setLoopMode error: $e');
    }
    notifyListeners();
  }

  /// Loop is off unless the caller passes [loopMode] explicitly (for example
  /// the Sivoham card) or the user picks it with the repeat button.
  Future<void> playWithLoop(List<AudioModel> songs, int index,
      {LoopMode loopMode = LoopMode.off}) async {
    await AudioBootstrap.ensureStarted();
    await setLoopMode(loopMode);
    await playSong(songs, index, resetLoopMode: false);
  }

  @override
  Future<void> dispose() async {
    await _cancelPlayerSubscriptions();
    try {
      await _audioPlayer?.dispose();
    } catch (_) {}
    _audioPlayer = null;
    _audioHandler = null;
    _isInitialized = false;
    _initFuture = null;
    _playlist = [];
    _currentIndex = -1;
    super.dispose();
  }
}
