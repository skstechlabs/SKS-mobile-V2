# Requirements Document

## Introduction

The Spiritual Calendar card on the SKS home page currently shows a placeholder panchang. Tithi is derived from a mean synodic month anchored to a hardcoded 2021 new moon and sliced into 30 equal parts, which ignores the real (unequal, roughly 21.5 to 26 hour) tithi durations and ignores sunrise. The Telugu month label is a fixed two-month offset from the Gregorian month. The recurring lunar event loops iterate forward from the same 2021 anchor and reach only about 2023, so after the subsequent `date.year == now.year` filter every lunar event is discarded in 2026. The static fallback festivals use hardcoded Gregorian dates for festivals whose Gregorian dates move each year. Finally, nothing reloads the panchang on a day change, so an app left open overnight keeps showing the previous day.

This feature replaces that placeholder with a real astronomical engine for the three values the card displays: tithi, paksha, and the Telugu (Amanta) masa. The engine is a pure-Dart Meeus-based ephemeris (truncated VSOP87 for the Sun, truncated ELP2000-82B for the Moon) with Lahiri (Chitrapaksha) ayanamsa for sidereal quantities and local sunrise computed for the device's actual GPS location. Tithi is sunrise-anchored with kshaya and vriddhi handling, masa follows the Amanta convention including Adhika and Kshaya masa naming, and the card rolls over automatically at the next sunrise. Location permission is requested alongside notification permission during onboarding, with Hyderabad as the labelled fallback whenever location is unavailable, and the card always displays the location the panchang was computed for. Below the card sits an upcoming sacred days list sourced from the organisation's own calendar in the backend database, with a const fallback covering at least three months for use when the backend supplies none. Because every sacred day, including Pournami, Amavasya, Masa Shivaratri, and Ekadashi, comes from the organisation's calendar or that const fallback rather than from per-user computation, sacred day dates are organisation-anchored by construction and cannot diverge between two devotees. The engine runs fully offline for any date.

## Glossary

- **Panchang_Engine**: The pure-Dart component that computes the tithi, the paksha, and the masa for a given local calendar date and geographic coordinate pair.
- **Ephemeris_Core**: The subcomponent of Panchang_Engine that computes apparent geocentric ecliptic longitudes of the Sun and the Moon, including ΔT, nutation, and aberration corrections.
- **Sunrise_Calculator**: The subcomponent of Panchang_Engine that computes local sunrise and sunset instants for a coordinate pair and a local calendar date.
- **Ayanamsa_Provider**: The subcomponent of Panchang_Engine that converts a tropical (apparent) longitude to a sidereal longitude using the Lahiri (Chitrapaksha) ayanamsa.
- **Masa_Resolver**: The subcomponent of Panchang_Engine that determines the Amanta lunar month name, including Adhika and Kshaya masa cases.
- **Location_Resolver**: The component that resolves the coordinate pair, IANA timezone identifier, and human-readable display name used for panchang computation.
- **Permission_Coordinator**: The onboarding component in `lib/features/auth/all_permissions_screen.dart` that requests notification permission and then location permission.
- **Panchang_Card**: The Spiritual Calendar section of the home page that displays the tithi, the paksha, the masa, the location display name, and the local sunrise time, together with the upcoming sacred days list.
- **Rollover_Scheduler**: The component that schedules recomputation of Panchang_Card content at the next panchang day boundary.
- **Sacred_Days_Service**: The component that assembles the upcoming sacred days list from the organisation's backend calendar endpoint and the const fallback.
- **Sacred_Days_Fallback_Constants**: The const Dart source file that declares at least three months of upcoming sacred days for use when the backend provides none.
- **Panchang_Day**: The interval from one local sunrise (inclusive) to the next local sunrise (exclusive) at the resolved coordinates.
- **Reference_Location**: Hyderabad, India, at latitude 17.3850 N, longitude 78.4867 E, IANA timezone `Asia/Kolkata`.
- **Tithi**: The lunar day index 1 to 30, defined as `floor(((apparent_longitude_moon − apparent_longitude_sun) mod 360) / 12) + 1`.
- **Elongation**: `(apparent_longitude_moon − apparent_longitude_sun) mod 360`, expressed in degrees.
- **Rashi**: The sidereal zodiac sign index 1 to 12, defined as `floor(sidereal_longitude / 30) + 1`, each segment spanning 30 degrees.
- **Kshaya_Tithi**: A tithi that begins after one local sunrise and ends before the next local sunrise, therefore touching no sunrise.
- **Vriddhi_Tithi**: A tithi that is prevailing at two consecutive local sunrises.
- **Amanta**: The lunar month convention in which a month runs from one Amavasya to the next Amavasya.
- **Solar_Ingress**: The instant at which the sidereal longitude of the Sun crosses a multiple of 30 degrees, that is, the Sun entering a new rashi.
- **Adhika_Masa**: An Amanta lunar month containing no Solar_Ingress, named after the following month with the prefix "Adhika".
- **Kshaya_Masa**: An Amanta lunar month containing two Solar_Ingress instants.
- **Golden_Fixture**: A stored test record pairing a date, a coordinate pair, and the panchang values published by an authoritative Telugu panchangam or the Rashtriya Panchang.
- **Notifications_Page**: The screen implemented in `lib/features/notifications/notifications_page.dart`.
- **Translation_Files**: The localisation resources `assets/translations/te.json` and `assets/translations/en.json`.
- **iOS_Info_Plist**: The iOS property list at `ios/Runner/Info.plist`.
- **Android_Manifest**: The Android manifest at `android/app/src/main/AndroidManifest.xml`.
- **Home_Page_Source**: The widget source file `lib/features/home/home_page.dart`.
- **Test_Suite**: The automated Dart and Flutter tests under `test/`.

## Requirements

### Requirement 1: Apparent Solar and Lunar Longitudes

**User Story:** As a devotee, I want the panchang to be computed from real astronomical positions, so that the tithi shown matches the sky and matches printed panchangams.

#### Acceptance Criteria

