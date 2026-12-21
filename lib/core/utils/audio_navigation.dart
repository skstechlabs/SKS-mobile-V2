import 'package:flutter/material.dart';
import '../services/now_playing_state.dart';
import '../../features/audio/now_playing_screen.dart';

/// The currently open NowPlayingScreen route, so other chrome (the footer
/// tabs) can dismiss it. It can live on the shell's nested navigator, where a
/// `go()` to the tab already showing, or to another tab, would otherwise leave
/// it on screen and make the tap look ignored.
Route<void>? _nowPlayingRoute;

/// Dismisses NowPlayingScreen if it is open. Playback is not touched.
void closeNowPlaying() {
  final route = _nowPlayingRoute;
  _nowPlayingRoute = null;
  if (route != null && route.isActive) {
    route.navigator?.removeRoute(route);
  }
}

/// Opens NowPlayingScreen as a slide-up modal from any context.
///
/// Guards against double-push using [nowPlayingVisible].
/// Sets [nowPlayingVisible] to `true` **before** the push so the mini player
/// hides instantly — no orange flash before the full screen appears.
void openNowPlaying(BuildContext context) {
  if (nowPlayingVisible.value) return; // already on screen

  // Hide mini player immediately before route animation starts
  nowPlayingVisible.value = true;

  final route = PageRouteBuilder<void>(
      opaque: false,                       // allows blur/overlay effect
      // token-exempt: no fill at all, the route barrier is see-through
      barrierColor: Colors.transparent,
      pageBuilder: (_, __, ___) => const NowPlayingScreen(),
      transitionsBuilder: (_, anim, __, child) => SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 1),
          end: Offset.zero,
        ).animate(CurvedAnimation(parent: anim, curve: Curves.easeOutCubic)),
        child: child,
      ),
      transitionDuration: const Duration(milliseconds: 320),
  );
  _nowPlayingRoute = route;
  Navigator.of(context, rootNavigator: false).push(route).whenComplete(() {
    if (identical(_nowPlayingRoute, route)) _nowPlayingRoute = null;
    // Safety net — reset flag if the route was popped via gesture without
    // going through NowPlayingScreen.dispose() (e.g. predictive back).
    nowPlayingVisible.value = false;
  });
}
