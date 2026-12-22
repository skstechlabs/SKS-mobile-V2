import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;

import '../../core/services/localization_service.dart';
import '../../core/theme/design_tokens.dart';
import '../../core/widgets/state/data_state_view.dart';
import '../../core/widgets/state/request_state.dart';
import '../home/widgets/youtube_playlist_section.dart';
import 'youtube_shorts_player.dart' show youtubeVideoRoute, youtubeVideoExtra;

/// In-memory cache of full playlists, keyed by playlist id, so re-opening
/// "View All" (or pull-to-refresh spam) does not hit YouTube again.
final Map<String, List<PlaylistVideo>> _playlistCache = {};
final Map<String, Future<List<PlaylistVideo>>> _playlistInFlight = {};

/// Fetches every video the playlist page exposes (first page, ~100 videos,
/// with durations). The RSS feed used by the home carousel is capped at the
/// 15 newest entries, so it cannot be used here. Falls back to the RSS/static
/// list when the page cannot be read.
Future<List<PlaylistVideo>> fetchAllPlaylistVideos(String playlistId,
    {bool force = false}) {
  if (!force) {
    final cached = _playlistCache[playlistId];
    if (cached != null) return Future.value(cached);
    final inFlight = _playlistInFlight[playlistId];
    if (inFlight != null) return inFlight;
  }
  final future = _loadAllPlaylistVideos(playlistId).then((videos) {
    if (videos.isNotEmpty) _playlistCache[playlistId] = videos;
    return videos;
  }).whenComplete(() => _playlistInFlight.remove(playlistId));
  _playlistInFlight[playlistId] = future;
  return future;
}

Future<List<PlaylistVideo>> _loadAllPlaylistVideos(String playlistId) async {
  try {
    final response = await http.get(
      Uri.parse('https://www.youtube.com/playlist?list=$playlistId&hl=en'),
      headers: const {
        'User-Agent':
            'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 '
                '(KHTML, like Gecko) Chrome/120.0 Safari/537.36',
        'Accept-Language': 'en-US,en;q=0.9',
        'Cookie': 'CONSENT=YES+1',
      },
    ).timeout(const Duration(seconds: 10));
    if (response.statusCode == 200) {
      final videos = parsePlaylistPageHtml(utf8.decode(response.bodyBytes));
      if (videos.isNotEmpty) return videos;
    }
  } catch (e) {
    debugPrint('YouTube playlist page fetch failed: $e');
  }
  return fetchPlaylistVideos(playlistId, maxResults: 100);
}

@visibleForTesting
List<PlaylistVideo> parsePlaylistPageHtml(String html) {
  final match =
      RegExp(r'var ytInitialData = (\{.*?\});</script>', dotAll: true)
          .firstMatch(html);
  if (match == null) return const [];
  final videos = <PlaylistVideo>[];
  final seen = <String>{};

  void walk(Object? node) {
    if (node is Map<String, dynamic>) {
      final r = node['playlistVideoRenderer'];
      if (r is Map<String, dynamic>) {
        final id = r['videoId'] as String?;
        final runs = (r['title'] as Map?)?['runs'] as List?;
        final title = runs != null && runs.isNotEmpty
            ? (runs.first as Map)['text'] as String?
            : null;
        if (id != null && id.isNotEmpty && title != null && seen.add(id)) {
          videos.add(PlaylistVideo(
            videoId: id,
            title: title,
            thumbnailUrl: 'https://i.ytimg.com/vi/$id/hqdefault.jpg',
            duration: (r['lengthText'] as Map?)?['simpleText'] as String?,
          ));
        }
        return;
      }
      final l = node['lockupViewModel'];
      if (l is Map<String, dynamic>) {
        // Current playlist page layout.
        final id = l['contentId'] as String?;
        final title = (((l['metadata'] as Map?)?['lockupMetadataViewModel']
                as Map?)?['title'] as Map?)?['content'] as String?;
        if (id != null && id.isNotEmpty && title != null && seen.add(id)) {
          videos.add(PlaylistVideo(
            videoId: id,
            title: title,
            thumbnailUrl: 'https://i.ytimg.com/vi/$id/hqdefault.jpg',
            duration: _firstBadgeText(l),
          ));
        }
        return;
      }
      node.values.forEach(walk);
    } else if (node is List) {
      node.forEach(walk);
    }
  }

  try {
    walk(jsonDecode(match.group(1)!));
  } catch (e) {
    debugPrint('YouTube playlist parse failed: $e');
    return const [];
  }
  return videos;
}

