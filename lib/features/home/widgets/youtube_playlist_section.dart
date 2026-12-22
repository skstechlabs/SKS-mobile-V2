import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../../../core/services/localization_service.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/design_tokens.dart';
import '../../video/youtube_shorts_player.dart'
    show youtubeVideoRoute, youtubeVideoExtra;

/// A single playlist entry shown on the home page.
class PlaylistConfig {
  final String title;
  final String subtitle;
  final String playlistId;

  /// The section's own hue. Read ONLY when [fixedPalette] is true; the
  /// tokenized path resolves every accent to a role token instead.
  final Color accentColor;

  /// Dead data, retained: nothing reads it. Deleting a `required` field
  /// would force an edit to the sealed `kalpataru_page.dart` call site.
  final Color bgColor;
  final String? emoji;

  /// Selects the FIXED palette — the literal colors this widget painted
  /// before the dark-theme overhaul.
  ///
  /// `YouTubePlaylistSection` renders inside a sealed immersive host
  /// (`kalpataru_page.dart`'s slide 7: a fixed white card on a fixed
  /// `#1A1208` backdrop). Making the widget unconditionally
  /// theme-dependent would put a flipping subtree inside a fixed plate —
  /// the same defect class the parchment pair exists to prevent — so the
  /// CALLER picks the palette instead of the ambient theme. This is the
  /// app's one documented "renders inside a sealed host" carve-out.
  final bool fixedPalette;

  /// True when every video of the playlist is a YouTube Short. Videos then
  /// open in the full-screen, portrait-locked shorts player.
  final bool isShorts;

  const PlaylistConfig({
    required this.title,
    required this.subtitle,
    required this.playlistId,
    required this.accentColor,
    required this.bgColor,
    this.emoji,
    this.fixedPalette = false,
    this.isShorts = false,
  });
}

/// Every color this widget paints, resolved once per build.
///
/// Two palettes, one widget: [_SectionPalette.tokenized] reads role tokens
/// off the context, [_SectionPalette.fixed] paints the section's own hue
/// and the literal text/card colors, so a sealed host keeps byte-identical
/// pixels in both themes. The alphas differ between the two only where the
/// contract caps an accent tint at 0.10.
@immutable
class _SectionPalette {
  const _SectionPalette({
    required this.accentDecor,
    required this.accentLabel,
    required this.accentIcon,
    required this.accentPlate,
    required this.onAccentPlate,
    required this.headerTitle,
    required this.bodyMuted,
    required this.cardTitle,
    required this.cardSurface,
    required this.cardShadow,
    required this.placeholderBase,
    required this.skeletonBase,
    required this.skeletonShadow,
    required this.chipTintAlpha,
    required this.ctaTintStrong,
    required this.ctaTintSoft,
    required this.ctaTileAlpha,
  });

  /// Gradients, tints and rings — decoration with no content on it.
  final Color accentDecor;

  /// Accent used AS TEXT (the chip label, the CTA title).
  final Color accentLabel;

  /// Accent used as a meaning-bearing icon.
  final Color accentIcon;

  /// A filled accent plate, and the only legal glyph color on it.
  final Color accentPlate;
  final Color onAccentPlate;

  /// Section header title — on the page canvas, not on a card.
  final Color headerTitle;

  /// Header subtitle and CTA subtitle.
  final Color bodyMuted;

  /// Video-card title — on a card surface.
  final Color cardTitle;
  final Color cardSurface;
  final Color cardShadow;

  /// HSL base the per-video placeholder gradient is rotated from.
  final Color placeholderBase;

  /// Loading skeleton block (its own animated alpha is applied on top).
  final Color skeletonBase;
  final Color skeletonShadow;

  /// The "View All" chip's tint alpha.
  final double chipTintAlpha;

  /// CTA-box gradient alphas and its nested icon-tile alpha. The tokenized
  /// path caps every accent tint at 0.10, because `accentText` on a 0.12
  /// tint measures 4.49 — 0.01 under the body-text floor — and the tile
  /// sits nested inside the box's own tint.
  final double ctaTintStrong;
  final double ctaTintSoft;
  final double ctaTileAlpha;

