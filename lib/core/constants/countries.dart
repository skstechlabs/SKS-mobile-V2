// All countries of the world, used by the profile Country picker.
//
// 195 sovereign states (193 UN members plus the two UN observer states,
// Vatican City and Palestine) and Kosovo and Taiwan, which most country
// pickers also list. Sorted alphabetically by English name.
//
// `name` is the canonical English value saved to the backend
// (`users.country`). It must never be translated or changed for an
// existing entry, because saved profiles store this exact string.
// `te` is the Telugu display name. `aliases` are extra search terms
// (old names, short forms) so a user typing "USA" or "Burma" still finds
// the right entry.

import '../services/localization_service.dart';

class CountryOption {
  final String name;
  final String te;
  final List<String> aliases;

  const CountryOption(this.name, this.te, [this.aliases = const []]);
}

class CountryConstants {
  CountryConstants._();

  static const String defaultCountry = 'India';

  static const List<CountryOption> all = [
    CountryOption('Afghanistan', 'ఆఫ్ఘనిస్తాన్'),
    CountryOption('Albania', 'అల్బేనియా'),
    CountryOption('Algeria', 'అల్జీరియా'),
    CountryOption('Andorra', 'అండోరా'),
    CountryOption('Angola', 'అంగోలా'),
    CountryOption('Antigua and Barbuda', 'ఆంటిగ్వా మరియు బార్బుడా'),
    CountryOption('Argentina', 'అర్జెంటీనా'),
    CountryOption('Armenia', 'ఆర్మేనియా'),
    CountryOption('Australia', 'ఆస్ట్రేలియా'),
    CountryOption('Austria', 'ఆస్ట్రియా'),
    CountryOption('Azerbaijan', 'అజర్‌బైజాన్'),
    CountryOption('Bahamas', 'బహామాస్'),
    CountryOption('Bahrain', 'బహ్రెయిన్'),
    CountryOption('Bangladesh', 'బంగ్లాదేశ్'),
    CountryOption('Barbados', 'బార్బడోస్'),
    CountryOption('Belarus', 'బెలారస్'),
    CountryOption('Belgium', 'బెల్జియం'),
    CountryOption('Belize', 'బెలీజ్'),
    CountryOption('Benin', 'బెనిన్'),
    CountryOption('Bhutan', 'భూటాన్'),
    CountryOption('Bolivia', 'బొలీవియా'),
    CountryOption('Bosnia and Herzegovina', 'బోస్నియా మరియు హెర్జెగోవినా'),
    CountryOption('Botswana', 'బోట్స్వానా'),
    CountryOption('Brazil', 'బ్రెజిల్'),
    CountryOption('Brunei', 'బ్రూనై'),
    CountryOption('Bulgaria', 'బల్గేరియా'),
    CountryOption('Burkina Faso', 'బుర్కినా ఫాసో'),
    CountryOption('Burundi', 'బురుండి'),
    CountryOption('Cabo Verde', 'కేప్ వెర్డే', ['Cape Verde']),
    CountryOption('Cambodia', 'కంబోడియా'),
    CountryOption('Cameroon', 'కామెరూన్'),
    CountryOption('Canada', 'కెనడా'),
    CountryOption('Central African Republic', 'సెంట్రల్ ఆఫ్రికన్ రిపబ్లిక్'),
    CountryOption('Chad', 'చాద్'),
    CountryOption('Chile', 'చిలీ'),
    CountryOption('China', 'చైనా'),
    CountryOption('Colombia', 'కొలంబియా'),
    CountryOption('Comoros', 'కొమొరోస్'),
    CountryOption('Congo', 'కాంగో', ['Republic of the Congo', 'Congo-Brazzaville']),
    CountryOption('Costa Rica', 'కోస్టారికా'),
    CountryOption("Côte d'Ivoire", 'ఐవరీ కోస్ట్', ['Ivory Coast', "Cote d'Ivoire"]),
    CountryOption('Croatia', 'క్రొయేషియా'),
    CountryOption('Cuba', 'క్యూబా'),
    CountryOption('Cyprus', 'సైప్రస్'),
    CountryOption('Czechia', 'చెక్ రిపబ్లిక్', ['Czech Republic']),
    CountryOption('Democratic Republic of the Congo', 'డెమొక్రాటిక్ రిపబ్లిక్ ఆఫ్ కాంగో', ['DR Congo', 'DRC', 'Congo-Kinshasa']),
    CountryOption('Denmark', 'డెన్మార్క్'),
    CountryOption('Djibouti', 'జిబూటి'),
    CountryOption('Dominica', 'డొమినికా'),
    CountryOption('Dominican Republic', 'డొమినికన్ రిపబ్లిక్'),
    CountryOption('Ecuador', 'ఈక్వెడార్'),
    CountryOption('Egypt', 'ఈజిప్ట్'),
    CountryOption('El Salvador', 'ఎల్ సాల్వడార్'),
    CountryOption('Equatorial Guinea', 'ఈక్వటోరియల్ గినియా'),
    CountryOption('Eritrea', 'ఎరిట్రియా'),
    CountryOption('Estonia', 'ఎస్టోనియా'),
    CountryOption('Eswatini', 'ఎస్వాటిని', ['Swaziland']),
    CountryOption('Ethiopia', 'ఇథియోపియా'),
    CountryOption('Fiji', 'ఫిజీ'),
    CountryOption('Finland', 'ఫిన్లాండ్'),
    CountryOption('France', 'ఫ్రాన్స్'),
    CountryOption('Gabon', 'గబాన్'),
    CountryOption('Gambia', 'గాంబియా'),
    CountryOption('Georgia', 'జార్జియా'),
    CountryOption('Germany', 'జర్మనీ'),
    CountryOption('Ghana', 'ఘనా'),
    CountryOption('Greece', 'గ్రీస్'),
    CountryOption('Grenada', 'గ్రెనడా'),
    CountryOption('Guatemala', 'గ్వాటెమాల'),
    CountryOption('Guinea', 'గినియా'),
    CountryOption('Guinea-Bissau', 'గినియా-బిస్సావు'),
    CountryOption('Guyana', 'గయానా'),
    CountryOption('Haiti', 'హైతీ'),
    CountryOption('Honduras', 'హోండురాస్'),
    CountryOption('Hungary', 'హంగేరీ'),
    CountryOption('Iceland', 'ఐస్‌లాండ్'),
    CountryOption('India', 'భారతదేశం', ['Bharat', 'Hindustan']),
    CountryOption('Indonesia', 'ఇండోనేషియా'),
    CountryOption('Iran', 'ఇరాన్'),
    CountryOption('Iraq', 'ఇరాక్'),
    CountryOption('Ireland', 'ఐర్లాండ్'),
    CountryOption('Israel', 'ఇజ్రాయెల్'),
    CountryOption('Italy', 'ఇటలీ'),
    CountryOption('Jamaica', 'జమైకా'),
    CountryOption('Japan', 'జపాన్'),
    CountryOption('Jordan', 'జోర్డాన్'),
    CountryOption('Kazakhstan', 'కజకిస్తాన్'),
    CountryOption('Kenya', 'కెన్యా'),
    CountryOption('Kiribati', 'కిరిబాటి'),
    CountryOption('Kosovo', 'కొసావో'),
    CountryOption('Kuwait', 'కువైట్'),
    CountryOption('Kyrgyzstan', 'కిర్గిజ్‌స్తాన్'),
    CountryOption('Laos', 'లావోస్'),
    CountryOption('Latvia', 'లాట్వియా'),
    CountryOption('Lebanon', 'లెబనాన్'),
    CountryOption('Lesotho', 'లెసోతో'),
    CountryOption('Liberia', 'లైబీరియా'),
    CountryOption('Libya', 'లిబియా'),
    CountryOption('Liechtenstein', 'లిక్టెన్‌స్టెయిన్'),
    CountryOption('Lithuania', 'లిథువేనియా'),
    CountryOption('Luxembourg', 'లక్సెంబర్గ్'),
    CountryOption('Madagascar', 'మడగాస్కర్'),
    CountryOption('Malawi', 'మలావి'),
    CountryOption('Malaysia', 'మలేషియా'),
    CountryOption('Maldives', 'మాల్దీవులు'),
    CountryOption('Mali', 'మాలి'),
    CountryOption('Malta', 'మాల్టా'),
    CountryOption('Marshall Islands', 'మార్షల్ దీవులు'),
    CountryOption('Mauritania', 'మౌరిటానియా'),
    CountryOption('Mauritius', 'మారిషస్'),
    CountryOption('Mexico', 'మెక్సికో'),
    CountryOption('Micronesia', 'మైక్రోనేషియా'),
    CountryOption('Moldova', 'మోల్డోవా'),
    CountryOption('Monaco', 'మొనాకో'),
    CountryOption('Mongolia', 'మంగోలియా'),
    CountryOption('Montenegro', 'మాంటెనెగ్రో'),
    CountryOption('Morocco', 'మొరాకో'),
    CountryOption('Mozambique', 'మొజాంబిక్'),
    CountryOption('Myanmar', 'మయన్మార్', ['Burma']),
    CountryOption('Namibia', 'నమీబియా'),
    CountryOption('Nauru', 'నౌరు'),
    CountryOption('Nepal', 'నేపాల్'),
    CountryOption('Netherlands', 'నెదర్లాండ్స్', ['Holland']),
    CountryOption('New Zealand', 'న్యూజిలాండ్'),
    CountryOption('Nicaragua', 'నికరాగ్వా'),
    CountryOption('Niger', 'నైజర్'),
    CountryOption('Nigeria', 'నైజీరియా'),
    CountryOption('North Korea', 'ఉత్తర కొరియా'),
    CountryOption('North Macedonia', 'ఉత్తర మాసిడోనియా', ['Macedonia']),
    CountryOption('Norway', 'నార్వే'),
    CountryOption('Oman', 'ఒమన్'),
    CountryOption('Pakistan', 'పాకిస్తాన్'),
    CountryOption('Palau', 'పలావు'),
    CountryOption('Palestine', 'పాలస్తీనా'),
    CountryOption('Panama', 'పనామా'),
    CountryOption('Papua New Guinea', 'పాపువా న్యూ గినియా'),
    CountryOption('Paraguay', 'పరాగ్వే'),
    CountryOption('Peru', 'పెరూ'),
    CountryOption('Philippines', 'ఫిలిప్పీన్స్'),
    CountryOption('Poland', 'పోలాండ్'),
    CountryOption('Portugal', 'పోర్చుగల్'),
    CountryOption('Qatar', 'ఖతార్'),
    CountryOption('Romania', 'రొమేనియా'),
    CountryOption('Russia', 'రష్యా', ['Russian Federation']),
    CountryOption('Rwanda', 'రువాండా'),
    CountryOption('Saint Kitts and Nevis', 'సెయింట్ కిట్స్ మరియు నెవిస్'),
    CountryOption('Saint Lucia', 'సెయింట్ లూసియా'),
    CountryOption('Saint Vincent and the Grenadines', 'సెయింట్ విన్సెంట్ మరియు గ్రెనడీన్స్'),
    CountryOption('Samoa', 'సమోవా'),
    CountryOption('San Marino', 'శాన్ మారినో'),
    CountryOption('Sao Tome and Principe', 'సావో టోమ్ మరియు ప్రిన్సిపే'),
    CountryOption('Saudi Arabia', 'సౌదీ అరేబియా', ['KSA']),
    CountryOption('Senegal', 'సెనెగల్'),
    CountryOption('Serbia', 'సెర్బియా'),
    CountryOption('Seychelles', 'సీషెల్స్'),
    CountryOption('Sierra Leone', 'సియెర్రా లియోన్'),
    CountryOption('Singapore', 'సింగపూర్'),
    CountryOption('Slovakia', 'స్లొవేకియా'),
    CountryOption('Slovenia', 'స్లోవేనియా'),
    CountryOption('Solomon Islands', 'సోలమన్ దీవులు'),
    CountryOption('Somalia', 'సోమాలియా'),
    CountryOption('South Africa', 'దక్షిణ ఆఫ్రికా'),
    CountryOption('South Korea', 'దక్షిణ కొరియా', ['Korea']),
    CountryOption('South Sudan', 'దక్షిణ సూడాన్'),
    CountryOption('Spain', 'స్పెయిన్'),
    CountryOption('Sri Lanka', 'శ్రీలంక'),
    CountryOption('Sudan', 'సూడాన్'),
    CountryOption('Suriname', 'సురినామ్'),
    CountryOption('Sweden', 'స్వీడన్'),
    CountryOption('Switzerland', 'స్విట్జర్లాండ్'),
    CountryOption('Syria', 'సిరియా'),
    CountryOption('Taiwan', 'తైవాన్'),
    CountryOption('Tajikistan', 'తజికిస్తాన్'),
    CountryOption('Tanzania', 'టాంజానియా'),
    CountryOption('Thailand', 'థాయిలాండ్'),
    CountryOption('Timor-Leste', 'తూర్పు తిమోర్', ['East Timor']),
    CountryOption('Togo', 'టోగో'),
    CountryOption('Tonga', 'టోంగా'),
    CountryOption('Trinidad and Tobago', 'ట్రినిడాడ్ మరియు టొబాగో'),
    CountryOption('Tunisia', 'ట్యునీషియా'),
    CountryOption('Turkey', 'టర్కీ', ['Türkiye', 'Turkiye']),
    CountryOption('Turkmenistan', 'తుర్క్‌మెనిస్తాన్'),
    CountryOption('Tuvalu', 'టువాలు'),
    CountryOption('Uganda', 'ఉగాండా'),
    CountryOption('Ukraine', 'ఉక్రెయిన్'),
    CountryOption('United Arab Emirates', 'యునైటెడ్ అరబ్ ఎమిరేట్స్', ['UAE', 'Dubai']),
    CountryOption('United Kingdom', 'యునైటెడ్ కింగ్‌డమ్', ['UK', 'Britain', 'Great Britain', 'England']),
    CountryOption('United States', 'అమెరికా సంయుక్త రాష్ట్రాలు', ['USA', 'US', 'America', 'United States of America']),
    CountryOption('Uruguay', 'ఉరుగ్వే'),
    CountryOption('Uzbekistan', 'ఉజ్బెకిస్తాన్'),
    CountryOption('Vanuatu', 'వనువాటు'),
    CountryOption('Vatican City', 'వాటికన్ సిటీ', ['Holy See']),
    CountryOption('Venezuela', 'వెనిజులా'),
    CountryOption('Vietnam', 'వియత్నాం'),
    CountryOption('Yemen', 'యెమెన్'),
    CountryOption('Zambia', 'జాంబియా'),
    CountryOption('Zimbabwe', 'జింబాబ్వే'),
  ];

