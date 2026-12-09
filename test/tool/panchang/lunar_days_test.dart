/// Accuracy tests for the lunar-day engine.
///
/// Expectations are dates published by independent panchangams, used here as
/// golden fixtures. Where two publishers disagree the date is excluded from the
/// strict assertions and listed in the `contested` test instead, because a
/// one-day split reflects a difference in observance rule rather than an error
/// in the astronomy.
///
/// Sources (content rephrased for licensing compliance):
///   Amavasya 2027  https://astroera.in/amavasya-2027-dates/
///                  https://www.ganeshaspeaks.com/predictions/festivals/amavasya/
///   Purnima 2027   https://astroera.in/purnima-2027-dates/
///                  https://hindutone.com/festivals/purnima-2027-dates-list/
///   Ekadashi 2027  https://hindutone.com/festivals/ekadashi-2027-list-dates/
///                  https://astroera.in/ekadashi-2027-list/
///                  https://www.mpanchang.com/vrats/ekadashi-dates-2027/
///   Dec 2026       https://hindutone.com/festivals/december-2026-hindu-festivals-dates-rituals-significance/
///                  https://hindutone.com/festivals/karthika-masam-2026-calendar-day-by-day/
library;

import 'package:flutter_test/flutter_test.dart';
import '../../../tool/panchang/engine/lunar_days.dart';

/// All lunar days the engine produces for the audited window.
late List<LunarDay> window;

List<DateTime> _of(LunarDayKind kind) => window
    .where((d) => d.kind == kind)
    .map((d) => d.date)
    .toList(growable: false);

List<DateTime> _inYear(LunarDayKind kind, int year) =>
    _of(kind).where((d) => d.year == year).toList(growable: false);

DateTime _d(int y, int m, int day) => DateTime(y, m, day);

/// Renders the engine's entries within a week of [expected], so a failure
/// shows what the engine actually thought instead of just "not found".
String _nearby(LunarDayKind kind, DateTime expected) {
  final near = window.where(
      (d) => d.kind == kind && d.date.difference(expected).inDays.abs() <= 7);
  if (near.isEmpty) return 'no $kind within 7 days';
  return near
      .map((d) => '${d.date.year}-${d.date.month}-${d.date.day}'
          ' (tithi ${d.tithi}, ${d.minutesFromSunriseToBoundary.toStringAsFixed(0)}'
          ' min from boundary)')
      .join(', ');
}

void expectPresent(LunarDayKind kind, DateTime expected) {
  expect(_of(kind), contains(expected),
      reason: 'expected $kind on $expected; engine gave: '
          '${_nearby(kind, expected)}');
}