  factory _SectionPalette.of(BuildContext context, PlaylistConfig cfg) =>
      cfg.fixedPalette
          ? _SectionPalette.fixed(cfg)
          : _SectionPalette.tokenized(context);

  factory _SectionPalette.tokenized(BuildContext context) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return _SectionPalette(
      accentDecor: colors.primary,
      accentLabel: colors.accentText,
      accentIcon: colors.primary,
      accentPlate: colors.accentFill,
      onAccentPlate: colors.onAccent,
      headerTitle: colors.onBackground,
      bodyMuted: colors.onSurfaceMuted,
      cardTitle: colors.onSurface,
      cardSurface: colors.surface,
      cardShadow: colors.shadowColor,
      placeholderBase: colors.thumbnailPlaceholderBase,
      skeletonBase: colors.divider,
      skeletonShadow: colors.shadowColor,
      chipTintAlpha: 0.08,
      ctaTintStrong: 0.10,
      ctaTintSoft: 0.05,
      ctaTileAlpha: 0.10,
    );
  }

  factory _SectionPalette.fixed(PlaylistConfig cfg) =>
      _SectionPalette(
        accentDecor: cfg.accentColor,
        accentLabel: cfg.accentColor,
        accentIcon: cfg.accentColor,
        accentPlate: cfg.accentColor,
        onAccentPlate: Colors.white, // token-exempt: fixedPalette path, pinned to the sealed host's pixels
        headerTitle: AppTheme.textPrimary, // token-exempt: fixedPalette path, pinned to the sealed host's pixels
        bodyMuted: AppTheme.textSecondary, // token-exempt: fixedPalette path, pinned to the sealed host's pixels
        cardTitle: AppTheme.textPrimary, // token-exempt: fixedPalette path, pinned to the sealed host's pixels
        cardSurface: Colors.white, // token-exempt: fixedPalette path, pinned to the sealed host's pixels
        cardShadow: cfg.accentColor.withValues(alpha: 0.1),
        // The section's own hue, NOT `thumbnailPlaceholderBase`: that
        // token is a light/dark pair, and a sealed host's pixels may not
        // move with the theme.
        placeholderBase: cfg.accentColor,
        skeletonBase: Colors.grey, // token-exempt: fixedPalette path, pinned to the sealed host's pixels
        skeletonShadow: Colors.black.withValues(alpha: 0.04), // token-exempt: fixedPalette path, pinned to the sealed host's pixels
        chipTintAlpha: 0.10,
        ctaTintStrong: 0.12,
        ctaTintSoft: 0.06,
        ctaTileAlpha: 0.15,
      );

  /// The control plate over a thumbnail and the vignette above it are the
  /// SAME on both paths: a thumbnail is neither light nor dark, so neither
  /// the plate nor the glyph bound to it may flip. Both tokens carry one
  /// value in both palettes.
  static Color playPlate(BuildContext context) =>
      DesignTokens.of(context).colors.mediaControlPlate;

  static Color playGlyph(BuildContext context) =>
      DesignTokens.of(context).colors.onMediaControl;

  static Color vignette(BuildContext context) =>
      DesignTokens.of(context).colors.scrim;
}

/// ── Static fallback data (from RSS, updated 2026-07) ─────────────────────────
/// Used immediately so the UI never shows blank on emulator/no-network.

