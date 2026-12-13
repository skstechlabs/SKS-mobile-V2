// Test helpers that measure what a widget ACTUALLY painted.
//
// The field-reported defect (`.agents/tasks/dark-theme-overhaul/`) was not
// a wrong token value — every token measured fine in isolation. It was a
// wrong PAIRING: a fixed light panel with a theme-derived text color on
// top of it. A test that re-asserts the token table cannot see that, and
// none of the existing colour tests did.
//
// So these helpers read the resolved foreground off the `RenderParagraph`
// (i.e. the merged, effective `TextStyle` the text is painted with, not
// the partial style the call site happened to pass) and the resolved
// background off the nearest enclosing `DecoratedBox` — which is what a
// `Container(decoration: …)` builds — and hand both to the production
// `contrastRatio()`. A pump in each theme then measures a live ratio.
library;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// The color [finder]'s text is actually painted with.
///
/// Read off the render object rather than the `Text` widget, so a style
/// inherited from `DefaultTextStyle`/`textTheme` is included.
Color renderedTextColor(WidgetTester tester, Finder finder) {
  final RenderParagraph paragraph =
      tester.renderObject<RenderParagraph>(finder);
  final Color? color = paragraph.text.style?.color;
  expect(color, isNotNull,
      reason: 'the rendered text carries no resolved color, so nothing can '
          'be measured against its background');
  return color!;
}

/// The flat fill of the nearest enclosing decorated box, or `null` when
/// every ancestor up to the root paints a gradient or nothing at all.
///
/// A fully transparent fill is skipped rather than returned: it paints no
/// pixels, so it is not the background anything is read against (several
/// tap-target wrappers in this app use `Container(color:
/// Colors.transparent)` purely to make a hit-test region opaque).
Color? nearestFlatBackground(WidgetTester tester, Finder finder) {
  Color? found;
  tester.element(finder).visitAncestorElements((Element ancestor) {
    final Widget widget = ancestor.widget;
    if (widget is DecoratedBox) {
      final Decoration decoration = widget.decoration;
      if (decoration is BoxDecoration &&
          decoration.color != null &&
          decoration.color!.a > 0) {
        found = decoration.color;
        return false;
      }
    }
    if (widget is ColoredBox && widget.color.a > 0) {
      found = widget.color;
      return false;
    }
    return true;
  });
  return found;
}

/// The flat fill of the nearest enclosing decorated box, failing the test
/// when there is none.
Color requireFlatBackground(WidgetTester tester, Finder finder) {
  final Color? background = nearestFlatBackground(tester, finder);
  expect(background, isNotNull,
      reason: 'no enclosing DecoratedBox/ColoredBox paints a flat fill, so '
          'this text has no measurable background');
  return background!;
}
