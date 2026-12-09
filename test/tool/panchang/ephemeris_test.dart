import 'package:flutter_test/flutter_test.dart';
import '../../../tool/panchang/engine/ephemeris.dart';
import '../../../tool/panchang/engine/julian_day.dart';
import '../../../tool/panchang/engine/sunrise.dart';

void main() {
  group('julianDayUtc', () {
    test('matches the standard epochs', () {
      // Meeus ch. 7 worked examples.
      expect(julianDayUtc(2000, 1, 1, 12.0), closeTo(2451545.0, 1e-6));
      expect(julianDayUtc(1987, 1, 27, 0.0), closeTo(2446822.5, 1e-6));
      expect(julianDayUtc(1957, 10, 4, 19.0 + 26.0 / 60.0),
          closeTo(2436116.31, 1e-2));
    });

    test('2021-01-01 00:00 UT is JD 2459215.5', () {
      // The constant the old home_page.dart called "Jan 13 2021 new moon".
      expect(julianDayUtc(2021, 1, 1), closeTo(2459215.5, 1e-6));
    });
  });

  group('calendarDateFromJulianDay', () {
    test('inverts julianDayUtc across a wide span', () {
      final samples = <List<int>>[
        <int>[1900, 1, 1],
        <int>[1987, 1, 27],
        <int>[2000, 2, 29],
        <int>[2021, 1, 13],
        <int>[2026, 12, 8],
        <int>[2027, 4, 7],
        <int>[2100, 3, 1],
      ];

      for (final sample in samples) {
        final jd = julianDayUtc(sample[0], sample[1], sample[2]);
        final back = calendarDateFromJulianDay(jd);
        expect(back.year, sample[0], reason: 'year for $sample');
        expect(back.month, sample[1], reason: 'month for $sample');
        expect(back.day, sample[2], reason: 'day for $sample');
      }
    });

    test('regression: the old implementation dropped Meeus B = A + 1524', () {
      // The previous home_page.dart `_fromJulianDay` returned 2016-10-30 here,
      // a ~1524-day (4.17-year) backward shift that silently disabled every
      // computed lunar event. See the audit report §2b.
      final back = calendarDateFromJulianDay(2459215.5);
      expect(back.year, 2021);
      expect(back.month, 1);
      expect(back.day, 1);
    });
  });

  group('moonSunElongation', () {
    test('is near 0 degrees at a known new moon', () {
      // New moon 13 Jan 2021, 05:00 UTC.
      final jd = julianDayUtc(2021, 1, 13, 5.0);
      final elongation = moonSunElongation(jd);
      final fromZero = elongation > 180.0 ? 360.0 - elongation : elongation;
      expect(fromZero, lessThan(0.5), reason: 'elongation was $elongation deg');
    });

    test('is near 180 degrees at a known full moon', () {
      // Full moon 28 Jan 2021, 19:16 UTC.
      final jd = julianDayUtc(2021, 1, 28, 19.0 + 16.0 / 60.0);
      expect(moonSunElongation(jd), closeTo(180.0, 0.5));
    });

    test('advances about 12.19 degrees per day', () {
      final jd = julianDayUtc(2027, 6, 1);
      var previous = moonSunElongation(jd);
      final steps = <double>[];
      for (var i = 1; i <= 25; i++) {
        final current = moonSunElongation(jd + i);
        var delta = (current - previous) % 360.0;
        if (delta < 0) delta += 360.0;
        steps.add(delta);
        previous = current;
      }
      final mean = steps.reduce((a, b) => a + b) / steps.length;
      expect(mean, closeTo(12.19, 0.15));
    });
  });

  group('tithiAt', () {
    test('returns 1..30 across a full synodic month', () {
      final jd = julianDayUtc(2027, 3, 1);
      for (var i = 0; i < 30 * 24; i++) {
        final tithi = tithiAt(jd + i / 24.0);
        expect(tithi, inInclusiveRange(1, 30));
      }
    });

    test('tithi 15 brackets a full moon and 30 brackets a new moon', () {
      expect(tithiAt(julianDayUtc(2021, 1, 28, 19.0)), anyOf(15, 16));
      expect(tithiAt(julianDayUtc(2021, 1, 13, 4.0)), anyOf(30, 1));
    });
  });

  group('sunriseJulianDay', () {
    test('Hyderabad sunrise sits in a plausible annual band', () {
      // Hyderabad (17.4 N) sunrise ranges roughly 05:40-06:40 IST.
      final samples = <List<int>>[
        <int>[2027, 1, 15],
        <int>[2027, 4, 7],
        <int>[2027, 6, 21],
        <int>[2027, 10, 29],
        <int>[2027, 12, 13],
      ];
      for (final sample in samples) {
        final clock = sunriseLocalClock(sample[0], sample[1], sample[2]);
        final parts = clock.split(':');
        final minutes = int.parse(parts[0]) * 60 + int.parse(parts[1]);
        expect(minutes, inInclusiveRange(5 * 60 + 30, 6 * 60 + 50),
            reason: 'sunrise $clock on $sample');
      }
    });

    test('latest sunrise is in winter and earliest in late spring', () {
      int minutesOn(int y, int m, int d) {
        final parts = sunriseLocalClock(y, m, d).split(':');
        return int.parse(parts[0]) * 60 + int.parse(parts[1]);
      }

      // Hyderabad's earliest sunrise is in late May / early June, latest in
      // mid-January.
      expect(minutesOn(2027, 6, 5), lessThan(minutesOn(2027, 1, 15)));
    });
  });
}