const _energyAuraVideos = [
  PlaylistVideo(
      videoId: 't72O1Iz_i90',
      title: 'First time in human history..AURA captured in a Video',
      thumbnailUrl: 'https://i.ytimg.com/vi/t72O1Iz_i90/hqdefault.jpg'),
  PlaylistVideo(
      videoId: '8AHojegX06s',
      title: 'గురుదేవుల అద్భుత శక్తి మరియు ఆరా కళ్లారా చూడండి',
      thumbnailUrl: 'https://i.ytimg.com/vi/8AHojegX06s/hqdefault.jpg'),
  PlaylistVideo(
      videoId: 'OIcOvSfOA9c',
      title: 'ఇలాంటి ఫోటోస్ జీవితంలో చూసి ఉండరు.. చివరి ఫోటో మిస్ అవ్వద్దు',
      thumbnailUrl: 'https://i.ytimg.com/vi/OIcOvSfOA9c/hqdefault.jpg'),
  PlaylistVideo(
      videoId: 'uOcsLAH0_ys',
      title:
          'శక్తిపాతం అంటే ఇదే! గురుదేవులు ఈ శివరాత్రి రోజు శక్తిపాతం ఇస్తున్నారు',
      thumbnailUrl: 'https://i.ytimg.com/vi/uOcsLAH0_ys/hqdefault.jpg'),
  PlaylistVideo(
      videoId: 'q3VvekCzs14',
      title:
          'Unbelievable miraculous pics of Pujya Gurudev Sri Jeeveswara Yogi',
      thumbnailUrl: 'https://i.ytimg.com/vi/q3VvekCzs14/hqdefault.jpg'),
];

const _transformationVideos = [
  PlaylistVideo(
      videoId: '58X02gfQVFc',
      title:
          'ఇంతటి నిరాడంబర గురువుని మీరు చూసి ఉండరు | Never seen such simple, honest and humble Guru',
      thumbnailUrl: 'https://i.ytimg.com/vi/58X02gfQVFc/hqdefault.jpg'),
  PlaylistVideo(
      videoId: 'IyH-7BgEy00',
      title: 'నాకు షాక్ ట్రీట్మెంట్ ఇచ్చారు.. | I was given Shock Treatment..',
      thumbnailUrl: 'https://i.ytimg.com/vi/IyH-7BgEy00/hqdefault.jpg'),
  PlaylistVideo(
      videoId: 'R2goDa9crdM',
      title: 'నాకు కాన్సర్.. పరామర్శకి వచ్చి పరేషాన్ అయ్యేవారు.. #miracles',
      thumbnailUrl: 'https://i.ytimg.com/vi/R2goDa9crdM/hqdefault.jpg'),
  PlaylistVideo(
      videoId: 'Yp-BPYOGwrE',
      title: 'I was an atheist.. Gurudev\'s miracles changed me... #kalpataru',
      thumbnailUrl: 'https://i.ytimg.com/vi/Yp-BPYOGwrE/hqdefault.jpg'),
  PlaylistVideo(
      videoId: 'NbdWJ2cpnqM',
      title: '60 గంటల ధ్యానం కేవలం 3 రోజుల్లో | ఇది గురుదేవుల అనుగ్రహం',
      thumbnailUrl: 'https://i.ytimg.com/vi/NbdWJ2cpnqM/hqdefault.jpg'),
  PlaylistVideo(
      videoId: 'Gxm8-uy4MOw',
      title:
          'మరణానికి దగ్గరగా వెళ్లిన నన్ను తిరిగి తీసుకుని వచ్చిన నా గురుదేవులు',
      thumbnailUrl: 'https://i.ytimg.com/vi/Gxm8-uy4MOw/hqdefault.jpg'),
  PlaylistVideo(
      videoId: 'wkjk-8MkKjE',
      title: 'నాకు పునర్జన్మని ప్రసాదించిన నా సద్గురువు శ్రీ జీవేశ్వరులు',
      thumbnailUrl: 'https://i.ytimg.com/vi/wkjk-8MkKjE/hqdefault.jpg'),
  PlaylistVideo(
      videoId: 'ffI683d8Eyk',
      title:
          'ఇంత గొప్ప గురువుని ఎవ్వరూ వదులుకోవద్దు | Do not miss such a great Guru',
      thumbnailUrl: 'https://i.ytimg.com/vi/ffI683d8Eyk/hqdefault.jpg'),
  PlaylistVideo(
      videoId: 'nUNc0zhFeeg',
      title:
          'అజ్ఞానంతో గురుదేవుల ఎనర్జీ ఫోటోస్ ఎడిటింగ్ అనుకున్నాను.. ఆయన శక్తి అనంతం',
      thumbnailUrl: 'https://i.ytimg.com/vi/nUNc0zhFeeg/hqdefault.jpg'),
  PlaylistVideo(
      videoId: 'LDJgWnKI7mM',
      title:
          'ధ్యానంలో ఒక్క నిమిషంలోనే శక్తి తెలుస్తోంది | Energy & Vibration in 1 min',
      thumbnailUrl: 'https://i.ytimg.com/vi/LDJgWnKI7mM/hqdefault.jpg'),
];

