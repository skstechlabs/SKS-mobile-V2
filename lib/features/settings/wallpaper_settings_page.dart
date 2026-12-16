import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/design_tokens.dart';
import '../../core/services/wallpaper_service.dart';
import '../../core/services/localization_service.dart';
import '../../core/widgets/app_image.dart';
import '../../core/widgets/bottom_chrome.dart';

class WallpaperSettingsPage extends StatefulWidget {
  const WallpaperSettingsPage({Key? key}) : super(key: key);

  @override
  State<WallpaperSettingsPage> createState() => _WallpaperSettingsPageState();
}

class _WallpaperSettingsPageState extends State<WallpaperSettingsPage> {
  final WallpaperService _wallpaperService = WallpaperService();
  
  bool _isLoading = true;
  List<String> _availableWallpapers = [];
  // Tracks which index was explicitly set by the user — null means none yet
  int? _currentIndex;
  // URLs that failed with a fatal error (corrupt, undecodable) — hidden from grid
  final Set<String> _brokenUrls = {};

  @override
  void initState() {
    super.initState();
    _loadStatus();
  }

  Future<void> _loadStatus() async {
    setState(() => _isLoading = true);

    try {
      // Always force-refresh the wallpaper list when the page loads so that
      // any new wallpapers added to the CDN appear immediately.
      final wallpapers = await _wallpaperService.getAvailableWallpapers(
        forceRefresh: true,
      );

      if (mounted) {
        setState(() {
          _availableWallpapers = wallpapers;
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint('Error loading wallpaper status: $e');
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _setSpecificWallpaper(int index) async {
    // Show confirmation dialog first — lets the user pick which screen(s)
    // the wallpaper should apply to before confirming.
    WallpaperTarget selected = WallpaperTarget.homeScreen;
    final chosenTarget = await showDialog<WallpaperTarget>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setSelected) {
          return AlertDialog(
              shape:
                  RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              title: Row(
                children: [
                  Icon(Icons.wallpaper,
                      color: DesignTokens.of(context).colors.primary),
                  const SizedBox(width: 10),
                  const Flexible(child: Text('Set Wallpaper?')),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'This image will be set as your device wallpaper.',
                    style: TextStyle(fontSize: 14, height: 1.5),
                  ),
                  const SizedBox(height: 8),
                  RadioListTile<WallpaperTarget>(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text('Lock Screen'),
                    value: WallpaperTarget.lockScreen,
                    groupValue: selected,
                    onChanged: (value) {
                      if (value != null) setSelected(() => selected = value);
                    },
                  ),
                  RadioListTile<WallpaperTarget>(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text('Home Screen'),
                    value: WallpaperTarget.homeScreen,
                    groupValue: selected,
                    onChanged: (value) {
                      if (value != null) setSelected(() => selected = value);
                    },
                  ),
                  RadioListTile<WallpaperTarget>(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text('Both'),
                    value: WallpaperTarget.both,
                    groupValue: selected,
                    onChanged: (value) {
                      if (value != null) setSelected(() => selected = value);
                    },
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: () =>
                      Navigator.of(dialogContext).pop(selected),
                  style: ElevatedButton.styleFrom(
                    backgroundColor:
                        DesignTokens.of(context).colors.accentFill,
                    foregroundColor:
                        DesignTokens.of(context).colors.onAccent,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                  child: const Text('Set Wallpaper'),
                ),
              ],
          );
        },
      ),
    );

    if (chosenTarget == null) return;

    setState(() => _isLoading = true);

    try {
      final outcome = await _wallpaperService.setWallpaperByIndex(
        index,
        target: chosenTarget,
      );
      debugPrint(
          '✅ setWallpaperByIndex outcome: appliedDirectly=${outcome.appliedDirectly}, '
          'savedToPhotos=${outcome.savedToPhotos}');
      await _loadStatus();
      // Mark this index as current after successful set
      if (mounted) setState(() => _currentIndex = index);

      if (mounted) {
        if (outcome.appliedDirectly) {
          // Android — wallpaper was applied directly, same as always.
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: _snackContent(
                Icons.check_circle,
                DesignTokens.of(context).colors.success,
                'Wallpaper set successfully!',
              ),
              duration: const Duration(seconds: 3),
            ),
          );
        } else if (outcome.savedToPhotos) {
          // iOS — the image was saved to Photos, not applied directly.
          // Show the same success snackbar first, then follow up with
          // manual "set as wallpaper" instructions tailored to the
          // chosen target.
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: _snackContent(
                Icons.check_circle,
                DesignTokens.of(context).colors.success,
                'Wallpaper set successfully!',
              ),
              duration: const Duration(seconds: 3),
            ),
          );
          _showSavedToPhotosInstructionsDialog(chosenTarget);
        }
      }
    } on PhotosPermissionDeniedException catch (_) {
      debugPrint('Photos permission denied while setting wallpaper');
      if (mounted) {
        setState(() => _isLoading = false);
        _showPhotosPermissionDeniedDialog();
      }
    } catch (e) {
      debugPrint('Error setting wallpaper: $e');
      if (mounted) {
        setState(() => _isLoading = false);
        if (e.toString().contains('not supported on web')) {
          showDialog(
            context: context,
            builder: (context) => AlertDialog(
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20)),
              title: Row(
                children: [
                  Icon(Icons.info_outline,
                      color: DesignTokens.of(context).colors.primary),
                  const SizedBox(width: 12),
                  const Expanded(child: Text('Mobile Only Feature')),
                ],
              ),
              content: const Text(
                'Wallpaper setting is only available on mobile devices (Android/iOS).\n\n'
                'Please use the mobile app to set wisdom wallpapers on your device.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Got it'),
                ),
              ],
            ),
          );
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: _snackContent(
                Icons.error_outline,
                DesignTokens.of(context).colors.error,
                'Error: ${e.toString()}',
              ),
            ),
          );
        }
      }
    }
  }

  /// A snackbar's content row.
  ///
  /// These used to paint their own green/red plate under the themed
  /// `snackBarTheme` content color. They now take the themed plate and
  /// carry their severity in a leading [icon] tinted with the matching
  /// status token.
  Widget _snackContent(IconData icon, Color tint, String message) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 20, color: tint),
        const SizedBox(width: 10),
        Expanded(child: Text(message)),
      ],
    );
  }

  /// Target-specific clause appended to the "Saved to Photos" instructions,
  /// telling the user which screen(s) to choose in the native share sheet.
  String _targetInstructionClause(WallpaperTarget target) {
    switch (target) {
      case WallpaperTarget.lockScreen:
        return 'set it as your Lock Screen';
      case WallpaperTarget.homeScreen:
        return 'set it as your Home Screen';
      case WallpaperTarget.both:
        return 'set it as both your Lock Screen and Home Screen';
    }
  }

  /// Shown on iOS after a wallpaper image is saved to Photos (there is no
  /// public API to set the system wallpaper directly) — walks the user
  /// through the manual steps, tailored to the `WallpaperTarget` they chose.
  void _showSavedToPhotosInstructionsDialog(WallpaperTarget target) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Icon(Icons.photo_library_outlined,
                color: DesignTokens.of(context).colors.primary),
            const SizedBox(width: 10),
            const Flexible(child: Text('Saved to Photos')),
          ],
        ),
        content: Text(
          'Saved to Photos. Open Photos → select the image → Share → '
          'Use as Wallpaper → ${_targetInstructionClause(target)}.',
          style: const TextStyle(fontSize: 14, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Got it'),
          ),
        ],
      ),
    );
  }

  /// Shown on iOS when saving the wallpaper image to Photos fails because
  /// the user denied (or previously revoked) the "Add Photos Only"
  /// permission — guides them to Settings to grant it, rather than showing
  /// the generic red error snackbar.
  void _showPhotosPermissionDeniedDialog() {
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Icon(Icons.settings,
                color: DesignTokens.of(dialogContext).colors.primary),
            const SizedBox(width: 10),
            const Expanded(child: Text('Permission Required')),
          ],
        ),
        content: const Text(
          'Permission to save photos was denied, so this wallpaper could not '
          'be saved to your Photos library. Please enable "Photos" access '
          'for this app in Settings and try again.',
          style: TextStyle(fontSize: 14, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton.icon(
            onPressed: () async {
              Navigator.of(dialogContext).pop();
              try {
                await WallpaperService.platform.invokeMethod('openSettings');
              } catch (e) {
                debugPrint('openSettings error: $e');
              }
            },
            icon: const Icon(Icons.open_in_new, size: 16),
            label: const Text('Open Settings'),
            style: ElevatedButton.styleFrom(
              backgroundColor:
                  DesignTokens.of(dialogContext).colors.accentFill,
              foregroundColor: DesignTokens.of(dialogContext).colors.onAccent,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8)),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Back',
          onPressed: () => context.pop(),
        ),
        title: Text(context.tr('wisdom_wallpapers_title')),
      ),
      body: _isLoading
          ? Center(
              child: CircularProgressIndicator(color: colors.primary))
          : RefreshIndicator(
              onRefresh: _loadStatus,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                // Task 30.9 (Requirement 12.7): the page's trailing 40lp gap
                // clears the iOS home indicator but not Android's 3-button
                // navigation bar, so the real inset is added on top of it.
                padding:
                    EdgeInsets.only(bottom: bottomContentInset(context)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // ── Header ───────────────────────────────────────────────
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.all(20),
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        // Content-bearing accent gradient: the header's
                        // label and glyph are bound to it by `onAccent`.
                        gradient: LinearGradient(
                          colors: colors.accentGradientStops,
                        ),
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: [AppTheme.glowShadow],
                      ),
                      child: Column(
                        children: [
                          Container(
                            width: 64,
                            height: 64,
                            decoration: BoxDecoration(
                              color: colors.onAccent.withValues(alpha: 0.2),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(Icons.wallpaper,
                                color: colors.onAccent, size: 32),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            context.tr('wisdom_wallpapers_title'),
                            style: TextStyle(
                                color: colors.onAccent,
                                fontSize: 22,
                                fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            context.tr('tap_to_set_wallpaper'),
                            style: TextStyle(
                                color: colors.onAccent, fontSize: 13),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),

                    // ── Section heading ──────────────────────────────────────
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            context.tr('available_wallpapers'),
                            style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.bold,
                                color: colors.onBackground),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Tap an image to set it as your wallpaper',
                            style: TextStyle(
                                fontSize: 13, color: colors.onSurfaceMuted),
                          ),
                        ],
                      ),
                    ),

                    // ── Wallpaper grid ───────────────────────────────────────
                    if (_availableWallpapers.isEmpty)
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.all(40),
                          child: Text(
                            context.tr('no_wallpapers_available'),
                            style: TextStyle(color: colors.onSurfaceMuted),
                          ),
                        ),
                      )
                    else
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: GridView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            crossAxisSpacing: 16,
                            mainAxisSpacing: 16,
                            childAspectRatio: 0.7,
                          ),
                          // Only show wallpapers that haven't failed with a fatal error
                          itemCount: _availableWallpapers
                              .where((url) => !_brokenUrls.contains(url))
                              .length,
                          itemBuilder: (context, index) {
                            // Build against the filtered list
                            final filtered = _availableWallpapers
                                .where((url) => !_brokenUrls.contains(url))
                                .toList();
                            return _buildWallpaperCard(
                              _availableWallpapers.indexOf(filtered[index]),
                            );
                          },
                        ),
                      ),

                    const SizedBox(height: 40),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildWallpaperCard(int index) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    final imageUrl = _availableWallpapers[index];
    // Only show "Current" badge if user has explicitly set this image
    final isCurrent = _currentIndex == index;

    return Semantics(
      label: isCurrent
          ? 'Wallpaper ${index + 1}, currently selected'
          : 'Select wallpaper ${index + 1}',
      button: true,
      selected: isCurrent,
      child: GestureDetector(
      onTap: () => _setSpecificWallpaper(index),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            // The border IS the selection affordance, so the unselected
            // one takes `outline` rather than the decorative hairline.
            color: isCurrent ? colors.primary : colors.outline,
            width: isCurrent ? 3 : 1,
          ),
          boxShadow: isCurrent
              ? [BoxShadow(
                  color: colors.primary.withValues(alpha: 0.3),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                )]
              : null,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Stack(
            fit: StackFit.expand,
            children: [
              // The preview is NOT wrapped in `dimmedInDark`: the user is
              // judging the asset itself here, and dimming it would
              // misrepresent what the wallpaper will look like on their
              // home screen (design.md's documented exemption). The
              // scrim below sits under the label only.
              AppImage.network(
                imageUrl,
                fit: BoxFit.cover,
                // When image fails fatally (EncodingError, corrupt), hide it from grid
                errorBuilder: (_) {
                  // Schedule removal after the current frame — can't call setState in build
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (!_brokenUrls.contains(imageUrl) && mounted) {
                      debugPrint('🗑️ Removing broken wallpaper from grid: $imageUrl');
                      setState(() => _brokenUrls.add(imageUrl));
                    }
                  });
                  return const SizedBox.shrink();
                },
              ),
              if (isCurrent)
                Positioned(
                  top: 8, right: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: colors.accentFill,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.check_circle,
                            color: colors.onAccent, size: 13),
                        const SizedBox(width: 4),
                        Text('Current',
                            style: TextStyle(
                                color: colors.onAccent,
                                fontSize: 11,
                                fontWeight: FontWeight.bold)),
                      ],
                    ),
                  ),
                ),
              // Bottom label
              Positioned(
                bottom: 0, left: 0, right: 0,
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        colors.scrim.withValues(alpha: 0),
                        colors.scrim,
                      ],
                    ),
                  ),
                  child: Text(
                    'Image ${index + 1}',
                    style: const TextStyle(
                        // token-exempt: white over the media scrim
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w600),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }

}

