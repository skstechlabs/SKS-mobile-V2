// The app's single `SystemUiOverlayStyle` producer.
//
// Status-bar and navigation-bar chrome is a color decision like any other,
// so it comes from the same token contract as the pixels below it
// (`design_tokens.dart`). Keeping one producer is what makes an in-app
// theme change and an OS theme change land identically: a widget that mixes
// its own style — an `AppBar.systemOverlayStyle`, or an imperative
// `SystemChrome.setSystemUIOverlayStyle` — wins over the ancestor
// `AnnotatedRegion`, which is how dark status-bar icons ended up on the
// dark canvas.
//
// `AppBar.systemOverlayStyle` and `SystemChrome.setSystemUIOverlayStyle`
// are reserved to `main.dart` plus the two documented full-bleed-media
// screens, which must restore the themed style on `dispose()`.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'design_tokens.dart';

/// The overlay style for a [brightness], built from that palette's tokens.
SystemUiOverlayStyle overlayStyleFor(Brightness brightness) {
  final AppColorTokens colors = (brightness == Brightness.dark
          ? DesignTokens.dark
          : DesignTokens.light)
      .colors;
  // Android (`statusBarIconBrightness`/`systemNavigationBarIconBrightness`)
  // wants the *icon's* brightness — the inverse of the background.
  final Brightness iconBrightness =
      brightness == Brightness.dark ? Brightness.light : Brightness.dark;
  return SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: iconBrightness,
    // iOS (`statusBarBrightness`) wants the *background's* brightness.
    statusBarBrightness: brightness,
    systemNavigationBarColor: colors.background,
    systemNavigationBarIconBrightness: iconBrightness,
    systemNavigationBarDividerColor: Colors.transparent,
    // Android 15+ (targetSdk 36) ignores systemNavigationBarColor and
    // forces edge-to-edge, which otherwise makes the OS paint its own
    // translucent contrast scrim over the real nav-bar inset — showing as a
    // Scaffold-background-colored strip below our footer under 3-button
    // navigation. This is the one Flutter-level switch (per flutter/engine
    // PlatformPlugin's own edge-to-edge comment) that actually turns that
    // scrim off on every Android version/nav mode, unlike the native
    // WindowCompat call alone.
    systemNavigationBarContrastEnforced: false,
  );
}
