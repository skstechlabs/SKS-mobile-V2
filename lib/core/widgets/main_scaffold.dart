import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';
import '../theme/design_tokens.dart';
import '../icons/icon_system.dart';
import '../services/audio_bootstrap.dart';
import '../services/enhanced_audio_player_service.dart';
import '../services/notification_storage_service.dart';
import '../services/localization_service.dart';
import '../services/now_playing_state.dart';
import '../services/onesignal_service.dart';
import '../utils/audio_navigation.dart';
import 'bottom_chrome.dart';
import 'mini_audio_player.dart';
import 'offline_banner.dart';
import 'press_scale.dart';

/// Darkens [color] toward black by [amount] (0.0-1.0) for the meditation
/// nav badge — a plain Color.lerp rather than a new Design_Tokens field,
/// since this is a one-off visual treatment specific to this single badge,
/// not a reusable color role.
Color _darkenForBadge(Color color, [double amount = 0.22]) =>
    // token-exempt: lerp endpoint, not a painted color — [color] is the token
    Color.lerp(color, Colors.black, amount) ?? color;

class MainScaffold extends StatefulWidget {
  final Widget child;
  final int currentIndex;

  const MainScaffold({
    super.key,
    required this.child,
    required this.currentIndex,
  });

  @override
  State<MainScaffold> createState() => _MainScaffoldState();
}

class _MainScaffoldState extends State<MainScaffold> {
  final EnhancedAudioPlayerService _audioService = EnhancedAudioPlayerService();
  final NotificationStorageService _notificationService =
      NotificationStorageService();
  final OneSignalService _oneSignal = OneSignalService();
  int _unreadCount = 0;
  DateTime? _lastBackPressTime;

  @override
  void initState() {
    super.initState();
    // Via AudioBootstrap, not EnhancedAudioPlayerService().initialize()
    // directly: AudioService.init() is no longer awaited before runApp(), and
    // initialize() picks a standalone AudioPlayer (no media notification, no
    // lock-screen controls) whenever MyAudioHandler.isServiceRunning is still
    // false. ensureStarted() does the two in the right order and is
    // single-flight, so this shares the post-first-frame call in main().
    AudioBootstrap.ensureStarted();
    _audioService.addListener(_onAudioStateChanged);
    // The body's reserved bottom padding includes the mini player's height
    // whenever it is visible, and the mini player also hides itself while
    // NowPlayingScreen is open — so the inset has to recompute on that
    // notifier too, not only when a song is loaded or cleared.
    nowPlayingVisible.addListener(_onNowPlayingVisibilityChanged);
    _notificationService.addListener(_onNotificationsChanged);
    _updateUnreadCount();
  }

  @override
  void dispose() {
    _audioService.removeListener(_onAudioStateChanged);
    nowPlayingVisible.removeListener(_onNowPlayingVisibilityChanged);
    _notificationService.removeListener(_onNotificationsChanged);
    super.dispose();
  }

  void _onAudioStateChanged() {
    if (!mounted) return;
    final hasAudio = _audioService.currentSong != null;
    if (hasAudio != _hadAudio) {
      _hadAudio = hasAudio;
      setState(() {});
    }
  }

  void _onNowPlayingVisibilityChanged() {
    if (mounted) setState(() {});
  }

  bool _hadAudio = false;

  void _onNotificationsChanged(List<NotificationModel> notifications) {
    _updateUnreadCount();
  }

  void _updateUnreadCount() {
    if (mounted)
      setState(() => _unreadCount = _notificationService.getUnreadCount());
  }