1. THE Ephemeris_Core SHALL compute the apparent geocentric ecliptic longitude of the Sun from a truncated VSOP87 series and SHALL return it in degrees normalized to the half-open interval [0, 360).
2. THE Ephemeris_Core SHALL compute the apparent geocentric ecliptic longitude of the Moon from a truncated ELP2000-82B series and SHALL return it in degrees normalized to the half-open interval [0, 360).
3. FOR ALL instants from 1900-01-01T00:00:00Z through 2100-12-31T23:59:59Z, THE Ephemeris_Core SHALL apply both nutation in longitude and annual aberration to each computed apparent longitude before returning it.
4. FOR ALL instants from 1900-01-01T00:00:00Z through 2100-12-31T23:59:59Z, THE Ephemeris_Core SHALL convert Universal Time to Terrestrial Time using the Espenak–Meeus ΔT polynomials, with ΔT expressed in seconds, before evaluating any ephemeris series.
5. FOR ALL dates from 1900-01-01 through 2100-12-31, THE Ephemeris_Core SHALL compute the apparent solar longitude such that the absolute difference from the full VSOP87 solution is less than or equal to 1.0 arcsecond.
6. FOR ALL dates from 1900-01-01 through 2100-12-31, THE Ephemeris_Core SHALL compute the apparent lunar longitude such that the absolute difference from the full ELP2000-82B solution is less than or equal to 10.0 arcseconds.
7. THE Ephemeris_Core SHALL compute every longitude without any network request, and FOR ALL repeated evaluations of the same instant SHALL return longitude values that are identical to the last represented digit.
8. THE Ephemeris_Core SHALL be implemented as Dart source inside the application repository and SHALL load every ephemeris coefficient from Dart constants compiled into the application binary.
9. THE Ephemeris_Core SHALL depend only on packages whose licence permits redistribution inside a closed-source commercial application, excluding packages licensed under the GNU Affero General Public License and packages licensed under the GNU Lesser General Public License.
10. THE Ephemeris_Core SHALL expose a Julian Day conversion pair consisting of a calendar-instant-to-Julian-Day function that accepts a UTC calendar instant at a resolution of 1 millisecond and a Julian-Day-to-calendar-instant function that returns a UTC calendar instant at a resolution of 1 millisecond, replacing the `_julianDay` and `_fromJulianDay` helpers in Home_Page_Source.
11. FOR ALL UTC instants from 1900-01-01T00:00:00Z through 2100-12-31T23:59:59Z, THE Ephemeris_Core SHALL reproduce the original instant to within 1 millisecond when the calendar-instant-to-Julian-Day result is passed back through the Julian-Day-to-calendar-instant function.
12. IF a requested instant falls outside 1900-01-01T00:00:00Z through 2100-12-31T23:59:59Z, THEN THE Ephemeris_Core SHALL reject the request with an error indicating the unsupported date range and SHALL return no longitude value.
13. WHEN the Panchang_Engine requests the apparent solar longitude and the apparent lunar longitude for a single instant, THE Ephemeris_Core SHALL return both longitudes within 50 milliseconds.

### Requirement 2: Sidereal Longitudes via Lahiri Ayanamsa

**User Story:** As a devotee who also reads a printed Telugu panchangam, I want sidereal quantities computed with the Lahiri ayanamsa, so that the month label agrees with the panchangam.

#### Acceptance Criteria

1. WHEN an ayanamsa value is requested for an instant within the supported range of 1900-01-01T00:00:00Z through 2100-12-31T23:59:59Z, THE Ayanamsa_Provider SHALL return the Lahiri (Chitrapaksha) ayanamsa as adopted by the Government of India Calendar Reform Committee, expressed in degrees with a resolution of 0.0001 degrees or finer.
2. THE Ayanamsa_Provider SHALL produce an ayanamsa value within 1 arcminute of 24 degrees 13 arcminutes at epoch 2026.0.
3. THE Ayanamsa_Provider SHALL model the ayanamsa precession rate at 50.3 arcseconds per year with a tolerance of 0.5 arcseconds per year, measured as the mean annual change in returned ayanamsa values across any two instants separated by at least 10 years within the supported range of 1900-01-01T00:00:00Z through 2100-12-31T23:59:59Z.
4. WHEN a sidereal longitude is required, THE Panchang_Engine SHALL subtract the Ayanamsa_Provider value for that same instant from the apparent longitude and normalise the result into the range 0 degrees inclusive to 360 degrees exclusive, adding or subtracting whole multiples of 360 degrees as needed, so that a result of exactly 360 degrees is reported as 0 degrees and no negative value is reported.
5. WHEN rashi or Solar_Ingress is computed, THE Panchang_Engine SHALL derive it from sidereal longitudes produced per criterion 4, using 30 degree segments for rashi, and a crossing of an exact multiple of 30 degrees by the sidereal solar longitude for Solar_Ingress.
6. THE Panchang_Engine SHALL compute tithi from Elongation in 12 degree segments, without applying any ayanamsa to either input longitude.
7. IF an ayanamsa value is requested for an instant outside the supported range of 1900-01-01T00:00:00Z through 2100-12-31T23:59:59Z, THEN THE Ayanamsa_Provider SHALL return no ayanamsa value and SHALL return an error indicating the requested instant is outside the supported range, leaving any previously returned values unchanged.
8. WHILE computing a single panchang result for one instant, THE Panchang_Engine SHALL apply one ayanamsa value, obtained for that instant, to every sidereal longitude in that result, such that the difference between the ayanamsa values applied to any two longitudes in the result is 0.
9. IF a sidereal longitude falls exactly on a segment boundary of 30 degrees, or an Elongation value falls exactly on a segment boundary of 12 degrees, within a tolerance of 0.0001 degrees, THEN THE Panchang_Engine SHALL assign it to the segment that begins at that boundary.

### Requirement 3: Local Sunrise and Sunset

**User Story:** As a devotee, I want sunrise computed for the place where I am, so that the day's tithi rolls over at my own sunrise.

#### Acceptance Criteria

1. WHEN given a coordinate pair with latitude in the range −90 to +90 degrees and longitude in the range −180 to +180 degrees, and a local calendar date in the range 1900-01-01 through 2100-12-31 interpreted in the resolved IANA timezone for that coordinate pair, THE Sunrise_Calculator SHALL compute the sunrise instant and the sunset instant for that date using the Meeus rising and setting algorithm, each expressed to a resolution of 1 second, and SHALL return both instants within 100 milliseconds per request.
2. THE Sunrise_Calculator SHALL use a geometric centre altitude of −0.833 degrees for both the sunrise computation and the sunset computation to account for atmospheric refraction and solar semi-diameter.
3. WHEN given a coordinate pair whose absolute latitude is at or below 60 degrees, THE Sunrise_Calculator SHALL compute a sunrise instant and a sunset instant that each fall within 60 seconds of the value published by the United States Naval Observatory for the same date and coordinates.
4. THE Sunrise_Calculator SHALL express each computed instant both as a Universal Time instant and as a local wall-clock time in the resolved IANA timezone, together with the UTC offset in effect at that instant.
5. IF the Sun does not cross the −0.833 degree altitude on the requested local calendar date, THEN THE Sunrise_Calculator SHALL report that date as having no sunrise and no sunset, and SHALL withhold both instants rather than returning a substitute value.
6. IF the Sun does not cross the −0.833 degree altitude on the requested local calendar date, THEN THE Sunrise_Calculator SHALL report whether the Sun remained continuously above or continuously below that altitude for the whole date.
7. IF no IANA timezone can be resolved for the supplied coordinate pair, THEN THE Sunrise_Calculator SHALL use the Reference_Location timezone Asia/Kolkata for the local wall-clock expression and SHALL report that the fallback timezone was applied.
8. IF the supplied latitude is outside −90 to +90 degrees, the supplied longitude is outside −180 to +180 degrees, or the supplied local calendar date is outside 1900-01-01 through 2100-12-31, THEN THE Sunrise_Calculator SHALL reject the request with an error indicating which input is out of range, and SHALL compute no sunrise or sunset instant for that request.

