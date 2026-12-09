import 'dart:async';

import 'package:flutter/material.dart';

import '../services/localization_service.dart';
import '../theme/design_tokens.dart';

/// The single shared [ImageProvider] for the Guruji logo used by the launch
/// screen.
///
/// It has to be ONE shared instance, and it deliberately does NOT depend on
/// `devicePixelRatio`: [precacheSksLogo] runs before `runApp()` (where there
/// is no `BuildContext`, so no `createLocalImageConfiguration`) and
/// `SplashScreen` resolves the same object from a widget afterwards. Both must
/// land on the SAME `imageCache` key, or the pre-`runApp` decode is wasted and
/// the first Flutter frame paints an empty box where the native splash's logo
/// was.
///
/// 450x450 is the asset's native `@3x`/xxhdpi size, so it stays sharp up to a
/// 3x DPR while decoding the 600x600 source down (~44% less RGBA memory).
const ImageProvider kSksLogoImage = ResizeImage(
  AssetImage('assets/images/Guruji_logo.JPG'),
  width: 450,
  height: 450,
);

/// Decodes [kSksLogoImage] into the `imageCache` without a [BuildContext].
///
/// `precacheImage()` needs a context, which does not exist before `runApp()`,
/// so this resolves the provider directly and waits for the first frame (or an
/// error) through an [ImageStreamListener]. Bounded at 150ms and the timeout is
/// swallowed: a slow decode must never hold the launch, and the decode keeps
/// running in the background either way.
///
/// Measured caveat: that 150ms is not a hard ceiling. On `emulator-5554` the
/// asset read itself stalls for up to ~900ms in early startup, and the same
/// stall delays this timeout's `Timer`, so the call was observed returning at
/// 800-1030ms. Once the bytes are in hand the manifest lookup + resize +
/// decode cost 0-2ms.
///
/// Call it AFTER `AssetCacheService.configureCacheLimits()`, which must precede
/// any decode.
Future<void> precacheSksLogo() async {
  final Completer<void> completer = Completer<void>();
  final ImageStream stream = kSksLogoImage.resolve(ImageConfiguration.empty);
  void settle() {
    if (!completer.isCompleted) completer.complete();
  }

  final ImageStreamListener listener = ImageStreamListener(
    (ImageInfo image, bool synchronousCall) => settle(),
    onError: (Object error, StackTrace? stackTrace) => settle(),
  );
  stream.addListener(listener);
  try {
    await completer.future.timeout(const Duration(milliseconds: 150));
  } catch (_) {
    // Timed out — the decode continues on its own; the widget's own
    // ImageStream listener picks it up when it lands.
  } finally {
    stream.removeListener(listener);
  }
}

/// The word shown under the launch logo — 'Sivoham' in English, 'శివోహం' in
/// Telugu.
///
/// The loader can render before `LocalizationService` is ready (its
/// `initialize()` is bounded at 1s in `main()` and retried from
/// `_SpiritualAppState.initState`), and `translate()` returns the KEY itself on
/// a miss, so every not-ready/miss/empty case falls back to the literal
/// `'Sivoham'`. It must never render a raw key or an empty string.
String sksBrandWord() {
  const String key = 'splash_loading_brand';
  const String fallback = 'Sivoham';
  final LocalizationService localization = LocalizationService();
  if (!localization.isInitialized) return fallback;
  final String word = localization.translate(key);
  if (word.isEmpty || word == key) return fallback;
  return word;
}

/// Three dots pulsing in sequence on one repeating controller — the animated
/// part of the launch screen, so the user can see the app is working instead of
/// staring at a motionless logo.
class SivohamLoadingIndicator extends StatefulWidget {
  const SivohamLoadingIndicator({
    super.key,
    this.dotSize = 10,
    this.color,
  });

  /// Diameter of each dot at full pulse, in logical pixels.
  final double dotSize;

  /// Overrides the dot colour; defaults to
  /// `DesignTokens.of(context).colors.primary`.
  final Color? color;

  @override
  State<SivohamLoadingIndicator> createState() =>
      _SivohamLoadingIndicatorState();
}