/// First `thumbnailBadgeViewModel.text` under [node] (the duration badge).
String? _firstBadgeText(Object? node) {
  if (node is Map<String, dynamic>) {
    final badge = node['thumbnailBadgeViewModel'];
    if (badge is Map && badge['text'] is String) return badge['text'] as String;
    for (final v in node.values) {
      final t = _firstBadgeText(v);
      if (t != null) return t;
    }
  } else if (node is List) {
    for (final v in node) {
      final t = _firstBadgeText(v);
      if (t != null) return t;
    }
  }
  return null;
}

/// "View All" screen: every video of one playlist. Videos already loaded by
/// the home carousel are shown immediately; the full list replaces them once
/// fetched.
class PlaylistVideosPage extends StatefulWidget {
  final String playlistId;
  final String title;
  final List<PlaylistVideo> initialVideos;

  /// True for Shorts playlists: videos open in the portrait full-screen player.
  final bool isShorts;

  const PlaylistVideosPage({
    super.key,
    required this.playlistId,
    required this.title,
    this.isShorts = false,
    this.initialVideos = const [],
  });

  @override
  State<PlaylistVideosPage> createState() => _PlaylistVideosPageState();
}

class _PlaylistVideosPageState extends State<PlaylistVideosPage> {
  late List<PlaylistVideo> _videos;
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _videos = _playlistCache[widget.playlistId] ?? widget.initialVideos;
    _load();
  }

  Future<void> _load({bool force = false}) async {
    if (!force && _playlistCache.containsKey(widget.playlistId)) {
      setState(() => _loading = false);
      return;
    }
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final videos =
          await fetchAllPlaylistVideos(widget.playlistId, force: force);
      if (!mounted) return;
      setState(() {
        // Never replace a non-empty list with a shorter/empty failure result.
        if (videos.length >= _videos.length) _videos = videos;
        _loading = false;
        _failed = _videos.isEmpty;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = _videos.isEmpty;
      });
    }
  }

  void _play(PlaylistVideo video) {
    context.push(youtubeVideoRoute(isShorts: widget.isShorts),
        extra: youtubeVideoExtra(
          isShorts: widget.isShorts,
          videos: _videos,
          video: video,
        ));
  }

  @override
  Widget build(BuildContext context) {
    final colors = DesignTokens.of(context).colors;
    final RequestState<List<PlaylistVideo>> state = _videos.isNotEmpty
        ? Success(_videos)
        : _loading
            ? const Loading()
            : _failed
                ? Failure(
                    context.tr('error'),
                    () => _load(force: true),
                  )
                : const Empty();

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        title: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        bottom: _loading && _videos.isNotEmpty
            ? const PreferredSize(
                preferredSize: Size.fromHeight(2),
                child: LinearProgressIndicator(minHeight: 2),
              )
            : null,
      ),
      body: DataStateView<List<PlaylistVideo>>(
        state: state,
        emptyBuilder: (context) => Center(
          child: Text(context.tr('yt_no_videos'),
              style: TextStyle(color: colors.onSurfaceMuted)),
        ),
        successBuilder: (context, videos) => RefreshIndicator(
          onRefresh: () => _load(force: true),
          child: ListView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            itemCount: videos.length,
            itemBuilder: (context, i) => _VideoTile(
              key: ValueKey(videos[i].videoId),
              video: videos[i],
              onTap: () => _play(videos[i]),
            ),
          ),
        ),
      ),
    );
  }
}

class _VideoTile extends StatelessWidget {
  final PlaylistVideo video;
  final VoidCallback onTap;

  const _VideoTile({super.key, required this.video, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = DesignTokens.of(context).colors;
    return Semantics(
      label: '${context.tr('yt_play')} ${video.title}',
      button: true,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          margin: const EdgeInsets.only(bottom: 14),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                  color: colors.shadowColor,
                  blurRadius: 12,
                  offset: const Offset(0, 4)),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(16)),
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ColoredBox(color: colors.thumbnailPlaceholderBase),
                      CachedNetworkImage(
                        imageUrl: video.thumbnailUrl,
                        fit: BoxFit.cover,
                        memCacheWidth: 600,
                        fadeInDuration: const Duration(milliseconds: 120),
                        placeholder: (_, __) => const SizedBox.shrink(),
                        errorWidget: (_, __, ___) => const SizedBox.shrink(),
                      ),
                      Center(
                        child: Container(
                          width: 46,
                          height: 46,
                          decoration: BoxDecoration(
                            color: colors.mediaControlPlate,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(Icons.play_arrow_rounded,
                              color: colors.onMediaControl, size: 30),
                        ),
                      ),
                      if (video.duration != null)
                        Positioned(
                          right: 8,
                          bottom: 8,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: colors.mediaControlPlate,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(video.duration!,
                                style: TextStyle(
                                    color: colors.onMediaControl,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600)),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                child: Text(video.title,
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        height: 1.3,
                        color: colors.onSurface),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