### Requirement 4: Tithi Determination at Sunrise

**User Story:** As a devotee, I want the tithi that prevails at sunrise to name the day, so that observances such as Ekadashi fasting fall on the correct day.

#### Acceptance Criteria

1. THE Panchang_Engine SHALL compute Tithi as `floor(Elongation / 12) + 1`, where Elongation is the apparent geocentric Moon-minus-Sun longitude difference normalized into the half-open range 0 degrees inclusive to 360 degrees exclusive, yielding an integer Tithi index from 1 through 30 inclusive.
2. THE Panchang_Engine SHALL name a Panchang_Day with the prevailing Tithi, defined as the Tithi whose start instant is at or before the local sunrise instant that opens that Panchang_Day and whose end instant is strictly after that same sunrise instant.
3. THE Panchang_Engine SHALL compute the end instant of the prevailing tithi to within 1 minute of the instant at which Elongation reaches the next integer multiple of 12 degrees, and SHALL expose that instant as the tithi end time in the same local time zone used to compute the sunrise instants bounding the Panchang_Day.
4. IF the prevailing tithi end instant is equal to the opening local sunrise instant of a Panchang_Day within the 1 minute computation tolerance, THEN THE Panchang_Engine SHALL select the immediately following tithi as the prevailing Tithi for that Panchang_Day.
5. IF the prevailing tithi ends at or after the next local sunrise instant that closes the Panchang_Day, THEN THE Panchang_Engine SHALL report that tithi as a Vriddhi_Tithi and SHALL name both consecutive Panchang_Day values with that tithi index.
6. IF a tithi begins strictly after the local sunrise that opens a Panchang_Day and ends strictly before the next local sunrise that closes that Panchang_Day, THEN THE Panchang_Engine SHALL report that tithi as a Kshaya_Tithi and SHALL omit that tithi index from the sequence of day-naming tithis.
7. IF a Panchang_Day contains a Kshaya_Tithi, THEN THE Panchang_Engine SHALL expose the skipped tithi index together with its start and end instants, each computed to within 1 minute, alongside the day-naming tithi for that Panchang_Day.
8. THE Panchang_Engine SHALL assign Shukla Paksha to day-naming tithi indices 1 through 15 inclusive and Krishna Paksha to day-naming tithi indices 16 through 30 inclusive.
9. THE Panchang_Engine SHALL label day-naming tithi index 15 as Pournami and day-naming tithi index 30 as Amavasya.
10. FOR ALL Panchang_Day values, THE Panchang_Engine SHALL emit exactly one day-naming Tithi index and at most one Kshaya_Tithi, and SHALL NOT report the same Panchang_Day as containing both a Vriddhi_Tithi that spans its two bounding sunrises and a Kshaya_Tithi.
11. IF the end instant of the prevailing tithi cannot be resolved to within the 1 minute tolerance within 48 hours after the opening local sunrise of the Panchang_Day, THEN THE Panchang_Engine SHALL retain the computed day-naming tithi index, SHALL report the tithi end time as unavailable, and SHALL return an error indication identifying the Panchang_Day whose tithi end instant is unresolved.
12. IF the requested instant falls at or after local midnight and before the local sunrise of that same local calendar date, THEN THE Panchang_Engine SHALL attribute that instant to the Panchang_Day opened by the preceding local sunrise.

### Requirement 5: Amanta Masa Naming

**User Story:** As a Telugu devotee, I want the correct Telugu lunar month name, so that the card does not contradict the month announced at the ashram.

#### Acceptance Criteria

1. THE Masa_Resolver SHALL define each lunar month as the half-open Amanta interval starting at one Amavasya instant inclusive and ending at the next Amavasya instant exclusive, and SHALL attribute each Solar_Ingress instant to the single lunar month whose half-open interval contains that instant.
2. WHEN a lunar month contains exactly one Solar_Ingress, THE Masa_Resolver SHALL name that month after the rashi that the Sun enters at that Solar_Ingress, applying the mapping Mesha to Chaitra, Vrishabha to Vaishakha, Mithuna to Jyeshtha, Karka to Ashadha, Simha to Shravana, Kanya to Bhadrapada, Tula to Ashwayuja, Vrischika to Kartika, Dhanu to Margashira, Makara to Pushya, Kumbha to Magha, and Meena to Phalguna.
3. WHEN a lunar month contains no Solar_Ingress, THE Masa_Resolver SHALL report that month as an Adhika_Masa and SHALL name it with the prefix "Adhika" applied to the name mapped from the rashi entered at the Solar_Ingress contained in the immediately following lunar month.
4. WHEN a lunar month contains two Solar_Ingress instants, THE Masa_Resolver SHALL report that month as a Kshaya_Masa and SHALL name the month after the rashi entered at the earlier of the two Solar_Ingress instants.
5. THE Masa_Resolver SHALL determine each Amavasya instant, defined as the instant at which Elongation crosses 0 degrees, and each Solar_Ingress instant to within 1 minute of the instant implied by the full VSOP87 and ELP2000-82B solutions for that same event.
6. THE Masa_Resolver SHALL expose, for each resolved lunar month, the resolved month name, the month start instant and the month end instant each as a Universal Time instant and as a local wall-clock time in the resolved IANA timezone, the count of contained Solar_Ingress instants, a flag indicating whether the month is an Adhika_Masa, and a flag indicating whether the month is a Kshaya_Masa.
7. WHEN a masa is requested for a Panchang_Day, THE Masa_Resolver SHALL resolve the lunar month whose half-open interval contains the local sunrise instant that opens that Panchang_Day.
8. WHERE a lunar month is a Kshaya_Masa, THE Masa_Resolver SHALL expose the name mapped from the rashi entered at the later of the two Solar_Ingress instants as the suppressed month name, together with that Solar_Ingress instant.
9. IF the requested date lies outside 1900-01-01 through 2100-12-31, or an Amavasya instant or a Solar_Ingress instant bounding the requested month cannot be determined to within 1 minute, THEN THE Masa_Resolver SHALL return a failure result indicating that the masa is unresolved, SHALL emit no month name, and SHALL leave the Adhika_Masa flag and the Kshaya_Masa flag unset.

### Requirement 6: Location Resolution

**User Story:** As a devotee anywhere in the world, I want the panchang computed for where I actually am, so that sunrise and tithi match my own day.

#### Acceptance Criteria