const _kalpataruVideos = [
  PlaylistVideo(
      videoId: 'V_Bw8U12zBQ',
      title:
          'ఇంతటి గురువు ఇప్పటి వరకు లేరు.. Siva Kundalini Sadhana | Sri Jeeveswara Yogi',
      thumbnailUrl: 'https://i.ytimg.com/vi/V_Bw8U12zBQ/hqdefault.jpg'),
  PlaylistVideo(
      videoId: 'D53cVUtYKX8',
      title:
          'మా 4 సం. పాపకు గుండెలో రంధ్రాలు శక్తిపాతం, కల్పతరుతో సర్జరీ లేకుండా తగ్గిపోయాయి',
      thumbnailUrl: 'https://i.ytimg.com/vi/D53cVUtYKX8/hqdefault.jpg'),
  PlaylistVideo(
      videoId: 'vjSXEVFdj5M',
      title: 'CANCER got CURED completely with KALPATARU.. check REPORTS..',
      thumbnailUrl: 'https://i.ytimg.com/vi/vjSXEVFdj5M/hqdefault.jpg'),
  PlaylistVideo(
      videoId: '8MJeO4uqKWU',
      title:
          'సంవత్సరం నుండి జాబ్ లేదు.. కల్పతరు టెక్నిక్ చేసిన గంటలోనే అద్భుతం',
      thumbnailUrl: 'https://i.ytimg.com/vi/8MJeO4uqKWU/hqdefault.jpg'),
  PlaylistVideo(
      videoId: 'FOGibypNhF0',
      title: 'భరించలేని సర్జరీ నొప్పి నిమిషాల్లో మాయం అయ్యింది.. Mr. Kurt, USA',
      thumbnailUrl: 'https://i.ytimg.com/vi/FOGibypNhF0/hqdefault.jpg'),
  PlaylistVideo(
      videoId: 'Z0Oa317GdtA',
      title:
          'Gurudev blessed me with New Life | మరణం అంచులదాక వెళ్లిన నాకు పునర్జన్మ',
      thumbnailUrl: 'https://i.ytimg.com/vi/Z0Oa317GdtA/hqdefault.jpg'),
  PlaylistVideo(
      videoId: 'wfve0hs-uLQ',
      title:
          'Kalpataru - World\'s Fastest and Easiest Healing & Manifestation Technique',
      thumbnailUrl: 'https://i.ytimg.com/vi/wfve0hs-uLQ/hqdefault.jpg'),
  PlaylistVideo(
      videoId: 'rw1g4_GBY9w',
      title: 'నా PCOD ప్రాబ్లం, 3 cm గడ్డలు.. కల్పతరుతో తగ్గిపోయాయి',
      thumbnailUrl: 'https://i.ytimg.com/vi/rw1g4_GBY9w/hqdefault.jpg'),
  PlaylistVideo(
      videoId: 'dGBxwv_26Bs',
      title: 'Appendicitis cured in 1 day with Kalpataru.. without surgery',
      thumbnailUrl: 'https://i.ytimg.com/vi/dGBxwv_26Bs/hqdefault.jpg'),
  PlaylistVideo(
      videoId: 'J_kbdcu03VE',
      title:
          'కల్పతరుతో నా మైగ్రేన్ తలనొప్పి 2 నిమిషాల్లో తగ్గింది.. మళ్లీ తిరిగి రాలేదు!',
      thumbnailUrl: 'https://i.ytimg.com/vi/J_kbdcu03VE/hqdefault.jpg'),
  PlaylistVideo(
      videoId: 's0wtZraiGVc',
      title: 'Sciatica Pain Gone in 3 Days with Kalpataru',
      thumbnailUrl: 'https://i.ytimg.com/vi/s0wtZraiGVc/hqdefault.jpg'),
  PlaylistVideo(
      videoId: 'KQdjejEGsd0',
      title:
          'Three Years After Marriage… Pregnancy, Normal Delivery, Healthy Baby – Miracle of Kalpataru!',
      thumbnailUrl: 'https://i.ytimg.com/vi/KQdjejEGsd0/hqdefault.jpg'),
  PlaylistVideo(
      videoId: 'zjyt2sPf1nQ',
      title:
          '400 ఎకరాలకు కల్పతరు చేశాను.. చుట్టూ వర్షం పడింది.. మా ఊరిలో తప్ప..',
      thumbnailUrl: 'https://i.ytimg.com/vi/zjyt2sPf1nQ/hqdefault.jpg'),
  PlaylistVideo(
      videoId: 'ltV-OBOAegU',
      title:
          'Cancer cells vanished after doing Kalpataru | Doctors are shocked in Australia',
      thumbnailUrl: 'https://i.ytimg.com/vi/ltV-OBOAegU/hqdefault.jpg'),
  PlaylistVideo(
      videoId: 'ZH4yE6S7b70',
      title:
          'Doctors got shocked! Blood clots in Kidney got healed with Kalpataru',
      thumbnailUrl: 'https://i.ytimg.com/vi/ZH4yE6S7b70/hqdefault.jpg'),
];

