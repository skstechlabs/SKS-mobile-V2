/// The recurring lunar observances, computed rather than stored.
///
/// Pournami, Amavasya, Ekadashi, Pradosham and Masa Shivaratri are each a pure
/// function of tithi, so they are derived here and never read from the
/// database. That split is deliberate: these days need no yearly data entry and
/// cannot go stale, while named festivals (Ugadi, Sankranti, Diwali, Gurudev's
/// Jayanti) stay in `spiritual_calendar_events` where a human can correct them
/// without an app release.
///
/// It also removes a duplication hazard. The old `home_page.dart` generated its
/// own lunar days *and* appended whatever the API returned, with no
/// de-duplication, so any `lunar` / `ekadashi` / `pradosham` /
/// `masa_sivaratri` row in the database would have rendered twice. See
/// `.agents/tasks/panchang-data-source-audit/report.md` §2a.
///
/// ## How a tithi is assigned to a civil day
///
/// A tithi is a 12° arc of Moon−Sun elongation, so it lasts anywhere from
/// about 19 to about 26 hours and does not line up with a civil day. This
/// engine works on tithi *spans* and applies one documented rule:
///
///   1. If a sunrise falls inside the span, the observance is on the date of
///      the first such sunrise. This is the ordinary case and the standard
///      `tithi at sunrise` convention.
///   2. If no sunrise falls inside the span — a *kshaya* or skipped tithi,
///      which begins after one sunrise and ends before the next — the
///      observance is on the date the span begins.
///
/// Rule 2 matters. Without it, February 2027 has no Pournami at all, because
/// tithi 15 that month starts after sunrise and ends before the next one.
///
/// [LunarDayKind.masaShivaratri] is the one exception to both rules. It is a
/// night observance, so it is derived as the civil day immediately before each
/// Amavasya rather than from the tithi running at sunrise. See the note on
/// that enum constant.
///
/// Published panchangams sometimes differ from this by one day, because
/// observance rules differ between traditions (whether a tithi must be
/// uncontaminated by the previous one, whether the day it *predominates* wins,
/// and the Smarta versus Vaishnava split on Ekadashi). Those are differences of
/// rule, not of astronomy. A community that follows a different rule should
/// override the specific dates as database rows, which always win over a
/// computed day.
///
/// Pure Dart. No `package:flutter` import.
library;

import 'ephemeris.dart';
import 'julian_day.dart';
import 'sunrise.dart';

// `lunarDaysBetween` takes a `ReferenceLocation`, so callers need these names
// from the same import rather than reaching into `sunrise.dart` themselves.
export 'sunrise.dart' show ReferenceLocation, hyderabad;

/// A recurring observance fixed by tithi alone.
enum LunarDayKind {
  /// Full moon, tithi 15.
  pournami,

  /// New moon, tithi 30.
  amavasya,

  /// Eleventh tithi of either paksha (11 or 26).
  ekadashi,

  /// Thirteenth tithi of either paksha (13 or 28).
  pradosham,

  /// Krishna Chaturdashi, the night before the new moon.
  ///
  /// This one is **not** placed by the tithi-at-sunrise rule. Shivaratri is a
  /// night observance — the name means "night of Shiva" — and the tradition
  /// fixes it by *nishita kala*, the midnight during which Chaturdashi runs,
  /// not by sunrise. So it is derived as the civil day immediately before each
  /// Amavasya, which is both what the observance means and what a reader
  /// scanning the list expects to see.
  ///
  /// Deriving it also removes an edge case. When the Amavasya tithi is kshaya
  /// it can be assigned to the same civil date as the Chaturdashi at sunrise,
  /// and a sunrise-rule Masa Shivaratri then collides with its own Amavasya.
  /// February 2025 is a real instance: tithi 29 ran at sunrise on the 27th and
  /// tithi 30 began and ended between the sunrises of the 27th and 28th, so
  /// both landed on 2025-02-27. Published calendars put that Shivaratri on the
  /// 26th.
  masaShivaratri,
}

/// How an observance was mapped onto a civil date.
enum TithiDayRule {
  /// A sunrise fell inside the tithi span. The ordinary case.
  currentAtSunrise,

  /// The span began and ended between two sunrises, so it was assigned to the
  /// date it began. A *kshaya* tithi.
  skippedTithi,

  /// Fixed as the civil day immediately before an Amavasya, rather than by
  /// the tithi running at sunrise. Used only for [LunarDayKind.masaShivaratri]
  /// — see the note on that constant.
  nightBeforeAmavasya,
}

