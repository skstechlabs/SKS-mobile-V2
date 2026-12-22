/// Picks the total duration to show for a track.
///
/// Some MP3s have no Xing/Info/VBRI header and start with a low-bitrate frame,
/// so the player estimates the length from the file size at that low bitrate
/// and reports a duration several times too long (e.g. 26:39 for a 3:35 song).
/// When the backend duration ([modelSeconds]) is known, it replaces a
/// [playerDuration] that is missing, zero, or more than 20% longer than it.
/// A shorter player duration is kept as is.
///
/// This is for display and progress only. Seeking and completion still use
/// the player's own timeline.
Duration resolveDisplayDuration({
  required Duration? playerDuration,
  int? modelSeconds,
}) {
  final player = playerDuration ?? Duration.zero;
  if (modelSeconds == null || modelSeconds <= 0) return player;

  final model = Duration(seconds: modelSeconds);
  if (player <= Duration.zero) return model;
  if (player.inMilliseconds > model.inMilliseconds * 1.2) return model;
  return player;
}
