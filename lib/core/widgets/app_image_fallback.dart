// UI Modernization — Image_Component fallback widget (Phase 5, task 25.2,
// `.kiro/specs/ui-modernization-production-readiness`).
//
// `AppImageFallback` is the single widget `AppImage` (`app_image.dart`)
// renders on every image-load failure path: a `.network` load whose retry
// budget is exhausted (or that hit a fatal, non-retryable error), a missing
// `.asset`, or an invalid `.svg`. Task 25.1 ported `CachedImage`'s retry
// counter / fatal-error short-circuit *decision* logic into `app_image.dart`
// unchanged; this task only supplies the widget that decision renders once
// it gives up, promoting what was a temporary inline `_AppImageFallbackBox`
// placeholder into a real, reusable, named widget (Requirement 10.4).
//
// Visual relationship to `CachedImage._buildErrorWidget` (`cached_image.dart`):
// same idea — a muted box with a centered "broken image" icon, so a failed
// image never leaves an empty or obviously-broken area — but the colors are
// now sourced from the ambient `Theme`/`DesignTokens` instead of the
// hardcoded `AppTheme.softGray`/`AppTheme.textSecondary` constants
// `CachedImage` uses. That hardcoded pair is light-palette-only; reading
// `theme.colorScheme.surfaceContainerHighest` (a muted/neutral Material 3
// surface role that already exists in `ThemeManager`'s generated
// `ColorScheme`, see `theme_manager.dart`) and
// `DesignTokens.of(context).colors.unselectedIconColor` (the same icon-state
// token the Icon_System already uses for an inactive icon, see
// `design_tokens.dart`'s `AppColorTokens`) instead means this fallback also
// renders correctly against the dark palette, which is an intentional
// improvement over `CachedImage`'s fallback, not a behavior change callers
// need to account for.
library;

import 'package:flutter/material.dart';

import '../theme/design_tokens.dart';

/// The "image failed to load" placeholder for the `Image_Component` family.
///
/// Fills the box [AppImage] already reserved for the image (Requirement
/// 10.3 — this widget does not itself size anything; it just fills
/// whatever space its parent gives it) with a centered [icon] and, when
/// [message] is supplied, a caption below it. Both colors are read from the
/// ambient `Theme`/`DesignTokens` (see the file-level comment above) rather
/// than hardcoded, so the fallback automatically matches whichever palette
/// is active.
class AppImageFallback extends StatelessWidget {
  const AppImageFallback({
    super.key,
    this.icon = Icons.image_not_supported_rounded,
    this.message,
    this.iconSize = 40,
  });

  /// The glyph shown for a failed image. Defaults to the same
  /// "image not supported" concept `CachedImage`'s fallback already used,
  /// so no caller sees a different icon purely from this refactor.
  final IconData icon;

  /// An optional short caption shown below [icon] (e.g. "Couldn't load
  /// image"). `null` (the default) renders just the icon, matching
  /// `CachedImage`'s existing icon-only fallback.
  final String? message;

  /// The icon's logical pixel size. Defaults to 40, matching
  /// `CachedImage`'s existing fallback icon size.
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = DesignTokens.of(context);
    final iconColor = tokens.colors.unselectedIconColor;

    final iconWidget = Icon(icon, color: iconColor, size: iconSize);

    return Container(
      color: theme.colorScheme.surfaceContainerHighest,
      alignment: Alignment.center,
      child: message == null
          ? iconWidget
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                iconWidget,
                SizedBox(height: tokens.spacing[0]),
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: tokens.spacing[1],
                  ),
                  child: Text(
                    message!,
                    style: tokens.typography.caption.copyWith(
                      color: iconColor,
                    ),
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
    );
  }
}