/// One observance on one civil date.
class LunarDay {
  const LunarDay({
    required this.date,
    required this.kind,
    required this.tithi,
    required this.rule,
    required this.minutesFromSunriseToBoundary,
  });

  /// Local civil date at midnight, so it compares cleanly against
  /// `DateTime` windows built from the current time.
  final DateTime date;

  final LunarDayKind kind;

  /// Tithi number, 1..30.
  final int tithi;

  /// Which assignment rule produced [date].
  final TithiDayRule rule;

  /// Distance from that date's sunrise to the nearer end of the tithi span, in
  /// minutes. Negative is not possible; a skipped tithi reports 0.
  ///
  /// Small values mark a date an authoritative panchangam could legitimately
  /// place on the adjacent day.
  final double minutesFromSunriseToBoundary;

  /// True when the span boundary sits within half an hour of sunrise, so the
  /// civil date is sensitive to the observance rule in use.
  bool get isBoundaryMarginal =>
      rule == TithiDayRule.skippedTithi || minutesFromSunriseToBoundary < 30.0;

  @override
  String toString() =>
      '${date.year}-${_pad(date.month)}-${_pad(date.day)} ${kind.name} '
      '(tithi $tithi, ${rule.name}, '
      '${minutesFromSunriseToBoundary.toStringAsFixed(0)} min)';

  static String _pad(int value) => value.toString().padLeft(2, '0');
}

/// Maps a tithi number to an observance, or `null` for the ordinary tithis
/// that carry no entry in this app's calendar.
LunarDayKind? lunarDayKindForTithi(int tithi) {
  switch (tithi) {
    case 11:
    case 26:
      return LunarDayKind.ekadashi;
    case 13:
    case 28:
      return LunarDayKind.pradosham;
    case 15:
      return LunarDayKind.pournami;
    case 29:
      return LunarDayKind.masaShivaratri;
    case 30:
      return LunarDayKind.amavasya;
    default:
      return null;
  }
}

/// A single tithi occurrence, bounded by the instants its elongation arc
/// begins and ends.
class _TithiSpan {
  const _TithiSpan(this.tithi, this.startJd, this.endJd);

  final int tithi;
  final double startJd;
  final double endJd;
}

/// Signed difference between the elongation at [jd] and [targetDegrees],
/// folded into `(-180, 180]` so it changes sign exactly at the target.
double _signedGap(double jd, double targetDegrees) {
  return ((moonSunElongation(jd) - targetDegrees + 540.0) % 360.0) - 180.0;
}

/// Instant where the elongation reaches [targetDegrees], given a bracket
/// `[lo, hi]` across which [_signedGap] changes from negative to positive.
double _bisectCrossing(double lo, double hi, double targetDegrees) {
  var low = lo;
  var high = hi;
  // 40 halvings of a 30-minute bracket resolves far below a millisecond.
  for (var i = 0; i < 40; i++) {
    final mid = (low + high) / 2.0;
    if (_signedGap(mid, targetDegrees) < 0) {
      low = mid;
    } else {
      high = mid;
    }
  }
  return (low + high) / 2.0;
}

/// Elongation at which tithi [tithi] ends. Tithi `k` covers
/// `[(k-1)*12, k*12)`, and tithi 30 ends at 360° which is 0°.
double _endElongationOf(int tithi) => (tithi % 30) * 12.0;

/// Every complete tithi span overlapping `[fromJd, toJd]`.
List<_TithiSpan> _tithiSpans(double fromJd, double toJd) {
  // 30-minute coarse steps. A tithi never lasts less than ~18 hours, so a
  // step can never skip a whole span.
  const double coarseStep = 1.0 / 48.0;

  final spans = <_TithiSpan>[];
  var jd = fromJd;
  var tithi = tithiAt(jd);
  var spanStart = fromJd;
  var haveCompleteSpan = false;

  while (jd < toJd) {
    final next = jd + coarseStep;
    final nextTithi = tithiAt(next);

    if (nextTithi != tithi) {
      final boundary = _bisectCrossing(jd, next, _endElongationOf(tithi));
      // The first span is clipped by fromJd, so its start is unknown. Drop it.
      if (haveCompleteSpan) {
        spans.add(_TithiSpan(tithi, spanStart, boundary));
      }
      haveCompleteSpan = true;
      spanStart = boundary;
      tithi = nextTithi;
    }

    jd = next;
  }

  return spans;
}

