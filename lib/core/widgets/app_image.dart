// UI Modernization — Image_Component (Phase 5, task 25.1,
// `.kiro/specs/ui-modernization-production-readiness`).
//
// Consolidates `CachedImage` (`cached_image.dart`) and
// `OptimizedImage`/`OptimizedNetworkImage` (`optimized_image.dart`) into one
// widget, `AppImage`, per `design.md`'s Image_Component section. The three
// named constructors mirror the design document exactly:
//
//   AppImage.network(source, {width, height, aspectRatio, fit, ...})
//   AppImage.asset(source, {...})
//   AppImage.svg(source, {...})
//
// Layout stability (Requirement 10.3): [_reserveLayout] wraps the resolved
// content in a `SizedBox`/`AspectRatio` sized from [width]/[height]/
// [aspectRatio] *before* building the network/asset/svg content, so the
// occupied box is identical across the loading, loaded, and fallback states
// (see Property 19 in design.md).
//
// `.network` (Requirement 10.1): delegates to `CachedNetworkImage` using the
// same [SksCacheManager] `CachedImage` already uses (Requirement 5.2 keeps
// `cached_network_image`), and ports `CachedImage`'s retry counter /
// fatal-error short-circuit logic (`_maxRetries = 3`; immediate fallback on
// 404/`SocketException`/decode errors) unchanged — see
// `_NetworkAppImageBody` below.
//
// `.svg` (Requirement 10.2) disambiguation: rather than adding a separate
// `isNetwork` flag or two named sub-constructors, [source] itself decides —
// an `http://`/`https://`-prefixed [source] routes through
// `SvgPicture.network`; anything else is treated as an asset path and routes
// through `SvgPicture.asset`. This matches how `CachedImage` already
// disambiguates its own `imageUrl` parameter (see its `build()`), so callers
// migrating from `CachedImage`/raw `Image.asset` don't need to learn a new
// parameter.
//
// Fallback handling (Requirement 10.4, task 25.2): every failure path
// (network error after retries are exhausted, missing asset, invalid SVG)
// renders the real `AppImageFallback` widget (`app_image_fallback.dart`)
// rather than leaving an empty or broken-image area. `AppImageFallback`
// owns only the *rendered* fallback UI; the retry-counter / fatal-error
// *decision* logic ported from `CachedImage` below is unchanged by task
// 25.2 — it still decides *when* to give up, `AppImageFallback` just
// supplies what gets shown once it does.
//
// Existing call sites are migrated by task 25.4. One site
// (`wallpaper_settings_page.dart`) needed its business logic (removing a
// fatally-broken wallpaper URL from the grid) preserved rather than simply
// dropped, which is why `errorBuilder` exists below: when supplied, it
// replaces the default `AppImageFallback` rendering on every failure path
// for that `AppImage` instance; when omitted (`null`, the default), nothing
// changes for the other already-migrated call sites.
library;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../services/sks_cache_manager.dart';
import '../theme/app_theme.dart';
import '../theme/design_tokens.dart';
import 'app_image_fallback.dart';

/// Dims opaque media in the dark palette and leaves it untouched in light.
///
/// The field report's "very bright rings" are the quick-action artwork:
/// three of the four PNGs are colortype 2 (no alpha), so their baked
/// `#FFFFFF` plate fills the whole disc at 18.65:1 against the dark
/// canvas. `BlendMode.modulate` multiplies every channel, which dims the
/// plate and the illustration's ink together — so the multiplier is chosen
/// two-sided: the plate's relative luminance must land at or below 0.40
/// while the ink keeps at least 3:1 against that plate (see design.md,
/// "Why there are two media-dim tokens, and the ceiling rule").
///
/// [photo] selects the lighter photographic multiplier
/// (`mediaDimPhoto`, plate L 0.497); the default is the artwork
/// multiplier (`mediaDimArtwork`, plate L 0.352). Photographs have no
/// ink/plate relationship and usually sit under a scrim already, so
/// dimming them as hard as artwork only makes them murky.
///
/// Both tokens are `null` in light, where [child] is returned unchanged —
/// no `ColorFiltered` is inserted at all, so light mode pays nothing for
/// this.
Widget dimmedInDark(BuildContext context, Widget child, {bool photo = false}) {
  final AppColorTokens colors = DesignTokens.of(context).colors;
  final Color? dim = photo ? colors.mediaDimPhoto : colors.mediaDimArtwork;
  return dim == null
      ? child
      : ColorFiltered(
          colorFilter: ColorFilter.mode(dim, BlendMode.modulate),
          child: child,
        );
}