const _fallbackMap = {
  'PL5n5gvsTFZLyL154q7-4Bp51EnACr2Kcr': _energyAuraVideos,
  'PL5n5gvsTFZLxNeqKLWpTPYfdWBU84zKzE': _transformationVideos,
  'PL5n5gvsTFZLwrGFrtAa3sLgq5BVOpL7K_': _kalpataruVideos,
};

class PlaylistVideo {
  final String videoId;
  final String title;
  final String thumbnailUrl;
  final String? duration;

  const PlaylistVideo({
    required this.videoId,
    required this.title,
    required this.thumbnailUrl,
    this.duration,
  });
}

/// ── Fetch ──────────────────────────────────────────────────────────────────────

/// Returns static fallback immediately, then tries to refresh from RSS.
/// This ensures content is always visible even with no network.
Future<List<PlaylistVideo>> fetchPlaylistVideos(String playlistId,
    {int maxResults = 20}) async {
  // Try live RSS first (works on real device; may fail on emulator)
  try {
    final rssUrl =
        'https://www.youtube.com/feeds/videos.xml?playlist_id=$playlistId';
    final response = await http.get(Uri.parse(rssUrl), headers: {
      'User-Agent': 'Mozilla/5.0'
    }).timeout(const Duration(seconds: 6));

    if (response.statusCode == 200 && response.body.contains('<yt:videoId>')) {
      final videos = <PlaylistVideo>[];
      final videoIdRx = RegExp(r'<yt:videoId>(.*?)</yt:videoId>');
      final titleRx = RegExp(r'<media:title>(.*?)</media:title>', dotAll: true);
      final thumbRx = RegExp(r'<media:thumbnail url="(.*?)"');

      final ids = videoIdRx
          .allMatches(response.body)
          .map((m) => m.group(1)!.trim())
          .toList();
      final titles = titleRx
          .allMatches(response.body)
          .map((m) => _decodeXml(m.group(1)!.trim()))
          .toList();
      final thumbs = thumbRx
          .allMatches(response.body)
          .map((m) => m.group(1)!.trim())
          .toList();

      for (int i = 0; i < ids.length && videos.length < maxResults; i++) {
        if (ids[i].isEmpty) continue;
        videos.add(PlaylistVideo(
          videoId: ids[i],
          title: i < titles.length
              ? titles[i]
              : LocalizationService().translate('yt_video_fallback'),
          thumbnailUrl: i < thumbs.length
              ? thumbs[i]
              : 'https://i.ytimg.com/vi/${ids[i]}/hqdefault.jpg',
        ));
      }
      if (videos.isNotEmpty) return videos;
    }
  } catch (e) {
    debugPrint('YouTube RSS fetch failed: $e — using static fallback');
  }

  // Fall back to static data (always available, no network needed)
  return List<PlaylistVideo>.from(
      _fallbackMap[playlistId] ?? <PlaylistVideo>[]);
}

