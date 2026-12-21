import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/services/localization_service.dart';
import '../../core/services/sks_cache_manager.dart';
import '../../core/constants/cdn_images.dart';
import '../../core/services/image_preloader_service.dart';
import '../../core/theme/design_tokens.dart';
import '../../core/theme/system_overlay.dart';
import '../../main.dart' show themeManager;

// ─────────────────────────────────────────────────────────────────────────────
// PATCH: inject new onboarding quote keys so they work even before a rebuild.
// rootBundle caches the asset JSON from build time; patchStrings() fills gaps.
// ─────────────────────────────────────────────────────────────────────────────
void _patchOnboardingStrings() {
  LocalizationService().patchStrings({
    'onb_slide1_quote':
        'Liberation is not reserved for the few. It is the birthright of every human being.',
    'onb_slide2_quote':
        'I am not here to prove that I am God. I am here to prove that you are God.',
    'onb_slide3_quote':
        'Kundalini is not a metaphor. It is a living force within you, waiting to be awakened.',
    'onb_slide7_quote':
        'I am not here to prove that I am God. I am here to prove that you are God.\n— Sri Jeeveswara Yogi Gurudev',
    // Updated bodies (in case old bundled JSON is still active)
    'onb_slide1_body':
        'A non-profit spiritual organisation founded by Parama Pujya Sri Jeeveswara Yogi Gurudev — dedicated to guiding every soul on the path to Moksha.\n\nSalvation is the birthright of every human being. Freely given, open to all, with no barriers or prerequisites.',
    'onb_slide2_body':
        'Born with an awakened Kundalini, Gurudev entered Samadhi at age 8. At 13, he set out alone to Srisailam — where Lord Shiva himself appeared as his Guru and bestowed Mantra Deeksha.\n\nAfter 24+ years of unbroken Sadhana and attaining Enlightenment, he left a flourishing career to devote his entire life to humanity.',
    'onb_slide3_body':
        'Kundalini is the primordial cosmic energy lying coiled at the base of the spine — the very source of creation, resting within every human being.\n\nWhen awakened through Sadhana, it rises through the seven chakras, dissolving all blocks, and leads the seeker to Samadhi — union with the Divine.',
    'onb_slide7_title': 'Your Journey Begins Now',
    'onb_slide7_body':
        'You are not alone on this path. A global family of seekers walks alongside you, held in Gurudev\'s boundless grace.\n\nEvery step in Sadhana brings you closer to the light that has always lived within you.\n\n🙏 Jai Gurudev 🙏',
  });
}

// ── Colors ────────────────────────────────────────────────────────────────────
//
// This screen used to carry its own six-constant palette (_kGold,
// _kGoldLight, _kSaffron, _kTextDark, _kTextMid, _kCardBg) and read no
// theme at all, so every slide stayed cream-on-warm-brown on a dark
// canvas. Each of those roles now comes from `AppColorTokens`:
//
//   _kCardBg  -> colors.background        (the wave panel and the photo's
//                                         bottom blend into it)
//   _kTextDark-> colors.onBackground      (slide titles, quote body)
//   _kTextMid -> colors.onSurfaceMuted    (slide bodies)
//   _kGold    -> colors.secondary         (dots, tints, borders, glow)
//               colors.secondaryText      (the tag label, the quote glyph)
//   _kSaffron -> colors.primary           (the back glyph)
//               colors.accentGradientStops (the final CTA's fill)
//
// The two things that stay fixed are documented where they occur: each
// slide's `overlayColor` (a backdrop BEHIND a photograph, so it is media,
// not theme) and the ink on the gold "Next" pill — `secondary` is gold in
// BOTH palettes, so the only legible foreground on it is fixed too, the
// same bound-pair rule the parchment and media plates follow.

const String _kOnboardingDoneKey = 'onboarding_completed_v1';

