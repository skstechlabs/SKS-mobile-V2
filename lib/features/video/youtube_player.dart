import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/services/localization_service.dart';

/// In-app YouTube player using youtube_player_iframe (official IFrame API).
///
/// If the video has embedding disabled (e.g. Shorts, restricted videos),
/// the player automatically falls back to opening in the YouTube app/browser.
class YouTubeVideoPlayer extends StatefulWidget {
  final String videoId;
  final String title;

  const YouTubeVideoPlayer({
    super.key,
    required this.videoId,
    required this.title,
  });

  @override
  State<YouTubeVideoPlayer> createState() => _YouTubeVideoPlayerState();
}

class _YouTubeVideoPlayerState extends State<YouTubeVideoPlayer> {
  YoutubePlayerController? _controller;
  bool _hasError = false;
  bool _launched = false;
  bool _showPoster = true;

  bool get _isPlaylist =>
      widget.videoId.startsWith('PL') ||
      widget.videoId.startsWith('videoseries') ||
      widget.videoId.contains('list=');

  String get _listId {
    if (widget.videoId.contains('list=')) {
      return widget.videoId.split('list=').last.split('&').first;
    }
    return widget.videoId;
  }

  String get _externalUrl => _isPlaylist
      ? 'https://www.youtube.com/playlist?list=$_listId'
      : 'https://www.youtube.com/watch?v=${widget.videoId}';

  /// Origin/referrer sent to YouTube for the embedded player.
  ///
  /// YouTube rejects embeds that send no referrer (Error 153) or that claim
  /// to be youtube.com itself (Error 152), showing "Video unavailable".
  /// Using our own HTTPS domain gives YouTube a valid embedding origin.
  static const String _embedOrigin = 'https://app.sivakundalini.org';

  @override
  void initState() {
    super.initState();

    final params = YoutubePlayerParams(
      showControls: true,
      showFullscreenButton: true,
      enableCaption: false,
      playsInline: true,
      strictRelatedVideos: !_isPlaylist,
      loop: false,
      origin: _embedOrigin,
    );
    // Single video: the id is handed to the controller up front so the
    // iframe starts playing it as soon as the player is ready, instead of
    // waiting for a post-frame `loadVideoById` round trip.
    _controller = _isPlaylist
        ? YoutubePlayerController(params: params)
        : YoutubePlayerController.fromVideoId(
            videoId: widget.videoId,
            autoPlay: true,
            params: params,
          );

    // Listen for errors — auto-launch external if embedding is blocked
    _controller!.listen((value) {
      if (_showPoster &&
          mounted &&
          value.playerState != PlayerState.unknown &&
          value.playerState != PlayerState.unStarted) {
        setState(() => _showPoster = false);
      }
      if (value.hasError && !_hasError && mounted) {
        debugPrint('YouTube IFrame error: ${value.error} — opening external');
        setState(() => _hasError = true);
        Future.delayed(const Duration(milliseconds: 300), _openExternal);
      }
    });

    if (_isPlaylist) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _controller!.loadPlaylist(
          list: [_listId],
          listType: ListType.playlist,
        );
      });
    }
  }

  @override
  void dispose() {
    _controller?.close();
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    super.dispose();
  }

  Future<void> _openExternal() async {
    if (_launched) return;
    _launched = true;

    final ytApp = Uri.parse(_isPlaylist
        ? 'vnd.youtube://www.youtube.com/playlist?list=$_listId'
        : 'vnd.youtube://${widget.videoId}');
    final web = Uri.parse(_externalUrl);

    try {
      if (await canLaunchUrl(ytApp)) {
        await launchUrl(ytApp, mode: LaunchMode.externalApplication);
      } else {
        await launchUrl(web, mode: LaunchMode.externalApplication);
      }
    } catch (_) {
      await launchUrl(web, mode: LaunchMode.externalApplication);
    }

    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    // Error state: show loading while opening YouTube
    if (_hasError) {
      return Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back, color: Colors.white),
            tooltip: context.tr('back'),
            onPressed: () => Navigator.pop(context),
          ),
          title: Text(widget.title,
              style: const TextStyle(color: Colors.white, fontSize: 15,
                  fontWeight: FontWeight.w600),
              maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const CircularProgressIndicator(color: Colors.red),
              const SizedBox(height: 16),
              Text(
                'Opening in YouTube…',
                style: TextStyle(color: Colors.white.withValues(alpha: 0.7),
                    fontSize: 14),
              ),
            ],
          ),
        ),
      );
    }

    // youtube_player_iframe 6.x: YoutubePlayer handles fullscreen itself,
    // so YoutubePlayerScaffold (deprecated) is no longer needed.
    final player = YoutubePlayer(
      controller: _controller!,
      aspectRatio: 16 / 9,
      enableFullScreenOnVerticalDrag: true,
    );

    return YoutubePlayerControllerProvider(
      controller: _controller!,
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back, color: Colors.white),
            tooltip: context.tr('back'),
            onPressed: () => Navigator.pop(context),
          ),
          title: Text(widget.title,
              style: const TextStyle(color: Colors.white, fontSize: 15,
                  fontWeight: FontWeight.w600),
              maxLines: 1, overflow: TextOverflow.ellipsis),
          actions: [
            IconButton(
              icon: const Icon(Icons.open_in_new, color: Colors.white54,
                  size: 20),
              tooltip: context.tr('open_in_youtube'),
              onPressed: _openExternal,
            ),
          ],
        ),
        body: Column(
          children: [
            AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  player,
                  // Thumbnail (already in the image cache from the list)
                  // covers the blank WebView until the player starts.
                  if (!_isPlaylist && _showPoster)
                    IgnorePointer(
                      child: ColoredBox(
                        color: Colors.black,
                        child: CachedNetworkImage(
                          imageUrl:
                              'https://i.ytimg.com/vi/${widget.videoId}/hqdefault.jpg',
                          fit: BoxFit.cover,
                          fadeInDuration: Duration.zero,
                          errorWidget: (_, __, ___) =>
                              const SizedBox.shrink(),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: Container(
                color: const Color(0xFF0F0F0F),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(widget.title,
                          style: const TextStyle(color: Colors.white,
                              fontSize: 16, fontWeight: FontWeight.w600,
                              height: 1.4)),
                      const SizedBox(height: 12),
                      const Divider(color: Colors.white12),
                      const SizedBox(height: 4),
                      OutlinedButton.icon(
                        onPressed: _openExternal,
                        icon: const Icon(Icons.open_in_new, size: 15,
                            color: Colors.white38),
                        label: Text(context.tr('open_in_youtube'),
                            style: const TextStyle(color: Colors.white38,
                                fontSize: 12)),
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: Colors.white12),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(20)),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 6),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
