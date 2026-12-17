import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Shared sizing for an `AppBar` whose title must stay fully readable at large
/// OS text sizes.
///
/// Flutter's `AppBar` wraps its `title` in a `DefaultTextStyle` with
/// `softWrap: false` and `overflow: ellipsis`, and a `ThemeData` cannot change
/// either, so a long title (Telugu "ప్రొఫైల్ సవరించు" at 2.0x) was cut to
/// "ప్రొఫైల్ స…". A screen opts in with both halves of this contract:
///
/// ```dart
/// AppBar(
///   toolbarHeight: appBarToolbarHeight(context),
///   title: AppBarTitleText(context.tr('edit_profile'), style: ...),
/// )
/// ```
///
/// The title then wraps to [kAppBarTitleMaxLines] lines and the toolbar grows
/// to hold them.

/// Font size of the theme's app bar title (`AppBarTheme.titleTextStyle`), and
/// the default size [appBarToolbarHeight] sizes the toolbar for. A screen whose
/// title is larger passes its own size.
const double kAppBarTitleFontSize = 20;

/// Explicit line height of an [AppBarTitleText], so the height reserved by
/// [appBarToolbarHeight] is exact instead of whatever the bundled font's own
/// metrics say (same reasoning as `kBottomNavLabelLineHeight`).
const double kAppBarTitleLineHeight = 1.4;

/// How many lines a title may wrap to before it is cut off.
const int kAppBarTitleMaxLines = 2;

/// Toolbar height that holds [kAppBarTitleMaxLines] lines of a title of
/// [titleFontSize] at the current text scale. At 1.0x (and below) this is
/// exactly [kToolbarHeight], so nothing moves at the default text size.
double appBarToolbarHeight(
  BuildContext context, {
  double titleFontSize = kAppBarTitleFontSize,
}) {
  final double scaled = MediaQuery.textScalerOf(context).scale(titleFontSize);
  if (scaled <= titleFontSize) return kToolbarHeight;
  return math.max(
    kToolbarHeight,
    kAppBarTitleMaxLines * kAppBarTitleLineHeight * scaled,
  );
}

/// An `AppBar` title that wraps instead of ellipsizing. Pair it with
/// [appBarToolbarHeight].
class AppBarTitleText extends StatelessWidget {
  const AppBarTitleText(this.data, {super.key, this.style, this.textAlign});

  final String data;
  final TextStyle? style;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    return Text(
      data,
      style: (style ?? const TextStyle()).copyWith(height: kAppBarTitleLineHeight),
      textAlign: textAlign,
      maxLines: kAppBarTitleMaxLines,
      softWrap: true,
      overflow: TextOverflow.visible,
    );
  }
}
