# Audio Files

Only small, latency-critical sounds are bundled in this folder. Songs (bhajans)
and guided meditation tracks are not bundled. They stream from the CDN using the
`audio_url` returned by the audio API, and are cached on the device after the
first download.

## Bundled files (listed in `pubspec.yaml`):
- `Meditation_start.mp3`, `Meditation_end.mp3` - legacy cue sounds, last fallback tier
- `Meditation_start_english.mp3`, `Meditation_end_english.mp3` - English cue sounds
- `Meditation_start_telugu.mp3`, `Meditation_end_telugu.mp3` - Telugu cue sounds
- `silence_10s.wav` - silent looping keep-alive that holds the audio session open
- `Sivoham_ringtone.mp3` - ringtone preview

## Not bundled (CDN):
- Bhajans / songs
- Guided meditation tracks (10 min, 15 min)

Do not add songs or guided meditations here. They would be shipped in every
APK/AAB/IPA, and the app never reads them from assets.

## Other files:
- `README.md`, `Tables.txt`, `commads.txt`, `Video multilnguage insert queries.txt` are
  notes only and are not bundled.
