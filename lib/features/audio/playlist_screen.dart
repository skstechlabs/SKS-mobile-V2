import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';

import '../../core/services/enhanced_audio_player_service.dart';
import '../../core/services/localization_service.dart';
import '../../core/models/audio_model.dart';
import '../../core/services/sks_cache_manager.dart';
import '../../core/theme/design_tokens.dart';
import '../../core/widgets/sks_loader.dart';
import '../../core/utils/audio_navigation.dart';

// ── Token lookups ─────────────────────────────────────────────────────────
//
// This screen painted its body with `AppTheme.spiritualGradient` (the light
// cream wash) and its empty state with a plain `Colors.grey`, so both
// stayed light-colored on a dark canvas. The first fix wrapped them in a
// `Theme.of(context).brightness` branch, which only moved the problem — a
// branch here and a fixed fill at the call site is the pairing the field
// report hit. Both are now PURE token lookups: one role in, one
// `AppColorTokens` field out, no brightness read in this file. The
// `Card`/`ListTile` default text/surface colors (left as `null` throughout)
// already come from the ambient `Theme.of(context)` wired up by
// `ThemeManager`.
LinearGradient _bodyGradient(BuildContext context) {
  final AppColorTokens colors = DesignTokens.of(context).colors;
  return LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: <Color>[colors.surface, colors.background],
  );
}

Color _emptyStateColor(BuildContext context) =>
    DesignTokens.of(context).colors.onSurfaceMuted;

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
    LocalizationService().addListener(_onAudioStateChanged);
  }

  @override
  void dispose() {
    _audioService.removeListener(_onAudioStateChanged);
    LocalizationService().removeListener(_onAudioStateChanged);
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
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        backgroundColor: colors.accentFill,
        foregroundColor: colors.onAccent,
        actions: [
          IconButton(
            icon: const Icon(Icons.play_circle_filled),
            onPressed: () async {
              if (widget.songs.isNotEmpty) {
                await _audioService.playSong(widget.songs, 0);
                if (mounted) _openPlayer();
              }
            },
            tooltip: context.tr('play_all'),
          ),
        ],
      ),
      body: Container(
        decoration: BoxDecoration(
          gradient: _bodyGradient(context),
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
                      context.tr('no_songs_available'),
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
                        ? colors.primary.withValues(alpha: 0.1)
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
                              ? LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: colors.accentGradientStops,
                                )
                              : null,
                        ),
                        child: song.thumbnailUrl == null
                            ? Icon(Icons.music_note, color: colors.onAccent)
                            : null,
                      ),
                      title: Text(
                        song.displayTitle,
                        style: TextStyle(
                          fontWeight: isCurrentSong
                              ? FontWeight.bold
                              : FontWeight.normal,
                          color: isCurrentSong ? colors.accentText : null,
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
                                      color: colors.accentText,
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
                                color: colors.primary,
                              ),
                              tooltip: isCurrentSong && _audioService.isPlaying
                                  ? 'Pause ${song.displayTitle}'
                                  : 'Play ${song.displayTitle}',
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