1. WHEN Panchang_Card requests panchang values, THE Location_Resolver SHALL return, within 15 seconds of the request, exactly one resolution consisting of a coordinate pair with latitude in the range -90.0000 to 90.0000 degrees and longitude in the range -180.0000 to 180.0000 degrees each rounded to 4 decimal places, exactly one IANA timezone identifier, and exactly one display name of 1 to 64 characters.
2. WHEN location permission is granted and the device reports a position, THE Location_Resolver SHALL use the device coordinate pair, SHALL determine the IANA timezone identifier for that coordinate pair, and SHALL set the display name from a reverse geocoding lookup of that coordinate pair that completes within 5 seconds.
3. IF location permission is denied, THEN THE Location_Resolver SHALL use the Reference_Location coordinate pair (17.3850 N, 78.4867 E), SHALL set the timezone identifier to Asia/Kolkata, and SHALL set the display name to the Hyderabad label.
4. IF location permission is permanently denied, THEN THE Location_Resolver SHALL use the Reference_Location coordinate pair (17.3850 N, 78.4867 E), SHALL set the timezone identifier to Asia/Kolkata, and SHALL set the display name to the Hyderabad label.
5. IF device location services are disabled, THEN THE Location_Resolver SHALL use the Reference_Location coordinate pair (17.3850 N, 78.4867 E), SHALL set the timezone identifier to Asia/Kolkata, and SHALL set the display name to the Hyderabad label.
6. IF a device position lookup does not complete within 10 seconds, THEN THE Location_Resolver SHALL abandon that lookup, SHALL use the Reference_Location coordinate pair (17.3850 N, 78.4867 E), SHALL set the timezone identifier to Asia/Kolkata, and SHALL set the display name to the Hyderabad label.
7. IF a device position lookup reports an error, or a reverse geocoding lookup reports an error or does not complete within 5 seconds while no device coordinate pair is available, THEN THE Location_Resolver SHALL use the Reference_Location coordinate pair (17.3850 N, 78.4867 E), SHALL set the timezone identifier to Asia/Kolkata, and SHALL set the display name to the Hyderabad label.
8. IF a reverse geocoding lookup reports an error or does not complete within 5 seconds while a device coordinate pair is available, THEN THE Location_Resolver SHALL retain the device coordinate pair and its determined timezone identifier, and SHALL set the display name to the latitude and longitude of that coordinate pair each rounded to 4 decimal places with a north/south and east/west hemisphere indicator.
9. WHEN a resolution is returned, THE Location_Resolver SHALL persist the resolved coordinate pair, timezone identifier, display name, and the resolution timestamp to local storage.
10. WHILE a persisted resolution is readable and less than 24 hours old, THE Location_Resolver SHALL return that persisted resolution unchanged and SHALL NOT request a new device position.
11. FOR ALL application foreground sessions, where a foreground session begins when the application enters the foreground and ends when the application leaves the foreground, THE Location_Resolver SHALL issue at most one device position request.
12. THE Location_Resolver SHALL obtain device coordinates through the `geolocator` package declared in `pubspec.yaml`.
13. THE Location_Resolver SHALL determine the IANA timezone identifier for the resolved coordinate pair and SHALL resolve local wall-clock times for that identifier through the `timezone` package database.
14. IF no persisted resolution exists, or the persisted resolution cannot be read, or the persisted resolution is 24 hours old or older, THEN THE Location_Resolver SHALL discard any persisted resolution and SHALL perform a new resolution according to criteria 2 through 8.
15. IF no IANA timezone identifier can be determined for the resolved coordinate pair, or the determined identifier is absent from the `timezone` package database, THEN THE Location_Resolver SHALL use the Reference_Location coordinate pair (17.3850 N, 78.4867 E), SHALL set the timezone identifier to Asia/Kolkata, and SHALL set the display name to the Hyderabad label.
16. WHILE no resolution has been returned for the current request, THE Panchang_Card SHALL withhold panchang values and SHALL display a pending indication, while remaining visible on the home page in accordance with Requirement 7 criterion 5.

### Requirement 7: Location Attribution on the Card

**User Story:** As a devotee, I want to see which place the panchang was computed for, so that I know whether I am reading my own sunrise or the Hyderabad default.

#### Acceptance Criteria

1. WHILE Panchang_Card displays panchang values, THE Panchang_Card SHALL display the Location_Resolver display name, truncated to at most 40 characters when the display name is longer.
2. WHEN Panchang_Card renders panchang values computed from a resolution produced by any Reference_Location fallback outcome of Requirement 6 criteria 3 through 7, THE Panchang_Card SHALL display the Hyderabad label together with an indication stating that panchang values are computed for the default location rather than for the device location.
3. WHILE location permission is in a requestable state, WHEN Panchang_Card renders panchang values computed from a resolution produced by any Reference_Location fallback outcome of Requirement 6 criteria 3 through 7, THE Panchang_Card SHALL display a control that presents the operating system location prompt.
4. THE Panchang_Card SHALL display the local sunrise instant used to determine the current Panchang_Day as a wall-clock time in the resolved IANA timezone at a resolution of 1 minute.
5. THE Panchang_Card SHALL remain visible for every Location_Resolver outcome, including a device-coordinate resolution, every Reference_Location fallback outcome of Requirement 6 criteria 3 through 7, and an in-progress resolution that has not yet returned, and SHALL NOT be hidden, collapsed, or omitted from the home page for any of these outcomes.
6. WHILE a resolution is in progress, THE Panchang_Card SHALL display the upcoming sacred days list and an indication that the location is still being resolved in place of panchang values.
7. IF location permission is permanently denied, THEN THE Panchang_Card SHALL display a control that opens the operating system application settings in place of the control specified in criterion 3.
8. WHEN Location_Resolver returns a device-coordinate resolution after the user has activated the control specified in criterion 3, THE Panchang_Card SHALL display the new display name and the sunrise instant recomputed for the new coordinate pair within 5 seconds of that resolution being returned, and SHALL remove the default-location indication.
9. IF the resolved coordinate pair is a device coordinate pair whose display name equals the Hyderabad label, THEN THE Panchang_Card SHALL omit the default-location indication and SHALL omit the control specified in criterion 3.

### Requirement 8: Onboarding Permission Sequence

**User Story:** As a new user, I want to be asked for notification and location permission in one place during onboarding, so that the app works fully from first launch.

#### Acceptance Criteria

