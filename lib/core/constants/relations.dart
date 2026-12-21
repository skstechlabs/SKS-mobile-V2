// Relationship options for "Referred relation" on the profile form:
// how the person who referred the user is related to them.
//
// `value` is the canonical English value saved to the backend
// (`users.referrer_relation`); never change it for an existing entry.
// `te` is the Telugu display name. `aliases` are extra search terms.
//
// Telugu distinguishes elder and younger siblings and paternal and
// maternal relatives, so those are separate entries. The English values
// say which one is meant (e.g. "Elder Brother", "Paternal Uncle").

import '../services/localization_service.dart';

class RelationOption {
  final String value;
  final String te;
  final List<String> aliases;

  const RelationOption(this.value, this.te, [this.aliases = const []]);
}

class RelationConstants {
  RelationConstants._();

  static const List<RelationOption> all = [
    // Immediate family
    RelationOption('Father', 'తండ్రి', ['Dad', 'Nanna']),
    RelationOption('Mother', 'తల్లి', ['Mom', 'Amma']),
    RelationOption('Husband', 'భర్త', ['Spouse']),
    RelationOption('Wife', 'భార్య', ['Spouse']),
    RelationOption('Son', 'కొడుకు'),
    RelationOption('Daughter', 'కూతురు'),
    RelationOption('Elder Brother', 'అన్నయ్య', ['Brother', 'Anna']),
    RelationOption('Younger Brother', 'తమ్ముడు', ['Brother', 'Thammudu']),
    RelationOption('Elder Sister', 'అక్క', ['Sister', 'Akka']),
    RelationOption('Younger Sister', 'చెల్లెలు', ['Sister', 'Chelli']),
    RelationOption('Stepfather', 'సవతి తండ్రి'),
    RelationOption('Stepmother', 'సవతి తల్లి'),
    RelationOption('Stepson', 'సవతి కొడుకు'),
    RelationOption('Stepdaughter', 'సవతి కూతురు'),
    RelationOption('Stepbrother', 'సవతి సోదరుడు'),
    RelationOption('Stepsister', 'సవతి సోదరి'),

    // Grandparents and grandchildren
    RelationOption('Paternal Grandfather', 'తాతయ్య (నాన్న వైపు)', ['Grandfather', 'Thatha']),
    RelationOption('Paternal Grandmother', 'నానమ్మ', ['Grandmother']),
    RelationOption('Maternal Grandfather', 'తాతయ్య (అమ్మ వైపు)', ['Grandfather', 'Thatha']),
    RelationOption('Maternal Grandmother', 'అమ్మమ్మ', ['Grandmother']),
    RelationOption('Grandson', 'మనవడు'),
    RelationOption('Granddaughter', 'మనవరాలు'),
    RelationOption('Great-grandfather', 'ముత్తాత'),
    RelationOption('Great-grandmother', 'ముత్తవ్వ'),
    RelationOption('Great-grandson', 'మునిమనవడు'),
    RelationOption('Great-granddaughter', 'మునిమనవరాలు'),

    // Uncles and aunts
    RelationOption("Paternal Uncle (Father's elder brother)", 'పెదనాన్న', ['Uncle']),
    RelationOption("Paternal Uncle (Father's younger brother)", 'బాబాయ్', ['Uncle', 'Chinnanna']),
    RelationOption("Paternal Aunt (Father's sister)", 'మేనత్త', ['Aunt', 'Atta']),
    RelationOption("Maternal Uncle (Mother's brother)", 'మేనమామ', ['Uncle', 'Mama']),
    RelationOption("Maternal Aunt (Mother's elder sister)", 'పెద్దమ్మ', ['Aunt']),
    RelationOption("Maternal Aunt (Mother's younger sister)", 'పిన్ని', ['Aunt']),
    RelationOption("Aunt (Father's elder brother's wife)", 'పెద్దమ్మ (పెదనాన్న భార్య)', ['Aunt']),
    RelationOption("Aunt (Father's younger brother's wife)", 'పిన్ని (బాబాయ్ భార్య)', ['Aunt']),
    RelationOption("Aunt (Mother's brother's wife)", 'అత్త (మేనమామ భార్య)', ['Aunt']),
    RelationOption("Uncle (Father's sister's husband)", 'మామయ్య (మేనత్త భర్త)', ['Uncle']),
    RelationOption("Uncle (Mother's elder sister's husband)", 'పెదనాన్న (పెద్దమ్మ భర్త)', ['Uncle']),
    RelationOption("Uncle (Mother's younger sister's husband)", 'బాబాయ్ (పిన్ని భర్త)', ['Uncle']),

    // Cousins, nephews and nieces
    RelationOption('Cousin Brother', 'బావ / వరుసకు అన్న / తమ్ముడు', ['Cousin']),
    RelationOption('Cousin Sister', 'వదిన / వరుసకు అక్క / చెల్లెలు', ['Cousin']),
    RelationOption('Nephew', 'మేనల్లుడు / అన్న కొడుకు'),
    RelationOption('Niece', 'మేనకోడలు / అన్న కూతురు'),

    // In-laws
    RelationOption('Father-in-law', 'మామగారు'),
    RelationOption('Mother-in-law', 'అత్తగారు'),
    RelationOption('Son-in-law', 'అల్లుడు'),
    RelationOption('Daughter-in-law', 'కోడలు'),
    RelationOption('Brother-in-law', 'బావ / బావమరిది / మరిది', ['Bava']),
    RelationOption('Sister-in-law', 'వదిన / మరదలు / ఆడపడుచు', ['Vadina']),
    RelationOption("Co-brother (Wife's sister's husband)", 'తోడల్లుడు', ['Co-brother']),
    RelationOption("Co-sister (Husband's brother's wife)", 'తోడికోడలు', ['Co-sister']),

    // Other family
    RelationOption('Guardian', 'సంరక్షకుడు'),
    RelationOption('Foster Parent', 'పెంపుడు తల్లిదండ్రులు'),
    RelationOption('Adopted Son', 'దత్త పుత్రుడు'),
    RelationOption('Adopted Daughter', 'దత్త పుత్రిక'),
    RelationOption('Other Relative', 'ఇతర బంధువు', ['Relative']),

    // Outside the family
    RelationOption('Friend', 'స్నేహితుడు / స్నేహితురాలు'),
    RelationOption('Best Friend', 'ప్రాణ స్నేహితుడు / స్నేహితురాలు'),
    RelationOption('Neighbour', 'పొరుగువారు', ['Neighbor']),
    RelationOption('Colleague', 'సహోద్యోగి', ['Co-worker']),
    RelationOption('Employer', 'యజమాని', ['Boss']),
    RelationOption('Employee', 'ఉద్యోగి'),
    RelationOption('Business Partner', 'వ్యాపార భాగస్వామి'),
    RelationOption('Classmate', 'సహాధ్యాయి'),
    RelationOption('Teacher', 'ఉపాధ్యాయుడు / గురువు'),
    RelationOption('Student', 'విద్యార్థి'),
    RelationOption('Doctor', 'వైద్యుడు'),
    RelationOption('Fellow Sadhak', 'తోటి సాధకుడు', ['Sadhak', 'Sadhaka']),
    RelationOption('SKS Volunteer', 'SKS స్వచ్ఛంద సేవకుడు', ['Volunteer', 'Sevak']),
    RelationOption('SKS Teacher', 'SKS గురువు / శిక్షకుడు'),
    RelationOption('Acquaintance', 'పరిచయస్తుడు'),
    RelationOption('Other', 'ఇతరులు'),
  ];

  static final Map<String, RelationOption> _byValue = {
    for (final r in all) r.value: r,
  };

  static final List<String> values = [for (final r in all) r.value];

  /// Display name of [value] in the app's current language.
  static String label(String value) {
    final r = _byValue[value];
    if (r == null) return value;
    return LocalizationService().currentLocale.languageCode == 'te'
        ? r.te
        : r.value;
  }

  /// English value, Telugu name and aliases, used for type-to-search.
  static List<String> searchTerms(String value) {
    final r = _byValue[value];
    if (r == null) return [value];
    return [r.value, r.te, ...r.aliases];
  }

  static bool isValid(String? value) =>
      value != null && _byValue.containsKey(value);
}
