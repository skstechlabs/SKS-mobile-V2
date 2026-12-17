import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'mini_audio_player.dart';

/// The single source of truth for how tall the app's bottom chrome is.
///
/// The chrome is the [MiniAudioPlayer] plate stacked on top of the bottom
/// navigation bar, both drawn inside `MainScaffold`'s body `Stack` rather
/// than in `Scaffold.bottomNavigationBar` (the meditation button rises above
/// the bar via `Positioned(top: -riseAbove)` with `Clip.none`, and a
/// `Scaffold` slot would clip its hit test away). Because the chrome floats
/// over the body instead of displacing it, the body has to reserve the same
/// height itself — and the reservation used to be a hardcoded `bottom: 72`
/// that was always short: the bar alone is 82lp, plus the device's bottom
/// inset (0-34 on iOS, 24-52 on Android's 3-button nav), plus another 64lp
/// whenever a song is loaded. Every consumer now reads the functions below
/// so the reservation and the chrome itself cannot drift apart.

/// Resting height of [MiniAudioPlayer]'s plate, and the floor below which
/// [miniAudioPlayerHeight] never goes, so nothing moves at 1.0x text scale.
const double kMiniAudioPlayerHeight = 64;

/// Type metrics of the mini player's two lines, shared with
/// `mini_audio_player.dart` so the plate's height and the text it has to hold
/// come from the same numbers. As with the nav label above, the explicit
/// [kMiniAudioPlayerLineHeight] is what makes the derivation exact: without a
/// `TextStyle.height` the bundled Inter font lays each line out at ~1.45x, and
/// the 64lp plate overflowed by exactly 10lp at font_scale 2.0 on
/// emulator-5554 — measured, not predicted.
const double kMiniAudioPlayerTitleFontSize = 13;
const double kMiniAudioPlayerArtistFontSize = 11;
const double kMiniAudioPlayerLineHeight = 1.25;
const double kMiniAudioPlayerProgressHeight = 3;

/// Height of the mini player's plate at the current text scale: its progress
/// bar plus its title and artist lines, floored at [kMiniAudioPlayerHeight].
double miniAudioPlayerHeight(BuildContext context) {
  final TextScaler scaler = MediaQuery.textScalerOf(context);
  final double contentHeight = kMiniAudioPlayerProgressHeight +
      scaler.scale(kMiniAudioPlayerTitleFontSize) *
          kMiniAudioPlayerLineHeight +
      scaler.scale(kMiniAudioPlayerArtistFontSize) *
          kMiniAudioPlayerLineHeight;
  return math.max(kMiniAudioPlayerHeight, contentHeight);
}

// The bottom nav item's own vertical stack, as laid out by _NavImageItem /
// _NavIconItem in main_scaffold.dart: a square icon box, a 2lp spacer, the
// label, a second 2lp spacer, and the active-tab indicator.
//
// The icon box is the LARGEST of the five items' (nav.events is 46 where the
// other four are 44), so the height derived below is the TALLEST item's —
// which is the one the bar has to fit.
const double _navIconBoxSize = 46;
const double _navItemSpacing = 2;
const double _navActiveIndicatorHeight = 3;

/// Type metrics of a bottom-nav label, shared with `main_scaffold.dart`'s
/// `_NavImageItem`/`_NavIconItem` so the room reserved below and the height
/// the label actually renders at come from the same three numbers.
///
/// The explicit [kBottomNavLabelLineHeight] is what makes the reservation
/// exact instead of a guess: with no `TextStyle.height`, a line box is
/// whatever the bundled font's own metrics say (Inter measures ~1.45x, so a
/// two-line label took 32lp where this formula predicts 27.5lp, overflowing
/// the bar by 1lp). Same font-size x line-height x lines pairing that
/// `home_page.dart`'s quick-action labels already use.
const double kBottomNavLabelFontSize = 11;
const double kBottomNavLabelLineHeight = 1.25;
const int kBottomNavLabelMaxLines = 2;

/// The bar's height before this task, kept as a floor so nothing moves at
/// 1.0x text scale (the derived content height is only 80.5lp there).
const double _navBarMinHeight = 82;

/// Height of the bottom navigation bar's own content, excluding the device's
/// bottom inset (the bar adds that itself via `SafeArea(top: false)`).
///
/// Derived from what the bar actually contains rather than from a magic
/// multiplier: a label that wraps to two lines at a large OS font size needs
/// room for two lines, since the `width / 5` slot is only ~78lp and a word
/// like "Classes" needs ~90lp at 2.0x.
double bottomNavContentHeight(BuildContext context) {
  final double labelHeight =
      MediaQuery.textScalerOf(context).scale(kBottomNavLabelFontSize) *
          kBottomNavLabelLineHeight *
          kBottomNavLabelMaxLines;
  final double contentHeight = _navIconBoxSize +
      _navItemSpacing * 2 +
      _navActiveIndicatorHeight +
      labelHeight;
  return math.max(_navBarMinHeight, contentHeight);
}

/// Total height occluded by the bottom chrome for the given [context], which
/// must resolve a `MediaQuery` BELOW the `Scaffold` so its bottom padding is
/// the same value the nav bar's own `SafeArea(top: false)` sees.
double bottomChromeHeight(BuildContext context) =>
    bottomNavContentHeight(context) +
    MediaQuery.paddingOf(context).bottom +
    (MiniAudioPlayer.isVisible ? miniAudioPlayerHeight(context) : 0);

/// How much room a screen must leave free below its own last control, on top
/// of the room it already has.
///
/// A route that renders inside the shell (the six tab pages, and every route
/// pushed over them: `/profile`, `/reminders`, ...) sits in `MainScaffold`'s
/// body, which already reserves the whole footer with
/// `Padding(bottom: bottomChromeHeight)`. Such a screen's viewport ends at the
/// top of the footer, so it must add NOTHING for it: returning the footer
/// height here reserved it a second time and left ~140lp of dead space under
/// the last control (measured on /profile, /profile/edit, iPhone 17 Pro).
///
/// A route that renders with no shell above it (reached with `go`, e.g. right
/// after login) has no footer and no body padding, so the only occluder is
/// the device's own bottom inset: the iOS home indicator (34lp) or Android's
/// navigation bar (24lp with gestures, up to 52lp in 3-button mode).
///
/// Only for a screen that does NOT already wrap its body in a bottom
/// `SafeArea`; doing both double-counts the device inset.
double bottomContentInset(BuildContext context) {
  return BottomChromeInset.of(context) > 0
      ? 0
      : MediaQuery.paddingOf(context).bottom;
}
/// Publishes [bottomChromeHeight] to the subtree the chrome overlaps, so a
/// screen that pins its own control to the bottom can keep it clear of the
/// chrome without re-deriving the contract or hardcoding a spacer.
class BottomChromeInset extends InheritedWidget {
  const BottomChromeInset({
    super.key,
    required this.height,
    required super.child,
  });

  /// The occluded height in logical pixels.
  final double height;

  /// The chrome height published by the nearest ancestor, or 0 when there is
  /// none — screens outside the shell route carry no footer at all.
  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<BottomChromeInset>()?.height ??
      0;

  @override
  bool updateShouldNotify(BottomChromeInset oldWidget) =>
      oldWidget.height != height;
}
