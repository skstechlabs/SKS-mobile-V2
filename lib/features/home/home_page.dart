import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/app_theme.dart';
import '../../core/constants/app_constants.dart';
import '../../core/constants/cdn_images.dart';
import '../../core/theme/design_tokens.dart';
import '../../core/icons/icon_system.dart';
import '../../core/models/audio_model.dart';
import '../../core/services/enhanced_audio_player_service.dart';
import '../../core/providers/audio_provider.dart';
import '../../core/services/api_service.dart';
import '../../core/services/localization_service.dart';
import '../../core/services/quotes_service.dart';
import '../../core/services/image_preloader_service.dart';
import '../../core/widgets/app_image.dart';
import '../../core/widgets/press_scale.dart';
import 'widgets/youtube_playlist_section.dart';
import '../../core/utils/audio_navigation.dart';

// ── Theme-aware color helpers (Checkpoint 32, Requirement 14.7) ───────────
//
// `HomePage` previously read the literal `AppTheme.textPrimary`/
// `AppTheme.textSecondary` constants directly wherever a `Text`'s style
// wasn't already derived from `Theme.of(context).textTheme` — those two
// constants are tuned for the light palette only, so they stayed
// light-colored (near-unreadable against a dark background/surface) when
// the user switched to dark mode. These helpers resolve to the
// already-defined, contrast-vetted dark counterparts
// (`AppTheme.textPrimaryDark`/`textSecondaryDark` — see `app_theme.dart`'s
// task-31.2 doc comments and `theme_manager.dart`'s `_buildThemeData`,
// which already uses this exact ternary) whenever the active theme is
// dark, and are otherwise byte-identical to the previous literal, so
// light mode is unchanged.
//
// `_surface` similarly replaces a literal `AppTheme.cardSurface`/
// `Colors.white` card background with `DesignTokens.of(context).colors
// .surface` — in light mode `AppColorTokens.light.surface` is
// `AppTheme.cardSurface` (`0xFFFFFFFF`), i.e. exactly `Colors.white`, so
// this is also a no-op in light mode while resolving to the dark palette's
// real card-surface color in dark mode.
Color _appTextPrimary(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? AppTheme.textPrimaryDark
        : AppTheme.textPrimary;

Color _appTextSecondary(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? AppTheme.textSecondaryDark
        : AppTheme.textSecondary;

Color _surface(BuildContext context) => DesignTokens.of(context).colors.surface;

class HomePage extends StatefulWidget {
  const HomePage({Key? key}) : super(key: key);

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late AnimationController _glowController;
  // Timer removed — quote rotation now handled by _QuoteRotatorWidget
  // to avoid rebuilding the entire HomePage every 3 seconds.
  final EnhancedAudioPlayerService _audioService = EnhancedAudioPlayerService();
  final AudioProvider _audioProvider = AudioProvider();
  final ApiService _apiService = ApiService();
  final QuotesService _quotesService = QuotesService();
  // Tracks whether the Sivoham chanting card's own track is currently
  // playing, kept in sync by `_onAudioStateChanged` so the card's icon
  // reflects real playback state instead of a stale value from the last
  // unrelated rebuild (see design.md §3).
  bool _isSivohamCardPlaying = false;

  // The Sivoham chanting card always plays the first item of the live
  // `meditation` category list — shared by the tap handler and the audio
  // state listener so both use one definition of "the Sivoham track".
  AudioModel? get _firstMeditation =>
      _audioProvider.meditations.isNotEmpty
          ? _audioProvider.meditations.first
          : null;

  List<Map<String, dynamic>> _upcomingEvents = [];
  bool _isLoadingEvents = true;

  List<Map<String, dynamic>> _gatherings = [];
  bool _isLoadingGatherings = true;

  // Quotes from database - now stores full quote objects
  List<Map<String, dynamic>> _quotes = [];

  // Backend spiritual calendar events (admin-managed)
  List<Map<String, dynamic>> _backendCalendarEvents = [];

  // Preset reminders state
  final Map<String, bool> _presetReminders = {
    'morning_meditation': false,
    'evening_meditation': false,
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _glowController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat(reverse: true);
    _audioService.initialize();
    _audioService.addListener(_onAudioStateChanged);
    _audioProvider.addListener(_onAudioProviderChanged);

    // Warm in-memory image cache now that the widget tree is available
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ImagePreloaderService().preloadCriticalImages(context);
      }
    });

    // Quote rotation is now handled by _QuoteRotatorWidget — no timer here.

    // Load events from database
    _loadEvents();
    _loadPresetReminders();
    _loadGatherings();
    _loadQuotes();
    _loadAudios();
    _loadCalendarEvents();

    // Listen for language changes to refresh quotes
    LocalizationService().addListener(_onLanguageChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Trigger image preload from the home page context.
    // This is the fallback for cases where the splash context was already
    // disposed before preloading could complete (e.g. fresh install).
    // ImagePreloaderService guards against double-preloading internally.
    if (!ImagePreloaderService().isPreloaded) {
      ImagePreloaderService().preloadCriticalImages(context);
    }
  }

  void _onLanguageChanged() {
    debugPrint('[HomePage] Language changed, refreshing quotes');
    // Clear stale quotes immediately so the card shows fallback in the new
    // language rather than the old-language API quotes while fetching.
    if (mounted) {
      setState(() {
        _quotes = [];
      });
    }
    _loadQuotes();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Removed aggressive reload on resume - cache handles data freshness
    // Only specific user actions (pull-to-refresh, explicit refresh button) will force refresh
  }

  /// Extract YouTube video ID from various URL formats
  /// Supports:
  /// - https://www.youtube.com/watch?v=VIDEO_ID
  /// - https://youtu.be/VIDEO_ID
  /// - https://youtube.com/shorts/VIDEO_ID
  /// - https://www.youtube.com/embed/VIDEO_ID
  String? _extractYouTubeVideoId(String url) {
    try {
      final uri = Uri.parse(url);

      // Format: youtube.com/watch?v=VIDEO_ID
      if (uri.host.contains('youtube.com') && uri.path == '/watch') {
        return uri.queryParameters['v'];
      }

      // Format: youtu.be/VIDEO_ID
      if (uri.host == 'youtu.be') {
        return uri.pathSegments.isNotEmpty ? uri.pathSegments[0] : null;
      }

      // Format: youtube.com/shorts/VIDEO_ID
      if (uri.host.contains('youtube.com') && uri.pathSegments.isNotEmpty) {
        if (uri.pathSegments[0] == 'shorts' && uri.pathSegments.length > 1) {
          return uri.pathSegments[1];
        }
        // Format: youtube.com/embed/VIDEO_ID
        if (uri.pathSegments[0] == 'embed' && uri.pathSegments.length > 1) {
          return uri.pathSegments[1];
        }
      }

      return null;
    } catch (e) {
      debugPrint('Error extracting YouTube video ID: $e');
      return null;
    }
  }

  Future<void> _loadQuotes() async {
    try {
      debugPrint('[HomePage] Loading quotes from QuotesService');
      final quotes = await _quotesService.getQuotes();

      if (mounted) {
        setState(() {
          // If API returned quotes use them, otherwise _quotes stays empty
          // and _buildDailyQuoteCard will use translation-based fallbacks
          _quotes = quotes;
        });
        debugPrint('[HomePage] ✅ Loaded ${quotes.length} quotes');

        // If API returned nothing, trigger a rebuild so the fallback quotes
        // from translations are shown immediately
        if (quotes.isEmpty && mounted) {
          debugPrint('[HomePage] No API quotes — using translation fallbacks');
          setState(
              () {}); // force rebuild so _buildDailyQuoteCard picks up fallbacks
        }
      }
    } catch (e) {
      debugPrint('[HomePage] ❌ Error loading quotes: $e');
      // Trigger rebuild so fallback translation quotes render
      if (mounted) setState(() {});
    }
  }

  Future<void> _loadPresetReminders() async {
    try {
      // Use cached data by default
      final response = await _apiService.getReminders();
      if (response['success'] == true && mounted) {
        final reminders =
            List<Map<String, dynamic>>.from(response['reminders'] ?? []);

        setState(() {
          // Reset to false first
          _presetReminders['morning_meditation'] = false;
          _presetReminders['evening_meditation'] = false;

          // Check which preset reminders exist and are active
          // Check for BOTH English and Telugu titles (case-insensitive)
          for (var reminder in reminders) {
            final title = (reminder['title'] as String).toLowerCase();
            final isActive = reminder['isActive'] as bool;

            // Check for Morning Meditation (English or Telugu)
            if (title == 'morning meditation' || title == 'ఉదయం ధ్యానం') {
              // Only show as ON if active, ignore inactive ones
              if (isActive) {
                _presetReminders['morning_meditation'] = true;
              }
            }
            // Check for Evening Meditation (English or Telugu)
            else if (title == 'evening meditation' ||
                title == 'సాయంత్రం ధ్యానం') {
              // Only show as ON if active, ignore inactive ones
              if (isActive) {
                _presetReminders['evening_meditation'] = true;
              }
            }
          }

          debugPrint(
              '📍 Preset reminders state: morning=${_presetReminders['morning_meditation']}, evening=${_presetReminders['evening_meditation']}');
        });
      }
    } catch (e) {
      // Silent fail - reminders are optional
      debugPrint('Error loading preset reminders: $e');
    }
  }

  Future<void> _loadEvents() async {
    if (!mounted) return;

    try {
      // Use cached data by default
      final response = await _apiService.getEvents();

      if (response['success'] == true && mounted) {
        final allEvents =
            List<Map<String, dynamic>>.from(response['events'] ?? []);
        setState(() {
          // Limit to 2-3 events for home page
          _upcomingEvents = allEvents.take(3).toList();
          _isLoadingEvents = false;
        });
      } else if (mounted) {
        setState(() {
          _upcomingEvents = [];
          _isLoadingEvents = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _upcomingEvents = [];
          _isLoadingEvents = false;
        });
      }
    }
  }

  /// Sanitize a gathering image URL — replace known broken/dead R2 buckets
  /// with a local fallback asset so the card always shows something.
  String _sanitizeGatheringImage(String url) {
    if (url.isEmpty) return '';
    // The old bucket pub-355e960f52b74285b588743c0efff20b.r2.dev is dead
    if (url.contains('pub-355e960f52b74285b588743c0efff20b.r2.dev') ||
        url.contains('pub-dd90b1233fb04abcb6ca3930721e7056.r2.dev')) {
      return ''; // Return empty so the fallback icon shows
    }
    return url;
  }

  Future<void> _loadGatherings() async {
    if (!mounted) return;

    try {
      // Use cached data by default
      final response = await _apiService.getGatherings();

      if (response['success'] == true && mounted) {
        final allGatherings =
            List<Map<String, dynamic>>.from(response['gatherings'] ?? []);
        setState(() {
          _gatherings = allGatherings;
          _isLoadingGatherings = false;
        });
      } else if (mounted) {
        setState(() {
          _gatherings = [];
          _isLoadingGatherings = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _gatherings = [];
          _isLoadingGatherings = false;
        });
      }
    }
  }

  Future<void> _loadCalendarEvents() async {
    try {
      final lang = _isTelugu ? 'te' : 'en';
      final response =
          await _apiService.getSpiritualCalendarEvents(lang: lang, days: 60);
      if (response['success'] == true && mounted) {
        setState(() {
          _backendCalendarEvents =
              List<Map<String, dynamic>>.from(response['events'] ?? []);
        });
      }
    } catch (e) {
      debugPrint('[HomePage] Calendar events load error: $e');
    }
  }

  Future<void> _loadAudios() async {
    try {
      // Use cached data by default
      await _audioProvider.fetchAllAudios();
      // Preload images in background after audios load
      ImagePreloaderService().preloadAllImages(context);
      // Preload meditation sounds so they're ready when user opens Meditation page
      ImagePreloaderService.preloadMeditationSounds();
    } catch (e) {
      debugPrint('Error loading audios: $e');
    }
  }

  void _onAudioStateChanged() {
    // Do NOT rebuild the entire home page on every audio state change.
    // MiniAudioPlayer is its own widget that listens independently.
    // HomePage only needs to rebuild if audio affects a visible home
    // element — the Sivoham chanting card's play/pause icon does, so we
    // recompute whether its track is playing and only setState when that
    // actually changes (mirrors MainScaffold._onAudioStateChanged's
    // _hadAudio guard, main_scaffold.dart:60-67).
    if (!mounted) return;
    final firstMeditation = _firstMeditation;
    final currentSong = _audioService.currentSong;
    final isPlayingNow = firstMeditation != null &&
        currentSong != null &&
        currentSong.id == firstMeditation.id &&
        _audioService.isPlaying;
    if (isPlayingNow != _isSivohamCardPlaying) {
      _isSivohamCardPlaying = isPlayingNow;
      setState(() {});
    }
  }

  void _onAudioProviderChanged() {
    // Rebuild when audio data loads (bhajans/meditations appear)
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _glowController.dispose();
    _audioService.removeListener(_onAudioStateChanged);
    _audioProvider.removeListener(_onAudioProviderChanged);
    LocalizationService().removeListener(_onLanguageChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildGurujiHeaderSection(), // Guruji image + name (as before)
          _buildQuickActions(), // About Guruji, Kundalini, Chakras, Kalpataru
          _buildDailyQuoteCard(), // Today's Inspiration (image card)
          _buildMeditationTimer(), // Daily Sadhana card
          _buildMeditationMusic(), // Chanting / Meditation music
          _buildSpiritualCalendar(), // Telugu Spiritual Calendar
          _buildRingtoneSettings(), // Sivoham Ringtone
          _buildWallpaperSettings(), // Guruji Wallpapers
          _buildDailyReminders(), // Daily Reminders
          const SizedBox(height: 20),
          _buildRecentGatherings(),
          _buildUpcomingPrograms(),
          _buildYouTubePlaylists(),
          // RepaintBoundary isolates these two purely-static, translation-only
          // sections (no dependency on any _HomePageState field) from the
          // quotes/events/gatherings/audio setState calls above, matching the
          // quick-actions row's isolation (Requirement 15.3).
          RepaintBoundary(child: _buildVisionMission()),
          RepaintBoundary(child: _buildOurValues()),
          const SizedBox(height: 40),
        ],
      ),
    );
  }

  // ── Guruji image + name section (exactly as before) ───────────────────────
  Widget _buildGurujiHeaderSection() {
    return Column(
      children: [
        // Full-width Guruji image
        SizedBox(
          height: 260,
          width: double.infinity,
          child: Stack(
            fit: StackFit.expand,
            children: [
              const AppImage.network(
                CdnImages.homeHeroImage,
                fit: BoxFit.cover,
              ),
              Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      AppTheme.cream.withValues(alpha: 0.85),
                    ],
                    stops: const [0.5, 1.0],
                  ),
                ),
              ),
            ],
          ),
        ),

        // Guruji name section — identical to the previous design
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
          child: Column(
            children: [
              // Decorative divider
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 30,
                    height: 1.5,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(colors: [
                        Colors.transparent,
                        AppTheme.gold.withValues(alpha: 0.5),
                      ]),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Icon(Icons.auto_awesome,
                        size: 13, color: AppTheme.gold.withValues(alpha: 0.7)),
                  ),
                  Container(
                    width: 30,
                    height: 1.5,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(colors: [
                        AppTheme.gold.withValues(alpha: 0.5),
                        Colors.transparent,
                      ]),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              // Moksha Guru subtitle
              Text(
                context.tr('parama_pujya'),
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.primary.withValues(alpha: 0.8),
                  letterSpacing: 2.5,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 6),
              // Guruji's name — uses the Design_Tokens typography scale's
              // H3 role (`textTheme.headlineLarge`, 22/bold) as its base,
              // via `Theme.of(context)` rather than a duplicated literal
              // (Requirement 7.4); the color/letterSpacing/height overrides
              // below reproduce the exact pre-existing appearance.
              Text(
                context.tr('sri_jeeveswara_yogi'),
                style: Theme.of(context).textTheme.headlineLarge?.copyWith(
                      color: AppTheme.primary,
                      letterSpacing: 0.5,
                      height: 1.2,
                    ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 10),
              // Bottom decorative divider
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 30,
                    height: 1.5,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(colors: [
                        Colors.transparent,
                        AppTheme.gold.withValues(alpha: 0.5),
                      ]),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Icon(Icons.auto_awesome,
                        size: 13, color: AppTheme.gold.withValues(alpha: 0.7)),
                  ),
                  Container(
                    width: 30,
                    height: 1.5,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(colors: [
                        AppTheme.gold.withValues(alpha: 0.5),
                        Colors.transparent,
                      ]),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ── Quick-action icon grid: About Guruji, Kundalini, Chakras, Kalpataru ──
  Widget _buildQuickActions() {
    final actions = [
      _QuickAction(
        iconId: 'home.guruji',
        label: context.tr('quick_about_guruji'),
        onTap: () => context.push('/guru-journey'),
        imageAssetPath: 'assets/images/icons/guruji-icon.png',
      ),
      _QuickAction(
        iconId: 'home.kundalini',
        label: context.tr('quick_kundalini'),
        onTap: () => context.push('/kundalini-science'),
        imageAssetPath: 'assets/images/icons/kundalini-icon.png',
      ),
      _QuickAction(
        iconId: 'home.chakras',
        label: context.tr('quick_chakras'),
        onTap: () => context.push('/chakras', extra: {'initialIndex': 0}),
        imageAssetPath: 'assets/images/icons/chakras-icon.png',
      ),
      _QuickAction(
        iconId: 'home.kalpatharu',
        label: context.tr('kalpataru'),
        onTap: () => context.go('/kalpataru'),
        imageAssetPath: 'assets/images/icons/kalpatharu-icon.png',
      ),
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
      // RepaintBoundary isolates this row so audio/quote setState calls on
      // the parent HomePage never trigger a repaint of the icons.
      child: RepaintBoundary(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (var i = 0; i < actions.length; i++)
              _buildQuickActionItem(actions[i], i),
          ],
        ),
      ),
    );
  }

  // Font size and line height for each quick-action label, pulled out so
  // the fixed label-height reservation in `_buildQuickActionItem` (below)
  // computes from the exact same values the `Text`'s own `style` uses —
  // `height: 1.3` matches the line-height convention this file already
  // uses for other bold/semibold labels (see e.g. the daily-quote and
  // event-card title styles above).
  static const double _quickActionLabelFontSize = 13;
  static const double _quickActionLabelLineHeight = 1.3;

  Widget _buildQuickActionItem(_QuickAction action, int index) {
    return PressScale(
      child: Semantics(
        label: action.label,
        button: true,
        child: GestureDetector(
          onTap: action.onTap,
          child: SizedBox(
            // Caps each item's width so the label wraps vertically instead of
            // growing past its 80lp icon circle — at larger device text-scale
            // factors the label text would otherwise widen each item beyond
            // its share of the row, overflowing the enclosing
            // `Row(mainAxisAlignment: spaceBetween)` horizontally
            // (Requirement 7.5).
            width: 80,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 80,
                  height: 80,
                  decoration: BoxDecoration(
                    color: AppTheme.tagBg,
                    shape: BoxShape.circle,
                    border: Border.all(color: AppTheme.tagBorder, width: 1),
                    boxShadow: [
                      BoxShadow(
                        color: AppTheme.primary.withValues(alpha: 0.07),
                        blurRadius: 8,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: ClipOval(
                    child: Center(
                      // The guruji/kundalini/chakras/kalpataru PNGs replace
                      // the vector `AppIcon` glyph in this same circle
                      // (treatment/sizing/padding unchanged). `BoxFit.contain`
                      // inside an 80x80 box keeps every PNG's rendered
                      // footprint capped to the same bounding size regardless
                      // of its own source aspect ratio (e.g. the narrower
                      // kundalini-icon.png vs the square others), so none
                      // renders larger/smaller than its neighbors.
                      child: action.imageAssetPath != null
                          ? Image.asset(
                              action.imageAssetPath!,
                              width: 80,
                              height: 80,
                              fit: BoxFit.contain,
                            )
                          : AppIcon(
                              action.iconId,
                              size: 80,
                            ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                // Reserve a fixed height for the label area sized to fit 2
                // lines at this style, scaled by the active text-scale
                // factor. Without this, a longer label (e.g. "About
                // Gurudev") that wraps to 2 lines makes its Column taller
                // than the other 3 items' Columns, and the Row's default
                // `CrossAxisAlignment.center` then centers the *shorter*
                // columns within that extra height — shifting their
                // circles down relative to the longer item's circle
                // instead of keeping all 4 circles level. Reserving the
                // same label height for every item regardless of how many
                // lines its own text takes keeps all 4 Columns (and thus
                // all 4 circles) the same height, so extra text only adds
                // empty space below the row rather than misaligning it.
                SizedBox(
                  height: MediaQuery.textScalerOf(context)
                          .scale(_quickActionLabelFontSize) *
                      _quickActionLabelLineHeight *
                      2,
                  child: Text(
                    action.label,
                    style: TextStyle(
                      fontSize: _quickActionLabelFontSize,
                      fontWeight: FontWeight.w600,
                      height: _quickActionLabelLineHeight,
                      color: _appTextPrimary(context),
                    ),
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    )
        // Card-appearance entrance: fade + slide-in, staggered per item
        // (Requirement 8.1 — card appearances; 8.2 — ≤600ms per animation).
        //
        // Task 29.6 (Requirement 8.7): non-essential, so while
        // reduce-motion is enabled both the delay and duration collapse to
        // zero — the item appears in its final state immediately instead
        // of fading/sliding in.
        .animate()
        .fadeIn(
            delay: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : (60 * index).ms,
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : 300.ms)
        .slideY(
            begin: 0.15,
            end: 0,
            delay: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : (60 * index).ms,
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : 300.ms,
            curve: Curves.easeOut);
  }

  // ── Today's Inspiration — Guruji image with quotes overlay ──────────────
  Widget _buildDailyQuoteCard() {
    // Fallback quotes — shown only when API is unavailable AND no cache exists.
    // The full English/Telugu quote lists from AppConstants are used directly
    // (bypassing context.tr()) and selected by the current locale, the same
    // way QuotesService picks its language.
    final languageCode = LocalizationService().currentLocale.languageCode;
    final fallbackQuoteList = languageCode == 'te'
        ? AppConstants.dailyQuotesTelugu
        : AppConstants.dailyQuotesEnglish;
    final fallbackQuotes = [
      for (final quote in fallbackQuoteList) {'quote_text': quote},
    ];

    // Prefer API quotes (already language-filtered by QuotesService).
    // Only fall back when _quotes is genuinely empty (API + cache both failed).
    final quotes = _quotes.isNotEmpty ? _quotes : fallbackQuotes;

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        boxShadow: [AppTheme.softShadow],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Stack(
          children: [
            // Full-width Guruji image — natural size, no crop
            Image.asset(
              'assets/images/Guruji-quotes.png',
              width: double.infinity,
              fit: BoxFit.fitWidth,
            ),
            // Left-side gradient so quotes are readable without covering Guruji
            Positioned.fill(
              child: Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [
                      Color(0xEEF5EDE2), // strong warm cream on left
                      Color(0xCCF5EDE2), // slightly transparent mid
                      Color(0x44F5EDE2), // very light toward Guruji
                      Colors.transparent, // fully clear on right (Guruji side)
                    ],
                    stops: [0.0, 0.35, 0.55, 0.75],
                  ),
                ),
              ),
            ),
            // Quote text — left side only, never overlaps Guruji
            Positioned(
              left: 18,
              top: 18,
              bottom: 18,
              right: 160, // keeps text clear of Guruji image on right
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  // Opening quote mark
                  Text(
                    '\u201C',
                    style: TextStyle(
                      fontSize: 36,
                      height: 0.8,
                      color: AppTheme.primary.withValues(alpha: 0.6),
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  // Rotating quote
                  _QuoteRotatorWidget(quotes: quotes),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMeditationTimer() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Column(
        children: [
          // ── Daily Sadhana card ────────────────────────────────────────
          PressScale(
            child: Semantics(
              label: context.tr('daily_sadhana_title'),
              button: true,
              child: GestureDetector(
                onTap: () => context.push('/meditation/timer'),
                child: Container(
                  // No fixed `height` here (previously 160): at larger device
                  // text-scale factors the title/subtitle text below needs
                  // more vertical room than a fixed 160lp allows, which
                  // overflowed the card (Requirement 7.5). `IntrinsicHeight`
                  // below sizes the Row — and this Container along with it —
                  // to whichever side (image or text) needs more height, so
                  // the card still renders at ~160lp at the default 1.0x text
                  // scale (unchanged from before) and grows only when the
                  // text actually needs it.
                  decoration: BoxDecoration(
                    // Checkpoint 32 (Requirement 14.7): this warm-cream
                    // gradient is the Daily Sadhana card's light-palette
                    // design — kept byte-identical when light. It has no
                    // dark-palette equivalent gradient, so dark mode falls
                    // back to the plain `colors.surface` card color
                    // instead of floating a light cream card over a dark
                    // background.
                    gradient: Theme.of(context).brightness == Brightness.dark
                        ? null
                        : const LinearGradient(
                            begin: Alignment.centerLeft,
                            end: Alignment.centerRight,
                            colors: [
                              Color(0xFFF5EDE2),
                              Color(0xFFF8F2EA),
                              Color(0xFFF0EAE4),
                            ],
                          ),
                    color: Theme.of(context).brightness == Brightness.dark
                        ? _surface(context)
                        : null,
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: [AppTheme.softShadow],
                  ),
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // ── Left: Guruji image, face/head only ───────────
                        ClipRRect(
                          borderRadius: const BorderRadius.horizontal(
                              left: Radius.circular(20)),
                          child: Image.asset(
                            'assets/images/icons/Guruji_Thratakam-icon.png',
                            width: 155,
                            fit: BoxFit.cover,
                            alignment: Alignment.topCenter,
                          ),
                        ),
                        // ── Right: text + button ──────────────────────────
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(12, 20, 20, 20),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    // H4 role (`headlineMedium`, 20/w600) for
                                    // the card heading, caption role
                                    // (`bodySmall`, 12/normal) for its
                                    // subtitle — sourced from the typography
                                    // scale (Requirement 7.4) instead of
                                    // duplicated literals.
                                    Text(
                                      context.tr('daily_sadhana_title'),
                                      style: Theme.of(context)
                                          .textTheme
                                          .headlineMedium
                                          ?.copyWith(
                                              fontWeight: FontWeight.bold,
                                              height: 1.2),
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      context.tr('daily_sadhana_subtitle'),
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(
                                            color: _appTextSecondary(context),
                                            height: 1.4,
                                          ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 16, vertical: 11),
                                  decoration: BoxDecoration(
                                    gradient: AppTheme.primaryGradient,
                                    borderRadius: BorderRadius.circular(30),
                                  ),
                                  child: Text(
                                    context.tr('meditation_start'),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),

          const SizedBox(height: 10),

          // ── View Meditation Journey button ───────────────────────────
          PressScale(
            child: Semantics(
              label: context.tr('view_meditation_journey'),
              button: true,
              child: GestureDetector(
                onTap: () => context.push('/meditation/history'),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  decoration: BoxDecoration(
                    color: _surface(context),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppTheme.tagBorder, width: 1.5),
                    boxShadow: [AppTheme.softShadow],
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.bar_chart_rounded,
                          color: AppTheme.primary, size: 18),
                      const SizedBox(width: 8),
                      // Task 30.1 (Requirement 12.1): wrapped in Flexible with a
                      // visible ellipsis — at narrow phone widths (360–390lp)
                      // this label previously overflowed the button's Row
                      // without any truncation indicator.
                      Flexible(
                        child: Text(
                          context.tr('view_meditation_journey'),
                          style: const TextStyle(
                            color: AppTheme.primary,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSpiritualCalendar() {
    final now = DateTime.now();
    final events = _getSpiritualEvents(now);
    final todayEvents = events.where((e) => _isSameDay(e.date, now)).toList();
    final upcomingEvents = events
        .where((e) =>
            e.date.isAfter(now) &&
            e.date.isBefore(now.add(const Duration(days: 30))))
        .toList()
      ..sort((a, b) => a.date.compareTo(b.date));

    final teluguMonths = _isTelugu
        ? [
            'చైత్రం',
            'వైశాఖం',
            'జ్యేష్ఠం',
            'ఆషాఢం',
            'శ్రావణం',
            'భాద్రపదం',
            'ఆశ్వయుజం',
            'కార్తీకం',
            'మార్గశిరం',
            'పుష్యం',
            'మాఘం',
            'ఫాల్గుణం',
          ]
        : [
            'Chaitra',
            'Vaishakha',
            'Jyeshtha',
            'Ashadha',
            'Shravana',
            'Bhadrapada',
            'Ashwayuja',
            'Karthika',
            'Margasira',
            'Pushya',
            'Magha',
            'Phalguna',
          ];
    // Approximate Telugu month (offset ~2 months from Gregorian)
    final teluguMonthIdx = (now.month + 10) % 12;
    final teluguMonth = teluguMonths[teluguMonthIdx];
    final tithi = _getTithi(now);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Section header ──────────────────────────────────────────
          Row(
            children: [
              Container(
                width: 4,
                height: 22,
                decoration: BoxDecoration(
                  color: AppTheme.gold,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                _t('ఆధ్యాత్మిక పంచాంగం', 'Spiritual Calendar'),
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                  color: _appTextPrimary(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // ── Today's panchang card ────────────────────────────────────
          Container(
            width: double.infinity,
            decoration: BoxDecoration(
              // Checkpoint 32 (Requirement 14.7): same light-only
              // gradient / dark-surface-fallback pattern as the Daily
              // Sadhana card above — see its comment for rationale.
              gradient: Theme.of(context).brightness == Brightness.dark
                  ? null
                  : const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFFFFF8EE), Color(0xFFFFF3DC)],
                    ),
              color: Theme.of(context).brightness == Brightness.dark
                  ? _surface(context)
                  : null,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                  color: AppTheme.gold.withValues(alpha: 0.40), width: 1.5),
              boxShadow: [AppTheme.softShadow],
            ),
            child: Column(
              children: [
                // Gold header bar
                Container(
                  width: double.infinity,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                  decoration: BoxDecoration(
                    gradient: AppTheme.goldGradient,
                    borderRadius:
                        const BorderRadius.vertical(top: Radius.circular(18)),
                  ),
                  child: Row(
                    children: [
                      // Task 30.1 (Requirement 12.1): wrapped in Flexible
                      // with a visible ellipsis — at narrow phone widths
                      // (360–390lp) this date label previously overflowed
                      // the gold header bar (pushed out by the Spacer and
                      // the teluguMonth badge) without any truncation
                      // indicator.
                      Flexible(
                        child: Text(
                          '${_t('నేడు', 'Today')} · ${_formatDate(now)}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.25),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          teluguMonth,
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
                // Panchang details grid
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          _panchaangItem('🌙', _t('తిథి', 'Tithi'), tithi.name),
                          const SizedBox(width: 8),
                          _panchaangItem(
                              '☀️', _t('పక్షం', 'Paksha'), tithi.paksha),
                          const SizedBox(width: 8),
                          _panchaangItem(
                              '🌸', _t('మాసం', 'Month'), teluguMonth),
                        ],
                      ),
                      if (todayEvents.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppTheme.primary.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                                color:
                                    AppTheme.primary.withValues(alpha: 0.20)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '🎊  ${_t('నేటి విశేషాలు', "Today's Events")}',
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: AppTheme.primary,
                                ),
                              ),
                              const SizedBox(height: 6),
                              ...todayEvents.map((e) => Padding(
                                    padding: const EdgeInsets.only(top: 2),
                                    child: Row(
                                      children: [
                                        Text(e.emoji,
                                            style:
                                                const TextStyle(fontSize: 14)),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            e.titleTe,
                                            style: TextStyle(
                                              fontSize: 13,
                                              color: _appTextPrimary(context),
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  )),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),

          // ── Upcoming events list ─────────────────────────────────────
          Container(
            decoration: BoxDecoration(
              color: _surface(context),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppTheme.tagBorder),
              boxShadow: [AppTheme.softShadow],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                  child: Row(
                    children: [
                      const SizedBox(
                        width: 32,
                        height: 32,
                        child: Center(
                          child: AppIcon('nav.events', size: 32),
                        ),
                      ),
                      const SizedBox(width: 8),
                      // `Expanded` + `maxLines`/`overflow` lets this title
                      // shrink-to-ellipsis instead of pushing the "30
                      // days" label past the Row's width at larger device
                      // text-scale factors (Requirement 7.5).
                      Expanded(
                        child: Text(
                          _t('రాబోయే విశేష తిథులు', 'Upcoming Sacred Days'),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: _appTextPrimary(context),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        _t('30 రోజులు', '30 days'),
                        style: TextStyle(
                          fontSize: 11,
                          color: _appTextSecondary(context),
                        ),
                      ),
                    ],
                  ),
                ),
                // Intentionally the accent tag-border color (not the
                // generic divider token) to match this card's saffron-tag
                // styling — named via AppTheme.tagBorder instead of a raw
                // hex literal.
                const Divider(height: 1, color: AppTheme.tagBorder),
                if (upcomingEvents.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      _t('రాబోయే ఈవెంట్లు లేవు', 'No upcoming events'),
                      style: TextStyle(
                          color: _appTextSecondary(context), fontSize: 13),
                    ),
                  )
                else
                  ...upcomingEvents.take(6).map((e) => _buildEventRow(e, now)),
                const SizedBox(height: 4),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _panchaangItem(String emoji, String label, String value) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        decoration: BoxDecoration(
          // Checkpoint 32 (Requirement 14.7): `colors.surface` is exactly
          // `Colors.white` in the light palette (see `AppColorTokens
          // .light`), so this is unchanged in light mode and resolves to
          // the dark palette's real surface color in dark mode.
          color: _surface(context).withValues(alpha: 0.70),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppTheme.gold.withValues(alpha: 0.20)),
        ),
        child: Column(
          children: [
            Text(emoji, style: const TextStyle(fontSize: 18)),
            const SizedBox(height: 4),
            Text(label,
                style: TextStyle(
                    fontSize: 10, color: _appTextSecondary(context))),
            const SizedBox(height: 2),
            Text(value,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: _appTextPrimary(context),
                ),
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
    );
  }

  Widget _buildEventRow(_SpiritualEvent event, DateTime now) {
    final daysLeft = event.date.difference(now).inDays;
    final isVeryClose = daysLeft <= 3;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      decoration: BoxDecoration(
        border: Border(
            bottom: BorderSide(
                color: const Color(0xFFEDD5BC).withValues(alpha: 0.50))),
      ),
      child: Row(
        children: [
          // Event icon — no background for CDN images, circle bg for emoji
          event.emoji.startsWith('http')
              ? Image.network(
                  event.emoji,
                  width: 52,
                  height: 52,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: event.color.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: const Center(
                        child: Text('🕉️', style: TextStyle(fontSize: 26))),
                  ),
                )
              : Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: event.color.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                    border:
                        Border.all(color: event.color.withValues(alpha: 0.30)),
                  ),
                  child: Center(
                      child: Text(event.emoji,
                          style: const TextStyle(fontSize: 26))),
                ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(event.titleTe,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: _appTextPrimary(context),
                    )),
                const SizedBox(height: 2),
                Text(
                  _formatDate(event.date),
                  style: TextStyle(
                      fontSize: 11, color: _appTextSecondary(context)),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: isVeryClose
                  ? AppTheme.primary.withValues(alpha: 0.12)
                  : AppTheme.tagBg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: isVeryClose
                    ? AppTheme.primary.withValues(alpha: 0.30)
                    : AppTheme.tagBorder,
              ),
            ),
            child: Text(
              daysLeft == 0
                  ? _t('నేడు', 'Today')
                  : '$daysLeft ${_t('రోజులు', 'days')}',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: isVeryClose ? AppTheme.primary : _appTextSecondary(context),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Helpers ─────────────────────────────────────────────────────────────

  bool get _isTelugu =>
      LocalizationService().currentLocale.languageCode == 'te';
  String _t(String te, String en) => _isTelugu ? te : en;

  bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  String _formatDate(DateTime d) {
    final months = _isTelugu
        ? [
            'జన',
            'ఫిబ్ర',
            'మార్చి',
            'ఏప్రి',
            'మే',
            'జూన్',
            'జులై',
            'ఆగ',
            'సెప్ట',
            'అక్టో',
            'నవం',
            'డిసెం'
          ]
        : [
            'Jan',
            'Feb',
            'Mar',
            'Apr',
            'May',
            'Jun',
            'Jul',
            'Aug',
            'Sep',
            'Oct',
            'Nov',
            'Dec'
          ];
    return '${d.day} ${months[d.month - 1]} ${d.year}';
  }

  _TithiInfo _getTithi(DateTime date) {
    // Approximate lunar tithi from Julian date
    const double synodicMonth = 29.53058867;
    final jd = _julianDay(date);
    const double knownNewMoon = 2459215.5; // Jan 13 2021 new moon (JD)
    final daysSince = jd - knownNewMoon;
    final moonAge = daysSince % synodicMonth;
    final tithi = (moonAge / synodicMonth * 30).floor() + 1;

    final tithiNames = _isTelugu
        ? [
            'ప్రతిపద',
            'ద్వితీయ',
            'తృతీయ',
            'చతుర్థి',
            'పంచమి',
            'షష్ఠి',
            'సప్తమి',
            'అష్టమి',
            'నవమి',
            'దశమి',
            'ఏకాదశి',
            'ద్వాదశి',
            'త్రయోదశి',
            'చతుర్దశి',
            'పూర్ణిమ',
            'ప్రతిపద',
            'ద్వితీయ',
            'తృతీయ',
            'చతుర్థి',
            'పంచమి',
            'షష్ఠి',
            'సప్తమి',
            'అష్టమి',
            'నవమి',
            'దశమి',
            'ఏకాదశి',
            'ద్వాదశి',
            'త్రయోదశి',
            'చతుర్దశి',
            'అమావాస్య',
          ]
        : [
            'Pratipada',
            'Dwitiya',
            'Tritiya',
            'Chaturthi',
            'Panchami',
            'Shashti',
            'Saptami',
            'Ashtami',
            'Navami',
            'Dashami',
            'Ekadashi',
            'Dwadashi',
            'Trayodashi',
            'Chaturdashi',
            'Purnima',
            'Pratipada',
            'Dwitiya',
            'Tritiya',
            'Chaturthi',
            'Panchami',
            'Shashti',
            'Saptami',
            'Ashtami',
            'Navami',
            'Dashami',
            'Ekadashi',
            'Dwadashi',
            'Trayodashi',
            'Chaturdashi',
            'Amavasya',
          ];
    final idx = (tithi - 1).clamp(0, 29);
    final paksha = idx < 15
        ? _t('శుక్ల పక్షం', 'Shukla Paksha')
        : _t('కృష్ణ పక్షం', 'Krishna Paksha');
    return _TithiInfo(name: tithiNames[idx], paksha: paksha);
  }

  double _julianDay(DateTime date) {
    final y = date.year;
    final m = date.month;
    final d = date.day + date.hour / 24.0;
    final a = (14 - m) ~/ 12;
    final yr = y + 4800 - a;
    final mo = m + 12 * a - 3;
    return d +
        (153 * mo + 2) ~/ 5 +
        365 * yr +
        yr ~/ 4 -
        yr ~/ 100 +
        yr ~/ 400 -
        32045;
  }

  List<_SpiritualEvent> _getSpiritualEvents(DateTime now) {
    final year = now.year;
    final List<_SpiritualEvent> events = [];

    // ── Full moons, new moons, Maha Shivaratri & Ekadashi ───────────────────
    // Maha Shivaratri = day before Amavasya (Krishna Chaturdashi, 14th tithi)
    const double synodicMonth = 29.53058867;
    const double knownNewMoon = 2459215.5;
    for (int i = -2; i < 15; i++) {
      final nmJD = knownNewMoon + i * synodicMonth; // New moon (Amavasya)
      final fmJD =
          knownNewMoon + (i + 0.5) * synodicMonth; // Full moon (Pournami)
      final msJD = nmJD - 1; // Day before Amavasya = Maha Shivaratri

      final nmDate = _fromJulianDay(nmJD);
      final fmDate = _fromJulianDay(fmJD);
      final msDate = _fromJulianDay(msJD);

      if (fmDate.year == year || fmDate.year == year + 1) {
        events.add(_SpiritualEvent(
          date: fmDate,
          emoji: '🌕',
          titleTe: _t('పూర్ణిమ', 'Pournami'),
          color: AppTheme.gold,
          type: 'lunar',
        ));
      }
      if (msDate.year == year || msDate.year == year + 1) {
        events.add(_SpiritualEvent(
          date: msDate,
          emoji: '🕉️',
          titleTe: _t('మాస శివరాత్రి', 'Masa Shivaratri'),
          color: const Color(0xFF5C35B0),
          type: 'shivaratri',
        ));
      }
      if (nmDate.year == year || nmDate.year == year + 1) {
        events.add(_SpiritualEvent(
          date: nmDate,
          emoji: '🌑',
          titleTe: _t('అమావాస్య', 'Amavasya'),
          color: const Color(0xFF37474F),
          type: 'lunar',
        ));
      }
    }

    // ── Ekadashi (11th lunar day — every ~15 days) ────────────────────────
    for (int i = 0; i < 25; i++) {
      final ek1JD = knownNewMoon + i * synodicMonth + 10.5; // Shukla Ekadashi
      final ek2JD = knownNewMoon + i * synodicMonth + 25.5; // Krishna Ekadashi
      for (final jd in [ek1JD, ek2JD]) {
        final d = _fromJulianDay(jd);
        if (d.year == year) {
          events.add(_SpiritualEvent(
            date: d,
            emoji: '🌿',
            titleTe: _t('ఏకాదశి', 'Ekadashi'),
            color: const Color(0xFF2E7D32),
            type: 'ekadashi',
          ));
        }
      }
    }

    // ── Backend / admin-managed events (festivals, Gurudev birthday etc.) ────
    for (final e in _backendCalendarEvents) {
      try {
        final dateStr = e['date']?.toString() ?? '';
        if (dateStr.isEmpty) continue;
        final date = DateTime.parse(dateStr);
        events.add(_SpiritualEvent(
          date: date,
          emoji: e['emoji']?.toString() ?? '🕉️',
          titleTe: e['title']?.toString() ?? '',
          color: _parseColor(e['colorHex']?.toString()),
          type: e['type']?.toString() ?? 'festival',
        ));
      } catch (_) {}
    }

    // ── Fallback static festivals (used when backend is unreachable) ─────────
    if (_backendCalendarEvents.isEmpty) {
      final festivals = [
        _SpiritualEvent(
            date: DateTime(year, 1, 14),
            emoji: '🌾',
            titleTe: _t('మకర సంక్రాంతి', 'Makar Sankranti'),
            color: const Color(0xFF2E7D32),
            type: 'festival'),
        _SpiritualEvent(
            date: DateTime(year, 3, 30),
            emoji: '🌸',
            titleTe: _t('ఉగాది', 'Ugadi'),
            color: const Color(0xFF1565C0),
            type: 'festival'),
        _SpiritualEvent(
            date: DateTime(year, 7, 22),
            emoji: '🙏',
            titleTe: _t('గురుదేవ్ జయంతి', "Gurujdev's Birthday"),
            color: AppTheme.primary,
            type: 'gurudev'),
        _SpiritualEvent(
            date: DateTime(year, 8, 26),
            emoji: '🐘',
            titleTe: _t('వినాయక చవితి', 'Vinayaka Chavithi'),
            color: const Color(0xFF2E7D32),
            type: 'festival'),
        _SpiritualEvent(
            date: DateTime(year, 10, 20),
            emoji: '🪔',
            titleTe: _t('దీపావళి', 'Diwali'),
            color: AppTheme.gold,
            type: 'festival'),
      ];
      events.addAll(festivals);
    }

    return events;
  }

  /// Parse a hex color string like '#C4622D' into a Flutter Color.
  Color _parseColor(String? hex) {
    if (hex == null || hex.isEmpty) return AppTheme.primary;
    try {
      final clean = hex.replaceFirst('#', '');
      return Color(int.parse('FF$clean', radix: 16));
    } catch (_) {
      return AppTheme.primary;
    }
  }

  DateTime _fromJulianDay(double jd) {
    final z = jd.floor() + 1;
    final a = ((z - 1867216.25) / 36524.25).floor();
    final b = z + a - (a ~/ 4) + 1;
    final c = ((b - 122.1) / 365.25).floor();
    final d = (365.25 * c).floor();
    final e = ((b - d) / 30.6001).floor();
    final day = b - d - (30.6001 * e).floor();
    final month = e < 14 ? e - 1 : e - 13;
    final year = month > 2 ? c - 4716 : c - 4715;
    return DateTime(year, month, day);
  }

  Widget _buildRingtoneSettings() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      child: Semantics(
        label: context.tr('sivoham_ringtone'),
        button: true,
        child: GestureDetector(
          onTap: () => context.push('/settings/ringtone'),
          child: Container(
            // No fixed height — let content determine size
            constraints: const BoxConstraints(minHeight: 88),
            decoration: BoxDecoration(
              // Checkpoint 32 (Requirement 14.7): light-only pastel
              // tint — see the Daily Sadhana card's comment above for
              // the dark-fallback rationale.
              color: Theme.of(context).brightness == Brightness.dark
                  ? _surface(context)
                  : const Color(0xFFFFF8F0),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppTheme.tagBorder),
              boxShadow: [AppTheme.softShadow],
            ),
            child: Stack(
              clipBehavior: Clip.hardEdge,
              children: [
                Positioned(
                  right: -20,
                  top: -20,
                  child: Container(
                    width: 120,
                    height: 120,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppTheme.primary.withValues(alpha: 0.07),
                    ),
                  ),
                ),
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      const SizedBox(
                        width: 64,
                        height: 64,
                        child: Center(
                          child: AppIcon('home.ringtone', size: 64),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              context.tr('sivoham_ringtone'),
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                                color: _appTextPrimary(context),
                                height: 1.3,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 3),
                            Text(
                              context.tr('set_as_ringtone'),
                              style: TextStyle(
                                fontSize: 13,
                                color: _appTextSecondary(context),
                                height: 1.3,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 7),
                        decoration: BoxDecoration(
                          gradient: AppTheme.primaryGradient,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          context.tr('set_now'),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                          maxLines: 2,
                          textAlign: TextAlign.center,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildWallpaperSettings() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      child: Semantics(
        label: context.tr('wisdom_wallpaper'),
        button: true,
        child: GestureDetector(
          onTap: () => context.push('/settings/wallpaper'),
          child: Container(
            // No fixed height — let content determine size
            constraints: const BoxConstraints(minHeight: 88),
            decoration: BoxDecoration(
              // Checkpoint 32 (Requirement 14.7): light-only pastel
              // tint — see the Daily Sadhana card's comment above for
              // the dark-fallback rationale.
              color: Theme.of(context).brightness == Brightness.dark
                  ? _surface(context)
                  : AppTheme.tagBg,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppTheme.tagBorder),
              boxShadow: [AppTheme.softShadow],
            ),
            child: Stack(
              clipBehavior: Clip.hardEdge,
              children: [
                Positioned(
                  right: -20,
                  top: -20,
                  child: Container(
                    width: 120,
                    height: 120,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppTheme.gold.withValues(alpha: 0.10),
                    ),
                  ),
                ),
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      const SizedBox(
                        width: 64,
                        height: 64,
                        child: Center(
                          child: AppIcon('home.wallpaper', size: 64),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              context.tr('wisdom_wallpaper'),
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                                color: _appTextPrimary(context),
                                height: 1.3,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 3),
                            Text(
                              context.tr('set_daily_wallpaper'),
                              style: TextStyle(
                                fontSize: 13,
                                color: _appTextSecondary(context),
                                height: 1.3,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 7),
                        decoration: BoxDecoration(
                          gradient: AppTheme.goldGradient,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          context.tr('set_now'),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                          maxLines: 2,
                          textAlign: TextAlign.center,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDailyReminders() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      child: Semantics(
        label: context.tr('daily_reminders'),
        button: true,
        child: GestureDetector(
          onTap: () => context.push('/reminders'),
          child: Container(
            constraints: const BoxConstraints(minHeight: 88),
            decoration: BoxDecoration(
              // Checkpoint 32 (Requirement 14.7): light-only pastel
              // tint — see the Daily Sadhana card's comment above for
              // the dark-fallback rationale.
              color: Theme.of(context).brightness == Brightness.dark
                  ? _surface(context)
                  : AppTheme.tagBg,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppTheme.tagBorder),
              boxShadow: [AppTheme.softShadow],
            ),
            child: Stack(
              clipBehavior: Clip.hardEdge,
              children: [
                Positioned(
                  right: -20,
                  top: -20,
                  child: Container(
                    width: 120,
                    height: 120,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppTheme.primary.withValues(alpha: 0.07),
                    ),
                  ),
                ),
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      const SizedBox(
                        width: 64,
                        height: 64,
                        child: Center(
                          child: AppIcon('home.reminders', size: 64),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              context.tr('daily_reminders'),
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                                color: _appTextPrimary(context),
                                height: 1.3,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 3),
                            Text(
                              context.tr('enable_reminders_subtitle'),
                              style: TextStyle(
                                fontSize: 13,
                                color: _appTextSecondary(context),
                                height: 1.3,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 7),
                        decoration: BoxDecoration(
                          gradient: AppTheme.primaryGradient,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          context.tr('manage'),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                          maxLines: 2,
                          textAlign: TextAlign.center,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildYouTubePlaylists() {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(height: 24),
        YouTubePlaylistSection(
          config: PlaylistConfig(
            title: 'Energy and Aura',
            subtitle: 'Pictures of Pujya Gurudev',
            playlistId: 'PL5n5gvsTFZLyL154q7-4Bp51EnACr2Kcr',
            accentColor: Color(0xFFE65100),
            bgColor: Color(0xFFFFF3EE),
          ),
        ),
        SizedBox(height: 28),
        YouTubePlaylistSection(
          config: PlaylistConfig(
            title: 'Journeys of Transformation',
            subtitle: 'Stories of spiritual awakening',
            playlistId: 'PL5n5gvsTFZLxNeqKLWpTPYfdWBU84zKzE',
            accentColor: Color(0xFF6A1B9A),
            bgColor: Color(0xFFFAF4FF),
          ),
        ),
        SizedBox(height: 24),
      ],
    );
  }

  Widget _buildVisionMission() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Column(
        children: [
          _buildInfoCard(
            iconId: 'home.our-vision',
            title: context.tr('our_vision'),
            body: context.tr('vision_text'),
          ),
          const SizedBox(height: 16),
          _buildInfoCard(
            iconId: 'home.our-mission',
            title: context.tr('our_mission'),
            body: context.tr('mission_text'),
          ),
        ],
      ),
    );
  }

  /// Shared warm-themed card for Vision / Mission
  Widget _buildInfoCard({
    required AppIconId iconId,
    required String title,
    required String body,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: _surface(context),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.tagBorder, width: 1),
        boxShadow: [AppTheme.softShadow],
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: AppTheme.primary.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: Center(child: AppIcon(iconId, size: 60)),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // H3 role (`headlineSmall`, 18/w600) for the card
                    // heading — sourced from the typography scale
                    // (Requirement 7.4) instead of a duplicated literal.
                    Text(title,
                        style:
                            Theme.of(context).textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: AppTheme.primary,
                                )),
                    const SizedBox(height: 3),
                    Container(
                      height: 2,
                      width: 48,
                      decoration: BoxDecoration(
                        gradient: AppTheme.goldGradient,
                        borderRadius: BorderRadius.circular(1),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppTheme.tagBg,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              body,
              // Body role (`bodyMedium`, 14/normal) — sourced from the
              // typography scale (Requirement 7.4) instead of a
              // duplicated literal.
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    height: 1.7,
                    letterSpacing: 0.2,
                  ),
              textAlign: TextAlign.justify,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOurValues() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: _surface(context),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.tagBorder, width: 1),
        boxShadow: [AppTheme.softShadow],
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header row
          Row(
            children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: AppTheme.gold.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Padding(
                  padding: EdgeInsets.all(6),
                  child: Center(child: AppIcon('home.our-values', size: 60)),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // H3 role (`headlineSmall`, 18/w600) — sourced from
                    // the typography scale (Requirement 7.4), matching
                    // `_buildInfoCard`'s title style above.
                    Text(context.tr('our_values'),
                        style:
                            Theme.of(context).textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: AppTheme.primary,
                                )),
                    const SizedBox(height: 3),
                    Container(
                      height: 2,
                      width: 48,
                      decoration: BoxDecoration(
                        gradient: AppTheme.goldGradient,
                        borderRadius: BorderRadius.circular(1),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          // Values list
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppTheme.tagBg,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildValueItem(
                    context.tr('value_surrenderance'), Icons.favorite_border),
                const SizedBox(height: 12),
                _buildValueItem(
                    context.tr('value_practice'), Icons.self_improvement),
                const SizedBox(height: 12),
                _buildValueItem(
                    context.tr('value_service'), Icons.volunteer_activism),
                const SizedBox(height: 12),
                _buildValueItem(context.tr('value_gratitude'), Icons.spa),
                const SizedBox(height: 12),
                _buildValueItem(
                    context.tr('value_acceptance_forgiveness'), Icons.healing),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildValueItem(String title, IconData icon) {
    return Row(
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            gradient: AppTheme.primaryGradient,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: Colors.white, size: 18),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: _appTextPrimary(context),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMeditationMusic() {
    final firstMeditation = _firstMeditation;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Title with padding
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 20, 20, 16),
          // child: Text(
          //   context.tr('daily_meditation'),
          //   style: Theme.of(context).textTheme.headlineMedium?.copyWith(
          //         fontSize: 20,
          //         fontWeight: FontWeight.bold,
          //       ),
          // ),
        ),
        // Full width image
        Semantics(
          label: (firstMeditation != null &&
                  _audioService.currentSong != null &&
                  _audioService.currentSong!.id == firstMeditation.id &&
                  _audioService.isPlaying)
              ? 'Pause ${context.tr('guided_meditation')}'
              : 'Play ${context.tr('guided_meditation')}',
          button: true,
          child: GestureDetector(
            onTap: () async {
              if (firstMeditation != null) {
                final currentSong = _audioService.currentSong;
                final bool isCurrentlyPlaying;
                if (currentSong == null) {
                  isCurrentlyPlaying = false;
                } else {
                  isCurrentlyPlaying = currentSong.id == firstMeditation.id &&
                      _audioService.isPlaying;
                }

                if (!isCurrentlyPlaying) {
                  // Single-item playlist + native LoopMode.one: the
                  // expanded player's queue strip only renders for
                  // playlist.length > 1 (now_playing_screen.dart), and the
                  // native player (ExoPlayer/AVPlayer) loops this one track
                  // directly rather than auto-advancing through the full
                  // meditation list (see design.md §2.8/§4.1).
                  await _audioService.playWithLoop(
                    [firstMeditation],
                    0,
                    loopMode: LoopMode.one,
                  );
                }
                if (mounted) openNowPlaying(context);
              }
            },
            child: Stack(
              children: [
                // Full image — no cropping, card height adapts to image
                Image.asset(
                  'assets/images/sivoham chanting.png',
                  width: double.infinity,
                  fit: BoxFit.fitWidth,
                ),
                // Overlay: play button + title
                Positioned.fill(
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.65),
                        ],
                        stops: const [0.5, 1.0],
                      ),
                      border: () {
                        if (firstMeditation == null ||
                            _audioService.currentSong == null) return null;
                        final currentSong = _audioService.currentSong!;
                        final isPlaying =
                            currentSong.id == firstMeditation.id &&
                                _audioService.isPlaying;
                        return isPlaying
                            ? Border.all(color: AppTheme.primary, width: 3)
                            : null;
                      }(),
                    ),
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Container(
                            width: 56,
                            height: 56,
                            decoration: const BoxDecoration(
                              color: AppTheme.primary,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              () {
                                if (firstMeditation == null ||
                                    _audioService.currentSong == null)
                                  return Icons.play_arrow;
                                final currentSong = _audioService.currentSong!;
                                final isPlaying =
                                    currentSong.id == firstMeditation.id &&
                                        _audioService.isPlaying;
                                return isPlaying
                                    ? Icons.pause
                                    : Icons.play_arrow;
                              }(),
                              color: Colors.white,
                              size: 32,
                            ),
                          ),
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            // Task 30.1 (Requirement 12.1): wrapped in
                            // Flexible with a visible ellipsis — once the
                            // meditation duration badge below is present
                            // (`firstMeditation != null`), this title
                            // previously overflowed the Row at narrow phone
                            // widths (360–390lp) without any truncation
                            // indicator.
                            Flexible(
                              child: Text(
                                context.tr('guided_meditation'),
                                style: Theme.of(context)
                                    .textTheme
                                    .titleLarge
                                    ?.copyWith(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 20,
                                    ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (firstMeditation != null)
                              Text(
                                '${firstMeditation.durationSeconds ~/ 60}:${(firstMeditation.durationSeconds % 60).toString().padLeft(2, '0')}',
                                style: Theme.of(context)
                                    .textTheme
                                    .bodyLarge
                                    ?.copyWith(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w500,
                                    ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildRecentGatherings() {
    // Show loading state
    if (_isLoadingGatherings) {
      return const Padding(
        padding: EdgeInsets.all(20),
        child: Center(
          child: CircularProgressIndicator(color: AppTheme.saffron),
        ),
      );
    }

    // Don't show section if no gatherings
    if (_gatherings.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Text(
            context.tr('recent_gatherings'),
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
          ),
        ),
        const SizedBox(height: 16),
        SizedBox(
          height: 340,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: _gatherings.length,
            itemBuilder: (context, index) {
              final gathering = _gatherings[index];
              final title = gathering['title'] as String? ?? 'Untitled';
              final date = gathering['date'] as String? ?? '';
              final description = gathering['description'] as String? ?? '';
              final imageUrl = _sanitizeGatheringImage(
                  gathering['imageUrl'] as String? ?? '');
              final videoUrl = gathering['videoUrl'] as String? ?? '';
              final participants = gathering['participants'] as String?;

              return InkWell(
                onTap: () async {
                  if (videoUrl.isNotEmpty) {
                    try {
                      // Extract YouTube video ID from URL
                      String? videoId = _extractYouTubeVideoId(videoUrl);

                      if (videoId != null) {
                        // Play YouTube video in-app via go_router
                        context.push(
                          '/youtube-player',
                          extra: {'videoId': videoId, 'title': title},
                        );
                      } else {
                        // Fallback to external browser if video ID extraction fails
                        final uri = Uri.parse(videoUrl);
                        await launchUrl(uri,
                            mode: LaunchMode.externalApplication);
                      }
                    } catch (e) {
                      debugPrint('Error launching video: $e');
                    }
                  }
                },
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  width: 300,
                  margin: const EdgeInsets.only(right: 16),
                  decoration: BoxDecoration(
                    // Checkpoint 32 (Requirement 14.7): `colors.surface`
                    // is exactly `Colors.white` in the light palette —
                    // see the panchang mini-tile's comment above.
                    color: _surface(context),
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.08),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Stack(
                        children: [
                          ClipRRect(
                            borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(20)),
                            child: SizedBox(
                              height: 180,
                              width: 300,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  // Saffron gradient — always visible
                                  Container(
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.topLeft,
                                        end: Alignment.bottomRight,
                                        colors: [
                                          AppTheme.saffron
                                              .withValues(alpha: 0.85),
                                          AppTheme.gold.withValues(alpha: 0.6),
                                        ],
                                      ),
                                    ),
                                  ),
                                  // Try imageUrl first, then YouTube thumbnail
                                  if (imageUrl.isNotEmpty)
                                    Image.network(
                                      imageUrl,
                                      fit: BoxFit.cover,
                                      loadingBuilder: (_, child, prog) =>
                                          prog == null
                                              ? child
                                              : const SizedBox.shrink(),
                                      errorBuilder: (_, __, ___) {
                                        // Try YouTube thumbnail as secondary fallback
                                        final ytId =
                                            _extractYouTubeVideoId(videoUrl);
                                        if (ytId != null) {
                                          return Image.network(
                                            'https://i.ytimg.com/vi/$ytId/hqdefault.jpg',
                                            fit: BoxFit.cover,
                                            errorBuilder: (_, __, ___) =>
                                                const SizedBox.shrink(),
                                          );
                                        }
                                        return const SizedBox.shrink();
                                      },
                                    )
                                  else if (videoUrl.isNotEmpty) ...[
                                    // No imageUrl — use YouTube thumbnail directly
                                    Builder(builder: (ctx) {
                                      final ytId =
                                          _extractYouTubeVideoId(videoUrl);
                                      if (ytId == null)
                                        return const SizedBox.shrink();
                                      return Image.network(
                                        'https://i.ytimg.com/vi/$ytId/hqdefault.jpg',
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, __, ___) =>
                                            const SizedBox.shrink(),
                                      );
                                    }),
                                  ],
                                ],
                              ),
                            ),
                          ),
                          // Play button overlay
                          if (videoUrl.isNotEmpty)
                            Positioned.fill(
                              child: IgnorePointer(
                                child: Container(
                                  decoration: BoxDecoration(
                                    borderRadius: const BorderRadius.vertical(
                                        top: Radius.circular(20)),
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [
                                        Colors.transparent,
                                        Colors.black.withValues(alpha: 0.3),
                                      ],
                                    ),
                                  ),
                                  child: Center(
                                    child: Container(
                                      padding: const EdgeInsets.all(12),
                                      decoration: BoxDecoration(
                                        color: AppTheme.saffron
                                            .withValues(alpha: 0.9),
                                        shape: BoxShape.circle,
                                      ),
                                      child: const Icon(
                                        Icons.play_arrow,
                                        color: Colors.white,
                                        size: 32,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                style: Theme.of(context)
                                    .textTheme
                                    .titleMedium
                                    ?.copyWith(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 15,
                                    ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  const Icon(
                                    Icons.calendar_today,
                                    size: 14,
                                    color: AppTheme.primary,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      date,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodyMedium
                                          ?.copyWith(
                                            color: AppTheme.primary,
                                            fontWeight: FontWeight.w500,
                                            fontSize: 12,
                                          ),
                                    ),
                                  ),
                                ],
                              ),
                              if (participants != null &&
                                  participants.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Row(
                                  children: [
                                    Icon(
                                      Icons.people,
                                      size: 14,
                                      color: _appTextSecondary(context),
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        participants,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodyMedium
                                            ?.copyWith(
                                              color: _appTextSecondary(context),
                                              fontSize: 12,
                                            ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                              const SizedBox(height: 6),
                              Expanded(
                                child: Text(
                                  description,
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodyMedium
                                      ?.copyWith(
                                        color: _appTextSecondary(context),
                                        fontSize: 12,
                                        height: 1.3,
                                      ),
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 20),
      ],
    );
  }

  Widget _buildUpcomingPrograms() {
    if (_isLoadingEvents || _upcomingEvents.isEmpty) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
            child: Text(
              context.tr('upcoming_programs'),
              // H4 role (`headlineMedium`, 20/w600) — sourced from the
              // typography scale (Requirement 7.4) instead of a
              // duplicated literal.
              style: Theme.of(context)
                  .textTheme
                  .headlineMedium
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
          ),
          ..._upcomingEvents.map((event) => _buildEventCard(event)).toList(),
        ],
      ),
    );
  }

  Widget _buildEventCard(Map<String, dynamic> event) {
    final title = event['title'] as String? ?? 'Untitled Event';
    final rawDate = event['eventDate'] as String? ?? '';
    final location = event['location'] as String? ?? '';
    final imageUrl = event['imageUrl'] as String?;

    // Format ISO date to readable string
    final displayDate = _formatEventDate(rawDate);

    return Semantics(
      label: 'View $title event details',
      button: true,
      child: GestureDetector(
        onTap: () => context.go('/events'),
        child: Container(
          margin: const EdgeInsets.only(bottom: 16),
          decoration: BoxDecoration(
            color: _surface(context),
            borderRadius: BorderRadius.circular(16),
            boxShadow: [AppTheme.cardShadow],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // Image or placeholder
              ClipRRect(
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(16)),
                child: SizedBox(
                  width: double.infinity,
                  height: 160,
                  child: imageUrl != null && imageUrl.isNotEmpty
                      ? AppImage.network(
                          imageUrl,
                          width: double.infinity,
                          height: 160,
                          fit: BoxFit.cover,
                        )
                      : Container(
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              colors: [AppTheme.primary, AppTheme.lightSaffron],
                            ),
                          ),
                          child: const Center(
                            child: Icon(Icons.event_rounded,
                                size: 56, color: Colors.white),
                          ),
                        ),
                ),
              ),
              // Details
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: _appTextPrimary(context),
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (displayDate.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          const Icon(Icons.calendar_today_rounded,
                              size: 14, color: AppTheme.primary),
                          const SizedBox(width: 6),
                          Text(
                            displayDate,
                            style: const TextStyle(
                              fontSize: 13,
                              color: AppTheme.primary,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (location.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Icon(Icons.location_on_rounded,
                              size: 14, color: _appTextSecondary(context)),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              location,
                              style: TextStyle(
                                fontSize: 13,
                                color: _appTextSecondary(context),
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Converts ISO 8601 date string to a readable format like "22 Jul 2026"
  String _formatEventDate(String raw) {
    if (raw.isEmpty) return '';
    try {
      final dt = DateTime.parse(raw).toLocal();
      const months = [
        'Jan',
        'Feb',
        'Mar',
        'Apr',
        'May',
        'Jun',
        'Jul',
        'Aug',
        'Sep',
        'Oct',
        'Nov',
        'Dec'
      ];
      return '${dt.day} ${months[dt.month - 1]} ${dt.year}';
    } catch (_) {
      // If it's already a readable string just return it
      return raw;
    }
  }
} // end _HomePageState

/// Simple data holder for quick-action grid items.
class _QuickAction {
  final AppIconId iconId;
  final String label;
  final VoidCallback onTap;
  // Optional raster replacement for the vector `iconId` glyph (task:
  // guruji/kundalini/chakras/kalpataru PNGs). When set, `_buildQuickActionItem`
  // renders this PNG via `Image.asset` inside the same circle in place of
  // `AppIcon`; `iconId`/the IconMapping registry entry are kept (not
  // deleted) as the documented fallback identity for this slot.
  final String? imageAssetPath;
  const _QuickAction(
      {required this.iconId,
      required this.label,
      required this.onTap,
      this.imageAssetPath});
}

/// Self-contained widget that rotates through quotes every 3 seconds.
/// Isolates the Timer-driven setState to this widget only,
/// preventing the entire HomePage from rebuilding on each tick.
class _QuoteRotatorWidget extends StatefulWidget {
  final List<Map<String, dynamic>> quotes;

  const _QuoteRotatorWidget({required this.quotes});

  @override
  State<_QuoteRotatorWidget> createState() => _QuoteRotatorWidgetState();
}

class _QuoteRotatorWidgetState extends State<_QuoteRotatorWidget> {
  int _index = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _startTimer();
  }

  @override
  void didUpdateWidget(_QuoteRotatorWidget old) {
    super.didUpdateWidget(old);
    // Reset index if quotes list changed
    if (old.quotes != widget.quotes) {
      _index = 0;
    }
  }

  void _startTimer() {
    _timer?.cancel();
    if (widget.quotes.length > 1) {
      _timer = Timer.periodic(const Duration(seconds: 4), (_) {
        if (mounted && widget.quotes.isNotEmpty) {
          setState(() {
            _index = (_index + 1) % widget.quotes.length;
          });
        }
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.quotes.isEmpty) return const SizedBox.shrink();
    final quote =
        widget.quotes[_index % widget.quotes.length]['quote_text'] as String? ??
            '';
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 600),
      transitionBuilder: (child, anim) =>
          FadeTransition(opacity: anim, child: child),
      child: Text(
        key: ValueKey(_index),
        quote,
        style: TextStyle(
          fontSize: 13,
          height: 1.6,
          color: _appTextPrimary(context),
          fontWeight: FontWeight.w500,
          letterSpacing: 0.2,
          fontStyle: FontStyle.italic,
        ),
        textAlign: TextAlign.left,
        maxLines: 6,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

/// Spiritual calendar event data model
class _SpiritualEvent {
  final DateTime date;
  final String emoji;
  final String titleTe;
  final Color color;
  final String type;

  const _SpiritualEvent({
    required this.date,
    required this.emoji,
    required this.titleTe,
    required this.color,
    required this.type,
  });
}

/// Lunar tithi information
class _TithiInfo {
  final String name;
  final String paksha;
  const _TithiInfo({required this.name, required this.paksha});
}
