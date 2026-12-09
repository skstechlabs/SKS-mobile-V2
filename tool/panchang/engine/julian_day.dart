/// Julian Day conversions for the panchang engine.
///
/// These replace the `_julianDay` / `_fromJulianDay` helpers that used to live
/// in `lib/features/home/home_page.dart`. The old `_fromJulianDay` was missing
/// Meeus's `B = A + 1524` term, which shifted every converted date backwards by
/// ~1524 days (≈4.17 years) and silently killed the whole lunar-event
/// generator. See `.agents/tasks/panchang-data-source-audit/report.md` §2b.
///
/// Pure Dart on purpose: no `package:flutter` import anywhere under
/// `tool/panchang/engine/`, enforced by
/// `test/tool/panchang/panchang_purity_test.dart`.
library;

/// Julian Day for a UTC calendar date (Meeus, *Astronomical Algorithms*, ch. 7).
///
/// [hour] is the UTC time of day as a fraction of an hour, so 6.5 means
/// 06:30 UTC. Valid for Gregorian dates, which is every date this app shows.
double julianDayUtc(int year, int month, int day, [double hour = 0.0]) {
  var y = year;
  var m = month;
  if (m <= 2) {
    y -= 1;
    m += 12;
  }
  final a = (y / 100).floor();
  final b = 2 - a + (a / 4).floor();
  return (365.25 * (y + 4716)).floor() +
      (30.6001 * (m + 1)).floor() +
      day +
      b -
      1524.5 +
      hour / 24.0;
}

/// Julian Day for [instant], which is converted to UTC first.
double julianDayFromDateTime(DateTime instant) {
  final utc = instant.toUtc();
  final hour = utc.hour +
      utc.minute / 60.0 +
      utc.second / 3600.0 +
      utc.millisecond / 3600000.0;
  return julianDayUtc(utc.year, utc.month, utc.day, hour);
}

/// A calendar date with the time of day kept as a day fraction.
class CalendarDate {
  const CalendarDate(this.year, this.month, this.day, this.dayFraction);

  final int year;
  final int month;
  final int day;

  /// Time of day as a fraction of a day: 0.0 is midnight, 0.5 is noon.
  final double dayFraction;

  /// This date as a UTC [DateTime], including the time of day.
  DateTime toUtcDateTime() {
    final ms = (dayFraction * Duration.millisecondsPerDay).round();
    return DateTime.utc(year, month, day).add(Duration(milliseconds: ms));
  }

  @override
  String toString() => '$year-${_pad(month)}-${_pad(day)}'
      ' (+${dayFraction.toStringAsFixed(5)}d)';

  static String _pad(int v) => v.toString().padLeft(2, '0');
}

/// Inverse of [julianDayUtc] (Meeus, *Astronomical Algorithms*, ch. 7).
///
/// This is the conversion the old `_fromJulianDay` got wrong.
CalendarDate calendarDateFromJulianDay(double jd) {
  final shifted = jd + 0.5;
  final z = shifted.floor();
  final f = shifted - z;

  final int a;
  if (z < 2299161) {
    a = z;
  } else {
    final alpha = ((z - 1867216.25) / 36524.25).floor();
    a = z + 1 + alpha - (alpha / 4).floor();
  }

  final b = a + 1524; // the term the old implementation dropped
  final c = ((b - 122.1) / 365.25).floor();
  final d = (365.25 * c).floor();
  final e = ((b - d) / 30.6001).floor();

  final day = b - d - (30.6001 * e).floor();
  final month = e < 14 ? e - 1 : e - 13;
  final year = month > 2 ? c - 4716 : c - 4715;

  return CalendarDate(year, month, day, f);
}

/// TT − UT in seconds, from the Espenak–Meeus polynomial for 2005–2050.
///
/// The app only ever asks about dates within a year or two of now, so the
/// single 2005–2050 piece is enough; outside that span the value degrades
/// gracefully rather than throwing, because a few seconds of error moves a
/// tithi boundary by well under a minute.
double deltaTSeconds(double jd) {
  final year = 2000.0 + (jd - 2451545.0) / 365.25;
  final t = year - 2000.0;
  return 62.92 + 0.32217 * t + 0.005589 * t * t;
}

/// Terrestrial-Time Julian Day for a Universal-Time Julian Day.
double terrestrialTime(double jdUt) => jdUt + deltaTSeconds(jdUt) / 86400.0;