1. THE Permission_Coordinator SHALL present a notification permission item and a location permission item on a single screen, with no intermediate route change between the two items.
2. WHEN the user activates the primary permission control, THE Permission_Coordinator SHALL request the notification system prompt first and SHALL request the location system prompt only after the notification system prompt has been dismissed, so that no more than one operating system permission prompt is displayed at any time.
3. WHEN the notification permission request completes with any outcome of granted, denied, or permanently denied, THE Permission_Coordinator SHALL remain on the permission screen and SHALL request the location system prompt within 1000 ms of the notification prompt being dismissed.
4. WHEN the notification permission request and the location permission request have both completed with any outcome of granted, denied, or permanently denied, THE Permission_Coordinator SHALL record that the permission screen has been seen and SHALL navigate to the home route within 1000 ms.
5. WHILE the location permission item is displayed and before the location system prompt is requested, THE Permission_Coordinator SHALL display a location purpose message stating that location is used to compute sunrise and panchang for the user's place.
6. WHEN the user activates the skip control, THE Permission_Coordinator SHALL record that the permission screen has been seen, SHALL request no further operating system permission prompt, and SHALL navigate to the home route within 1000 ms.
7. IF the location permission status is permanently denied, THEN THE Permission_Coordinator SHALL display a control that opens the operating system application settings for the app instead of re-requesting the location system prompt.
8. THE Permission_Coordinator SHALL display, independently for notification permission and for location permission, exactly one of the three states granted, denied, or permanently denied, and SHALL update each displayed state within 1000 ms of reading a changed operating system status.
9. WHEN the application returns to the foreground while the permission screen is displayed, THE Permission_Coordinator SHALL re-read the operating system status of notification permission and of location permission within 1000 ms, and SHALL NOT navigate to the home route on the basis of notification permission alone while the location permission request has not completed.
10. FOR ALL runs on Android and on iOS, THE Permission_Coordinator SHALL complete the notification-then-location permission sequence on the single permission screen before navigating to the home route.
11. IF notification permission is already granted when the permission screen is displayed, THEN THE Permission_Coordinator SHALL request the location system prompt and SHALL NOT navigate to the home route until the location permission request has completed.
12. IF a permission request returns an error or does not return a status within 30 seconds, THEN THE Permission_Coordinator SHALL treat that permission as denied, SHALL display an error indication identifying which permission could not be read, SHALL retain any status already obtained for the other permission, and SHALL continue the remaining steps of the sequence.
13. WHERE the platform is neither Android nor iOS, THE Permission_Coordinator SHALL record that the permission screen has been seen and SHALL navigate to the home route without requesting any operating system permission prompt.

### Requirement 9: Re-asking for Location Later

**User Story:** As a user who skipped location during onboarding, I want a clear later opportunity to grant it, so that I can get an accurate panchang without hunting through settings.

#### Acceptance Criteria

1. WHILE location permission is not granted and no decline withholding window is in effect, WHEN Notifications_Page becomes visible, THE Notifications_Page SHALL display a location permission request within 2 seconds, carrying the location purpose message declared in Translation_Files stating that location is used to compute an accurate panchang for the user's place, an accept control, and a decline control.
2. WHILE the operating system permits a further location prompt, WHEN the user activates the accept control, THE Notifications_Page SHALL present the operating system location prompt.
3. IF location permission is reported as permanently denied on Android, being the "Don't ask again" state, or as denied on iOS after the single permitted system prompt has already been presented, THEN THE Notifications_Page SHALL withhold the operating system location prompt and SHALL display a control that opens the operating system application settings for this application when activated.
4. WHEN the location permission request ends without permission being granted, whether by the user activating the decline control or by the operating system prompt completing in a non-granted state, THE Notifications_Page SHALL persist that instant to local storage as the most recent decline instant.
5. WHEN location permission becomes granted, THE Location_Resolver SHALL discard the persisted Reference_Location resolution and SHALL resolve the device coordinate pair within the 10 second position lookup bound, notwithstanding the limit of one device position request per application foreground session.
6. WHILE fewer than 168 hours have elapsed since the most recent persisted decline instant, THE Notifications_Page SHALL withhold the location permission request on every Notifications_Page open, including across application restarts and across application foreground sessions.
7. WHEN the application returns to the foreground while Notifications_Page is displayed, THE Notifications_Page SHALL re-read the operating system location permission status and SHALL update the displayed request or settings control to match that status.
8. WHEN location permission becomes granted, THE Notifications_Page SHALL remove the location permission request and the settings control from the page and SHALL clear the persisted decline instant.

### Requirement 10: Platform Permission Declarations

**User Story:** As a release engineer, I want the platform permission declarations to match the actual use of location, so that App Store review does not reject the build.

#### Acceptance Criteria

1. THE iOS_Info_Plist SHALL declare `NSLocationWhenInUseUsageDescription` with a non-empty string of 20 to 200 characters that names location as the input used to compute sunrise, sunset, and panchang timings for the user's location, and that contains no reference to nearby events.
2. THE iOS_Info_Plist SHALL declare `NSLocationWhenInUseUsageDescription` as the only key whose name begins with `NSLocation`, and SHALL NOT declare `NSLocationAlwaysUsageDescription` or `NSLocationAlwaysAndWhenInUseUsageDescription`.
3. THE Android_Manifest SHALL declare `android.permission.ACCESS_FINE_LOCATION` and `android.permission.ACCESS_COARSE_LOCATION`.
4. THE Android_Manifest SHALL NOT declare `android.permission.ACCESS_BACKGROUND_LOCATION`.
5. THE Translation_Files SHALL each declare the same set of keys for the location purpose message used by Permission_Coordinator and by Notifications_Page, with every such key resolving to a non-empty string of 20 to 200 characters in both te.json and en.json.
6. IF a location purpose message key is absent or resolves to an empty string in te.json, THEN THE Permission_Coordinator and THE Notifications_Page SHALL display the en.json value for that key rather than the raw key name or an empty label.

### Requirement 11: High-Latitude and Polar Fallback

**User Story:** As a diaspora devotee in Tromso or Anchorage, I want the panchang to still work on days with no sunrise, so that the card does not break or disappear.

#### Acceptance Criteria

1. IF no sunrise instant exists at the resolved coordinate pair within the local calendar date, being 00:00:00.000 through 23:59:59.999 in the resolved location's timezone, whether because the sun remains continuously above or continuously below the horizon, THEN THE Panchang_Engine SHALL use the Reference_Location sunrise instant for that same local calendar date, expressed as a UTC instant, as the Panchang_Day boundary.
2. WHEN a substituted Panchang_Day boundary is used, THE Panchang_Engine SHALL set the day-boundary-substituted flag to true and SHALL report the substituted boundary instant to UTC second precision together with Reference_Location as the boundary source.
3. WHEN a substituted Panchang_Day boundary is used, THE Panchang_Card SHALL display a visual indication, within the card and without auto-dismissal, stating that the day boundary follows the Reference_Location sunrise, and SHALL keep that indication visible for as long as the card displays that Panchang_Day.
4. WHEN a substituted Panchang_Day boundary is used, THE Panchang_Engine SHALL compute tithi, paksha, and masa from that substituted boundary instant, applying the identical computation rules and numerical tolerances used for a Panchang_Day with a local sunrise.
5. FOR ALL coordinate pairs with absolute latitude from 0.0 through 90.0 degrees inclusive and absolute longitude from 0.0 through 180.0 degrees inclusive, and for all local calendar dates from 1900-01-01 through 2100-12-31 inclusive, THE Panchang_Engine SHALL return a complete panchang result, where complete means non-null values for tithi, paksha, masa, the Panchang_Day boundary instant, and the day-boundary-substituted flag, with no unhandled error raised.
6. IF no sunrise instant exists at the resolved coordinate pair and the Reference_Location sunrise instant for that local calendar date also cannot be computed, THEN THE Panchang_Engine SHALL use 06:00:00 Asia/Kolkata local time on that calendar date as the Panchang_Day boundary, SHALL set the day-boundary-substituted flag to true, and SHALL still return a complete panchang result as defined in criterion 5.
7. IF the resolved coordinate pair has absolute latitude greater than 90.0 degrees or absolute longitude greater than 180.0 degrees, THEN THE Panchang_Engine SHALL reject the coordinate pair, SHALL compute the panchang from the Reference_Location coordinates, SHALL set the day-boundary-substituted flag to true, and SHALL return an indication that the supplied coordinates were out of range, without discarding or altering the previously stored resolved location.
8. IF a sunrise instant exists at the resolved coordinate pair within the local calendar date, THEN THE Panchang_Engine SHALL set the day-boundary-substituted flag to false and THE Panchang_Card SHALL omit the substituted-boundary indication.