/// The shared bottom-up scrim for text laid over a photograph or
/// wallpaper, applied in BOTH themes — white-on-photo was never verified
/// in light either.
///
/// `scrim` is `#000000` at 0.55 in both palettes, because what it has to
/// beat is the image, not the theme: over the worst-case image pixels
/// (`#FFFFFF`, `#C8C2BA`, `#767270`) white text on it measures 4.74:1,
/// 7.18:1 and 12.57:1, where a 0.35 alpha gives 2.43:1 on the blown
/// highlight. The gradient therefore holds FULL strength across the first
/// 45% of its travel and fades out above it, so [child] — the
/// bottom-aligned text block — stays inside the full-strength band.
Widget mediaScrim(BuildContext context, {required Widget child}) {
  final Color scrim = DesignTokens.of(context).colors.scrim;
  return DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.bottomCenter,
        end: Alignment.topCenter,
        colors: <Color>[scrim, scrim, scrim.withValues(alpha: 0)],
        stops: const <double>[0.0, 0.45, 1.0],
      ),
    ),
    child: child,
  );
}

enum _AppImageKind { network, asset, svg }

/// One widget for every photograph, logo, and vector illustration in the
/// app (Requirement 10). See the file-level comment above for the
/// consolidation this replaces and the design decisions behind each
/// constructor.
class AppImage extends StatelessWidget {
  /// Loads a remote raster image through `cached_network_image`
  /// (Requirement 10.1).
  const AppImage.network(
    this.source, {
    super.key,
    this.width,
    this.height,
    this.aspectRatio,
    this.fit = BoxFit.cover,
    this.semanticLabel,
    this.errorBuilder,
  }) : _kind = _AppImageKind.network;

  /// Loads a bundled raster asset through `Image.asset`.
  const AppImage.asset(
    this.source, {
    super.key,
    this.width,
    this.height,
    this.aspectRatio,
    this.fit = BoxFit.cover,
    this.semanticLabel,
    this.errorBuilder,
  }) : _kind = _AppImageKind.asset;

  /// Loads a vector illustration asset through `flutter_svg`
  /// (Requirement 10.2). See the file-level comment above for how [source]
  /// disambiguates `SvgPicture.network` vs. `SvgPicture.asset`.
  const AppImage.svg(
    this.source, {
    super.key,
    this.width,
    this.height,
    this.aspectRatio,
    this.fit = BoxFit.contain,
    this.semanticLabel,
    this.errorBuilder,
  }) : _kind = _AppImageKind.svg;

  /// A network URL (`.network`, or `.svg` when http(s)-prefixed) or a
  /// bundled asset path (`.asset`, or `.svg` otherwise).
  final String source;

  final double? width;
  final double? height;

  /// When set, reserves a box of this aspect ratio (Requirement 10.3)
  /// instead of / in addition to [width]/[height].
  final double? aspectRatio;

  final BoxFit fit;

  /// Describes the image for assistive technology. `null` leaves the image
  /// unlabeled (e.g. purely decorative images).
  final String? semanticLabel;

  /// Replaces the default `AppImageFallback` rendering on every failure
  /// path (network retries-exhausted/fatal, missing asset, invalid svg)
  /// for this `AppImage` instance, when supplied.
  ///
  /// When `null` (the default), behavior is unchanged: `AppImageFallback`
  /// renders on failure, as it always has — every call site that doesn't
  /// pass this parameter keeps its exact existing behavior.
  final WidgetBuilder? errorBuilder;

