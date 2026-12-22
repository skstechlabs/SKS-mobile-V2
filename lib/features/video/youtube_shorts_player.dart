import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/services/localization_service.dart';
import '../home/widgets/youtube_playlist_section.dart' show PlaylistVideo;

/// Route used to play a video of a playlist: Shorts playlists open the
/// full-screen portrait player, every other playlist the regular one.
String youtubeVideoRoute({required bool isShorts}) =>
    isShorts ? '/youtube-shorts' : '/youtube-player';

/// Route `extra` for [youtubeVideoRoute]. Shorts playlists additionally get
/// the ordered playlist and the tapped index so the player can move to the
/// next / previous short.
Map<String, dynamic> youtubeVideoExtra({
  required bool isShorts,
  required List<PlaylistVideo> videos,
  required PlaylistVideo video,
}) {
  final extra = <String, dynamic>{
    'videoId': video.videoId,
    'title': video.title,
  };
  if (isShorts) {
    extra['videos'] = videos;
    extra['index'] = videos.indexWhere((v) => v.videoId == video.videoId);
  }
  return extra;
}

/// Full-screen, portrait-locked player for YouTube Shorts (9:16 videos).
///
/// Locks the orientation to portrait and hides the system bars while open.
/// On dispose (back button, system back, iOS swipe back) the app's own
/// orientation set (see `main.dart`) and edge-to-edge system UI are restored.
///
/// Navigation: swipe up / down, the previous / next buttons in the bottom bar,
/// or auto-advance when a short ends. A top bar holds the back button, title
/// and counter. Both bars are separate rows outside the video, because the
/// WebView platform view is painted above any Flutter widget overlapping it.
/// The iframe's own controls are turned off and a transparent Flutter layer
/// sits above the platform view, so taps and vertical drags are always
/// received by Flutter.
class YouTubeShortsPlayer extends StatefulWidget {
  final String videoId;
  final String title;

  /// Ordered playlist. When empty, only [videoId] is played.
  final List<PlaylistVideo> videos;

  /// Index of the first short in [videos]. Falls back to a lookup by
  /// [videoId] when out of range or not matching.
  final int initialIndex;

  const YouTubeShortsPlayer({
    super.key,
    required this.videoId,
    required this.title,
    this.videos = const [],
    this.initialIndex = 0,
  });

  @override
  State<YouTubeShortsPlayer> createState() => _YouTubeShortsPlayerState();
}

class _YouTubeShortsPlayerState extends State<YouTubeShortsPlayer> {
  /// Same origin as the regular player so YouTube accepts the embed.
  static const String _embedOrigin = 'https://app.sivakundalini.org';

  /// The orientations the app allows globally (mirrors `main.dart`).
  static const List<DeviceOrientation> _appOrientations = [
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ];

  static const String _hintCountKey = 'shorts_swipe_hint_shown_count';
  static const int _hintMaxShows = 2;
  static const double _swipeDistance = 50;
  static const double _swipeVelocity = 300;

  late final YoutubePlayerController _controller;
  late final List<PlaylistVideo> _videos;
  late final ValueNotifier<int> _index;
  final ValueNotifier<bool> _showPoster = ValueNotifier(true);
  final ValueNotifier<PlayerState> _state = ValueNotifier(PlayerState.unknown);
  final ValueNotifier<bool> _hintVisible = ValueNotifier(false);
  final ValueNotifier<bool> _tapFeedback = ValueNotifier(false);

  StreamSubscription<YoutubePlayerValue>? _sub;
  Timer? _hintTimer;
  Timer? _feedbackTimer;
  double _dragDy = 0;
  bool _launched = false;

  PlaylistVideo get _current => _videos[_index.value];
  bool get _multiple => _videos.length > 1;

  @override
  void initState() {
    super.initState();
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

    _videos = widget.videos.isNotEmpty
        ? widget.videos
        : [
            PlaylistVideo(
              videoId: widget.videoId,
              title: widget.title,
              thumbnailUrl: _thumbnail(widget.videoId),
            ),
          ];
    var start = widget.initialIndex;
    if (start < 0 ||
        start >= _videos.length ||
        _videos[start].videoId != widget.videoId) {
      start = _videos.indexWhere((v) => v.videoId == widget.videoId);
      if (start < 0) start = 0;
    }
    _index = ValueNotifier(start);

    _controller = YoutubePlayerController.fromVideoId(
      videoId: _videos[start].videoId,
      autoPlay: true,
      params: const YoutubePlayerParams(
        // Our own overlay handles tap / swipe; the iframe controls would
        // only compete with it.
        showControls: false,
        showFullscreenButton: false,
        enableCaption: false,
        playsInline: true,
        strictRelatedVideos: true,
        loop: false,
        origin: _embedOrigin,
      ),
    );

    _sub = _controller.listen(_onPlayerValue);
    if (_multiple) _maybeShowHint();
  }