### Requirement 12: Timezone and Daylight Saving Correctness

**User Story:** As a devotee in a region that observes daylight saving time, I want sunrise and tithi end times shown in correct local clock time, so that the card is usable on and around transition days.

#### Acceptance Criteria

1. THE Panchang_Engine SHALL convert each Universal Time instant to a local wall-clock time equal to that instant plus the offset supplied for that instant by the IANA timezone database of the `timezone` package, to within 1 second.
2. THE Panchang_Engine SHALL anchor each Panchang_Day to the calendar date in effect at the current instant in the resolved IANA timezone identifier rather than to a fixed Universal Time offset or to a fixed 24-hour wall-clock increment from the previous Panchang_Day.
3. WHEN a local calendar date contains a daylight saving transition, THE Panchang_Engine SHALL apply the database offset in effect at each converted instant, so that an instant before the transition and an instant after the transition within the same Panchang_Day are each presented with their own offset.
4. WHEN the resolved IANA timezone identifier changes, THE Panchang_Engine SHALL recompute every displayed local time for the new identifier within 2 seconds of the change and SHALL display no local time derived from the previous identifier after that recomputation completes.
5. THE Panchang_Engine SHALL derive every local time within one panchang result from exactly one resolved IANA timezone identifier.
6. IF the resolved IANA timezone identifier is absent from the `timezone` package database, THEN THE Panchang_Engine SHALL use the Reference_Location timezone `Asia/Kolkata` for all local times and SHALL expose a flag identifying the timezone as substituted.
7. IF a local wall-clock time required as a Panchang_Day bound does not exist in the resolved IANA timezone because a spring-forward transition skips it, THEN THE Panchang_Engine SHALL use the first existing instant after the skipped interval as that bound.
8. IF a local wall-clock time required as a Panchang_Day bound occurs twice in the resolved IANA timezone because a fall-back transition repeats it, THEN THE Panchang_Engine SHALL use the earlier of the two instants as that bound.

### Requirement 13: Automatic Day Rollover

**User Story:** As a devotee who leaves the app open, I want the panchang to update itself at sunrise, so that I never read yesterday's tithi.

#### Acceptance Criteria

1. WHEN Panchang_Card is inserted into the widget tree and Location_Resolver has resolved a coordinate pair and an IANA timezone identifier, THE Rollover_Scheduler SHALL schedule exactly one pending recomputation at the earliest Panchang_Day boundary strictly after the current instant for that resolved coordinate pair.
2. WHEN the scheduled Panchang_Day boundary is reached, THE Rollover_Scheduler SHALL trigger recomputation for the Panchang_Day containing the current instant, SHALL cause Panchang_Card to display the recomputed values within 60 seconds of that boundary instant, and SHALL schedule the following Panchang_Day boundary.
3. WHEN the application returns to the foreground, IF the current instant is at or after the Panchang_Day boundary that ends the displayed Panchang_Day, THEN THE Rollover_Scheduler SHALL trigger recomputation for the Panchang_Day containing the current instant, SHALL cause Panchang_Card to display the recomputed values within 2 seconds of the foreground event, and SHALL schedule the next Panchang_Day boundary.
4. WHEN the resolved coordinate pair or the resolved IANA timezone identifier changes, THE Rollover_Scheduler SHALL cancel the pending recomputation, SHALL trigger recomputation for the Panchang_Day containing the current instant at the changed values, SHALL cause Panchang_Card to display the recomputed values within 2 seconds of the change, and SHALL schedule the next Panchang_Day boundary for the changed values.
5. WHEN Panchang_Card is removed from the widget tree, THE Rollover_Scheduler SHALL cancel the pending recomputation and SHALL make no subsequent update to Panchang_Card.
6. THE Rollover_Scheduler SHALL trigger every recomputation through Panchang_Engine without issuing a network request.
7. WHEN the application returns to the foreground and the current instant is before the Panchang_Day boundary that ends the displayed Panchang_Day, THE Rollover_Scheduler SHALL retain the displayed panchang values and SHALL leave the pending recomputation scheduled for that boundary.
8. IF the scheduled recomputation fires while the current instant is more than 60 seconds before the scheduled Panchang_Day boundary, THEN THE Rollover_Scheduler SHALL retain the displayed panchang values and SHALL reschedule one pending recomputation for that boundary.
9. IF a triggered recomputation does not produce a complete panchang result, THEN THE Rollover_Scheduler SHALL retain the previously displayed panchang values, SHALL cause Panchang_Card to display an indication that the panchang could not be updated, and SHALL schedule the next Panchang_Day boundary.

### Requirement 14: Upcoming Sacred Days from the Organisation Calendar

**User Story:** As a devotee, I want the upcoming sacred days list to come from the organisation's own calendar in the backend database, so that the festivals and events I see are the ones the organisation observes.

#### Acceptance Criteria