  final _AppImageKind _kind;

  /// The `.svg` network-vs-asset disambiguation rule (see the file-level
  /// comment above): an `http://`/`https://`-prefixed [source] is a network
  /// source.
  ///
  /// Exposed as a static method so tests can assert this rule directly
  /// without exercising `flutter_svg`'s actual load pipeline — a real
  /// network/asset fetch isn't needed to verify which branch a given
  /// [source] takes.
  @visibleForTesting
  static bool isNetworkSource(String source) =>
      source.startsWith('http://') || source.startsWith('https://');

  bool get _isNetworkSource => AppImage.isNetworkSource(source);

  @override
  Widget build(BuildContext context) {
    final Widget content = switch (_kind) {
      _AppImageKind.network => _NetworkAppImageBody(
          url: source,
          fit: fit,
          errorBuilder: errorBuilder,
        ),
      _AppImageKind.asset => _AssetAppImageBody(
          path: source,
          fit: fit,
          errorBuilder: errorBuilder,
        ),
      _AppImageKind.svg => _SvgAppImageBody(
          source: source,
          isNetwork: _isNetworkSource,
          fit: fit,
          errorBuilder: errorBuilder,
        ),
    };

    final Widget sized = _reserveLayout(content);

    if (semanticLabel == null) return sized;
    return Semantics(label: semanticLabel, image: true, child: sized);
  }

  /// Reserves (width, height, aspectRatio) up front (Requirement 10.3) so
  /// the box occupied by this widget never changes between the loading,
  /// loaded, and fallback states.
  Widget _reserveLayout(Widget child) {
    if (aspectRatio != null) {
      return SizedBox(
        width: width,
        height: height,
        child: AspectRatio(aspectRatio: aspectRatio!, child: child),
      );
    }
    if (width != null || height != null) {
      return SizedBox(width: width, height: height, child: child);
    }
    return child;
  }
}

/// `.network` body: `CachedNetworkImage` + the retry/fatal-error logic
/// ported from `CachedImage` (`cached_image.dart`'s `_CachedImageState`).
class _NetworkAppImageBody extends StatefulWidget {
  const _NetworkAppImageBody({
    required this.url,
    required this.fit,
    this.errorBuilder,
  });

  final String url;
  final BoxFit fit;
  final WidgetBuilder? errorBuilder;

  @override
  State<_NetworkAppImageBody> createState() => _NetworkAppImageBodyState();
}

class _NetworkAppImageBodyState extends State<_NetworkAppImageBody> {
  int _retryCount = 0;
  static const int _maxRetries = 3;
  // Incremented to force CachedNetworkImage to reload on retry.
  int _imageKey = 0;

  /// Ported verbatim from `CachedImage._onError`'s fatal-error string list:
  /// these errors never self-recover, so retrying wastes the retry budget.
  static bool _isFatalError(Object? error) {
    final errorStr = error?.toString() ?? '';
    return errorStr.contains('Failed host lookup') ||
        errorStr.contains('No address associated with hostname') ||
        errorStr.contains('SocketException') ||
        errorStr.contains('errno = 7') ||
        errorStr.contains('statusCode: 404') ||
        errorStr.contains('Invalid statusCode: 404') ||
        errorStr.contains('EncodingError') ||
        errorStr.contains('cannot be decoded') ||
        errorStr.contains('Invalid image data') ||
        errorStr.contains('FormatException');
  }