String _decodeXml(String s) => s
    .replaceAll('&amp;', '&')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'");

/// ── Section widget ─────────────────────────────────────────────────────────

class YouTubePlaylistSection extends StatefulWidget {
  final PlaylistConfig config;

  const YouTubePlaylistSection({super.key, required this.config});

  @override
  State<YouTubePlaylistSection> createState() => _YouTubePlaylistSectionState();
}

class _YouTubePlaylistSectionState extends State<YouTubePlaylistSection> {
  late Future<List<PlaylistVideo>> _future;

  /// Videos already loaded for the carousel, handed to the "View All" screen
  /// so it can paint instantly while it fetches the rest.
  List<PlaylistVideo> _loaded = const [];

  @override
  void initState() {
    super.initState();
    _future = fetchPlaylistVideos(widget.config.playlistId).then((videos) {
      _loaded = videos;
      return videos;
    });
  }

  void _openVideo(PlaylistVideo video, List<PlaylistVideo> videos) {
    context.push(youtubeVideoRoute(isShorts: widget.config.isShorts),
        extra: youtubeVideoExtra(
          isShorts: widget.config.isShorts,
          videos: videos,
          video: video,
        ));
  }

  /// "View All": opens the in-app screen listing every video of the playlist.
  void _openAllVideos() {
    context.push('/youtube-playlist', extra: {
      'playlistId': widget.config.playlistId,
      'title': widget.config.title,
      'isShorts': widget.config.isShorts,
      'videos': _loaded,
    });
  }

  Future<void> _openFullPlaylist() async {
    // Open the entire playlist in-app using youtube_player_iframe
    context.push('/youtube-player', extra: {
      'videoId': widget.config.playlistId,
      'title': widget.config.title,
    });
  }

