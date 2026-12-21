// Option lists for the profile form (native language, "how did you know
// about us").
//
// `value` is the canonical English value saved to the backend; never change
// it for an existing entry. `te` is the Telugu display name. `aliases` are
// other stored forms that map to the option (older app builds saved
// 'తెలుగు (Telugu)', and the OTP login service defaults to 'en').

import '../services/localization_service.dart';

class ProfileOption {
  final String value;
  final String te;
  final List<String> aliases;

  const ProfileOption(this.value, this.te, [this.aliases = const []]);
}

bool _isTelugu() => LocalizationService().currentLocale.languageCode == 'te';

String _labelOf(List<ProfileOption> options, String value) {
  for (final o in options) {
    if (o.value == value) return _isTelugu() ? o.te : o.value;
  }
  return value;
}

String? _matchOf(List<ProfileOption> options, String? stored) {
  final v = stored?.trim();
  if (v == null || v.isEmpty) return null;
  final lower = v.toLowerCase();
  for (final o in options) {
    if (o.value.toLowerCase() == lower || o.te == v) return o.value;
    for (final a in o.aliases) {
      if (a.toLowerCase() == lower) return o.value;
    }
  }
  return null;
}

class NativeLanguages {
  NativeLanguages._();

  static const List<ProfileOption> all = [
    ProfileOption('Telugu', 'తెలుగు', ['te', 'తెలుగు (Telugu)']),
    ProfileOption('Hindi', 'హిందీ', ['hi']),
    ProfileOption('Tamil', 'తమిళం', ['ta']),
    ProfileOption('Kannada', 'కన్నడ', ['kn']),
    ProfileOption('Malayalam', 'మలయాళం', ['ml']),
    ProfileOption('Marathi', 'మరాఠీ', ['mr']),
    ProfileOption('Gujarati', 'గుజరాతీ', ['gu']),
    ProfileOption('Bengali', 'బెంగాలీ', ['bn']),
    ProfileOption('Odia', 'ఒడియా', ['or', 'Oriya']),
    ProfileOption('Punjabi', 'పంజాబీ', ['pa']),
    ProfileOption('Urdu', 'ఉర్దూ', ['ur']),
    ProfileOption('English', 'ఇంగ్లీష్', ['en']),
    ProfileOption('Other', 'ఇతర భాష'),
  ];

  static final List<String> values = [for (final o in all) o.value];

  static String label(String value) => _labelOf(all, value);

  /// Maps a stored value (including older forms) to an option value.
  static String? match(String? stored) => _matchOf(all, stored);
}

class ReferralSources {
  ReferralSources._();

  static const String other = 'Other';

  static const List<ProfileOption> all = [
    ProfileOption('Friends-Family', 'స్నేహితులు / కుటుంబం'),
    ProfileOption('SKS YouTube Videos', 'SKS యూట్యూబ్ వీడియోలు'),
    ProfileOption('Facebook', 'ఫేస్‌బుక్'),
    ProfileOption('Instagram', 'ఇన్‌స్టాగ్రామ్'),
    ProfileOption('Gurudev Interview in PMC', 'PMC లో గురుదేవుల ఇంటర్వ్యూ'),
    ProfileOption('Gurudev Interview in Other Channels',
        'ఇతర ఛానెళ్లలో గురుదేవుల ఇంటర్వ్యూ'),
    ProfileOption(other, 'ఇతరులు'),
  ];

  static final List<String> values = [for (final o in all) o.value];

  static String label(String value) => _labelOf(all, value);

  static String? match(String? stored) => _matchOf(all, stored);
}