Future<bool> hasCompletedOnboarding() async {
  final prefs = await SharedPreferences.getInstance();
  return prefs.getBool(_kOnboardingDoneKey) ?? false;
}

Future<void> markOnboardingDone() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setBool(_kOnboardingDoneKey, true);
}

// ── Slide model ───────────────────────────────────────────────────────────────

class _SlideData {
  final String imageUrl; // CDN or asset path
  final String accentEmoji; // small decorative emoji
  final String tagKey;
  final String titleKey;
  final String bodyKey;
  final String guruQuoteKey; // optional inline gurudev quote
  final List<_Bullet> bullets;
  final Color overlayColor; // tint for the gradient overlay
  final bool imageOnBottom; // image anchors to bottom (portrait shots)

  const _SlideData({
    required this.imageUrl,
    required this.accentEmoji,
    required this.tagKey,
    required this.titleKey,
    required this.bodyKey,
    this.guruQuoteKey = '',
    this.bullets = const [],
    // token-exempt: media backdrop behind a photograph
    this.overlayColor = const Color(0xFF1A0A00),
    this.imageOnBottom = false,
  });
}

class _Bullet {
  final String emoji;
  final String textKey;
  const _Bullet(this.emoji, this.textKey);
}

// ── Slide definitions (7 slides) ─────────────────────────────────────────────

final _slides = <_SlideData>[
  // 1 · Welcome — full Guruji portrait
  _SlideData(
    imageUrl: CdnImages.onboardingImage1,
    accentEmoji: '🕉️',
    tagKey: 'onb_tag_welcome',
    titleKey: 'onb_slide1_title',
    bodyKey: 'onb_slide1_body',
    guruQuoteKey: 'onb_slide1_quote',
    // token-exempt: media backdrop behind a photograph
    overlayColor: const Color(0xFF1A0500),
    imageOnBottom: true,
    bullets: const [
      _Bullet('🌍', 'onb_f1_a'),
      _Bullet('🆓', 'onb_f1_b'),
      _Bullet('🤲', 'onb_f1_c'),
    ],
  ),

  // 2 · Gurudev — divine encounter image
  _SlideData(
    imageUrl: CdnImages.onboardingImage2,
    accentEmoji: '🙏',
    tagKey: 'onb_tag_gurudev',
    titleKey: 'onb_slide2_title',
    bodyKey: 'onb_slide2_body',
    guruQuoteKey: 'onb_slide2_quote',
    // token-exempt: media backdrop behind a photograph
    overlayColor: const Color(0xFF0A1020),
    bullets: const [
      _Bullet('⚡', 'onb_f2_a'),
      _Bullet('🏔️', 'onb_f2_b'),
      _Bullet('✨', 'onb_f2_c'),
    ],
  ),

  // 3 · Kundalini — kundalini/chakra energy image
  _SlideData(
    imageUrl: CdnImages.onboardingImage3,
    accentEmoji: '🌀',
    tagKey: 'onb_tag_kundalini',
    titleKey: 'onb_slide3_title',
    bodyKey: 'onb_slide3_body',
    guruQuoteKey: 'onb_slide3_quote',
    // token-exempt: media backdrop behind a photograph
    overlayColor: const Color(0xFF0A0020),
    bullets: const [
      _Bullet('🔥', 'onb_f3_a'),
      _Bullet('🌸', 'onb_f3_b'),
      _Bullet('☀️', 'onb_f3_c'),
    ],
  ),

  // 4 · Classes — meditation/guruji teaching image
  _SlideData(
    imageUrl: CdnImages.onboardingImage4,
    accentEmoji: '📚',
    tagKey: 'onb_tag_learn',
    titleKey: 'onb_slide4_title',
    bodyKey: 'onb_slide4_body',
    // token-exempt: media backdrop behind a photograph
    overlayColor: const Color(0xFF001010),
    imageOnBottom: true,
    bullets: const [
      _Bullet('1️⃣', 'onb_f4_a'),
      _Bullet('🎥', 'onb_f4_b'),
      _Bullet('🔓', 'onb_f4_c'),
    ],
  ),

  // 5 · Meditation timer — serene meditation image
  _SlideData(
    imageUrl: CdnImages.onboardingImage5,
    accentEmoji: '🧘',
    tagKey: 'onb_tag_meditate',
    titleKey: 'onb_slide5_title',
    bodyKey: 'onb_slide5_body',
    // token-exempt: media backdrop behind a photograph
    overlayColor: const Color(0xFF001020),
    bullets: const [
      _Bullet('⏱️', 'onb_f5_a'),
      _Bullet('🔔', 'onb_f5_b'),
      _Bullet('📊', 'onb_f5_c'),
    ],
  ),

  // 6 · Bhajans — guruji smile / devotional image
  _SlideData(
    imageUrl: CdnImages.onboardingImage6,
    accentEmoji: '🎵',
    tagKey: 'onb_tag_bhajans',
    titleKey: 'onb_slide6_title',
    bodyKey: 'onb_slide6_body',
    // token-exempt: media backdrop behind a photograph
    overlayColor: const Color(0xFF200010),
    imageOnBottom: true,
    bullets: const [
      _Bullet('🎶', 'onb_f6_a'),
      _Bullet('📿', 'onb_f6_b'),
      _Bullet('🖼️', 'onb_f6_c'),
    ],
  ),

  // 7 · Begin — guruji30 contemplative
  _SlideData(
    imageUrl: CdnImages.onboardingImage7,
    accentEmoji: '🌟',
    tagKey: 'onb_tag_begin',
    titleKey: 'onb_slide7_title',
    bodyKey: 'onb_slide7_body',
    guruQuoteKey: 'onb_slide7_quote',
    // token-exempt: media backdrop behind a photograph
    overlayColor: const Color(0xFF1A0500),
    imageOnBottom: true,
  ),
];

