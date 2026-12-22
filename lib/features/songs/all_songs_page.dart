import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../../core/models/audio_model.dart';
import '../../core/providers/audio_provider.dart';
import '../../core/services/enhanced_audio_player_service.dart';
import '../../core/services/localization_service.dart';
import '../../core/services/sks_cache_manager.dart';
import '../../core/theme/design_tokens.dart';
import '../../core/utils/audio_navigation.dart';

// ── Token lookups ─────────────────────────────────────────────────────────
//
// This page read `AppTheme.cream`/`textPrimary`/`textSecondary`/
// `Colors.white`/`Colors.black87` literally, so it stayed light-colored on
// a dark canvas. The first fix wrapped the text roles in a
// `Theme.of(context).brightness` branch, which only moved the problem: a
// branch here and a fixed fill at the call site is the pairing the field
// report hit. All of them are now PURE token lookups — one role in, one
// `AppColorTokens` field out, no brightness read in this file — so the
// light/dark pair lives where the contrast matrix can measure it.
// `_titleText` collapses into `_appTextPrimary`: `onSurface` is the one
// primary-text role on a card in either palette.
Color _surface(BuildContext context) => DesignTokens.of(context).colors.surface;
Color _appTextPrimary(BuildContext context) =>
    DesignTokens.of(context).colors.onSurface;
Color _appTextSecondary(BuildContext context) =>
    DesignTokens.of(context).colors.onSurfaceMuted;
Color _titleText(BuildContext context) => _appTextPrimary(context);

ImageProvider _imgProvider(String url) {
  if (url.startsWith('http://') || url.startsWith('https://')) {
    return CachedNetworkImageProvider(url, cacheManager: SksCacheManager());
  }
  return const AssetImage('assets/images/Guruji_logo.JPG');
}

class AllSongsPage extends StatefulWidget {
  const AllSongsPage({super.key});

  @override
  State<AllSongsPage> createState() => _AllSongsPageState();
}