  Future<bool> _onWillPop() async {
    if (widget.currentIndex == 0) {
      // On Home tab — double-back-press to exit
      final now = DateTime.now();
      if (_lastBackPressTime == null ||
          now.difference(_lastBackPressTime!) > const Duration(seconds: 2)) {
        _lastBackPressTime = now;
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(context.tr('press_back_again_to_exit')),
              duration: const Duration(seconds: 2),
              behavior: SnackBarBehavior.floating,
              // No backgroundColor: the themed snackBarTheme plate
              // (surfaceElevated + onSurface text) is the measured pair.
              // A hardcoded dark-brown plate here would pair with that
              // themed content color and render dark-on-dark in light mode.
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
          );
        }
        return false;
      }
      return true;
    }
    // On any other tab — back always goes to Home, never exits app
    if (mounted) context.go('/');
    return false;
  }

  /// Footer tab navigation. Dismisses the full-screen player first when it is
  /// open (it can sit on the shell navigator with the bar still visible), so
  /// a tab tap is never swallowed by it. Playback keeps running.
  void _goTab(String location) {
    if (nowPlayingVisible.value) closeNowPlaying();
    context.go(location);
  }

  Future<void> _onNotificationTap(BuildContext context) async {
    final hasPermission = await _oneSignal.hasPermission();
    if (!mounted) return;
    if (hasPermission) {
      context.push('/notifications');
    } else {
      context.push('/notification-permission');
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // Always intercept — we fully control back behavior
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final shouldPop = await _onWillPop();
        if (shouldPop && mounted) SystemNavigator.pop();
      },
      child: Scaffold(
        backgroundColor: DesignTokens.of(context).colors.background,
        appBar: _buildAppBar(context),
        // The Builder resolves a MediaQuery BELOW the Scaffold, which is the
        // same one the nav bar's own `SafeArea(top: false)` reads — Scaffold
        // rewrites its body's MediaQuery (resizeToAvoidBottomInset consumes
        // view insets there), so measuring the chrome from the outer context
        // would reserve a different height than the chrome actually takes.
        body: Builder(builder: (BuildContext innerContext) {
          final double chromeHeight = bottomChromeHeight(innerContext);
          return Stack(
            children: [
              Padding(
                // The chrome floats over the body (it is NOT in
                // Scaffold.bottomNavigationBar — see bottom_chrome.dart), so
                // the body reserves its exact measured height instead of the
                // old hardcoded 72 that left the last control behind the
                // footer.
                padding: EdgeInsets.only(bottom: chromeHeight),
                // Published to the body's subtree so a screen that pins its
                // own control to the bottom can read the same contract
                // instead of hardcoding a spacer of its own.
                child: BottomChromeInset(
                  height: chromeHeight,
                  // Fade + slide entrance each time the active tab changes
                  // (Requirement 8.1 — screen transition). Keying the Animate
                  // wrapper to currentIndex forces a fresh play on every tab
                  // switch instead of only on the very first build; this is
                  // purely presentational and does not alter navigation.
                  //
                  // Task 29.6 (Requirement 8.7): this transition is
                  // non-essential, so while reduce-motion is enabled its
                  // duration collapses to zero — `flutter_animate` renders a
                  // zero-duration animation at its end state immediately,
                  // i.e. the new tab appears instantly instead of fading in.
                  child: OfflineBanner(child: widget.child)
                      .animate(key: ValueKey(widget.currentIndex))
                      .fadeIn(
                          duration: MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : 220.ms)
                      .slideY(
                          begin: 0.03,
                          end: 0,
                          duration: MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : 220.ms,
                          curve: Curves.easeOut),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const MiniAudioPlayer(),
                    _buildBottomNav(innerContext),
                  ],
                ),
              ),
            ],
          );
        }),
      ),
    );
  }

  PreferredSizeWidget _buildAppBar(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final textScaleFactor = MediaQuery.textScalerOf(context).scale(1.0);
    final titleFontSize =
        (screenWidth / 20).clamp(16.0, 22.0) / textScaleFactor.clamp(1.0, 2.0);
    // Show a back-to-home button on non-home tabs, but NOT for full-screen
    // slide pages (kalpataru, kundalini, guru-journey, chakras) which have
    // their own AppBar with a back button overlaid on the slides.
    final currentLocation = GoRouterState.of(context).uri.path;
    final isFullScreenSlidePage = currentLocation.startsWith('/kalpataru') ||
        currentLocation.startsWith('/kundalini') ||
        currentLocation.startsWith('/guru-journey') ||
        currentLocation.startsWith('/chakras') ||
        currentLocation.startsWith('/meditation/timer');
    final bool showBackButton =
        widget.currentIndex != 0 && !isFullScreenSlidePage;
    final colors = DesignTokens.of(context).colors;

    return AppBar(
      backgroundColor: colors.background,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleSpacing: showBackButton ? 0 : 16,
      centerTitle: false,
      automaticallyImplyLeading: false,
      leading: showBackButton
          ? IconButton(
              icon: Icon(Icons.arrow_back_ios_new_rounded,
                  color: colors.primary, size: 20),
              tooltip: context.tr('back_to_home'),
              onPressed: () => context.go('/'),
            )
          : null,
      // This AppBar declares no status-bar style of its own, deliberately:
      // an AppBar's own style wins over main.dart's ancestor
      // AnnotatedRegion, and the hardcoded
      // `statusBarIconBrightness: Brightness.dark` this used to carry
      // forced dark status-bar icons onto every MainScaffold screen in
      // dark mode. The single producer is `overlayStyleFor()`, applied in
      // main.dart — see design.md, "System chrome and native surfaces".
      title: Text(
        context.tr('app_full_name'),
        style: TextStyle(
          fontSize: titleFontSize,
          fontWeight: FontWeight.bold,
          color: colors.primary,
          letterSpacing: 0.2,
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      actions: [
        // Notification icon — small tight circle, icon clearly visible
        Semantics(
          label: context.tr('notifications'),
          button: true,
          child: PressScale(
            child: GestureDetector(
              onTap: () => _onNotificationTap(context),
              // Task 30.4 (Requirement 12.3): the 44x44 badge circle below
              // is purely visual — widening the hit-test area to >=48lp
              // via horizontal padding (instead of resizing the circle
              // itself) needs `HitTestBehavior.opaque`, since the default
              // `deferToChild` behavior would only respond where the
              // circle itself paints, not across the added invisible
              // padding.
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
                child: Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.center,
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: colors.parchment,
                        border: Border.all(
                            color: colors.parchmentBorder, width: 1.5),
                      ),
                      // The icon carries an EXPLICIT color because it sits
                      // on the parchment plate, not on the app-bar canvas
                      // the ambient appBarTheme.iconTheme describes.
                      child: Center(
                        child: AppIcon(
                          'action.notification-bell',
                          size: 38,
                          color: colors.onParchment,
                        ),
                      ),
                    ),
                    if (_unreadCount > 0)
                      Positioned(
                        right: -2,
                        top: -2,
                        child: Container(
                          width: 14,
                          height: 14,
                          decoration: BoxDecoration(
                            // Task 28.2 (Requirement 6.7): sourced from
                            // AppColorTokens.badge (was a hardcoded
                            // Color(0xFFFF3B30) literal duplicated here and
                            // in the chat-icon badge below).
                            color: colors.badge,
                            shape: BoxShape.circle,
                          ),
                          child: Center(
                            child: Text(
                              _unreadCount > 9 ? '9+' : _unreadCount.toString(),
                              style: TextStyle(
                                // Bound to the badge plate above.
                                color: colors.onBadge,
                                fontSize: 7,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        // Profile icon — same tight circle
        Semantics(
          label: context.tr('profile'),
          button: true,
          child: PressScale(
            child: GestureDetector(
              onTap: () => context.push('/profile'),
              // Task 30.4 (Requirement 12.3): the 44x44 circle plus its
              // existing right:16 padding already measures 60x56lp, but
              // needs `HitTestBehavior.opaque` to make that full padded
              // region actually tappable (not just the circle itself) —
              // see the matching note on the notification icon above.
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: const EdgeInsets.only(right: 16, top: 6, bottom: 6),
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: colors.parchment,
                    border:
                        Border.all(color: colors.parchmentBorder, width: 1.5),
                  ),
                  // Explicit color — see the notification disc above.
                  child: Center(
                    child: AppIcon(
                      'action.profile',
                      size: 38,
                      color: colors.onParchment,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(1),
        child: Container(
          height: 1,
          color: colors.divider.withValues(alpha: 0.5),
        ),
      ),
    );
  }

  Widget _buildBottomNav(BuildContext context) {
    // Read from the shared contract, not a literal, so the bar and the body
    // padding that reserves room for it cannot drift apart. `riseAbove`
    // below is derived from it and so adapts on its own.
    final double barHeight = bottomNavContentHeight(context);
    // Responsive icon size — scales with screen width, clamped between 90–120px
    final double medIconSize =
        (MediaQuery.of(context).size.width * 0.26).clamp(90.0, 120.0);
    // How far the icon rises above the bar top
    final double riseAbove = (medIconSize - barHeight) / 2 + 4;
    final colors = DesignTokens.of(context).colors;
    // Derived from the radius token scale ([8, 12, 16]) rather than a bare
    // literal — deliberately larger than the scale's own max so the
    // 82lp-tall bar reads as clearly rounded in a visual check.
    final double barCornerRadius = DesignTokens.of(context).radius.last + 4;

    return Container(
      // Matches the bar's own surface color so the SafeArea(top: false)
      // bottom-inset strip doesn't show a seam against it. The bottom nav
      // is the top elevation step, which is also where the nav-label and
      // nav-icon contrast rows are measured.
      color: colors.surfaceElevated,
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: barHeight,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              // ── Bar background ──────────────────────────────────────────
              Positioned.fill(
                child: Container(
                  decoration: BoxDecoration(
                    color: colors.surfaceElevated,
                    borderRadius: BorderRadius.only(
                      topLeft: Radius.circular(barCornerRadius),
                      topRight: Radius.circular(barCornerRadius),
                    ),
                    border: Border(
                      top: BorderSide(
                        // Acts as the bottom-nav's top divider/separator —
                        // sourced from the secondary (gold) color token
                        // rather than the AppTheme literal.
                        color: colors.secondary.withValues(alpha: 0.40),
                        width: 1.5,
                      ),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: colors.shadowColor,
                        blurRadius: 20,
                        offset: const Offset(0, -4),
                      ),
                    ],
                  ),
                ),
              ),
              // ── 4 regular items + 1 placeholder for meditation ──────────
              // Task 31.3 (Requirement 13.5): the meditation icon below is
              // declared AFTER this Row in the widget tree (it must paint on
              // top so it can rise above the bar), but it sits visually
              // BETWEEN "classes" and "songs" — the centre placeholder here
              // marks its true position. Each nav item carries an explicit
              // OrdinalSortKey so screen-reader focus order follows the
              // visual left-to-right order (home, classes, meditation,
              // songs, events) instead of the tree/paint order.
              Positioned.fill(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _NavImageItem(
                      iconId: 'nav.home',
                      label: context.tr('home'),
                      isActive: widget.currentIndex == 0,
                      onTap: () => _goTab('/'),
                      sortOrder: 0,
                    ),
                    _NavImageItem(
                      iconId: 'nav.classes',
                      label: context.tr('classes'),
                      isActive: widget.currentIndex == 1,
                      onTap: () => _goTab('/learnings'),
                      sortOrder: 1,
                    ),
                    // Centre placeholder — same width keeps spacing symmetric
                    SizedBox(width: MediaQuery.of(context).size.width / 5),
                    _NavImageItem(
                      iconId: 'nav.songs',
                      label: context.tr('songs'),
                      isActive: widget.currentIndex == 3,
                      onTap: () => _goTab('/all-songs'),
                      sortOrder: 3,
                    ),
                    _NavImageItem(
                      iconId: 'nav.events',
                      label: context.tr('events'),
                      isActive: widget.currentIndex == 4,
                      onTap: () => _goTab('/events'),
                      iconSize: 46,
                      sortOrder: 4,
                    ),
                  ],
                ),
              ),
              // ── Meditation icon — rises above bar, no circle ─────────────
              Positioned(
                top: -riseAbove,
                left: 0,
                right: 0,
                child: Center(
                  child: Semantics(
                    label: context.tr('meditation_timer'),
                    button: true,
                    selected: widget.currentIndex == 2,
                    sortKey: const OrdinalSortKey(2),
                    child: PressScale(
                      child: GestureDetector(
                        onTap: () => _goTab('/meditation/timer'),
                        behavior: HitTestBehavior.opaque,
                        child: SizedBox(
                          width: medIconSize,
                          height: medIconSize,
                          child: Center(
                            child: Container(
                              width: medIconSize * 0.78,
                              height: medIconSize * 0.78,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: _darkenForBadge(colors.primary),
                                boxShadow: [
                                  BoxShadow(
                                    color: colors.shadowColor,
                                    blurRadius: 10,
                                    offset: const Offset(0, 3),
                                  ),
                                ],
                              ),
                              child: Center(
                                child: AppIcon(
                                  'nav.meditation',
                                  selected: widget.currentIndex == 2,
                                  // Always white: this icon sits on the
                                  // darkened-primary badge circle above, not
                                  // the bar background. The disc is a dark
                                  // terracotta in BOTH palettes (4.5:1
                                  // against white), while `onAccent` is
                                  // near-black in dark and would vanish on
                                  // it — the same bound-pair reasoning as
                                  // the media-control plate.
                                  // token-exempt: fixed glyph on a disc that is dark in both palettes
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Individual bottom nav item — fixed icon box + label + active dot.
class _NavImageItem extends StatelessWidget {
  final AppIconId iconId;
  final String label;
  final bool isActive;
  final VoidCallback onTap;
  final double iconSize;
  // Task 31.3 (Requirement 13.5): explicit screen-reader focus-order
  // position among the bottom-nav's siblings (including the meditation
  // icon, which is painted separately — see _buildBottomNav). Keeps
  // semantics traversal matching the visual left-to-right order even
  // though the meditation icon is declared later in the widget tree.
  final int sortOrder;

  const _NavImageItem({
    required this.iconId,
    required this.label,
    required this.isActive,
    required this.onTap,
    required this.sortOrder,
    this.iconSize = 44,
  });

  @override
  Widget build(BuildContext context) {
    final colors = DesignTokens.of(context).colors;
    return Semantics(
      label: label,
      button: true,
      selected: isActive,
      sortKey: OrdinalSortKey(sortOrder.toDouble()),
      child: PressScale(
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: SizedBox(
            width: MediaQuery.of(context).size.width / 5,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: iconSize,
                  height: iconSize,
                  child: Center(
                    child: AppIcon(
                      iconId,
                      selected: isActive,
                      size: iconSize,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  style: TextStyle(
                    // Font size and line height come from bottom_chrome.dart
                    // because bottomNavContentHeight() reserves the bar's
                    // room from those same two numbers — see the note there
                    // on why the line height has to be explicit.
                    fontSize: kBottomNavLabelFontSize,
                    height: kBottomNavLabelLineHeight,
                    fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                    color: isActive
                        ? colors.selectedIconColor
                        : colors.unselectedIconColor,
                  ),
                  // Two lines, matching the room bottomNavContentHeight()
                  // reserves: the slot is only width/5 (~78lp) and a label
                  // like "Classes" needs ~90lp at 2.0x text scale, so one
                  // line would clip it. The ellipsis stays only as the
                  // past-two-lines backstop.
                  maxLines: kBottomNavLabelMaxLines,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 2),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  width: isActive ? 16 : 0,
                  height: 3,
                  decoration: BoxDecoration(
                    color: colors.selectedIconColor,
                    borderRadius: BorderRadius.circular(2),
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

/// Nav item using a Material IconData — for items without a custom PNG.
class _NavIconItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isActive;
  final VoidCallback onTap;

  const _NavIconItem({
    required this.icon,
    required this.label,
    required this.isActive,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = DesignTokens.of(context).colors;
    return Semantics(
      label: label,
      button: true,
      selected: isActive,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          width: MediaQuery.of(context).size.width / 5,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 44,
                height: 44,
                child: Icon(
                  icon,
                  size: 28,
                  color: isActive
                      ? colors.selectedIconColor
                      : colors.unselectedIconColor,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                style: TextStyle(
                  fontSize: kBottomNavLabelFontSize,
                  height: kBottomNavLabelLineHeight,
                  fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                  color: isActive
                      ? colors.selectedIconColor
                      : colors.unselectedIconColor,
                ),
                // Two lines — same reasoning as _NavImageItem above.
                maxLines: kBottomNavLabelMaxLines,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 2),
              AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                width: isActive ? 16 : 0,
                height: 3,
                decoration: BoxDecoration(
                  color: colors.selectedIconColor,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