1. WHEN the sacred days list is built for the active language, THE Sacred_Days_Service SHALL issue exactly one request through `ApiService.getSpiritualCalendarEvents` with the active language code and a horizon of 60 days.
2. WHEN the backend response reports success and carries at least 1 event, THE Sacred_Days_Service SHALL use those backend events, being the entries of the organisation's own calendar, as the sacred days source.
3. THE Sacred_Days_Service SHALL read the `date`, `emoji`, `title`, `colorHex`, and `type` fields of each backend event, treating `date` and `title` as required fields and `emoji`, `colorHex`, and `type` as optional fields.
4. IF a backend event omits `date`, carries a `date` value that cannot be parsed as a calendar date, or omits a non-empty `title`, THEN THE Sacred_Days_Service SHALL exclude that event from the list and SHALL retain every remaining event of the same response.
5. IF the backend response reports failure, omits the event list, or carries 0 events, THEN THE Sacred_Days_Service SHALL use Sacred_Days_Fallback_Constants as the sacred days source and SHALL return a list rather than an error indication to the caller.
6. WHILE the device is offline, THE Sacred_Days_Service SHALL supply the cached backend events when a cached response stored within the preceding 6 hours is available, and SHALL supply Sacred_Days_Fallback_Constants when no such cached response is available.
7. THE Sacred_Days_Service SHALL display every sacred day whose date falls from the current Panchang_Day inclusive through 30 days after the current Panchang_Day inclusive, sorted by ascending date, ordering entries that share one date with backend events before Sacred_Days_Fallback_Constants entries, and limiting the displayed list to the first 50 entries in that order.
8. WHEN the active language changes, THE Sacred_Days_Service SHALL reissue the request with the newly active language code and SHALL rebuild the displayed list from the response for that language code.
9. IF the request through `ApiService.getSpiritualCalendarEvents` does not return within 10 seconds, THEN THE Sacred_Days_Service SHALL stop waiting on that request and SHALL apply the failure behaviour of criterion 5.
10. IF a retained backend event omits `emoji`, `colorHex`, or `type`, or carries a value for one of those fields that cannot be parsed, THEN THE Sacred_Days_Service SHALL keep the event in the list and SHALL expose the affected attribute as absent.
11. THE Sacred_Days_Service SHALL obtain every recurring lunar observance, including Pournami, Amavasya, Masa Shivaratri, and Ekadashi, as an ordinary calendar entry supplied by the backend response or by Sacred_Days_Fallback_Constants, and SHALL derive no such observance from Panchang_Engine.

### Requirement 15: Fallback Sacred Days Constants

**User Story:** As a devotee with no connectivity, I want to still see the next sacred days, so that the card stays useful offline.

#### Acceptance Criteria

1. THE Sacred_Days_Fallback_Constants SHALL be declared as compile-time constant values in a dedicated const Dart source file under `lib/core/constants/`, with no value computed from the current date at runtime.
2. THE Sacred_Days_Fallback_Constants SHALL declare at least 1 and at most 200 sacred day entries, such that the latest entry date is at least 92 calendar days after the recorded validity start date, at least 1 entry falls within the first 31 calendar days from the recorded validity start date, and each of the three consecutive calendar months beginning at the recorded validity start date contains at least 1 entry.
3. THE Sacred_Days_Fallback_Constants SHALL declare for each entry one explicit calendar date carrying an absolute year, month and day, with no entry deriving its year from the current date, and SHALL declare entry dates in strictly ascending order with no two entries sharing the same date.
4. THE Sacred_Days_Fallback_Constants SHALL declare for each entry a non-empty Telugu title and a non-empty English title, each between 1 and 60 characters.
5. THE Sacred_Days_Fallback_Constants SHALL record a validity start date and a validity end date, where the validity end date is at least 92 calendar days after the validity start date and is not earlier than the latest declared entry date.
6. IF the current Panchang_Day falls after the recorded validity end date, THEN THE Panchang_Card SHALL omit all fallback entries from the sacred days list and SHALL NOT display an error indication for the omission.
7. IF no backend-supplied sacred day entry is available, THEN THE Panchang_Card SHALL source every sacred day entry it displays from Sacred_Days_Fallback_Constants and SHALL NOT use any inline festival date literal declared outside that const file.
8. WHEN Panchang_Card renders fallback sacred day entries, THE Panchang_Card SHALL exclude entries whose date is earlier than the current Panchang_Day, SHALL order the remaining entries by ascending date, and SHALL display at most the 5 earliest of them.
9. IF the sacred days list for the current Panchang_Day contains 0 entries after filtering, THEN THE Panchang_Card SHALL display a message indicating that no upcoming sacred days are available and SHALL retain the rest of the card content unchanged.

### Requirement 16: Localisation

**User Story:** As a Telugu-reading devotee, I want every panchang label in Telugu, so that the card reads as a panchangam and not as a translation.

#### Acceptance Criteria

1. THE Panchang_Card SHALL resolve the text of every displayed panchang label from the Translation_Files entry for the active language, with no label text supplied by literal strings inside the widget.
2. THE Translation_Files SHALL declare, in both the Telugu entry and the English entry, a non-empty value for each of the 30 tithi names, the 2 paksha names, and the 12 masa names, totalling 44 label keys per language.
3. THE Translation_Files SHALL declare a non-empty Telugu value and a non-empty English value for the Adhika prefix and for the Kshaya qualifier.
4. WHEN the active language changes, THE Panchang_Card SHALL redisplay every panchang label in the newly active language within 1 second, without requiring an application restart and without recomputing the panchang values.
5. THE Panchang_Card SHALL display the same computed panchang values, being the tithi index, the paksha, the masa name, and the tithi end time to the displayed minute, when the active language is Telugu and when it is English, with only the label text differing between the two languages.
6. THE Translation_Files SHALL declare the same set of panchang label keys in the Telugu entry and in the English entry, with no panchang label key present in one entry and absent from the other.
7. IF a panchang label key is absent or has an empty value in the active-language Translation_Files entry, THEN THE Panchang_Card SHALL display the English value for that key and SHALL NOT display the raw key name or a blank label.
8. IF a panchang label key is absent or has an empty value in both the active-language entry and the English entry, THEN THE Panchang_Card SHALL display a placeholder indicating that the label is unavailable and SHALL continue to display all remaining panchang fields unchanged.

### Requirement 17: Replacement of the Placeholder Implementation

**User Story:** As a maintainer, I want the placeholder panchang code removed, so that no code path can display a mean-synodic-month tithi again.

#### Acceptance Criteria

1. THE Home_Page_Source SHALL obtain the tithi index and tithi label for any displayed date from Panchang_Engine, and SHALL contain no definition of and no call to `_getTithi`, `_julianDay`, or `_fromJulianDay`, and no mean-synodic-month constant or fixed new-moon epoch constant.
2. THE Home_Page_Source SHALL obtain the Telugu month label for any displayed date from Masa_Resolver, and SHALL contain no expression that derives a month label from the Gregorian month number, including the `teluguMonths[(now.month + 10) % 12]` offset and any fixed-offset variant of it.
3. THE Home_Page_Source SHALL obtain every sacred day entry it displays, including every Pournami, Amavasya, Masa Shivaratri, and Ekadashi entry, from Sacred_Days_Service, which sources those entries from the organisation's backend calendar or from Sacred_Days_Fallback_Constants, and SHALL contain no fixed-interval loop that generates those occurrences from an epoch constant.
4. THE Panchang_Card SHALL obtain every panchang value it displays from Panchang_Engine, and SHALL perform no date arithmetic and no astronomical calculation of its own.
5. THE Panchang_Engine SHALL reside in a source file separate from Home_Page_Source and SHALL expose its panchang calculations through a public interface that a unit test can call without constructing any widget.
6. THE Home_Page_Source SHALL contain no inline static festival list and SHALL obtain every festival occurrence it displays from Sacred_Days_Service.
7. IF Panchang_Engine, Masa_Resolver, or Sacred_Days_Service cannot produce a value for the requested date, THEN THE Panchang_Card SHALL display an unavailable indicator in place of that value, SHALL NOT display a locally computed substitute value, and SHALL continue to display the values that were produced successfully.

