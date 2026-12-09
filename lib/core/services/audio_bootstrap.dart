import 'dart:async';
import 'dart:developer' as developer;

import 'package:audio_service/audio_service.dart';

import 'audio_handler.dart';
import 'enhanced_audio_player_service.dart';

/// Starts the audio stack on demand instead of before `runApp()`.
///
/// Both halves used to be awaited in `main()`: `AudioService.init()` (which
/// binds the Android media foreground service) and
/// `EnhancedAudioPlayerService().initialize()` (which opens the audio cache
/// directory, creates the `AudioPlayer` and — critically — attaches the
/// `processingStateStream` listener that auto-advances to the next track).
/// Nothing plays at launch, so both now run after the first frame; the
/// playback entry points `await ensureStarted()` so a user who taps play
/// before that lands still gets a fully wired player.
///
/// [ensureStarted] is single-flight (one [Completer], same pattern as
/// `ChatService.init()`) and never throws.
class AudioBootstrap {
  AudioBootstrap._();

  static Completer<void>? _completer;

  /// Whether [ensureStarted] has already completed.
  static bool get isStarted => _completer?.isCompleted ?? false;

  /// Initializes the audio stack exactly once per process. Concurrent callers
  /// share the first call's future; later callers get an already-completed one.
  static Future<void> ensureStarted() {
    final Completer<void>? inFlight = _completer;
    if (inFlight != null) return inFlight.future;

    final Completer<void> completer = Completer<void>();
    _completer = completer;
    _start(completer);
    return completer.future;
  }

  static Future<void> _start(Completer<void> completer) async {
    try {
      // Guard against warm-restart double-init — the Dart singleton survives
      // a hot restart while the platform service keeps running.
      if (!MyAudioHandler.isServiceRunning) {
        await AudioService.init(
          builder: () => MyAudioHandler(),
          config: const AudioServiceConfig(
            androidNotificationChannelId: 'com.spiritual.app.channel.audio',
            androidNotificationChannelName: 'SKS Audio',
            androidNotificationChannelDescription: 'SKS Audio Playback',
            androidNotificationOngoing: false,
            androidStopForegroundOnPause: true,
          ),
        );
        MyAudioHandler.isServiceRunning = true;
        developer.log('✅ AudioBootstrap: AudioService started');
      } else {
        developer.log('ℹ️ AudioBootstrap: AudioService already running');
      }
    } catch (e, st) {
      developer.log('❌ AudioBootstrap: AudioService.init failed: $e',
          stackTrace: st);
    }

    try {
      await EnhancedAudioPlayerService().initialize();
      developer.log('✅ AudioBootstrap: EnhancedAudioPlayerService ready');
    } catch (e, st) {
      developer.log(
          '❌ AudioBootstrap: EnhancedAudioPlayerService.initialize failed: $e',
          stackTrace: st);
    }

    if (!completer.isCompleted) completer.complete();
  }
}