  static final Map<String, CountryOption> _byName = {
    for (final c in all) c.name: c,
  };

  /// Country names for the picker: India first (most users), then the
  /// rest alphabetically.
  static final List<String> pickerNames = [
    defaultCountry,
    for (final c in all)
      if (c.name != defaultCountry) c.name,
  ];

  /// Display name of [name] in the app's current language.
  static String label(String name) {
    final c = _byName[name];
    if (c == null) return name;
    return LocalizationService().currentLocale.languageCode == 'te'
        ? c.te
        : c.name;
  }

  /// English name, Telugu name and aliases, used for type-to-search.
  static List<String> searchTerms(String name) {
    final c = _byName[name];
    if (c == null) return [name];
    return [c.name, c.te, ...c.aliases];
  }

  /// Maps a stored or free-text value (e.g. an older profile saved as
  /// "USA" via the old "Others" field) to a canonical [CountryOption.name].
  /// Returns null when nothing matches.
  static String? match(String? value) {
    final v = value?.trim().toLowerCase();
    if (v == null || v.isEmpty) return null;
    for (final c in all) {
      if (c.name.toLowerCase() == v || c.te == value!.trim()) return c.name;
      for (final a in c.aliases) {
        if (a.toLowerCase() == v) return c.name;
      }
    }
    return null;
  }
}