/// The local civil date containing the instant [jd].
DateTime _civilDate(double jd, ReferenceLocation location) {
  final shifted = jd + location.utcOffsetHours / 24.0;
  final calendar = calendarDateFromJulianDay(shifted);
  return DateTime(calendar.year, calendar.month, calendar.day);
}

/// Applies the two assignment rules documented on this library.
LunarDay? _assign(
  _TithiSpan span,
  LunarDayKind kind,
  ReferenceLocation location,
) {
  var candidate = _civilDate(span.startJd, location);

  // A span is under 26 hours, so it can only ever contain the sunrise of the
  // date it starts on or the following date. Three passes is slack.
  for (var i = 0; i < 3; i++) {
    final sunrise = sunriseJulianDay(
      candidate.year,
      candidate.month,
      candidate.day,
      location: location,
    );

    if (sunrise != null && sunrise >= span.startJd && sunrise < span.endJd) {
      final fromStart = (sunrise - span.startJd) * 1440.0;
      final toEnd = (span.endJd - sunrise) * 1440.0;
      return LunarDay(
        date: candidate,
        kind: kind,
        tithi: span.tithi,
        rule: TithiDayRule.currentAtSunrise,
        minutesFromSunriseToBoundary: fromStart < toEnd ? fromStart : toEnd,
      );
    }

    candidate = candidate.add(const Duration(days: 1));
  }

  // Kshaya tithi: no sunrise inside the span.
  return LunarDay(
    date: _civilDate(span.startJd, location),
    kind: kind,
    tithi: span.tithi,
    rule: TithiDayRule.skippedTithi,
    minutesFromSunriseToBoundary: 0.0,
  );
}

/// Every lunar observance whose civil date falls in `[from, to]`, ascending.
///
/// Both bounds are read as local civil dates; the time of day is ignored.
List<LunarDay> lunarDaysBetween(
  DateTime from,
  DateTime to, {
  ReferenceLocation location = hyderabad,
}) {
  final start = DateTime(from.year, from.month, from.day);
  final end = DateTime(to.year, to.month, to.day);
  if (end.isBefore(start)) return const <LunarDay>[];

  // Widen by two days at each end so a span straddling a bound is still
  // complete, then filter the results back to the requested window.
  final fromJd = julianDayUtc(start.year, start.month, start.day) -
      2.0 -
      location.utcOffsetHours / 24.0;
  final toJd = julianDayUtc(end.year, end.month, end.day) +
      2.0 -
      location.utcOffsetHours / 24.0;

  // Pass 1: place every sunrise-ruled observance, over the widened window so
  // an Amavasya just past `end` is still available to derive from.
  final placed = <LunarDay>[];
  for (final span in _tithiSpans(fromJd, toJd)) {
    final kind = lunarDayKindForTithi(span.tithi);
    if (kind == null) continue;
    // Tithi 29 is handled in pass 2, not here.
    if (kind == LunarDayKind.masaShivaratri) continue;

    final day = _assign(span, kind, location);
    if (day != null) placed.add(day);
  }

  // Pass 2: Masa Shivaratri is the civil day before each Amavasya. It
  // inherits the Amavasya's boundary margin, because if that date is
  // uncertain then so is the night before it.
  final amavasyaDays = placed
      .where((d) => d.kind == LunarDayKind.amavasya)
      .toList(growable: false);

  for (final amavasya in amavasyaDays) {
    placed.add(LunarDay(
      date: amavasya.date.subtract(const Duration(days: 1)),
      kind: LunarDayKind.masaShivaratri,
      tithi: 29,
      rule: TithiDayRule.nightBeforeAmavasya,
      minutesFromSunriseToBoundary: amavasya.minutesFromSunriseToBoundary,
    ));
  }

  final days = placed
      .where((d) => !d.date.isBefore(start) && !d.date.isAfter(end))
      .toList();

  days.sort((a, b) {
    final byDate = a.date.compareTo(b.date);
    // On a shared date, order by tithi so Shivaratri precedes its Amavasya.
    return byDate != 0 ? byDate : a.tithi.compareTo(b.tithi);
  });
  return days;
}

/// The tithi running at sunrise on [date], 1..30, or `-1` if the reference
/// observer has no sunrise that day.
int tithiOnDate(DateTime date, {ReferenceLocation location = hyderabad}) {
  final sunrise = sunriseJulianDay(
    date.year,
    date.month,
    date.day,
    location: location,
  );
  if (sunrise == null) return -1;
  return tithiAt(sunrise);
}