// ── Main screen ───────────────────────────────────────────────────────────────

class OnboardingScreen extends StatefulWidget {
  final String destination;
  const OnboardingScreen({super.key, this.destination = '/'});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen>
    with TickerProviderStateMixin {
  final _pageCtrl = PageController();
  int _page = 0;

  // Per-page entrance animation
  late AnimationController _entryCtrl;
  late Animation<double> _entryFade;
  late Animation<Offset> _entrySlide;

  // Glow pulse for CTA
  late AnimationController _glowCtrl;
  late Animation<double> _glowAnim;

  @override
  void initState() {
    super.initState();

    // Inject new translation keys immediately (before first build)
    _patchOnboardingStrings();

    // Preload all 7 slide images up front (direct feature request:
    // previously each slide's `CachedNetworkImage` only started
    // downloading when `PageView.builder` actually built that page —
    // i.e. the first time the user swiped to it — so slides beyond the
    // first visibly showed their emoji placeholder until the network
    // fetch finished. Precaching them all now, before the first slide
    // even renders, means every slide's image is already in
    // `SksCacheManager`'s cache (the same cache `CachedNetworkImage`
    // reads from in `_SlideImage`) by the time the user swipes to it.
    // Fire-and-forget: this must never block or delay showing the first
    // slide, and a failed image here still falls back to the same emoji
    // placeholder `_SlideImage` already handles.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ImagePreloaderService().preloadImages(context, [
          for (final slide in _slides) slide.imageUrl,
        ]);
      }
    });

    // Full-bleed media: the first 44% of the screen is a photograph, so
    // this screen is one of the two documented exceptions allowed to apply
    // an overlay style of its own (design.md > "System chrome"). It may
    // not BUILD one — `overlayStyleFor` is the single producer — and it
    // must put the themed style back when it leaves, which `dispose()`
    // does by asking `themeManager` for the style that applies AT THAT
    // MOMENT. Reading the top-level `themeManager` costs no BuildContext,
    // so `dispose()` can do that after the element is unmounted.
    SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.light);

    _entryCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 600));
    _entryFade = CurvedAnimation(parent: _entryCtrl, curve: Curves.easeOut);
    _entrySlide = Tween<Offset>(begin: const Offset(0, 0.08), end: Offset.zero)
        .animate(
            CurvedAnimation(parent: _entryCtrl, curve: Curves.easeOutCubic));
    _entryCtrl.forward();

    _glowCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 1800))
      ..repeat(reverse: true);
    _glowAnim = Tween<double>(begin: 0.55, end: 1.0)
        .animate(CurvedAnimation(parent: _glowCtrl, curve: Curves.easeInOut));
  }

  @override
  void dispose() {
    // Never read Theme.of(context) while unmounting — `themeManager` is a
    // top-level object, so this needs no BuildContext. Computed here rather
    // than captured in `initState`: under a `system` preference the OS theme
    // can flip while onboarding is on screen, and a captured value would put
    // the PRE-flip chrome back.
    SystemChrome.setSystemUIOverlayStyle(
        overlayStyleFor(themeManager.resolvedBrightness));
    _pageCtrl.dispose();
    _entryCtrl.dispose();
    _glowCtrl.dispose();
    super.dispose();
  }

  Future<void> _finish() async {
    await markOnboardingDone();
    if (mounted) context.go(widget.destination);
  }

  void _next() {
    if (_page < _slides.length - 1) {
      _pageCtrl.nextPage(
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeInOutCubic,
      );
    } else {
      _finish();
    }
  }

  void _back() {
    if (_page > 0) {
      _pageCtrl.previousPage(
        duration: const Duration(milliseconds: 380),
        curve: Curves.easeInOutCubic,
      );
    }
  }

  void _onPageChanged(int i) {
    setState(() => _page = i);
    _entryCtrl
      ..reset()
      ..forward();
  }

  @override
  Widget build(BuildContext context) {
    final isLast = _page == _slides.length - 1;
    final size = MediaQuery.of(context).size;
    // Image zone = top 44% of screen; card zone = remaining below the wave
    final imageHeight = size.height * 0.44;

    return Scaffold(
      backgroundColor: DesignTokens.of(context).colors.background,
      body: Stack(
        children: [
          // ── TOP: image zone (fixed height, image only) ──────────────
          Positioned(
            top: 0, left: 0, right: 0,
            height: imageHeight + 32, // +32 so image bleeds behind the wave
            child: PageView.builder(
              controller: _pageCtrl,
              itemCount: _slides.length,
              onPageChanged: _onPageChanged,
              itemBuilder: (_, i) => _SlideImage(slide: _slides[i]),
            ),
          ),

          // ── Safe-area top bar (over image) ──────────────────────────
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(child: _buildTopBar(context)),
          ),

          // ── BOTTOM: cream card panel with wave top edge ─────────────
          Positioned(
            top:
                imageHeight - 24, // slightly overlaps image to create wave join
            left: 0, right: 0, bottom: 0,
            child: _WavePanel(
              child: Column(
                children: [
                  // Animated content
                  Expanded(
                    child: FadeTransition(
                      opacity: _entryFade,
                      child: SlideTransition(
                        position: _entrySlide,
                        child: _SlideContent(
                          slide: _slides[_page],
                          animCtrl: _entryCtrl,
                        ),
                      ),
                    ),
                  ),
                  // Dots + nav
                  _buildBottomControls(context, isLast),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopBar(BuildContext context) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      child: Row(
        children: [
          // Step pill — semi-transparent on top of image
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(
              // A scrim pill over the photograph: the scrim and its
              // near-white foreground are the same in both palettes
              // because what they have to beat is the image.
              color: colors.scrim.withValues(alpha: 0.30),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                  color: colors.onInverseSurface.withValues(alpha: 0.30),
                  width: 1),
            ),
            child: Text(
              '${_page + 1} / ${_slides.length}',
              style: TextStyle(
                color: colors.onInverseSurface,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.2,
              ),
            ),
          ),
          const Spacer(),
          Semantics(
            label: context.tr('skip'),
            button: true,
            child: GestureDetector(
              onTap: _finish,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                decoration: BoxDecoration(
                  color: colors.scrim.withValues(alpha: 0.28),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                      color: colors.onInverseSurface.withValues(alpha: 0.25),
                      width: 1),
                ),
                child: Text(
                  context.tr('skip'),
                  style: TextStyle(
                      color: colors.onInverseSurface,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.3),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomControls(BuildContext context, bool isLast) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Dot indicators
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(_slides.length, (i) {
              final active = i == _page;
              return AnimatedContainer(
                duration: const Duration(milliseconds: 320),
                curve: Curves.easeInOut,
                margin: const EdgeInsets.symmetric(horizontal: 3.5),
                width: active ? 24 : 6,
                height: 6,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(3),
                  color: active
                      ? colors.secondary
                      : colors.secondary.withValues(alpha: 0.22),
                ),
              );
            }),
          ),

          const SizedBox(height: 14),

          // Nav row
          Row(
            children: [
              // Back button
              AnimatedOpacity(
                opacity: _page > 0 ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 200),
                child: Semantics(
                  label: context.tr('back'),
                  button: true,
                  enabled: _page > 0,
                  child: GestureDetector(
                    onTap: _page > 0 ? _back : null,
                    child: Container(
                      width: 50,
                      height: 50,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: colors.secondary.withValues(alpha: 0.10),
                        border: Border.all(
                            color: colors.secondary.withValues(alpha: 0.35),
                            width: 1.5),
                      ),
                      child: Icon(Icons.arrow_back_ios_rounded,
                          color: colors.primary, size: 18),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 14),

              // Next / Begin
              Expanded(
                child: AnimatedBuilder(
                  animation: _glowAnim,
                  builder: (_, __) => Semantics(
                    label: isLast
                        ? context.tr('onb_get_started')
                        : context.tr('next'),
                    button: true,
                    child: GestureDetector(
                      onTap: _next,
                      child: Container(
                        height: 52,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          gradient: LinearGradient(
                            colors: isLast
                                ? colors.accentGradientStops
                                : [
                                    colors.secondary,
                                    colors.secondary.withValues(alpha: 0.88),
                                  ],
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: (isLast
                                      ? colors.primary
                                      : colors.secondary)
                                  .withValues(
                                  alpha:
                                      isLast ? _glowAnim.value * 0.50 : 0.32),
                              blurRadius: isLast ? 26 : 14,
                              spreadRadius: isLast ? 2 : 0,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Center(
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Flexible(
                                child: Text(
                                  isLast
                                      ? context.tr('onb_get_started')
                                      : context.tr('next'),
                                  style: TextStyle(
                                    color: isLast
                                        ? colors.onAccent
                                        // token-exempt: fixed ink on the gold pill
                                        : const Color(0xFF2C1810),
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.4,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Icon(
                                isLast
                                    ? Icons.auto_awesome_rounded
                                    : Icons.arrow_forward_rounded,
                                color: isLast
                                    ? colors.onAccent
                                    // token-exempt: fixed ink on the gold pill
                                    : const Color(0xFF2C1810),
                                size: 18,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ── Wave-top cream panel ──────────────────────────────────────────────────────
// Clips the top edge with a smooth upward curve so the image peeks above it.

class _WavePanel extends StatelessWidget {
  final Widget child;
  const _WavePanel({required this.child});

  @override
  Widget build(BuildContext context) {
    return ClipPath(
      clipper: _WaveClipper(),
      child: Container(
        color: DesignTokens.of(context).colors.background,
        child: child,
      ),
    );
  }
}

class _WaveClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size size) {
    final path = Path();
    // Start from top-left
    path.moveTo(0, 32);
    // Cubic bezier curve for smooth wave at top
    path.cubicTo(
      size.width * 0.25,
      0,
      size.width * 0.75,
      0,
      size.width,
      32,
    );
    path.lineTo(size.width, size.height);
    path.lineTo(0, size.height);
    path.close();
    return path;
  }

  @override
  bool shouldReclip(_WaveClipper old) => false;
}

// ── Top image zone (image only, no overlay) ───────────────────────────────────

class _SlideImage extends StatelessWidget {
  final _SlideData slide;
  const _SlideImage({required this.slide});

  @override
  Widget build(BuildContext context) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Stack(
      fit: StackFit.expand,
      children: [
        // Background colour while loading
        Container(color: slide.overlayColor),

        // Photo
        CachedNetworkImage(
          imageUrl: slide.imageUrl,
          fit: BoxFit.cover,
          cacheManager: SksCacheManager(),
          alignment:
              slide.imageOnBottom ? Alignment.bottomCenter : Alignment.center,
          fadeInDuration: const Duration(milliseconds: 400),
          placeholder: (_, __) => Center(
            child:
                Text(slide.accentEmoji, style: const TextStyle(fontSize: 72)),
          ),
          errorWidget: (_, __, ___) => Center(
            child:
                Text(slide.accentEmoji, style: const TextStyle(fontSize: 72)),
          ),
        ),

        // Thin bottom gradient so image blends into the cream card smoothly
        Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          height: 80,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  colors.background.withValues(alpha: 0),
                  colors.background.withValues(alpha: 0.85),
                ],
              ),
            ),
          ),
        ),

        // Subtle radial gold glow at top-center (brand accent)
        Positioned(
          top: -30,
          left: 0,
          right: 0,
          child: Center(
            child: Container(
              width: 220,
              height: 220,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(colors: [
                  colors.secondary.withValues(alpha: 0.14),
                  colors.secondary.withValues(alpha: 0),
                ]),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ── Slide content — staggered entry animations ────────────────────────────────

class _SlideContent extends StatefulWidget {
  final _SlideData slide;
  final AnimationController animCtrl;

  const _SlideContent({required this.slide, required this.animCtrl});

  @override
  State<_SlideContent> createState() => _SlideContentState();
}

class _SlideContentState extends State<_SlideContent> {
  // Each logical group enters with a small stagger offset
  late Animation<double> _tagFade;
  late Animation<Offset> _tagSlide;
  late Animation<double> _titleFade;
  late Animation<Offset> _titleSlide;
  late Animation<double> _bodyFade;
  late Animation<Offset> _bodySlide;
  late Animation<double> _bulletFade;
  late Animation<double> _quoteFade;

  @override
  void initState() {
    super.initState();
    final c = widget.animCtrl;

    _tagFade = _fadeIn(c, 0.00, 0.45);
    _tagSlide = _slideIn(c, 0.00, 0.45);
    _titleFade = _fadeIn(c, 0.12, 0.55);
    _titleSlide = _slideIn(c, 0.12, 0.55);
    _bodyFade = _fadeIn(c, 0.25, 0.70);
    _bodySlide = _slideIn(c, 0.25, 0.70);
    _bulletFade = _fadeIn(c, 0.40, 0.85);
    _quoteFade = _fadeIn(c, 0.55, 1.00);
  }

  Animation<double> _fadeIn(AnimationController c, double begin, double end) =>
      Tween<double>(begin: 0, end: 1).animate(CurvedAnimation(
          parent: c, curve: Interval(begin, end, curve: Curves.easeOut)));

  Animation<Offset> _slideIn(AnimationController c, double begin, double end) =>
      Tween<Offset>(begin: const Offset(0, 0.12), end: Offset.zero).animate(
          CurvedAnimation(
              parent: c,
              curve: Interval(begin, end, curve: Curves.easeOutCubic)));

  @override
  Widget build(BuildContext context) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    final slide = widget.slide;
    final title = context.tr(slide.titleKey);
    final body = context.tr(slide.bodyKey);
    final hasQuote = slide.guruQuoteKey.isNotEmpty;
    final quote = hasQuote ? context.tr(slide.guruQuoteKey) : '';
    final hasBullets = slide.bullets.isNotEmpty;

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Tag pill ──────────────────────────────────────────────
          FadeTransition(
            opacity: _tagFade,
            child: SlideTransition(
              position: _tagSlide,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(
                  color: colors.secondary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                      color: colors.secondary.withValues(alpha: 0.35),
                      width: 1),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(slide.accentEmoji,
                        style: const TextStyle(fontSize: 13)),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        context.tr(slide.tagKey).toUpperCase(),
                        style: TextStyle(
                          color: colors.secondaryText,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.6,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          const SizedBox(height: 12),

          // ── Title ────────────────────────────────────────────────
          FadeTransition(
            opacity: _titleFade,
            child: SlideTransition(
              position: _titleSlide,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: colors.onBackground,
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      height: 1.2,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 8),
                  // Gold accent line
                  Container(
                    width: 44,
                    height: 2.5,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(colors: [
                        colors.secondary,
                        colors.secondary.withValues(alpha: 0.88),
                      ]),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 14),

          // ── Body text ────────────────────────────────────────────
          FadeTransition(
            opacity: _bodyFade,
            child: SlideTransition(
              position: _bodySlide,
              child: Text(
                body,
                style: TextStyle(
                  color: colors.onSurfaceMuted,
                  fontSize: 14,
                  height: 1.75,
                  letterSpacing: 0.1,
                ),
              ),
            ),
          ),

          // ── Bullets ──────────────────────────────────────────────
          if (hasBullets) ...[
            const SizedBox(height: 16),
            FadeTransition(
              opacity: _bulletFade,
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: colors.secondary.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                      color: colors.secondary.withValues(alpha: 0.18),
                      width: 1),
                ),
                child: Column(
                  children: slide.bullets.map((b) => _BulletRow(b)).toList(),
                ),
              ),
            ),
          ],

          // ── Gurudev quote ────────────────────────────────────────
          if (hasQuote && quote.isNotEmpty && quote != slide.guruQuoteKey) ...[
            const SizedBox(height: 16),
            FadeTransition(
              opacity: _quoteFade,
              child: Container(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      colors.secondary.withValues(alpha: 0.10),
                      colors.primary.withValues(alpha: 0.06),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                      color: colors.secondary.withValues(alpha: 0.30),
                      width: 1),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '\u201C',
                      style: TextStyle(
                        fontSize: 34,
                        height: 0.85,
                        // Full alpha: at 0.65 this glyph measured under
                        // 3:1 against the panel it sits on.
                        color: colors.secondaryText,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        quote,
                        style: TextStyle(
                          color: colors.onBackground,
                          fontSize: 13.5,
                          fontStyle: FontStyle.italic,
                          height: 1.62,
                          letterSpacing: 0.1,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],

          const SizedBox(height: 12),
        ],
      ),
    );
  }
}

// ── Bullet row ────────────────────────────────────────────────────────────────

class _BulletRow extends StatelessWidget {
  final _Bullet bullet;
  const _BulletRow(this.bullet);

  @override
  Widget build(BuildContext context) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  colors.secondary.withValues(alpha: 0.18),
                  colors.primary.withValues(alpha: 0.10),
                ],
              ),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                  color: colors.secondary.withValues(alpha: 0.25), width: 1),
            ),
            child: Center(
              child: Text(bullet.emoji, style: const TextStyle(fontSize: 18)),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                context.tr(bullet.textKey),
                style: TextStyle(
                  color: colors.onBackground,
                  fontSize: 13.5,
                  height: 1.45,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