void main() {
  setUpAll(() {
    // One scan, reused by every test: the engine walks sunrise per day and
    // this window is ~400 days.
    window = lunarDaysBetween(DateTime(2026, 11, 1), DateTime(2027, 12, 31));
  });

  group('Amavasya (tithi 30)', () {
    test('matches published 2027 dates', () {
      for (final expected in <DateTime>[
        _d(2027, 1, 7),
        _d(2027, 2, 6),
        _d(2027, 3, 8),
        _d(2027, 8, 2),
        _d(2027, 10, 29), // Diwali
        _d(2027, 12, 27),
      ]) {
        expectPresent(LunarDayKind.amavasya, expected);
      }
    });

    test('there are 13 in 2027', () {
      expect(_inYear(LunarDayKind.amavasya, 2027).length, 13);
    });

    test('matches Karthika Amavasya 2026', () {
      expectPresent(LunarDayKind.amavasya, _d(2026, 12, 8));
    });
  });

  group('Pournami (tithi 15)', () {
    test('matches published 2027 dates', () {
      for (final expected in <DateTime>[
        _d(2027, 1, 22), // Pausha, first of 2027
        _d(2027, 2, 20), // February, a kshaya tithi — rule 2
        _d(2027, 7, 18), // Guru Purnima
        _d(2027, 12, 13), // Margashirsha, last of 2027
      ]) {
        expectPresent(LunarDayKind.pournami, expected);
      }
    });

    test('there are 12 in 2027', () {
      expect(_inYear(LunarDayKind.pournami, 2027).length, 12);
    });

    test('matches Karthika Pournami 2026', () {
      expectPresent(LunarDayKind.pournami, _d(2026, 11, 24));
    });
  });

  group('Ekadashi (tithi 11 and 26)', () {
    test('matches published 2027 dates', () {
      for (final expected in <DateTime>[
        _d(2027, 1, 3), // Saphala
        _d(2027, 6, 14), // Nirjala
        _d(2027, 6, 30), // Yogini
        _d(2027, 7, 14), // Devshayani
        _d(2027, 11, 10), // Devutthana
        _d(2027, 12, 23), // Saphala
      ]) {
        expectPresent(LunarDayKind.ekadashi, expected);
      }
    });

    test('there are 25 in 2027', () {
      expect(_inYear(LunarDayKind.ekadashi, 2027).length, 25);
    });

    test('matches Dec 2026 Ekadashis', () {
      expectPresent(LunarDayKind.ekadashi, _d(2026, 12, 4)); // Utpanna
      expectPresent(LunarDayKind.ekadashi, _d(2026, 12, 20)); // Vaikunta
    });
  });

  group('Masa Shivaratri (tithi 29)', () {
    test('matches Karthika Masa Shivaratri 2026', () {
      expectPresent(LunarDayKind.masaShivaratri, _d(2026, 12, 7));
    });

    test('occurs once per lunar month, matching the Amavasya count', () {
      expect(_inYear(LunarDayKind.masaShivaratri, 2027).length,
          _inYear(LunarDayKind.amavasya, 2027).length);
    });

    test('falls exactly one day before an Amavasya, always', () {
      // The defining property, and the reason this kind is derived from
      // Amavasya rather than placed by tithi-at-sunrise. Under the sunrise
      // rule a kshaya Amavasya could land on the same civil date as the
      // Chaturdashi (February 2025 is a real case), breaking this invariant.
      final amavasyaDates = _of(LunarDayKind.amavasya).toSet();
      final shivaratris = _of(LunarDayKind.masaShivaratri);
      expect(shivaratris, isNotEmpty);

      for (final shivaratri in shivaratris) {
        expect(
          amavasyaDates.contains(shivaratri.add(const Duration(days: 1))),
          isTrue,
          reason: 'Masa Shivaratri $shivaratri is not the day before an '
              'Amavasya',
        );
      }
    });

    test('is never on the same date as an Amavasya', () {
      final amavasyaDates = _of(LunarDayKind.amavasya).toSet();
      for (final shivaratri in _of(LunarDayKind.masaShivaratri)) {
        expect(amavasyaDates.contains(shivaratri), isFalse,
            reason: 'Masa Shivaratri collided with its Amavasya on '
                '$shivaratri');
      }
    });

    test('holds the day-before rule across a five-year span', () {
      // Widened deliberately: the February 2025 collision only shows up
      // outside the main audit window.
      final wide =
          lunarDaysBetween(DateTime(2025, 1, 1), DateTime(2029, 12, 31));
      final amavasyaDates = wide
          .where((d) => d.kind == LunarDayKind.amavasya)
          .map((d) => d.date)
          .toSet();
      final shivaratris =
          wide.where((d) => d.kind == LunarDayKind.masaShivaratri).toList();

      expect(shivaratris.length, greaterThan(55));
      for (final s in shivaratris) {
        expect(
            amavasyaDates.contains(s.date.add(const Duration(days: 1))), isTrue,
            reason: '$s is not the day before an Amavasya');
      }
    });

    test('February 2025 lands on the 26th, not the 27th', () {
      // Published Maha Shivaratri 2025 is 26 February, the night before the
      // 27 February Amavasya. The sunrise rule put it on the 27th.
      final wide = lunarDaysBetween(DateTime(2025, 2, 1), DateTime(2025, 3, 5));
      final shivaratri = wide
          .where((d) => d.kind == LunarDayKind.masaShivaratri)
          .map((d) => d.date)
          .toList();
      expect(shivaratri, contains(_d(2025, 2, 26)));
      expect(shivaratri, isNot(contains(_d(2025, 2, 27))));
    });
  });

  group('structural invariants', () {
    test('dates are non-decreasing', () {
      for (var i = 1; i < window.length; i++) {
        expect(window[i].date.isBefore(window[i - 1].date), isFalse,
            reason: '${window[i]} precedes ${window[i - 1]}');
      }
    });

    test('two observances share a date only by a non-sunrise rule', () {
      // A shared date is legitimate but only for a documented reason: either
      // one entry is a kshaya tithi, or it is the derived Masa Shivaratri.
      // June 2027 is a real case — the derived Shivaratri on the 3rd shares
      // that date with the tithi-28 Pradosham.
      for (var i = 1; i < window.length; i++) {
        if (window[i].date != window[i - 1].date) continue;

        const nonSunrise = <TithiDayRule>{
          TithiDayRule.skippedTithi,
          TithiDayRule.nightBeforeAmavasya,
        };
        expect(
          nonSunrise.contains(window[i].rule) ||
              nonSunrise.contains(window[i - 1].rule),
          isTrue,
          reason: 'two sunrise-rule entries on one date: '
              '${window[i - 1]} and ${window[i]}',
        );
        expect((window[i].tithi - window[i - 1].tithi).abs(), 1,
            reason: 'shared date must involve adjacent tithis: '
                '${window[i - 1]} and ${window[i]}');
      }
    });

    test('no kind repeats on consecutive days', () {
      for (var i = 1; i < window.length; i++) {
        if (window[i].kind == window[i - 1].kind) {
          expect(window[i].date.difference(window[i - 1].date).inDays,
              greaterThan(1),
              reason: 'adhika tithi not de-duplicated around ${window[i]}');
        }
      }
    });

    test('every entry carries a tithi that maps back to its kind', () {
      for (final day in window) {
        expect(lunarDayKindForTithi(day.tithi), day.kind);
      }
    });

    test('an empty or inverted range yields no entries', () {
      expect(lunarDaysBetween(DateTime(2027, 5, 10), DateTime(2027, 5, 9)),
          isEmpty);
    });

    test('a single-day range never throws', () {
      expect(
          () => lunarDaysBetween(DateTime(2027, 5, 10), DateTime(2027, 5, 10)),
          returnsNormally);
    });
  });

  group('dates where published observance rules diverge from tithi-at-sunrise',
      () {
    // Each of these is within one day of a published date. The gap is a
    // difference of observance rule, not of astronomy: this engine uses the
    // tithi running at sunrise, while the named observance below is fixed by
    // a different time of day. Assert the pair so a real astronomical
    // regression (a two-day or larger shift) still fails the suite.
    //
    // A community that follows the published date should add it as a
    // `spiritual_calendar_events` row, which overrides the computed entry.

    void expectWithinOneDay(
      LunarDayKind kind,
      DateTime published,
      String why,
    ) {
      final dates = _of(kind);
      final matched =
          dates.any((d) => d.difference(published).inDays.abs() <= 1);
      expect(matched, isTrue,
          reason: '$why — engine gave: ${_nearby(kind, published)}');
    }

    test('Mahalaya (Sarva Pitru) Amavasya 2027-09-29', () {
      // Fixed by aparahna (afternoon) kala because tarpan is an afternoon
      // rite, so it falls a day before the sunrise-rule Amavasya.
      expectWithinOneDay(LunarDayKind.amavasya, _d(2027, 9, 29),
          'Mahalaya uses aparahna kala, not sunrise');
    });

    test('Sharad Purnima 2027-10-14', () {
      // A night observance: the full moon of the night of 14-15 October. The
      // tithi-at-sunrise date is the 15th.
      expectWithinOneDay(LunarDayKind.pournami, _d(2027, 10, 14),
          'Sharad Purnima is observed at night, not at sunrise');
    });

    test('Pausha Putrada Ekadashi 2027-01-18', () {
      // Single-source date. Tithi 11 begins after sunrise on the 18th and
      // ends shortly after sunrise on the 19th, so it predominates on the
      // 18th but is only current at sunrise on the 19th. Smarta and
      // Vaishnava practice split here.
      expectWithinOneDay(
          LunarDayKind.ekadashi,
          _d(2027, 1, 18),
          'Ekadashi observance rules split when the tithi starts after '
          'sunrise');
    });

    test('Karthika Pournami 2027 lands on 13 or 14 November', () {
      // mypanchang says Saturday 13 Nov (Varanasi, Bangalore); hindutone says
      // Sunday 14 Nov.
      expectWithinOneDay(LunarDayKind.pournami, _d(2027, 11, 13),
          'publishers disagree by one day');
    });
  });

  group('boundary reporting', () {
    test('marginal days are flagged rather than silently asserted', () {
      final marginal = window.where((d) => d.isBoundaryMarginal).toList();
      // Informational: these are the dates an authoritative panchangam could
      // legitimately place a day either side. Keep the count small; a large
      // number would mean the boundary metric is miscomputed.
      expect(marginal.length, lessThan(window.length ~/ 4),
          reason: 'too many marginal days: '
              '${marginal.map((d) => d.toString()).join(', ')}');
    });
  });
}
