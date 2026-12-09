/// Sunrise for a fixed reference observer.
///
/// Hindu convention assigns a tithi to the civil day on which it is running at
/// sunrise, so the lunar-day calendar needs a sunrise instant. This app uses a
/// single reference observer rather than the device's location: it keeps the
/// `geolocator` dependency, the runtime permission prompts, the iOS/Android
/// manifest changes and the "location unavailable" UI states out of the build
/// entirely.
///
/// The cost is bounded. Sunrise shifts by about 4 minutes per degree of
/// longitude, so across India the spread is roughly 100 minutes. A tithi
/// boundary has to fall inside that window for a user elsewhere in India to
/// see a different date, which is uncommon. For a Telugu organisation whose
/// members are concentrated in Telangana and Andhra Pradesh, Hyderabad is the
/// right reference.
///
/// Pure Dart. No `package:flutter` import.
library;

import 'dart:math' as math;

import 'ephemeris.dart';
import 'julian_day.dart';

const double _degToRad = math.pi / 180.0;
const double _radToDeg = 180.0 / math.pi;

/// An observer position with a fixed UTC offset.
class ReferenceLocation {
  const ReferenceLocation({
    required this.name,
    required this.latitude,
    required this.longitude,
    required this.utcOffsetHours,
  });

  final String name;

  /// Degrees, north positive.
  final double latitude;

  /// Degrees, east positive.
  final double longitude;

  /// Fixed offset from UTC in hours. India has no daylight saving, which is
  /// why a constant is safe here.
  final double utcOffsetHours;
}

/// Hyderabad, Telangana — the reference observer for all panchang dates.
const ReferenceLocation hyderabad = ReferenceLocation(
  name: 'Hyderabad',
  latitude: 17.3850,
  longitude: 78.4867,
  utcOffsetHours: 5.5,
);

/// Mean obliquity of the ecliptic in degrees (Meeus 22.2).
double _meanObliquity(double t) {
  return 23.0 +
      26.0 / 60.0 +
      21.448 / 3600.0 -
      (46.8150 * t + 0.00059 * t * t - 0.001813 * t * t * t) / 3600.0;
}

/// Equation of time in minutes (Meeus 28.3).
double _equationOfTimeMinutes(double jde) {
  final t = (jde - 2451545.0) / 36525.0;
  final epsilon = _meanObliquity(t);
  final l0 = normalizeDegrees(280.46646 + 36000.76983 * t + 0.0003032 * t * t);
  final m = 357.52911 + 35999.05029 * t - 0.0001537 * t * t;
  final e = 0.016708634 - 0.000042037 * t - 0.0000001267 * t * t;

  final y = math.pow(math.tan(epsilon / 2.0 * _degToRad), 2).toDouble();

  final radians = y * math.sin(2 * l0 * _degToRad) -
      2 * e * math.sin(m * _degToRad) +
      4 * e * y * math.sin(m * _degToRad) * math.cos(2 * l0 * _degToRad) -
      0.5 * y * y * math.sin(4 * l0 * _degToRad) -
      1.25 * e * e * math.sin(2 * m * _degToRad);

  return radians * _radToDeg * 4.0;
}

/// Standard altitude of the Sun's centre at apparent sunrise: refraction plus
/// the solar semidiameter (Meeus ch. 15).
const double _sunriseAltitudeDegrees = -0.833;

/// Julian Day (UT) of sunrise on the local calendar date [year]-[month]-[day]
/// at [location].
///
/// Returns `null` above the polar circles on days with no sunrise. That cannot
/// happen for [hyderabad], but the function stays honest for any caller that
/// passes a high-latitude observer.
double? sunriseJulianDay(
  int year,
  int month,
  int day, {
  ReferenceLocation location = hyderabad,
}) {
  // Start from 06:00 local and refine. Three passes converge to well under a
  // second, because each pass only changes the Sun's position by minutes.
  var jd = julianDayUtc(year, month, day, 6.0 - location.utcOffsetHours);

  for (var pass = 0; pass < 3; pass++) {
    final jde = terrestrialTime(jd);
    final t = (jde - 2451545.0) / 36525.0;

    final longitude = sunApparentLongitude(jde);
    final epsilon = _meanObliquity(t);
    final declination = math.asin(
            math.sin(epsilon * _degToRad) * math.sin(longitude * _degToRad)) *
        _radToDeg;

    final cosHourAngle = (math.sin(_sunriseAltitudeDegrees * _degToRad) -
            math.sin(location.latitude * _degToRad) *
                math.sin(declination * _degToRad)) /
        (math.cos(location.latitude * _degToRad) *
            math.cos(declination * _degToRad));

    if (cosHourAngle < -1.0 || cosHourAngle > 1.0) return null;

    final hourAngle = math.acos(cosHourAngle) * _radToDeg;
    final solarNoonUt =
        12.0 - location.longitude / 15.0 - _equationOfTimeMinutes(jde) / 60.0;
    final sunriseUt = solarNoonUt - hourAngle / 15.0;

    jd = julianDayUtc(year, month, day, sunriseUt);
  }

  return jd;
}

/// Sunrise as a local-clock time string (`HH:mm`), for diagnostics and tests.
String sunriseLocalClock(
  int year,
  int month,
  int day, {
  ReferenceLocation location = hyderabad,
}) {
  final jd = sunriseJulianDay(year, month, day, location: location);
  if (jd == null) return '--:--';
  final localDayFraction = (jd + 0.5 + location.utcOffsetHours / 24.0) % 1.0;
  final totalMinutes = (localDayFraction * 1440.0).round();
  final hours = (totalMinutes ~/ 60) % 24;
  final minutes = totalMinutes % 60;
  return '${hours.toString().padLeft(2, '0')}:'
      '${minutes.toString().padLeft(2, '0')}';
}
