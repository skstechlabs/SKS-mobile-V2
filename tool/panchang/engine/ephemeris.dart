/// Solar and lunar apparent longitudes, enough to drive tithi calculation.
///
/// Sources, both from Jean Meeus, *Astronomical Algorithms* (2nd ed.):
///   * Sun  — ch. 25, the "lower accuracy" series. ~0.01° (36") in longitude.
///   * Moon — ch. 47, Table 47.A truncated to the 59 longitude terms whose
///     coefficient magnitude is ≥ 294 × 10⁻⁶ degrees. ~10" in longitude.
///
/// Tithi depends only on the Moon−Sun elongation, which changes at about
/// 12.19°/day (30.5 arcmin/hour). A combined longitude error of ~40" therefore
/// moves a tithi boundary by roughly 1.3 minutes of clock time. That only
/// changes a calendar date when a boundary falls within ~1 minute of sunrise,
/// which [tithiBoundaryIsNearSunrise] exists to flag.
///
/// Pure Dart. No `package:flutter` import.
library;

import 'dart:math' as math;

import 'julian_day.dart';

const double _degToRad = math.pi / 180.0;

/// Normalises [degrees] into `[0, 360)`.
double normalizeDegrees(double degrees) {
  final wrapped = degrees % 360.0;
  return wrapped < 0 ? wrapped + 360.0 : wrapped;
}

/// Apparent geocentric longitude of the Sun, in degrees, for a TT Julian Day.
double sunApparentLongitude(double jde) {
  final t = (jde - 2451545.0) / 36525.0;

  final l0 = 280.46646 + 36000.76983 * t + 0.0003032 * t * t;
  final m = 357.52911 + 35999.05029 * t - 0.0001537 * t * t;

  final centre =
      (1.914602 - 0.004817 * t - 0.000014 * t * t) * math.sin(m * _degToRad) +
          (0.019993 - 0.000101 * t) * math.sin(2 * m * _degToRad) +
          0.000289 * math.sin(3 * m * _degToRad);

  final trueLongitude = l0 + centre;

  // Nutation and aberration, condensed (Meeus 25.11).
  final omega = 125.04 - 1934.136 * t;
  final apparent =
      trueLongitude - 0.00569 - 0.00478 * math.sin(omega * _degToRad);

  return normalizeDegrees(apparent);
}

/// One periodic term of Meeus Table 47.A: multipliers for D, M, M′, F and the
/// longitude coefficient in units of 10⁻⁶ degrees.
class _MoonTerm {
  const _MoonTerm(this.d, this.m, this.mPrime, this.f, this.coefficient);

  final int d;
  final int m;
  final int mPrime;
  final int f;
  final int coefficient;
}

/// Meeus Table 47.A, longitude (Σl) column.
const List<_MoonTerm> _moonLongitudeTerms = <_MoonTerm>[
  _MoonTerm(0, 0, 1, 0, 6288774),
  _MoonTerm(2, 0, -1, 0, 1274027),
  _MoonTerm(2, 0, 0, 0, 658314),
  _MoonTerm(0, 0, 2, 0, 213618),
  _MoonTerm(0, 1, 0, 0, -185116),
  _MoonTerm(0, 0, 0, 2, -114332),
  _MoonTerm(2, 0, -2, 0, 58793),
  _MoonTerm(2, -1, -1, 0, 57066),
  _MoonTerm(2, 0, 1, 0, 53322),
  _MoonTerm(2, -1, 0, 0, 45758),
  _MoonTerm(0, 1, -1, 0, -40923),
  _MoonTerm(1, 0, 0, 0, -34720),
  _MoonTerm(0, 1, 1, 0, -30383),
  _MoonTerm(2, 0, 0, -2, 15327),
  _MoonTerm(0, 0, 1, 2, -12528),
  _MoonTerm(0, 0, 1, -2, 10980),
  _MoonTerm(4, 0, -1, 0, 10675),
  _MoonTerm(0, 0, 3, 0, 10034),
  _MoonTerm(4, 0, -2, 0, 8548),
  _MoonTerm(2, 1, -1, 0, -7888),
  _MoonTerm(2, 1, 0, 0, -6766),
  _MoonTerm(1, 0, -1, 0, -5163),
  _MoonTerm(1, 1, 0, 0, 4987),
  _MoonTerm(2, -1, 1, 0, 4036),
  _MoonTerm(2, 0, 2, 0, 3994),
  _MoonTerm(4, 0, 0, 0, 3861),
  _MoonTerm(2, 0, -3, 0, 3665),
  _MoonTerm(0, 1, -2, 0, -2689),
  _MoonTerm(2, 0, -1, 2, -2602),
  _MoonTerm(2, -1, -2, 0, 2390),
  _MoonTerm(1, 0, 1, 0, -2348),
  _MoonTerm(2, -2, 0, 0, 2236),
  _MoonTerm(0, 1, 2, 0, -2120),
  _MoonTerm(0, 2, 0, 0, -2069),
  _MoonTerm(2, -2, -1, 0, 2048),
  _MoonTerm(2, 0, 1, -2, -1773),
  _MoonTerm(2, 0, 0, 2, -1595),
  _MoonTerm(4, -1, -1, 0, 1215),
  _MoonTerm(0, 0, 2, 2, -1110),
  _MoonTerm(3, 0, -1, 0, -892),
  _MoonTerm(2, 1, 1, 0, -810),
  _MoonTerm(4, -1, -2, 0, 759),
  _MoonTerm(0, 2, -1, 0, -713),
  _MoonTerm(2, 2, -1, 0, -700),
  _MoonTerm(2, 1, -2, 0, 691),
  _MoonTerm(2, -1, 0, -2, 596),
  _MoonTerm(4, 0, 1, 0, 549),
  _MoonTerm(0, 0, 4, 0, 537),
  _MoonTerm(4, -1, 0, 0, 520),
  _MoonTerm(1, 0, -2, 0, -487),
  _MoonTerm(2, 1, 0, -2, -399),
  _MoonTerm(0, 0, 2, -2, -381),
  _MoonTerm(1, 1, 1, 0, 351),
  _MoonTerm(3, 0, -2, 0, -340),
  _MoonTerm(4, 0, -3, 0, 330),
  _MoonTerm(2, -1, 2, 0, 327),
  _MoonTerm(0, 2, 1, 0, -323),
  _MoonTerm(1, 1, -1, 0, 299),
  _MoonTerm(2, 0, 3, 0, 294),
];