### Requirement 18: Correctness Properties

**User Story:** As a maintainer, I want machine-checkable properties over the engine, so that regressions in the astronomical code are caught automatically.

#### Acceptance Criteria

1. FOR ALL instants in the generated instant domain, THE Panchang_Engine SHALL compute an integer tithi index in the range 1 through 30 inclusive.
2. FOR ALL ordered instant pairs lying within the same interval between two consecutive Amavasya instants, THE Panchang_Engine SHALL compute an Elongation for the later instant that is greater than or equal to the Elongation for the earlier instant, SHALL increase that Elongation by at least 0.4 degrees for every pair separated by at least 1 hour, and SHALL compute a tithi index for the later instant greater than or equal to the tithi index for the earlier instant.
3. FOR ALL instants in the generated instant domain and all ayanamsa offset values in the range 0 degrees inclusive through 360 degrees exclusive, THE Panchang_Engine SHALL compute the same tithi index as it computes using the Ayanamsa_Provider value for that same instant, demonstrating ayanamsa independence of the Elongation-derived tithi.
4. FOR ALL instants in the generated instant domain, THE Ephemeris_Core SHALL satisfy a Julian Day round trip in which converting an instant to a Julian Day and back reproduces the original instant with an absolute difference of 1 second or less.
5. FOR ALL local calendar dates in the generated date domain and all coordinate pairs in the generated coordinate domain with absolute latitude at or below 60 degrees, THE Sunrise_Calculator SHALL compute a sunrise instant strictly earlier than the computed sunset instant for the same date, with a sunrise-to-sunset interval greater than 0 seconds and less than 24 hours.
6. FOR ALL Amanta lunar months whose opening Amavasya instant falls within the generated date domain, THE Masa_Resolver SHALL assign exactly one month name drawn from the 12 Amanta month names carrying at most one "Adhika" prefix, SHALL set the Adhika_Masa flag when and only when the month contains no Solar_Ingress, and SHALL set the Kshaya_Masa flag when and only when the month contains exactly two Solar_Ingress instants.
7. FOR ALL generated date ranges of at least 60 consecutive Panchang_Day values that span a Vriddhi_Tithi, THE Panchang_Engine SHALL name exactly two consecutive Panchang_Day values with the repeated tithi index.
8. FOR ALL generated date ranges of at least 60 consecutive Panchang_Day values that span a Kshaya_Tithi, THE Panchang_Engine SHALL name no Panchang_Day with the skipped tithi index and SHALL expose that skipped tithi index with its start and end instants on the Panchang_Day that contains it.
9. FOR ALL Location_Resolver outcomes enumerated in Requirement 6, being a resolved device position, denied location permission, permanently denied location permission, disabled location services, a position lookup timeout, a lookup error, and a reverse geocoding failure, THE Panchang_Card SHALL display a location display name of at least 1 character and at most 120 characters.
10. THE Test_Suite SHALL evaluate every property in this requirement with the `glados` property-based generator declared in `pubspec.yaml`, using at least 1000 generated cases per property, over a generated instant domain and generated date domain covering 1900-01-01T00:00:00Z through 2100-12-31T23:59:59Z and a generated coordinate domain covering latitudes −90 degrees through +90 degrees inclusive and longitudes −180 degrees inclusive through +180 degrees exclusive.
11. IF a property in this requirement fails for a generated case, THEN THE Test_Suite SHALL fail the test run and SHALL report the shrunk counterexample input together with the generator seed that produced it, so that the failing case is reproducible.
12. FOR ALL instants in the generated instant domain and all coordinate pairs in the generated coordinate domain, THE Panchang_Engine SHALL return a panchang result with the tithi, paksha, and masa fields populated and SHALL NOT terminate the computation with an unhandled error.

### Requirement 19: Golden Fixture Validation

**User Story:** As a maintainer, I want the engine validated against published panchangams, so that the output is trustworthy before release.

#### Acceptance Criteria

1. THE Test_Suite SHALL include at least 20 Golden_Fixture records, each record citing the publication name and edition year of an authoritative Telugu panchangam or the Rashtriya Panchang as the source of each expected value, together with the calendar date and the observer coordinates to which those expected values apply.
2. THE Golden_Fixture set SHALL include at least one date within an Adhika_Masa year whose expected Amanta masa name is the Adhika_Masa month itself.
3. THE Golden_Fixture set SHALL include at least one Kshaya_Tithi date and at least one Vriddhi_Tithi date, each record carrying the expected tithi index or indices for that date and the published tithi end instants at 1-second resolution.
4. THE Golden_Fixture set SHALL include at least one Amavasya date and at least one Pournami date, each record carrying the expected tithi index and the expected paksha.
5. THE Golden_Fixture set SHALL include at least one date on which the Amanta month boundary falls, such that an incorrect masa rule would produce a different month label, and that record SHALL carry the expected masa name for both that date and the immediately preceding date.
6. THE Golden_Fixture set SHALL include at least one date and coordinate pair whose latitude has an absolute value of 66.5 degrees or greater and on which no sunrise occurs, and that record SHALL carry the expected outcome indicating that sunrise is unavailable for that date.
7. THE Golden_Fixture set SHALL include at least one date on which the resolved timezone observes a daylight saving transition, and that record SHALL carry the expected sunrise instant and expected tithi end instant each expressed with its UTC offset.
8. FOR ALL Golden_Fixture records, THE Panchang_Engine SHALL compute a tithi index and a paksha exactly equal to the recorded values, and a masa name equal to the recorded name after trimming leading and trailing whitespace and case-folding.
9. FOR ALL Golden_Fixture records carrying a published tithi end time, THE Panchang_Engine SHALL compute a tithi end instant whose absolute difference from the published value is less than or equal to 120 seconds.
10. FOR ALL Golden_Fixture records carrying a published sunrise time, THE Panchang_Engine SHALL compute a sunrise instant whose absolute difference from the published value is less than or equal to 120 seconds.
11. IF a computed value for any Golden_Fixture record is unequal to the recorded value under criterion 8, or its absolute difference from the published value exceeds the 120-second tolerance of criterion 9 or criterion 10, THEN THE Test_Suite SHALL fail and SHALL report the record identifier, the field name, the expected value, the computed value, and the signed difference in seconds for time fields.
12. WHEN the Golden_Fixture validation executes, THE Test_Suite SHALL evaluate every Golden_Fixture record irrespective of earlier record failures and SHALL report the count of records evaluated, the count passed, and the count failed.
13. IF a Golden_Fixture record omits the source citation required by criterion 1 or omits an expected value for any of the tithi index, paksha, or masa name fields listed in criterion 8, THEN THE Test_Suite SHALL fail and SHALL report an error indicating which record and which missing element caused the failure, without substituting a default expected value.
