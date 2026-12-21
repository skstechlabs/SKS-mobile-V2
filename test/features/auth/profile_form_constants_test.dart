// Unit tests for the profile form's constants and date-of-birth helpers:
// every country / relation / language has an English and a Telugu name,
// values are unique, and DOB parsing and validation follow the rules the
// backend enforces (DD/MM/YYYY, a real date, age 5-120).
import 'package:flutter_test/flutter_test.dart';
import 'package:spiritual_app/core/constants/countries.dart';
import 'package:spiritual_app/core/constants/profile_options.dart';
import 'package:spiritual_app/core/constants/relations.dart';
import 'package:spiritual_app/core/utils/date_of_birth.dart';

void main() {
  group('CountryConstants', () {
    test('lists every country once, each with a Telugu name', () {
      final names = CountryConstants.all.map((c) => c.name).toList();
      // 193 UN members + Vatican City + Palestine + Kosovo + Taiwan.
      expect(names.length, 197);
      expect(names.toSet().length, names.length, reason: 'duplicate country');
      for (final c in CountryConstants.all) {
        expect(c.name.trim(), isNotEmpty);
        expect(c.te.trim(), isNotEmpty, reason: '${c.name} has no Telugu name');
        expect(c.name.length, lessThanOrEqualTo(100),
            reason: 'users.country is NVARCHAR(100)');
      }
    });

    test('includes major countries and India comes first in the picker', () {
      for (final n in ['India', 'United States', 'United Kingdom', 'Australia',
          'Canada', 'Singapore', 'United Arab Emirates', 'Nepal', 'Sri Lanka']) {
        expect(CountryConstants.pickerNames, contains(n));
      }
      expect(CountryConstants.pickerNames.first, 'India');
      expect(CountryConstants.pickerNames.length, CountryConstants.all.length);
    });

    test('search terms include English, Telugu and aliases', () {
      final terms = CountryConstants.searchTerms('United States');
      expect(terms, containsAll(['United States', 'USA', 'America']));
      expect(terms.any((t) => t.contains('అమెరికా')), isTrue);
    });

    test('maps older free-text values to the canonical name', () {
      expect(CountryConstants.match('usa'), 'United States');
      expect(CountryConstants.match(' india '), 'India');
      expect(CountryConstants.match('Burma'), 'Myanmar');
      expect(CountryConstants.match('Atlantis'), isNull);
      expect(CountryConstants.match(''), isNull);
    });
  });

  group('RelationConstants', () {
    test('values are unique and each has a Telugu name', () {
      final values = RelationConstants.values;
      expect(values.toSet().length, values.length, reason: 'duplicate relation');
      for (final r in RelationConstants.all) {
        expect(r.te.trim(), isNotEmpty, reason: '${r.value} has no Telugu name');
        expect(r.value.length, lessThanOrEqualTo(100),
            reason: 'users.referrer_relation is NVARCHAR(100)');
      }
    });

    test('covers family, in-laws and non-family relations', () {
      for (final v in ['Father', 'Mother', 'Husband', 'Wife', 'Son', 'Daughter',
          'Elder Brother', 'Younger Sister', 'Maternal Grandmother',
          "Maternal Uncle (Mother's brother)", 'Father-in-law', 'Daughter-in-law',
          'Cousin Brother', 'Nephew', 'Friend', 'Neighbour', 'Colleague',
          'Fellow Sadhak', 'Other']) {
        expect(RelationConstants.isValid(v), isTrue, reason: v);
      }
      expect(RelationConstants.isValid('Pet'), isFalse);
      expect(RelationConstants.isValid(null), isFalse);
    });

    test('search finds a relation by its Telugu name', () {
      expect(RelationConstants.searchTerms('Maternal Grandmother'),
          contains('అమ్మమ్మ'));
    });
  });

  group('NativeLanguages / ReferralSources', () {
    test('older stored language values map onto the new list', () {
      expect(NativeLanguages.match('English'), 'English');
      expect(NativeLanguages.match('తెలుగు (Telugu)'), 'Telugu');
      expect(NativeLanguages.match('te'), 'Telugu');
      expect(NativeLanguages.match('Klingon'), isNull);
    });

    test('every option has a Telugu name', () {
      for (final o in [...NativeLanguages.all, ...ReferralSources.all]) {
        expect(o.te.trim(), isNotEmpty, reason: o.value);
      }
    });

    test('referral sources keep the values older builds saved', () {
      expect(ReferralSources.values, containsAll([
        'Friends-Family', 'SKS YouTube Videos', 'Facebook', 'Instagram',
        'Gurudev Interview in PMC', 'Gurudev Interview in Other Channels',
        'Other',
      ]));
    });
  });

  group('DateOfBirth', () {
    test('parses real dates and rejects impossible ones', () {
      expect(DateOfBirth.parse('14/05/1990'), DateTime(1990, 5, 14));
      expect(DateOfBirth.parse('29/02/2000'), DateTime(2000, 2, 29));
      expect(DateOfBirth.parse('29/02/2023'), isNull);
      expect(DateOfBirth.parse('31/04/1990'), isNull);
      expect(DateOfBirth.parse('1990-05-14'), isNull);
      expect(DateOfBirth.parse('1/5/1990'), isNull);
    });

    test('formats as DD/MM/YYYY', () {
      expect(DateOfBirth.format(DateTime(1990, 5, 4)), '04/05/1990');
    });

    test('reads the backend ISO value without timezone shifts', () {
      expect(DateOfBirth.fromApi('1990-05-14'), '14/05/1990');
      expect(DateOfBirth.fromApi('1990-05-14T00:00:00.000Z'), '14/05/1990');
      expect(DateOfBirth.fromApi(null), isNull);
      expect(DateOfBirth.fromApi(''), isNull);
    });

    test('age counts only completed years', () {
      final today = DateTime(2026, 12, 21);
      expect(DateOfBirth.ageOn(DateTime(2000, 12, 21), today), 26);
      expect(DateOfBirth.ageOn(DateTime(2000, 12, 22), today), 25);
    });

    test('validate reports which rule failed', () {
      final now = DateTime.now();
      String fmt(DateTime d) => DateOfBirth.format(d);
      expect(DateOfBirth.validate(''), DobError.required);
      expect(DateOfBirth.validate('14-05-1990'), DobError.format);
      expect(DateOfBirth.validate('31/02/1990'), DobError.invalid);
      expect(DateOfBirth.validate(fmt(DateTime(now.year + 1, 1, 1))),
          DobError.future);
      expect(DateOfBirth.validate(fmt(DateTime(now.year - 2, 1, 1))),
          DobError.age);
      expect(DateOfBirth.validate(fmt(DateTime(now.year - 130, 1, 1))),
          DobError.age);
      expect(DateOfBirth.validate(fmt(DateTime(now.year - 30, 6, 15))), isNull);
    });

    test('picker bounds match the age limits', () {
      expect(DateOfBirth.validate(DateOfBirth.format(DateOfBirth.lastAllowed)),
          isNull);
      expect(DateOfBirth.validate(DateOfBirth.format(DateOfBirth.firstAllowed)),
          isNull);
    });
  });

  group('DobInputFormatter', () {
    TextEditingValue type(String text) => DobInputFormatter().formatEditUpdate(
        TextEditingValue.empty, TextEditingValue(text: text));

    test('inserts slashes as digits are typed', () {
      expect(type('1').text, '1');
      expect(type('14').text, '14');
      expect(type('140').text, '14/0');
      expect(type('1405').text, '14/05');
      expect(type('14051990').text, '14/05/1990');
    });

    test('drops non-digits and anything past 8 digits', () {
      expect(type('14/05/1990').text, '14/05/1990');
      expect(type('14a05b19901').text, '14/05/1990');
    });
  });
}
