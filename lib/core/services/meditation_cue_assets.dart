/// The one place that maps an app language onto a meditation cue filename
/// token (`Meditation_start_<token>.mp3` / `Meditation_end_<token>.mp3`).
///
/// Nothing else in the app may re-derive the cue language.
library;

/// Language code → cue filename token. Add a row here when a cue pair is
/// bundled for a new language.
const Map<String, String> kMeditationCueLanguages = {
  'en': 'english',
  'te': 'telugu',
};

/// Resolves [languageCode] to its cue token, defaulting to `english`.
///
/// The default is load-bearing, not defensive: `LocalizationService.initialize()`
/// restores `Locale(saved)` straight from `SharedPreferences` without checking
/// it against `supportedLocales`, so a stale preference from an older build
/// (e.g. `hi`) still reaches this function and must get the English cues rather
/// than silence.
String meditationCueLanguage(String languageCode) =>
    kMeditationCueLanguages[languageCode] ?? 'english';