  @override
  void dispose() {
    _sub?.cancel();
    _hintTimer?.cancel();
    _feedbackTimer?.cancel();
    _controller.close();
    _index.dispose();
    _showPoster.dispose();
    _state.dispose();
    _hintVisible.dispose();
    _tapFeedback.dispose();
    SystemChrome.setPreferredOrientations(_appOrientations);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  static String _thumbnail(String id) =>
      'https://i.ytimg.com/vi/$id/hqdefault.jpg';

  void _onPlayerValue(YoutubePlayerValue value) {
    if (!mounted) return;
    final s = value.playerState;
    final previous = _state.value;
    if (previous != s) {
      _state.value = s;
      if (s == PlayerState.ended) _onEnded();
    }

    // Hide the thumbnail once the *current* video is actually showing.
    if (_showPoster.value) {
      final metaId = value.metaData.videoId;
      final isCurrent = metaId.isEmpty || metaId == _current.videoId;
      final started = s == PlayerState.playing ||
          (metaId.isNotEmpty &&
              (s == PlayerState.paused || s == PlayerState.cued));
      if (started && isCurrent) _showPoster.value = false;
    }

    // Embedding blocked: hand over to the YouTube app/browser.
    if (value.hasError && !_launched) {
      debugPrint('YouTube IFrame error: ${value.error} — opening external');
      _openExternal();
    }
  }

  /// Auto-advance; on the last short stay put (tap shows replay).
  void _onEnded() {
    if (_index.value < _videos.length - 1) _goTo(_index.value + 1);
  }

  void _goTo(int target) {
    if (target < 0 || target >= _videos.length || target == _index.value) {
      return;
    }
    _dismissHint();
    _index.value = target;
    _showPoster.value = true;
    _state.value = PlayerState.unStarted;
    _controller.loadVideoById(videoId: _videos[target].videoId);
  }

  void _next() => _goTo(_index.value + 1);
  void _previous() => _goTo(_index.value - 1);

  void _togglePlay() {
    _dismissHint();
    switch (_state.value) {
      case PlayerState.playing:
      case PlayerState.buffering:
        _controller.pauseVideo();
      case PlayerState.ended:
        _controller.seekTo(seconds: 0, allowSeekAhead: true);
        _controller.playVideo();
      default:
        _controller.playVideo();
    }
    _tapFeedback.value = true;
    _feedbackTimer?.cancel();
    _feedbackTimer = Timer(const Duration(milliseconds: 700), () {
      if (mounted) _tapFeedback.value = false;
    });
  }

  void _onDragEnd(DragEndDetails d) {
    final vy = d.primaryVelocity ?? 0;
    final dy = _dragDy;
    _dragDy = 0;
    if (vy < -_swipeVelocity || dy < -_swipeDistance) {
      _next();
    } else if (vy > _swipeVelocity || dy > _swipeDistance) {
      _previous();
    }
  }

  Future<void> _maybeShowHint() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final shown = prefs.getInt(_hintCountKey) ?? 0;
      if (shown >= _hintMaxShows || !mounted) return;
      await prefs.setInt(_hintCountKey, shown + 1);
      if (!mounted) return;
      _hintVisible.value = true;
      _hintTimer = Timer(const Duration(seconds: 3), _dismissHint);
    } catch (e) {
      debugPrint('Shorts hint preference unavailable: $e');
    }
  }

  void _dismissHint() {
    _hintTimer?.cancel();
    if (_hintVisible.value) _hintVisible.value = false;
  }

  Future<void> _openExternal() async {
    if (_launched) return;
    _launched = true;
    final web = Uri.parse('https://www.youtube.com/shorts/${_current.videoId}');
    try {
      await launchUrl(web, mode: LaunchMode.externalApplication);
    } catch (e) {
      debugPrint('Could not open YouTube: $e');
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    // The WebView is a native platform view and is painted above Flutter
    // widgets that overlap it, so every control lives in its own row outside
    // the video rect instead of floating on top of it.
    return Scaffold(
      backgroundColor: Colors.black,
      body: Column(
        children: [
          ValueListenableBuilder<int>(
            valueListenable: _index,
            builder: (_, i, __) => ShortsTopBar(
              index: i,
              total: _videos.length,
              title: _videos[i].title,
              onBack: () => Navigator.of(context).maybePop(),
            ),
          ),
          Expanded(
            child: Center(
              child: AspectRatio(
                aspectRatio: 9 / 16,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    YoutubePlayer(
                      controller: _controller,
                      aspectRatio: 9 / 16,
                      enableFullScreenOnVerticalDrag: false,
                    ),
                    // Cached thumbnail covers the blank WebView until the
                    // current short is playing.
                    ValueListenableBuilder<bool>(
                      valueListenable: _showPoster,
                      builder: (_, show, __) => show
                          ? ValueListenableBuilder<int>(
                              valueListenable: _index,
                              builder: (_, i, __) => IgnorePointer(
                                child: ColoredBox(
                                  color: Colors.black,
                                  child: CachedNetworkImage(
                                    imageUrl: _thumbnail(_videos[i].videoId),
                                    fit: BoxFit.cover,
                                    fadeInDuration: Duration.zero,
                                    errorWidget: (_, __, ___) =>
                                        const SizedBox.shrink(),
                                  ),
                                ),
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                    // Transparent gesture layer above the platform view: tap
                    // toggles play / pause, vertical swipe moves between
                    // shorts.
                    Positioned.fill(
                      child: GestureDetector(
                        key: const Key('shorts_video_area'),
                        behavior: HitTestBehavior.opaque,
                        onTap: _togglePlay,
                        onVerticalDragStart: (_) {
                          _dragDy = 0;
                          _dismissHint();
                        },
                        onVerticalDragUpdate: (d) => _dragDy += d.delta.dy,
                        onVerticalDragEnd: _onDragEnd,
                        child: const SizedBox.expand(),
                      ),
                    ),
                    // Play / pause / replay icon.
                    Positioned.fill(
                      child: IgnorePointer(
                        child: ValueListenableBuilder<PlayerState>(
                          valueListenable: _state,
                          builder: (_, state, __) =>
                              ValueListenableBuilder<bool>(
                            valueListenable: _tapFeedback,
                            builder: (_, feedback, __) {
                              final IconData? icon;
                              if (state == PlayerState.ended) {
                                icon = Icons.replay;
                              } else if (state == PlayerState.paused ||
                                  state == PlayerState.cued) {
                                icon = Icons.play_arrow_rounded;
                              } else if (feedback) {
                                icon = Icons.pause_rounded;
                              } else {
                                icon = null;
                              }
                              return Center(
                                child: AnimatedOpacity(
                                  opacity: icon == null ? 0 : 1,
                                  duration: const Duration(milliseconds: 150),
                                  child: Container(
                                    width: 72,
                                    height: 72,
                                    decoration: const BoxDecoration(
                                      color: Colors.black54,
                                      shape: BoxShape.circle,
                                    ),
                                    child: Icon(
                                        icon ?? Icons.play_arrow_rounded,
                                        color: Colors.white,
                                        size: 44),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          ValueListenableBuilder<int>(
            valueListenable: _index,
            builder: (_, i, __) => ValueListenableBuilder<PlayerState>(
              valueListenable: _state,
              builder: (_, state, __) => ShortsBottomBar(
                index: i,
                total: _videos.length,
                playerState: state,
                hint: _multiple ? _hintVisible : null,
                onPrevious: _previous,
                onNext: _next,
                onTogglePlay: _togglePlay,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Top inset that never collapses: immersive mode can report 0 for the
/// status bar, so fall back to the larger of padding / viewPadding and a
/// fixed minimum.
double _safeInset(double padding, double viewPadding, double minimum) {
  final inset = padding > viewPadding ? padding : viewPadding;
  return inset > minimum ? inset : minimum;
}

/// Solid black bar above the video: back button (left), current title
/// (middle) and "n / total" counter (right). It sits in its own row, so the
/// video's platform view can never cover it, and it respects the notch /
/// status bar inset.
class ShortsTopBar extends StatelessWidget {
  final int index;
  final int total;
  final String title;
  final VoidCallback onBack;

  const ShortsTopBar({
    super.key,
    required this.index,
    required this.total,
    required this.title,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final top = _safeInset(mq.padding.top, mq.viewPadding.top, 12);
    final label = context.tr('back');
    return ColoredBox(
      color: Colors.black,
      child: Padding(
        padding: EdgeInsets.fromLTRB(8, top, 12, 4),
        child: SizedBox(
          height: 56,
          child: Row(
            children: [
              Semantics(
                button: true,
                label: label,
                excludeSemantics: true,
                child: Material(
                  key: const Key('shorts_back'),
                  color: Colors.white.withValues(alpha: 0.2),
                  shape: const StadiumBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: onBack,
                    child: ConstrainedBox(
                      constraints:
                          const BoxConstraints(minWidth: 48, minHeight: 48),
                      child: Padding(
                        padding: const EdgeInsets.only(left: 14, right: 16),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.arrow_back_ios_new,
                                color: Colors.white, size: 20),
                            const SizedBox(width: 6),
                            Text(
                              label,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  key: const Key('shorts_title'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              if (total > 1) ...[
                const SizedBox(width: 12),
                Text(
                  '${index + 1} / $total',
                  key: const Key('shorts_counter'),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Solid black bar below the video with Previous, Play / Pause and Next
/// buttons. Previous / Next are dimmed and disabled at the first / last
/// short and hidden for a single video. The swipe hint appears in a row
/// above the buttons, outside the video.
class ShortsBottomBar extends StatelessWidget {
  final int index;
  final int total;
  final PlayerState playerState;
  final ValueListenable<bool>? hint;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onTogglePlay;

  const ShortsBottomBar({
    super.key,
    required this.index,
    required this.total,
    required this.playerState,
    required this.onPrevious,
    required this.onNext,
    required this.onTogglePlay,
    this.hint,
  });

  Widget _button({
    required Key key,
    required IconData icon,
    required String tooltip,
    required VoidCallback? onPressed,
    double size = 56,
  }) {
    final enabled = onPressed != null;
    return Material(
      color: Colors.white.withValues(alpha: enabled ? 0.2 : 0.08),
      shape: const CircleBorder(),
      child: IconButton(
        key: key,
        icon: Icon(icon),
        iconSize: size * 0.55,
        color: Colors.white,
        disabledColor: Colors.white30,
        tooltip: tooltip,
        constraints: BoxConstraints.tightFor(width: size, height: size),
        onPressed: onPressed,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final multiple = total > 1;
    final playing = playerState == PlayerState.playing ||
        playerState == PlayerState.buffering;
    final IconData playIcon = playerState == PlayerState.ended
        ? Icons.replay
        : playing
            ? Icons.pause_rounded
            : Icons.play_arrow_rounded;
    final mq = MediaQuery.of(context);
    final bottom = _safeInset(mq.padding.bottom, mq.viewPadding.bottom, 8);
    return ColoredBox(
      color: Colors.black,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 4, 16, bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (hint != null)
              SizedBox(
                height: 32,
                child: IgnorePointer(
                  child: ValueListenableBuilder<bool>(
                    valueListenable: hint!,
                    builder: (_, visible, __) => AnimatedOpacity(
                      opacity: visible ? 1 : 0,
                      duration: const Duration(milliseconds: 300),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.swipe_up_alt,
                              color: Colors.white70, size: 18),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              context.tr('shorts_swipe_hint'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: Colors.white70, fontSize: 13),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (multiple) ...[
                  _button(
                    key: const Key('shorts_previous'),
                    icon: Icons.skip_previous_rounded,
                    tooltip: context.tr('shorts_previous'),
                    onPressed: index > 0 ? onPrevious : null,
                  ),
                  const SizedBox(width: 24),
                ],
                _button(
                  key: const Key('shorts_play_pause'),
                  icon: playIcon,
                  tooltip: context.tr(playing ? 'pause' : 'play'),
                  onPressed: onTogglePlay,
                  size: 64,
                ),
                if (multiple) ...[
                  const SizedBox(width: 24),
                  _button(
                    key: const Key('shorts_next'),
                    icon: Icons.skip_next_rounded,
                    tooltip: context.tr('shorts_next'),
                    onPressed: index < total - 1 ? onNext : null,
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