  void _onError(Object? error) {
    final isFatal = _isFatalError(error);
    if (!isFatal && _retryCount < _maxRetries && mounted) {
      Future.delayed(Duration(milliseconds: 800 * (_retryCount + 1)), () {
        if (mounted) {
          setState(() {
            _retryCount++;
            _imageKey++;
          });
        }
      });
    } else if (mounted) {
      // Fatal or max retries — jump straight to the fallback. This is
      // invoked from `errorWidget`'s builder (i.e. mid-build), so the
      // `setState` has to be deferred a microtask rather than called
      // synchronously, or Flutter rejects it with "setState() called
      // during build".
      Future.microtask(() {
        if (mounted) setState(() => _retryCount = _maxRetries);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return CachedNetworkImage(
      key: ValueKey('${widget.url}_$_imageKey'),
      imageUrl: widget.url,
      fit: widget.fit,
      // Same app-wide cache manager CachedImage uses: 365-day stale period,
      // 500 images — avoids a network round-trip for already-cached images.
      cacheManager: SksCacheManager(),
      httpHeaders: const {
        'Accept': 'image/webp,image/apng,image/*,*/*;q=0.8',
      },
      placeholder: (context, url) => const _AppImageLoadingBox(),
      errorWidget: (context, url, error) {
        final isFatal = _isFatalError(error);
        _onError(error);
        if (isFatal || _retryCount >= _maxRetries) {
          return widget.errorBuilder?.call(context) ?? const AppImageFallback();
        }
        return const _AppImageLoadingBox();
      },
      fadeInDuration: const Duration(milliseconds: 200),
      fadeOutDuration: const Duration(milliseconds: 100),
      cacheKey: widget.url,
    );
  }
}

/// `.asset` body: plain `Image.asset`, falling back inline on a missing or
/// undecodable asset (Requirement 10.4).
class _AssetAppImageBody extends StatelessWidget {
  const _AssetAppImageBody({
    required this.path,
    required this.fit,
    this.errorBuilder,
  });

  final String path;
  final BoxFit fit;
  final WidgetBuilder? errorBuilder;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      path,
      fit: fit,
      errorBuilder: (context, __, ___) =>
          errorBuilder?.call(context) ?? const AppImageFallback(),
    );
  }
}

/// `.svg` body: `SvgPicture.network`/`SvgPicture.asset`, chosen by
/// [isNetwork] (see `AppImage._isNetworkSource`).
class _SvgAppImageBody extends StatelessWidget {
  const _SvgAppImageBody({
    required this.source,
    required this.isNetwork,
    required this.fit,
    this.errorBuilder,
  });

  final String source;
  final bool isNetwork;
  final BoxFit fit;
  final WidgetBuilder? errorBuilder;

  @override
  Widget build(BuildContext context) {
    return isNetwork
        ? SvgPicture.network(
            source,
            fit: fit,
            placeholderBuilder: (_) => const _AppImageLoadingBox(),
            errorBuilder: (context, __, ___) =>
                errorBuilder?.call(context) ?? const AppImageFallback(),
          )
        : SvgPicture.asset(
            source,
            fit: fit,
            placeholderBuilder: (_) => const _AppImageLoadingBox(),
            errorBuilder: (context, __, ___) =>
                errorBuilder?.call(context) ?? const AppImageFallback(),
          );
  }
}

/// Default "still loading" box, matching `CachedImage._buildDefaultPlaceholder`.
///
/// Deliberately fixed-palette rather than tokenized. It occupies the space
/// a photograph is about to fill — media, which is neither light nor dark —
/// and, more decisively, [AppImage] is instantiated by all five sealed
/// immersive screens: a `DesignTokens.of(context)` read anywhere in this
/// library would make `AppImage` a theme-reading guest and break scan rule
/// 6b's seal on every one of them (see design.md, "Sealed fixed-palette
/// screens"). The two literals below therefore carry line-level
/// `token-exempt` suppressions.
class _AppImageLoadingBox extends StatelessWidget {
  const _AppImageLoadingBox();

  @override
  Widget build(BuildContext context) {
    return Container(
      // token-exempt: fixed so AppImage reads no theme and rule 6b's seal holds
      color: AppTheme.softGray,
      alignment: Alignment.center,
      child: const CircularProgressIndicator(
        // token-exempt: fixed so AppImage reads no theme (rule 6b seal)
        color: AppTheme.saffron,
        strokeWidth: 2,
      ),
    );
  }
}