class _AllSongsPageState extends State<AllSongsPage> {
  final EnhancedAudioPlayerService _service = EnhancedAudioPlayerService();
  final AudioProvider _provider = AudioProvider();
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _service.initialize();
    _service.addListener(_onAudioChanged);
    // Repaint when a background refresh updates the song list.
    _provider.addListener(_onAudioChanged);
    // Rebuild song titles when the user switches language (en <-> te).
    LocalizationService().addListener(_onAudioChanged);
    _loadSongs();
  }

  @override
  void dispose() {
    _service.removeListener(_onAudioChanged);
    _provider.removeListener(_onAudioChanged);
    LocalizationService().removeListener(_onAudioChanged);
    super.dispose();
  }

  void _onAudioChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadSongs() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      await _provider.fetchAllAudios();
      if (mounted) setState(() => _isLoading = false);
    } catch (e) {
      if (mounted) setState(() {
        _isLoading = false;
        _error = 'Failed to load songs';
      });
    }
  }

  List<AudioModel> get _songs => _provider.bhajans;

  /// Play song at [index] and open the full player immediately.
  Future<void> _play(int index) async {
    // Open the full-screen player right away — don't wait for audio to load.
    // This prevents the orange mini player from flashing before the screen appears.
    if (mounted) _openPlayer();
    await _service.playSong(_songs, index);
  }

  /// Play all songs from the beginning and open the full player immediately.
  Future<void> _playAll() async {
    if (_songs.isEmpty) return;
    if (mounted) _openPlayer();
    await _service.playWithLoop(_songs, 0);
  }

  /// Shuffle all songs and open the full player immediately.
  Future<void> _shuffle() async {
    if (_songs.isEmpty) return;
    final shuffled = List<AudioModel>.from(_songs)..shuffle();
    if (mounted) _openPlayer();
    await _service.playWithLoop(shuffled, 0);
  }

  void _openPlayer() {
    openNowPlaying(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: DesignTokens.of(context).colors.background,
      appBar: AppBar(
        backgroundColor: DesignTokens.of(context).colors.background,
        elevation: 0,
        surfaceTintColor: _surface(context),
        leading: null,
        automaticallyImplyLeading: false,
        title: Column(
          children: [
            Text(
              context.tr('all_songs'),
              style: TextStyle(
                color: _appTextPrimary(context),
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            if (!_isLoading && _songs.isNotEmpty)
              Text(
                '${_songs.length} ${context.tr('songs').toLowerCase()}',
                style: TextStyle(
                  color: _appTextSecondary(context),
                  fontSize: 12,
                  fontWeight: FontWeight.normal,
                ),
              ),
          ],
        ),
        centerTitle: true,
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.error_outline,
                          size: 48,
                          color: DesignTokens.of(context).colors.error),
                      const SizedBox(height: 16),
                      Text(_error!, textAlign: TextAlign.center),
                      const SizedBox(height: 16),
                      ElevatedButton(
                          onPressed: _loadSongs,
                          child: Text(context.tr('retry'))),
                    ],
                  ),
                )
              : _songs.isEmpty
                  ? Center(child: Text(context.tr('no_songs_available')))
                  : Column(
                      children: [
                        // ── Play All / Shuffle buttons ─────────────────
                        Container(
                          color: _surface(context),
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                          child: Row(
                            children: [
                              // Play All
                              Expanded(
                                child: ElevatedButton.icon(
                                  onPressed: _playAll,
                                  icon: const Icon(Icons.play_arrow_rounded,
                                      size: 22),
                                  label: Text(
                                    context.tr('play_all'),
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: DesignTokens.of(context)
                                        .colors
                                        .accentFill,
                                    foregroundColor: DesignTokens.of(context)
                                        .colors
                                        .onAccent,
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 14),
                                    shape: RoundedRectangleBorder(
                                      borderRadius:
                                          BorderRadius.circular(14),
                                    ),
                                    elevation: 0,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              // Shuffle
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: _shuffle,
                                  icon: const Icon(Icons.shuffle_rounded,
                                      size: 20),
                                  label: Text(
                                    context.tr('shuffle'),
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: DesignTokens.of(context)
                                        .colors
                                        .accentText,
                                    side: BorderSide(
                                        color: DesignTokens.of(context)
                                            .colors
                                            .outline,
                                        width: 1.5),
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 14),
                                    shape: RoundedRectangleBorder(
                                      borderRadius:
                                          BorderRadius.circular(14),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        // Color intentionally omitted — inherits
                        // `ThemeManager`'s `dividerTheme.color`
                        // (`AppColorTokens.divider`), replacing the
                        // hardcoded literal previously here.
                        const Divider(height: 1),

                        // ── Song list ──────────────────────────────────
                        Expanded(
                          child: ListView.builder(
                            padding: const EdgeInsets.only(
                                top: 8, left: 16, right: 16, bottom: 16),
                            itemCount: _songs.length,
                            itemBuilder: (_, i) =>
                                _SongTile(
                              song: _songs[i],
                              index: i,
                              service: _service,
                              onTap: () => _play(i),
                              onTapPlaying: () => _openPlayer(),
                            ),
                          ),
                        ),
                      ],
                    ),
    );
  }
}

// ── Song tile ────────────────────────────────────────────────────────────────

class _SongTile extends StatelessWidget {
  final AudioModel song;
  final int index;
  final EnhancedAudioPlayerService service;
  final VoidCallback onTap;        // starts playback
  final VoidCallback onTapPlaying; // opens player if already this song

  const _SongTile({
    required this.song,
    required this.index,
    required this.service,
    required this.onTap,
    required this.onTapPlaying,
  });

  bool get _isCurrent {
    final cur = service.currentSong;
    if (cur == null) return false;
    if (cur is AudioModel) return cur.id == song.id;
    return (cur as Map)['title'] == song.title;
  }

  bool get _isPlaying => _isCurrent && service.isPlaying;

  String _dur(int s) {
    final m = s ~/ 60;
    final sec = (s % 60).toString().padLeft(2, '0');
    return '$m:$sec';
  }

  @override
  Widget build(BuildContext context) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    final isCur = _isCurrent;
    final isPlay = _isPlaying;

    return Semantics(
      label: isCur
          ? 'Open now playing: ${song.displayTitle}'
          : 'Play ${song.displayTitle}',
      button: true,
      selected: isCur,
      child: GestureDetector(
      onTap: () {
        if (isCur) {
          // Already the active song — open the player immediately
          onTapPlaying();
          if (!isPlay) service.play();
        } else {
          onTap();
        }
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: isCur
              ? colors.primary.withValues(alpha: 0.08)
              : _surface(context),
          borderRadius: BorderRadius.circular(16),
          border: isCur
              ? Border.all(color: colors.primary, width: 1.5)
              : Border.all(color: colors.divider),
          boxShadow: [
            BoxShadow(
              color: colors.shadowColor,
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          children: [
            // Track number / equalizer icon
            SizedBox(
              width: 28,
              child: isCur
                  ? Icon(Icons.graphic_eq, color: colors.primary, size: 20)
                  : Text(
                      '${index + 1}',
                      style: TextStyle(
                        color: _appTextSecondary(context),
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                      textAlign: TextAlign.center,
                    ),
            ),
            const SizedBox(width: 10),

            // Album art
            Stack(
              alignment: Alignment.center,
              children: [
                Container(
                  width: 54,
                  height: 54,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    image: DecorationImage(
                      image: _imgProvider(
                          song.thumbnailUrl ?? ''),
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
                if (isCur)
                  Container(
                    width: 54,
                    height: 54,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      color: colors.scrim,
                    ),
                    child: Icon(
                      isPlay ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      // token-exempt: glyph on the scrim over album art, white in both themes
                      color: Colors.white,
                      size: 28,
                    ),
                  ),
              ],
            ),
            const SizedBox(width: 14),

            // Title + artist
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    song.displayTitle,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: isCur ? colors.accentText : _titleText(context),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    song.artist ?? song.description ?? 'Divine Chants',
                    style: TextStyle(
                        fontSize: 12, color: _appTextSecondary(context)),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),

            const SizedBox(width: 8),

            // Duration
            Text(
              _dur(song.durationSeconds),
              style: TextStyle(fontSize: 12, color: _appTextSecondary(context)),
            ),
            const SizedBox(width: 4),

            // Play / pause icon
            Icon(
              isPlay ? Icons.pause_rounded : Icons.play_arrow_rounded,
              color: colors.primary,
              size: 26,
            ),
          ],
        ),
      ),
      ),
    );
  }
}