class _SivohamLoadingIndicatorState extends State<SivohamLoadingIndicator>
    with SingleTickerProviderStateMixin {
  static const int _dotCount = 3;

  /// How far into the cycle each dot starts, as a fraction of it.
  static const double _stagger = 0.2;

  /// How long one dot's pulse lasts, as a fraction of the cycle.
  static const double _pulseWindow = 0.4;

  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    // Same pattern SKSLoader above uses: one repeating controller driving an
    // AnimatedBuilder, no per-dot controllers.
    _controller = AnimationController(
      duration: const Duration(milliseconds: 1200),
      vsync: this,
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// Triangular 0 -> 1 -> 0 pulse for the dot at [index].
  double _pulse(int index) {
    final double t = (_controller.value - index * _stagger) / _pulseWindow;
    if (t < 0 || t > 1) return 0;
    return 1 - (2 * t - 1).abs();
  }

  @override
  Widget build(BuildContext context) {
    final Color color = widget.color ?? DesignTokens.of(context).colors.primary;
    final double gap = DesignTokens.of(context).spacing[0];
    return AnimatedBuilder(
      animation: _controller,
      builder: (BuildContext context, Widget? child) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: List<Widget>.generate(_dotCount, (int index) {
            final double pulse = _pulse(index);
            return Padding(
              padding: EdgeInsets.symmetric(horizontal: gap / 2),
              child: Opacity(
                opacity: 0.35 + 0.65 * pulse,
                child: Container(
                  width: widget.dotSize * (0.6 + 0.4 * pulse),
                  height: widget.dotSize * (0.6 + 0.4 * pulse),
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            );
          }),
        );
      },
    );
  }
}

/// The launch screen's loader block: the animated indicator with the word
/// 'Sivoham' under it.
///
/// [done] swaps the indicator for a check mark, preserving what
/// `splash_screen.dart`'s `_isLoading` flag used to show.
class SivohamBrandLoader extends StatelessWidget {
  const SivohamBrandLoader({super.key, this.done = false});

  /// When true the indicator is replaced by `Icons.check_circle`.
  final bool done;

  @override
  Widget build(BuildContext context) {
    final DesignTokens tokens = DesignTokens.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: tokens.spacing[2],
          child: Center(
            child: done
                ? Icon(Icons.check_circle,
                    color: tokens.colors.primary, size: tokens.spacing[2])
                : const SivohamLoadingIndicator(),
          ),
        ),
        SizedBox(height: tokens.spacing[1]),
        Text(
          sksBrandWord(),
          textAlign: TextAlign.center,
          style: tokens.typography.h3.copyWith(
            color: tokens.colors.primary,
            letterSpacing: 1.5,
          ),
        ),
      ],
    );
  }
}

class SKSLoader extends StatefulWidget {
  final double size;
  final Color? backgroundColor;
  
  const SKSLoader({
    Key? key,
    this.size = 60,
    this.backgroundColor,
  }) : super(key: key);

  @override
  State<SKSLoader> createState() => _SKSLoaderState();
}

class _SKSLoaderState extends State<SKSLoader> with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _animation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(milliseconds: 1500),
      vsync: this,
    )..repeat(reverse: true);
    
    _animation = Tween<double>(begin: 0.8, end: 1.0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: widget.size,
      height: widget.size,
      decoration: widget.backgroundColor != null
          ? BoxDecoration(
              color: widget.backgroundColor,
              shape: BoxShape.circle,
            )
          : null,
      child: Center(
        child: AnimatedBuilder(
          animation: _animation,
          builder: (context, child) {
            return Transform.scale(
              scale: _animation.value,
              child: Image.asset(
                'assets/images/Guruji_logo.JPG',
                width: widget.size * 0.7,
                height: widget.size * 0.7,
                fit: BoxFit.contain,
                // Performance optimization
                cacheWidth: (widget.size * 0.7 * MediaQuery.of(context).devicePixelRatio).toInt(),
                cacheHeight: (widget.size * 0.7 * MediaQuery.of(context).devicePixelRatio).toInt(),
              ),
            );
          },
        ),
      ),
    );
  }
}

// Simple static loader without animation for better performance
class SKSLoaderStatic extends StatelessWidget {
  final double size;
  final Color? backgroundColor;
  
  const SKSLoaderStatic({
    Key? key,
    this.size = 60,
    this.backgroundColor,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: backgroundColor != null
          ? BoxDecoration(
              color: backgroundColor,
              shape: BoxShape.circle,
            )
          : null,
      child: Center(
        child: Image.asset(
          'assets/images/Guruji_logo.JPG',
          width: size * 0.7,
          height: size * 0.7,
          fit: BoxFit.contain,
          // Performance optimization
          cacheWidth: (size * 0.7 * MediaQuery.of(context).devicePixelRatio).toInt(),
          cacheHeight: (size * 0.7 * MediaQuery.of(context).devicePixelRatio).toInt(),
        ),
      ),
    );
  }
}