  @override
  Widget build(BuildContext context) {
    final cfg = widget.config;
    final palette = _SectionPalette.of(context, cfg);
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Section header ───────────────────────────────────────────────
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Accent bar
              Container(
                width: 4,
                height: 36,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      palette.accentDecor,
                      palette.accentDecor.withValues(alpha: 0.4)
                    ],
                  ),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 10),
              // Emoji badge (optional)
              if (cfg.emoji != null) ...[
                Text(cfg.emoji!, style: const TextStyle(fontSize: 20)),
                const SizedBox(width: 8),
              ],
              // Title + subtitle — takes all remaining space
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      cfg.title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: palette.headerTitle,
                        height: 1.25,
                      ),
                    ),
                    Text(
                      cfg.subtitle,
                      style: TextStyle(
                        fontSize: 11,
                        color: palette.bodyMuted,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              // View all button — fixed width so it never pushes title
              Semantics(
                label: context.tr('yt_view_all'),
                button: true,
                child: GestureDetector(
                  onTap: _openAllVideos,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      // 0.08, not the 0.10 cap: this chip sits in the
                      // section header on the PAGE CANVAS rather than on a
                      // card, and `accentText` on a 0.10 primary tint over
                      // `background` measures 4.446 — just under the body
                      // floor. Contrast against an accent tint rises as the
                      // alpha falls; 0.08 gives 4.55.
                      color: palette.accentDecor
                          .withValues(alpha: palette.chipTintAlpha),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                          color: palette.accentDecor.withValues(alpha: 0.3)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          context.tr('yt_view_all'),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: palette.accentLabel,
                          ),
                        ),
                        const SizedBox(width: 2),
                        Icon(Icons.chevron_right,
                            size: 14, color: palette.accentIcon),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // ── Video cards ──────────────────────────────────────────────────
          FutureBuilder<List<PlaylistVideo>>(
            future: _future,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return _buildLoadingRow(palette);
              }
              final videos = snapshot.data ?? [];
              if (videos.isEmpty) {
                return _buildEmptyState(palette);
              }
              return SizedBox(
                height: _videoCardHeight(context),
                child: ListView.builder(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.only(right: 4),
                  itemCount: videos.length,
                  itemBuilder: (ctx, i) =>
                      _buildVideoCard(videos[i], videos, palette),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  // Geometry of a carousel card. The rail is a horizontal, lazily built
  // `ListView`, so its cross-axis extent has to be a number rather than the
  // cards' intrinsic height — but that number is derived from the card's own
  // scaled title instead of being a literal, so the title box can never be
  // vertically clipped at a large OS font size (Requirement 7.5). 200lp is the
  // floor, so nothing moves at the default text scale.
  static const double _cardWidth = 200;
  static const double _cardThumbHeight = 112;
  static const double _cardTitleTopGap = 8;
  static const double _cardTitleBottomGap = 10;
  static const double _cardTitleFontSize = 11.5;
  static const double _cardTitleLineHeight = 1.3;
  static const int _cardTitleMaxLines = 2;
  static const double _cardMinHeight = 200;

  double _videoCardHeight(BuildContext context) {
    return (_cardThumbHeight +
            _cardTitleTopGap +
            _cardTitleBottomGap +
            MediaQuery.textScalerOf(context).scale(_cardTitleFontSize) *
                _cardTitleLineHeight *
                _cardTitleMaxLines)
        .clamp(_cardMinHeight, double.infinity);
  }

  Widget _buildVideoCard(PlaylistVideo video, List<PlaylistVideo> videos,
      _SectionPalette palette) {
    // Unique hue shift per card so each thumbnail area looks distinct.
    // Rotating a LIGHT terracotta in dark mode is what produced the bright
    // blocks behind the thumbnails, so the base itself is a token pair.
    final shift = video.videoId.codeUnits.fold(0, (a, b) => a + b) % 40 - 20;
    final base = HSLColor.fromColor(palette.placeholderBase);
    final c1 = HSLColor.fromAHSL(
            1, (base.hue + shift) % 360, base.saturation, base.lightness)
        .toColor();
    final c2 = HSLColor.fromAHSL(1, (base.hue + shift + 20) % 360,
            base.saturation, base.lightness - 0.1)
        .toColor();

    return Semantics(
      label: '${context.tr('yt_play')} ${video.title}',
      button: true,
      child: GestureDetector(
        onTap: () => _openVideo(video, videos),
        child: Container(
          width: _cardWidth,
          margin: const EdgeInsets.only(right: 12),
          decoration: BoxDecoration(
            color: palette.cardSurface,
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                  color: palette.cardShadow,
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
                child: SizedBox(
                  width: _cardWidth,
                  height: _cardThumbHeight,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      // Unique gradient — always visible, no network needed
                      Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [c1, c2],
                          ),
                        ),
                      ),
                      // Network thumbnail on top when available
                      CachedNetworkImage(
                        imageUrl: video.thumbnailUrl,
                        fit: BoxFit.cover,
                        memCacheWidth: 400,
                        fadeInDuration: const Duration(milliseconds: 120),
                        placeholder: (_, __) => const SizedBox.shrink(),
                        errorWidget: (_, __, ___) => const SizedBox.shrink(),
                      ),
                      // Bottom vignette
                      Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              _SectionPalette.vignette(context)
                                  .withValues(alpha: 0),
                              _SectionPalette.vignette(context)
                            ],
                            stops: const [0.4, 1.0],
                          ),
                        ),
                      ),
                      // Play button
                      Center(
                        child: Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: _SectionPalette.playPlate(context),
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                  color: _SectionPalette.vignette(context),
                                  blurRadius: 8)
                            ],
                          ),
                          child: Icon(Icons.play_arrow_rounded,
                              color: _SectionPalette.playGlyph(context),
                              size: 26),
                        ),
                      ),
                      // YouTube badge
                      Positioned(
                        bottom: 6,
                        right: 7,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 5, vertical: 2),
                          decoration: BoxDecoration(
                            // token-exempt: third-party brand mark over a thumbnail
                            color: Colors.red.shade700,
                            borderRadius: BorderRadius.circular(3),
                          ),
                          child: const Text('YouTube',
                              style: TextStyle(
                                  // token-exempt: third-party brand mark over a thumbnail
                                  color: Colors.white,
                                  fontSize: 7,
                                  fontWeight: FontWeight.bold)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    10, _cardTitleTopGap, 10, _cardTitleBottomGap),
                child: Text(video.title,
                    style: TextStyle(
                        fontSize: _cardTitleFontSize,
                        fontWeight: FontWeight.w600,
                        color: palette.cardTitle,
                        height: _cardTitleLineHeight),
                    maxLines: _cardTitleMaxLines,
                    overflow: TextOverflow.ellipsis),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLoadingRow(_SectionPalette palette) {
    return SizedBox(
      height: 200,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        itemCount: 4,
        itemBuilder: (_, __) => Container(
          width: 220,
          margin: const EdgeInsets.only(right: 14),
          decoration: BoxDecoration(
            color: palette.cardSurface,
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(color: palette.skeletonShadow, blurRadius: 8)
            ],
          ),
          child: Column(
            children: [
              _shimmer(palette, 220, 124,
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(16))),
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _shimmer(palette, 180, 12),
                    const SizedBox(height: 6),
                    _shimmer(palette, 130, 12),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _shimmer(_SectionPalette palette, double w, double h,
      {BorderRadius borderRadius = BorderRadius.zero}) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.3, end: 0.7),
      duration: const Duration(milliseconds: 800),
      builder: (_, v, __) => Container(
        width: w,
        height: h,
        decoration: BoxDecoration(
          color: palette.skeletonBase.withValues(alpha: v),
          borderRadius: borderRadius,
        ),
      ),
    );
  }

  Widget _buildEmptyState(_SectionPalette palette) {
    return Semantics(
      label: context.tr('yt_watch_playlist'),
      button: true,
      child: GestureDetector(
        onTap: _openFullPlaylist,
        child: Container(
          // A floor, not a fixed height, so the labels can grow the card
          // instead of being clipped by it (Requirement 7.5).
          constraints: const BoxConstraints(minHeight: 120),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                palette.accentDecor.withValues(alpha: palette.ctaTintStrong),
                palette.accentDecor.withValues(alpha: palette.ctaTintSoft),
              ],
            ),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
                color: palette.accentDecor.withValues(alpha: 0.25),
                width: 1.5),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  // Nested inside the box's own tint above, so it is
                  // measured against the tint-over-tint composite.
                  color:
                      palette.accentDecor.withValues(alpha: palette.ctaTileAlpha),
                  shape: BoxShape.circle,
                  border: Border.all(
                      color: palette.accentDecor.withValues(alpha: 0.4),
                      width: 1.5),
                ),
                child: Icon(Icons.play_arrow_rounded,
                    color: palette.accentIcon, size: 32),
              ),
              const SizedBox(width: 16),
              Flexible(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.tr('yt_watch_playlist'),
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: palette.accentLabel,
                        fontSize: 16,
                        letterSpacing: 0.3,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      context.tr('yt_opens_in_youtube'),
                      style: TextStyle(
                        fontSize: 12,
                        color: palette.bodyMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: palette.accentPlate,
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.chevron_right,
                    color: palette.onAccentPlate, size: 18),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
