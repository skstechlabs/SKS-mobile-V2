// Unit tests for `overlayStyleFor`, the app's single
// `SystemUiOverlayStyle` producer (`lib/core/theme/system_overlay.dart`).
//
// Two properties matter, and both are what the field-reported defect
// violated: the system icons are drawn in the INVERSE of the brightness
// behind them (dark icons on the dark canvas was the bug), and the
// navigation bar is painted the same color as the scaffold it continues —
// `colors.background` for the palette being shown, never a fixed one.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spiritual_app/core/theme/design_tokens.dart';
import 'package:spiritual_app/core/theme/system_overlay.dart';

void main() {
  for (final Brightness brightness in Brightness.values) {
    final String paletteName =
        brightness == Brightness.dark ? 'dark' : 'light';
    final Brightness expectedIconBrightness =
        brightness == Brightness.dark ? Brightness.light : Brightness.dark;
    final AppColorTokens colors = (brightness == Brightness.dark
            ? DesignTokens.dark
            : DesignTokens.light)
        .colors;

    group('overlayStyleFor($paletteName)', () {
      final SystemUiOverlayStyle style = overlayStyleFor(brightness);

      test('draws system icons in the inverse of the background', () {
        // Android asks for the icon's brightness...
        expect(style.statusBarIconBrightness, expectedIconBrightness);
        expect(
          style.systemNavigationBarIconBrightness,
          expectedIconBrightness,
        );
        // ...iOS asks for the background's.
        expect(style.statusBarBrightness, brightness);
      });

      test('paints the navigation bar the matching background token', () {
        expect(style.systemNavigationBarColor, colors.background);
      });

      test('leaves the status bar and the nav divider transparent', () {
        expect(style.statusBarColor, Colors.transparent);
        expect(style.systemNavigationBarDividerColor, Colors.transparent);
      });

      test('turns the OS nav-bar contrast scrim off', () {
        expect(style.systemNavigationBarContrastEnforced, isFalse);
      });
    });
  }

  test('the two brightnesses produce different nav-bar colors', () {
    // Guards against a fixed palette creeping back in: if both brightnesses
    // returned the same background, the assertions above would be
    // vacuously satisfied.
    expect(
      overlayStyleFor(Brightness.light).systemNavigationBarColor,
      isNot(overlayStyleFor(Brightness.dark).systemNavigationBarColor),
    );
  });
}