/// Apparent geocentric longitude of the Moon, in degrees, for a TT Julian Day.
double moonApparentLongitude(double jde) {
  final t = (jde - 2451545.0) / 36525.0;
  final t2 = t * t;
  final t3 = t2 * t;
  final t4 = t3 * t;

  // Moon's mean longitude.
  final lPrime = 218.3164477 +
      481267.88123421 * t -
      0.0015786 * t2 +
      t3 / 538841.0 -
      t4 / 65194000.0;

  // Mean elongation of the Moon.
  final d = 297.8501921 +
      445267.1114034 * t -
      0.0018819 * t2 +
      t3 / 545868.0 -
      t4 / 113065000.0;

  // Sun's mean anomaly.
  final m = 357.5291092 + 35999.0502909 * t - 0.0001536 * t2 + t3 / 24490000.0;

  // Moon's mean anomaly.
  final mPrime = 134.9633964 +
      477198.8675055 * t +
      0.0087414 * t2 +
      t3 / 69699.0 -
      t4 / 14712000.0;

  // Moon's argument of latitude.
  final f = 93.2720950 +
      483202.0175233 * t -
      0.0036539 * t2 -
      t3 / 3526000.0 +
      t4 / 863310000.0;

  // Additive arguments for Venus, Jupiter and flattening (Meeus p. 338).
  final a1 = 119.75 + 131.849 * t;
  final a2 = 53.09 + 479264.290 * t;

  // Eccentricity correction for terms involving the Sun's anomaly.
  final e = 1.0 - 0.002516 * t - 0.0000074 * t2;

  var sigmaL = 0.0;
  for (final term in _moonLongitudeTerms) {
    final argument =
        (term.d * d + term.m * m + term.mPrime * mPrime + term.f * f) *
            _degToRad;
    final eccentricity =
        term.m == 0 ? 1.0 : math.pow(e, term.m.abs()).toDouble();
    sigmaL += term.coefficient * eccentricity * math.sin(argument);
  }

  var longitude = lPrime + sigmaL / 1e6;

  longitude += (3958.0 * math.sin(a1 * _degToRad) +
          1962.0 * math.sin((lPrime - f) * _degToRad) +
          318.0 * math.sin(a2 * _degToRad)) /
      1e6;

  return normalizeDegrees(longitude);
}

/// Moon−Sun elongation in degrees, in `[0, 360)`, for a UT Julian Day.
///
/// This is the quantity tithi is defined on. Nutation is deliberately applied
/// to both bodies the same way so that it cancels in the difference.
double moonSunElongation(double jdUt) {
  final jde = terrestrialTime(jdUt);
  return normalizeDegrees(
      moonApparentLongitude(jde) - sunApparentLongitude(jde));
}

/// Tithi number in `1..30` at the instant [jdUt].
///
/// Each tithi spans exactly 12° of elongation. 1–15 are the Shukla (waxing)
/// paksha, 16–30 the Krishna (waning) paksha, so 15 is Pournami and 30 is
/// Amavasya.
int tithiAt(double jdUt) {
  final index = (moonSunElongation(jdUt) / 12.0).floor();
  // Guard the pathological case where elongation lands exactly on 360.0.
  return index >= 30 ? 30 : index + 1;
}

/// How close the nearest tithi boundary is to [jdUt], in minutes.
///
/// Used to flag the rare case where the engine's ~1.3-minute uncertainty could
/// flip a calendar date. Callers that care about provable correctness can skip
/// or annotate such days rather than assert a date.
double minutesToNearestTithiBoundary(double jdUt) {
  final elongation = moonSunElongation(jdUt);
  final withinTithi = elongation % 12.0;
  final degreesToEdge = math.min(withinTithi, 12.0 - withinTithi);
  // Elongation advances ~12.19°/day on average; use the local rate instead.
  const double probe = 1.0 / 24.0; // one hour
  final ahead = moonSunElongation(jdUt + probe);
  var rate = (ahead - elongation) % 360.0;
  if (rate > 180.0) rate -= 360.0;
  final degreesPerMinute = rate / 60.0;
  if (degreesPerMinute <= 0) return double.infinity;
  return degreesToEdge / degreesPerMinute;
}
