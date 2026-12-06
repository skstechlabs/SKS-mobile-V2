import 'package:audio_service/audio_service.dart';
import 'package:just_audio/just_audio.dart';
import 'package:flutter/foundation.dart';

class MyAudioHandler extends BaseAudioHandler with QueueHandler, SeekHandler {
  static final MyAudioHandler _instance = MyAudioHandler._internal();
  factory MyAudioHandler() => _instance;
  MyAudioHandler._internal() {
    _player.playbackEventStream.listen(_broadcastState,
        onError: (Object e, StackTrace st) {
      if (kDebugMode) print('playbackEventStream error: $e');
    });
  }

  /// Broadcasts the current player state as a [PlaybackState] so the OS
  /// lock-screen/notification media control reflects real play/pause/stop
  /// state and exposes working controls, instead of the never-updated
  /// default `PlaybackState()` (`controls: []`, `playing: false`) that
  /// `BaseAudioHandler` starts with.
  void _broadcastState(PlaybackEvent event) {
    final playing = _player.playing;
    playbackState.add(playbackState.value.copyWith(
      controls: [
        playing ? MediaControl.pause : MediaControl.play,
        MediaControl.stop,
      ],
      systemActions: const {MediaAction.seek},
      androidCompactActionIndices: const [0, 1],
      processingState: const {
        ProcessingState.idle: AudioProcessingState.idle,
        ProcessingState.loading: AudioProcessingState.loading,
        ProcessingState.buffering: AudioProcessingState.buffering,
        ProcessingState.ready: AudioProcessingState.ready,
        ProcessingState.completed: AudioProcessingState.completed,
      }[_player.processingState]!,
      playing: playing,
      updatePosition: _player.position,
      bufferedPosition: _player.bufferedPosition,
      speed: _player.speed,
    ));
  }

  /// Tracks whether `AudioService.init` has successfully registered this
  /// handler with the background audio service.
  ///
  /// Replaces the deprecated `AudioService.running` static getter (which
  /// `flutter analyze` flags as `deprecated_member_use`) with an explicit
  /// flag the app owns, since the package's suggested replacement
  /// (`PlaybackState.processingState` off an existing `AudioHandler`
  /// instance) doesn't apply to this one-time "has init already run"
  /// check performed before any handler/player exists.
  static bool isServiceRunning = false;

  final AudioPlayer _player = AudioPlayer();
  
  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> stop() async {
    await _player.stop();
    playbackState.add(playbackState.value.copyWith(
      processingState: AudioProcessingState.idle,
      playing: false,
    ));
  }

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> skipToNext() async {
    // Implementation will be added by the audio service
  }

  @override
  Future<void> skipToPrevious() async {
    // Implementation will be added by the audio service
  }

  Future<void> setUrl(String url) async {
    try {
      if (url.startsWith('assets/')) {
        await _player.setAsset(url);
      } else {
        await _player.setUrl(url);
      }
      
      // Update media item for notification
      mediaItem.add(MediaItem(
        id: url,
        album: 'SKS App',
        title: 'Audio Track',
        artist: 'SKS',
        duration: _player.duration,
        artUri: Uri.parse('https://example.com/albumart.jpg'),
      ));
    } catch (e) {
      if (kDebugMode) {
        print('Error loading audio: $e');
      }
    }
  }

  void setMediaItem(String title, String artist, {Duration? duration}) {
    mediaItem.add(MediaItem(
      id: title,
      album: 'SKS App',
      title: title,
      artist: artist,
      duration: duration ?? _player.duration,
      artUri: Uri.parse('https://example.com/albumart.jpg'),
    ));
  }

  AudioPlayer get player => _player;
}