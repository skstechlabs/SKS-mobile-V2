import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';

import '../../core/services/enhanced_audio_player_service.dart';
import '../../core/models/audio_model.dart';
import '../../core/services/sks_cache_manager.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/design_tokens.dart';
import '../../core/widgets/sks_loader.dart';
import '../../core/utils/audio_navigation.dart';

// ── Theme-aware color helpers (Checkpoint 32, Requirement 14.7) ───────────
//
// This screen previously painted its body background with
// `AppTheme.spiritualGradient` (an alias for `AppTheme.bgGradient`, the
// light cream/parchment gradient) unconditionally, and its empty-state
// icon/text with a plain `Colors.grey`, so both stayed light-colored
// (low-contrast against a dark surface) when the user switched to dark
// mode. `_bodyBackground`/`_bodyGradient` mirror the gradient/dark-surface
// -fallback ternary pattern already used by `home_page.dart`'s cards
// (render the existing light gradient unchanged in light mode; fall back
// to `DesignTokens.of(context).colors.background` in dark mode).
// `_emptyStateColor` mirrors `home_page.dart`/`all_songs_page.dart`'s
// `_appTextSecondary` pattern. The `Card`/`ListTile` default text/surface
// colors (left as `null` throughout this file) already come from the
// ambient `Theme.of(context)` wired up by `ThemeManager`, so they do not
// need a separate helper here.
LinearGradient? _bodyGradient(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? null
        : AppTheme.spiritualGradient;

Color? _bodyBackground(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? DesignTokens.of(context).colors.background
        : null;

Color _emptyStateColor(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? AppTheme.textSecondaryDark
        : Colors.grey;

ImageProvider _getImageProvider(String imageUrl) {
  if (imageUrl.startsWith('http://') || imageUrl.startsWith('https://')) {
    return CachedNetworkImageProvider(imageUrl,
        cacheManager: SksCacheManager());
  }
  return AssetImage(imageUrl);
}

class PlaylistScreen extends StatefulWidget {
  final String title;
  final List<AudioModel> songs;

  const PlaylistScreen({
    super.key,
    required this.title,
    required this.songs,
  });

  @override
  State<PlaylistScreen> createState() => _PlaylistScreenState();
}

class _PlaylistScreenState extends State<PlaylistScreen> {
  final EnhancedAudioPlayerService _audioService = EnhancedAudioPlayerService();

  @override
  void initState() {
    super.initState();
    _audioService.initialize();
    _audioService.addListener(_onAudioStateChanged);
  }

  @override
  void dispose() {
    _audioService.removeListener(_onAudioStateChanged);
    super.dispose();
  }

  void _onAudioStateChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  void _openPlayer() {
    openNowPlaying(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        backgroundColor: AppTheme.saffron,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.play_circle_filled),
            onPressed: () async {
              if (widget.songs.isNotEmpty) {
                await _audioService.playSong(widget.songs, 0);
                if (mounted) _openPlayer();
              }
            },
            tooltip: 'Play All',
          ),
        ],
      ),
      body: Container(
        decoration: BoxDecoration(
          gradient: _bodyGradient(context),
          color: _bodyBackground(context),
        ),
        child: widget.songs.isEmpty
            ? Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.music_off,
                        size: 64, color: _emptyStateColor(context)),
                    const SizedBox(height: 16),
                    Text(
                      'No songs available',
                      style: TextStyle(
                          fontSize: 18, color: _emptyStateColor(context)),
                    ),
                  ],
                ),
              )
            : ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: widget.songs.length,
                itemBuilder: (context, index) {
                  final song = widget.songs[index];

                  final currentSong = _audioService.currentSong;
                  final bool isCurrentSong =
                      currentSong != null && currentSong.id == song.id;

                  return Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    elevation: isCurrentSong ? 8 : 2,
                    color: isCurrentSong
                        ? AppTheme.saffron.withValues(alpha: 0.1)
                        : null,
                    child: ListTile(
                      leading: Container(
                        width: 50,
                        height: 50,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(8),
                          image: song.thumbnailUrl != null
                              ? DecorationImage(
                                  image: _getImageProvider(song.thumbnailUrl!),
                                  fit: BoxFit.cover,
                                )
                              : null,
                          gradient: song.thumbnailUrl == null
                              ? AppTheme.saffronGradient
                              : null,
                        ),
                        child: song.thumbnailUrl == null
                            ? const Icon(Icons.music_note, color: Colors.white)
                            : null,
                      ),
                      title: Text(
                        song.title,
                        style: TextStyle(
                          fontWeight: isCurrentSong
                              ? FontWeight.bold
                              : FontWeight.normal,
                          color: isCurrentSong ? AppTheme.saffron : null,
                        ),
                      ),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (song.artist != null) Text(song.artist!),
                          if (song.description != null)
                            Text(
                              song.description!,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          Text(
                            '${song.durationSeconds ~/ 60}:${(song.durationSeconds % 60).toString().padLeft(2, '0')}',
                            style:
                                Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: AppTheme.saffron,
                                    ),
                          ),
                        ],
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (isCurrentSong && _audioService.isPlaying)
                            const SKSLoaderStatic(size: 24)
                          else
                            IconButton(
                              icon: Icon(
                                isCurrentSong && _audioService.isPlaying
                                    ? Icons.pause_circle_filled
                                    : Icons.play_circle_filled,
                                color: AppTheme.saffron,
                              ),
                              tooltip: isCurrentSong && _audioService.isPlaying
                                  ? 'Pause ${song.title}'
                                  : 'Play ${song.title}',
                              onPressed: () async {
                                if (isCurrentSong && _audioService.isPlaying) {
                                  await _audioService.pause();
                                } else {
                                  await _audioService.playSong(
                                      widget.songs, index);
                                  if (mounted) _openPlayer();
                                }
                              },
                            ),
                        ],
                      ),
                      onTap: () async {
                        await _audioService.playSong(widget.songs, index);
                        if (mounted) _openPlayer();
                      },
                    ),
                  );
                },
              ),
      ),
    );
  }
}
