import 'package:flutter/material.dart';
import '../services/enhanced_audio_player_service.dart';
import '../services/localization_service.dart';
import '../services/now_playing_state.dart';
import '../theme/design_tokens.dart';
import '../utils/audio_navigation.dart';
import 'bottom_chrome.dart';

class MiniAudioPlayer extends StatefulWidget {
  const MiniAudioPlayer({super.key});

  /// Whether the mini player currently paints its plate (and therefore adds
  /// [kMiniAudioPlayerHeight] to the bottom chrome) rather than collapsing to
  /// nothing. It is hidden when no song is loaded, and while the full-screen
  /// NowPlayingScreen is open (which would duplicate its controls).
  ///
  /// `build` applies exactly this predicate, so the rendered widget and
  /// [bottomChromeHeight]'s reservation can never disagree.
  static bool get isVisible =>
      EnhancedAudioPlayerService().currentSong != null &&
      !nowPlayingVisible.value;

  @override
  State<MiniAudioPlayer> createState() => _MiniAudioPlayerState();
}

class _MiniAudioPlayerState extends State<MiniAudioPlayer> {
  final EnhancedAudioPlayerService _service = EnhancedAudioPlayerService();

  @override
  void initState() {
    super.initState();
    _service.initialize();
    _service.addListener(_onAudioStateChanged);
    // Listen to the global notifier so we rebuild when NowPlayingScreen
    // opens or closes — regardless of who pushed it.
    nowPlayingVisible.addListener(_onPlayerVisibilityChanged);
    // Rebuild so the song title follows the selected language.
    LocalizationService().addListener(_onAudioStateChanged);
  }

  @override
  void dispose() {
    _service.removeListener(_onAudioStateChanged);
    nowPlayingVisible.removeListener(_onPlayerVisibilityChanged);
    LocalizationService().removeListener(_onAudioStateChanged);
    super.dispose();
  }

  void _onAudioStateChanged() {
    if (mounted) setState(() {});
  }

  void _onPlayerVisibilityChanged() {
    if (mounted) setState(() {});
  }

  void _openPlayer() {
    openNowPlaying(context);
  }

  @override
  Widget build(BuildContext context) {
    // Hide when no song is loaded, or while the full-screen
    // NowPlayingScreen is open (avoids duplicate controls) — the predicate
    // lives on the widget so bottomChromeHeight() reads the same one.
    if (!MiniAudioPlayer.isVisible) {
      return const SizedBox.shrink();
    }

    // Non-null by MiniAudioPlayer.isVisible above.
    final song = _service.currentSong!;
    final AppColorTokens colors = DesignTokens.of(context).colors;
    final String title = song.displayTitle;
    final String artist = song.artist ?? song.description ?? 'Divine Chants';

    // Height from miniAudioPlayerHeight() — kMiniAudioPlayerHeight at the
    // default text scale, growing with the two labels beyond it, and the
    // same function the body's reservation adds. No SafeArea, so it doesn't
    // add a bottom inset inside the chrome Column (the nav bar below handles
    // that already).
    return Semantics(
      label: 'Open now playing: $title',
      button: true,
      child: GestureDetector(
        onTap: _openPlayer,
        child: Container(
          height: miniAudioPlayerHeight(context),
          decoration: BoxDecoration(
            // The accent gradient is a content-bearing plate, so every
            // foreground below is `onAccent` — the one color the contract
            // measures against it, and the one that stays legible when the
            // plate itself moves with the palette.
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: colors.accentGradientStops,
            ),
            boxShadow: [
              BoxShadow(
                color: colors.shadowColor,
                blurRadius: 10,
                offset: const Offset(0, -3),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // ── Thin progress bar (StreamBuilder → always live) ──────────
              SizedBox(
                height: kMiniAudioPlayerProgressHeight,
                child: StreamBuilder<Duration>(
                  stream: _service.player.positionStream,
                  builder: (ctx, snap) {
                    final pos = snap.data ?? Duration.zero;
                    final dur = _service.displayDuration;
                    final ratio = dur.inMilliseconds > 0
                        ? (pos.inMilliseconds / dur.inMilliseconds)
                            .clamp(0.0, 1.0)
                        : 0.0;
                    return LinearProgressIndicator(
                      value: ratio,
                      backgroundColor:
                          colors.onAccent.withValues(alpha: 0.25),
                      valueColor:
                          AlwaysStoppedAnimation<Color>(colors.onAccent),
                    );
                  },
                ),
              ),

              // ── Controls row ─────────────────────────────────────────────
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      // Title + artist
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: TextStyle(
                                color: colors.onAccent,
                                fontWeight: FontWeight.w600,
                                fontSize: kMiniAudioPlayerTitleFontSize,
                                height: kMiniAudioPlayerLineHeight,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              artist,
                              style: TextStyle(
                                color:
                                    colors.onAccent.withValues(alpha: 0.75),
                                fontSize: kMiniAudioPlayerArtistFontSize,
                                height: kMiniAudioPlayerLineHeight,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),

                      // Prev
                      IconButton(
                        padding: EdgeInsets.zero,
                        constraints:
                            const BoxConstraints(minWidth: 36, minHeight: 36),
                        icon: Icon(Icons.skip_previous_rounded,
                            color: colors.onAccent, size: 26),
                        tooltip: context.tr('previous_song'),
                        onPressed: () => _service.previousSong(),
                      ),

                      // Play / Pause
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: colors.onAccent.withValues(alpha: 0.2),
                          shape: BoxShape.circle,
                        ),
                        child: _service.isLoading
                            ? Padding(
                                padding: const EdgeInsets.all(9),
                                child: CircularProgressIndicator(
                                  color: colors.onAccent,
                                  strokeWidth: 2,
                                ),
                              )
                            : IconButton(
                                padding: EdgeInsets.zero,
                                icon: Icon(
                                  _service.isPlaying
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded,
                                  color: colors.onAccent,
                                  size: 24,
                                ),
                                tooltip: _service.isPlaying ? 'Pause' : 'Play',
                                onPressed: () {
                                  if (_service.isPlaying) {
                                    _service.pause();
                                  } else {
                                    _service.play();
                                  }
                                },
                              ),
                      ),

                      // Next
                      IconButton(
                        padding: EdgeInsets.zero,
                        constraints:
                            const BoxConstraints(minWidth: 36, minHeight: 36),
                        icon: Icon(Icons.skip_next_rounded,
                            color: colors.onAccent, size: 26),
                        tooltip: context.tr('next_song'),
                        onPressed: () => _service.nextSong(),
                      ),

                      // Close — stops playback only.
                      // NowPlayingScreen has its own × button to dismiss itself.
                      IconButton(
                        padding: EdgeInsets.zero,
                        constraints:
                            const BoxConstraints(minWidth: 32, minHeight: 32),
                        icon: Icon(Icons.close,
                            color: colors.onAccent.withValues(alpha: 0.7),
                            size: 20),
                        tooltip: context.tr('stop_playback'),
                        onPressed: () => _service.stop(),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
