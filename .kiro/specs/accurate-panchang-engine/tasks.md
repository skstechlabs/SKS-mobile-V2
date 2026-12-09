# Implementation Plan: Accurate Panchang Engine

## Overview

Implementation language is **Dart / Flutter**, as specified throughout the design document — no pseudocode was used, so no language selection is required.

The plan builds bottom-up: coefficient generators first (they enforce the truncation residual bounds that prove Requirements 1.5 and 1.6), then the pure engine layers in dependency order, then the platform and service layers, then the card, and finally the `home_page.dart` integration that deletes the placeholder code. The purity audit test lands in Task 1.3 so the "no `package:flutter` under `lib/core/panchang/`" rule is enforced while the engine is being written rather than audited afterwards.

Four decisions the design left open are resolved as follows, per the user:

- **State management**: `ChangeNotifier` singletons matching the convention of all 24 files in `lib/core/services/`. No bloc, no `get_it`. `equatable` is used for the new value types only.
- **`geolocator`**: pinned exactly to `14.0.2`. `package_info_plus` stays at `^8.0.0`.
- **Sacred days fallback data (Task 20.3)**: **blocked on user-supplied data.** Structure and tests are built; real dates must come from the organisation's calendar.
- **Golden fixtures (Task 14.3)**: **blocked on user-supplied data.** Format, loader, harness and reporting are built; expected values must be transcribed from an authoritative publication the user names.

Requirements 18 and 19 are mandatory, so property tests and the golden fixture harness are **not** marked optional. Only supplementary unit tests, benchmarks and generator self-tests carry the `*` marker.

## Tasks

- [ ] 1. Dependencies, engine scaffolding and purity enforcement
  - [ ] 1.1 Add the three new dependencies to `pubspec.yaml`
    - Declare `geolocator: 14.0.2` as an exact pin, `geocoding: ^5.0.1`, `flutter_timezone: ^5.1.1`
    - Add the explanatory comment block from the design verbatim: 14.2.0 needs Dart ^3.12.0 against this environment's Dart 3.10.4; 14.0.3–14.1.2 pull `geolocator_linux ^0.2.6` → `package_info_plus ^10.0.0`, conflicting with this app's `^8.0.0`
    - Do NOT raise `package_info_plus`; `timezone ^0.9.2` and `glados ^1.1.7` are already present
    - Run `flutter pub get` and confirm `package_info_plus` stays at `8.3.1`
    - _Requirements: 1.9, 6.12, 6.13_

  - [ ] 1.2 Create `lib/core/panchang/` with the angle helpers and typed exceptions
    - `angles.dart`: `normalize360`, `wrap180`, degree/radian helpers, and the segment-boundary snap that adds 1e-4° when `value mod segment` is within 1e-4° of `segment`
    - `models/panchang_exceptions.dart`: `PanchangRangeException` carrying the offending input name (`instant` | `latitude` | `longitude` | `date`) and a message
    - No `package:flutter` import in either file
    - _Requirements: 2.9, 1.12, 2.7, 3.8, 17.5_

  - [ ] 1.3 Write `test/audit/panchang_purity_test.dart`
    - Assert no file under `lib/core/panchang/` imports `package:flutter`, `dio`, `http` or `shared_preferences`
    - Assert files under `lib/core/panchang/data/` declare `const` lists and read no asset
    - Follow the existing `test/audit/` convention
    - _Requirements: 1.7, 1.8, 17.5_

  - [ ] 1.4 Write `test/audit/panchang_licence_test.dart` and `test/audit/panchang_dependency_pins_test.dart`
    - Assert no entry in `pubspec.lock` is AGPL or LGPL licensed, against the recorded licence table (geolocator MIT, geocoding MIT, flutter_timezone Apache-2.0, timezone BSD-2-Clause)
    - Assert `pubspec.yaml` pins `geolocator` to exactly `14.0.2` and carries the rationale comment
    - _Requirements: 1.9_

- [ ] 2. Ephemeris coefficient generators and reference fixtures
  - [ ] 2.1 Write `tool/panchang/generate_vsop87.dart`
    - Read the public-domain `VSOP87D.ear` series from `tool/panchang/data/` (tool-only, never added to the asset bundle)
    - Retain every term with amplitude ≥ 3e-8 rad (0.0062″); emit `lib/core/panchang/data/vsop87d_earth_l.g.dart` as `const` lists for L0..L5
    - Emit the sum of magnitudes of all discarded terms as both a header comment and `const double vsop87TruncationBoundArcsec`; **fail the generator** if that sum exceeds 0.20″
    - Record the actual retained term count per series in the header
    - _Requirements: 1.1, 1.5, 1.8_

  - [ ] 2.2 Write `tool/panchang/generate_elp2000.dart`
    - Read the ELP2000-82B main-problem Σl series from `tool/panchang/data/`
    - Retain every term with amplitude ≥ 0.01″ (2.8e-6 degree); emit `lib/core/panchang/data/elp2000_82b_lon.g.dart`
    - Emit the discarded-magnitude sum and `const double elp2000TruncationBoundArcsec`; **fail the generator** if it exceeds 2.0″
    - _Requirements: 1.2, 1.6, 1.8_

  - [ ] 2.3 Write `tool/panchang/generate_nutation.dart`
    - Emit `lib/core/panchang/data/nutation_iau1980.g.dart` with the full 63-term IAU 1980 series (Meeus Table 22.A) as `const` lists
    - The abridged 0.5″ formula is explicitly rejected; record why in the header
    - _Requirements: 1.3, 1.8_

  - [ ] 2.4 Write `tool/panchang/generate_reference_data.dart` and commit its output
    - Evaluate the **full** VSOP87D and ELP2000-82B series on a deterministic grid: every 10 days from 1900 through 2100 (≈7,300 points) plus perihelion/aphelion and lunar perigee/apogee dates where truncation error peaks
    - Write `test/fixtures/panchang/vsop87_reference.jsonl` and `elp2000_reference.jsonl` as `{"jdTt": …, "lambdaDeg": …}` records
    - Also emit full-solution Amavasya and Solar_Ingress instants for the masa accuracy test
    - Commit the output so CI needs no network; the script stays re-runnable
    - _Requirements: 1.5, 1.6, 5.5_

  - [ ] 2.5 Create `test/fixtures/panchang/usno_sunrise.json`
    - At least 24 records transcribed from the USNO Astronomical Applications rise/set tables, spanning latitudes 0° to 60° in both hemispheres, all four solstice and equinox weeks, plus mid-season dates
    - Each record cites the query parameters used and its retrieval date
    - _Requirements: 3.3_

  - [ ]* 2.6 Write `test/tool/panchang_generator_test.dart`
    - Assert each generator fails when its discarded-magnitude sum would exceed the declared bound
    - Assert the generated files parse as `const` declarations and expose the truncation bound constants
    - _Requirements: 1.5, 1.6_

- [ ] 3. Numeric primitives and the property-test harness
  - [ ] 3.1 Implement the Julian Day conversion pair in `lib/core/panchang/ephemeris_core.dart`
    - `julianDayFromUtc(DateTime utc)` using `millisecondsSinceEpoch / 86400000 + 2440587.5`
    - `utcFromJulianDay(double jd)` using `.round()` on the millisecond count, never `.floor()`
    - These replace `_julianDay` and `_fromJulianDay` in `home_page.dart`, which truncate to whole hours and to a date-only value respectively
    - _Requirements: 1.10, 1.11_

  - [ ] 3.2 Create `test/core/panchang/panchang_generators.dart`
    - One shared `const panchangExplore = ExploreConfig(numRuns: 1000, random: Random(42))` so the iteration count cannot drift between property tests
    - Generators: `any.panchangInstant` (1900-01-01T00:00:00Z … 2100-12-31T23:59:59Z, uniform in ms, with range endpoints and each ΔT piece join explicitly `choose`n), `any.panchangDate`, `any.panchangCoordinate` (lat −90…+90 inclusive, lon −180 inclusive…+180 exclusive, with ±90, ±66.5, ±60, 0, ±180 `choose`n), `any.panchangTimezone` (drawn from the `timezone` database, biased to DST zones and India), `any.locationOutcome`, `any.backendCalendarPayload`, `any.permissionOutcomePair`
    - Use the house import style: `import 'package:glados/glados.dart' hide group, expect, setUp, tearDown, test;`
    - Add a test asserting a deliberately false property fails with both a shrunk counterexample and the seed in the message
    - _Requirements: 18.10, 18.11_

  - [ ] 3.3 Write `test/core/panchang/julian_day_property_test.dart`
    - **Property 2: Julian Day round trip** — converting an instant to a Julian Day and back reproduces it exactly, and never differs by more than 1 ms
    - **Validates: Requirements 1.11, 18.4**

  - [ ] 3.4 Implement `lib/core/panchang/delta_t.dart`
    - All seven Espenak–Meeus piecewise polynomials from the design's table, with `y = year + (month - 0.5) / 12`, returning ΔT in seconds
    - `jdTt = jdUt + deltaT / 86400`
    - _Requirements: 1.4_

  - [ ]* 3.5 Write `test/core/panchang/delta_t_test.dart`
    - Assert continuity to under a second at each of the six polynomial joins
    - Assert published anchor values at known epochs
    - _Requirements: 1.4_

  - [ ] 3.6 Implement `lib/core/panchang/nutation.dart`
    - `Δψ` and `Δε` from the generated 63-term series; mean obliquity from the Laskar polynomial; true obliquity `ε = ε₀ + Δε`
    - _Requirements: 1.3_

  - [ ]* 3.7 Write `test/core/panchang/nutation_test.dart`
    - Assert `Δψ` magnitude is within the expected ±17″ envelope and that adding it to both λ☉ and λ☾ leaves the elongation unchanged
    - _Requirements: 1.3_

- [ ] 4. Checkpoint - Ensure all tests pass
  - Ensure all tests pass, ask the user if questions arise.

- [ ] 5. Ephemeris_Core apparent longitudes
  - [ ] 5.1 Implement the apparent solar longitude in `ephemeris_core.dart`
    - Evaluate VSOP87D Earth L, B, R with `τ = T/10`; `Θ = normalize360(L_deg + 180)`, `β = -B_deg`
    - Apply the FK5 correction (−0.09033″), nutation in longitude, then annual aberration (−20.4898″ / R with R in AU)
    - _Requirements: 1.1, 1.3_

  - [ ] 5.2 Implement the apparent lunar longitude in `ephemeris_core.dart`
    - Fundamental arguments L′, D, M, M′, F as quartics in T; eccentricity factor `E = 1 - 0.002516 T - 0.0000074 T²` applied as `E^|m|` to every term containing M
    - Σl from the generated series, plus the additive A1/A2/A3 terms (`+3958 sin A1 + 1962 sin(L′ − F) + 318 sin A2`, units 1e-6 degree)
    - Apply nutation in longitude, then the **0.70″ light-time term** — NOT the solar `−20.4898″/R` annual aberration term, which would inject a 20″ error, twice the whole tolerance of criterion 6
    - _Requirements: 1.2, 1.3_

  - [ ] 5.3 Complete the `EphemerisCore` facade
    - `sample(DateTime utc)` as the single memoised primitive returning λ☉, λ☾, β☉, β☾, R, Δψ, ε; 512-entry LRU keyed on `millisecondsSinceEpoch`
    - `apparentSunLongitude`, `apparentMoonLongitude`, `elongation` all read from `sample`, so one instant is one series evaluation
    - `minInstant` / `maxInstant` guards throwing `PanchangRangeException` outside 1900-01-01T00:00:00Z … 2100-12-31T23:59:59Z, computing nothing
    - _Requirements: 1.7, 1.12, 1.13_

  - [ ] 5.4 Write `test/core/panchang/angle_range_property_test.dart`
    - **Property 1: Every emitted angle and segment index is in range** — λ☉, λ☾, elongation and every sidereal longitude in [0, 360); rashi index 1–12; tithi index 1–30
    - **Validates: Requirements 1.1, 1.2, 2.4, 2.5, 4.1, 18.1**

  - [ ] 5.5 Write `test/core/panchang/determinism_property_test.dart`
    - **Property 3: Determinism** — two successive evaluations at the same instant return longitudes identical to the last represented digit
    - **Validates: Requirements 1.7**

  - [ ] 5.6 Write `test/core/panchang/ephemeris_accuracy_test.dart`
    - Load `vsop87_reference.jsonl` and `elp2000_reference.jsonl`; assert `max |Δλ| ≤ 1.0″` for the Sun and `≤ 10.0″` for the Moon
    - Report the worst offender's instant and signed difference on failure
    - Record the ~20-date JPL Horizons cross-check in the same directory as a diagnostic, not as an assertion of record
    - _Requirements: 1.5, 1.6_

  - [ ] 5.7 Write `test/core/panchang/elongation_monotonicity_property_test.dart`
    - **Property 8: Elongation increases strictly and fast enough to bracket a crossing** — within one inter-Amavasya interval the later instant's elongation and tithi index are each greater than or equal to the earlier's, and pairs ≥1 hour apart gain at least 0.4°
    - **Validates: Requirements 18.2**

  - [ ]* 5.8 Add the longitude-pair benchmark to `test/core/panchang/engine_performance_test.dart`
    - Median over a few hundred generated instants under 50 ms for a combined λ☉+λ☾ request, with p99 reported
    - Threshold is the requirement value, not the expected 0.1 ms, so this is a regression guard rather than a CI tripwire
    - _Requirements: 1.13_

- [ ] 6. Lahiri ayanamsa and sidereal conversion
  - [ ] 6.1 Implement `lib/core/panchang/ayanamsa_provider.dart`
    - `ayanamsa(T) = 23.853056 + pA(T)/3600` with `pA(T) = 5028.796195 T + 1.1054348 T² + 0.00007964 T³ − 0.000023857 T⁴` arcseconds, resolution 1e-6 degree
    - `sidereal = normalize360(apparent − ayanamsa(instant))`, so 360° reports as 0° and nothing negative is returned
    - Rashi index `floor(λ_sid / 30) + 1` using the boundary snap from Task 1.2
    - Range guard throwing `PanchangRangeException`, leaving previously returned values unchanged
    - One ayanamsa value is computed per result instant and threaded through every sidereal longitude, making the criterion-8 difference exactly zero by construction
    - _Requirements: 2.1, 2.3, 2.4, 2.5, 2.7, 2.8, 2.9_

  - [ ] 6.2 Write **Property 5** in `test/core/panchang/ayanamsa_property_test.dart`
    - **Property 5: Ayanamsa is monotonic and precesses at the Lahiri rate** — strictly increasing across ordered instant pairs; mean annual change within 0.5″/yr of 50.3″/yr for pairs ≥10 years apart
    - **Validates: Requirements 2.1, 2.3**

  - [ ] 6.3 Add **Property 6** to `test/core/panchang/ayanamsa_property_test.dart`
    - **Property 6: The tithi index is independent of the ayanamsa** — substituting any offset in [0, 360) for the provider's value yields the same tithi index
    - **Validates: Requirements 2.6, 18.3**

  - [ ]* 6.4 Write `test/core/panchang/ayanamsa_test.dart`
    - Assert the epoch 2026.0 value is within 1′ of 24°13′ (design computes 24°12′58.6″, a 1.4″ deviation)
    - Enumerate all 12 rashi and 30 tithi segment boundaries at ±1e-4 and ±1e-5 and assert each lands in the segment beginning at the boundary
    - _Requirements: 2.2, 2.9_

- [ ] 7. Timezone handling and the sunrise calculator
  - [ ] 7.1 Implement the timezone conversion helper under `lib/core/panchang/`
    - UTC instant → local wall-clock via the `timezone` package database offset for that instant, to within 1 second, plus the offset in effect
    - A local wall-clock bound skipped by a spring-forward transition resolves to the first existing instant after the gap; a bound repeated by a fall-back transition resolves to the earlier of the two instants
    - An identifier absent from the database substitutes `Asia/Kolkata` and reports the substitution
    - _Requirements: 3.4, 3.7, 12.1, 12.5, 12.6, 12.7, 12.8_

  - [ ] 7.2 Implement `lib/core/panchang/sunrise_calculator.dart`
    - Iterative Meeus rise/set at `h₀ = −0.833°` for both sunrise and sunset, starting from 12:00 local wall-clock on the requested date, refining δ and α separately at the rise and the set instants, converging to under 0.5 s in up to 10 iterations
    - Step 4 of the design's algorithm: verify both instants fall inside `[localMidnight, nextLocalMidnight)` of the requested local date; if not, treat the date as having no crossing even though `|cosH₀| ≤ 1`
    - No-crossing path: classify continuously-above versus continuously-below from the altitude at transit and antitransit, withhold both instants, return no substitute
    - Return `SunriseResult` carrying the UTC instants, local wall-clock times, the UTC offset, the no-crossing kind and the timezone-fallback flag
    - Input validation rejecting `|φ| > 90`, `|L| > 180` or a date outside 1900–2100 with a typed exception naming the offending input, computing nothing
    - _Requirements: 3.1, 3.2, 3.4, 3.5, 3.6, 3.7, 3.8_

  - [ ] 7.3 Write `test/core/panchang/sunrise_property_test.dart`
    - **Property 9: Sunrise precedes sunset, or neither exists** — for |lat| ≤ 60 sunrise is strictly earlier than sunset with an interval in (0, 24 h); for |lat| > 66.5 either both are present and so ordered, or both are withheld with exactly one of continuously-above / continuously-below reported
    - **Validates: Requirements 3.1, 3.5, 3.6, 18.5**

  - [ ] 7.4 Write `test/core/panchang/range_rejection_property_test.dart`
    - **Property 4: Out-of-range inputs are rejected and compute nothing** — across the ephemeris, the ayanamsa provider and the sunrise calculator, out-of-range instants, latitudes and longitudes each raise a range error naming the offending input and return no computed value
    - **Validates: Requirements 1.12, 2.7, 3.8**

  - [ ] 7.5 Write `test/core/panchang/sunrise_usno_test.dart`
    - Load `usno_sunrise.json`; assert `|Δ| ≤ 60 s` for both sunrise and sunset against every record
    - Note in the test that USNO publishes to the whole minute, so up to 30 s of the budget is their rounding
    - _Requirements: 3.3_

  - [ ]* 7.6 Write `test/core/panchang/sunrise_test.dart`
    - Assert the −0.833° constant is used for both rise and set
    - Assert an unknown timezone identifier substitutes `Asia/Kolkata` and reports the fallback
    - _Requirements: 3.2, 3.7_

- [ ] 8. Checkpoint - Ensure all tests pass
  - Ensure all tests pass, ask the user if questions arise.

- [ ] 9. The single crossing solver
  - [ ] 9.1 Implement `lib/core/panchang/crossing_solver.dart`
    - `findCrossing({f, from, step, horizon, tolerance = 1 s, maxIterations = 60})` where callers pass `f(t) = wrap180(angle(t) − target)`
    - Bracket forward in `step` increments until the sign changes negative→positive or `horizon` is exhausted; step sizes per the design table (tithi end 6 h / 48 h horizon, Amavasya 6 h / 32 d each direction, Solar_Ingress 24 h / 40 d)
    - Brent refinement (inverse quadratic interpolation with bisection fallback) to `|b − a| ≤ 1 s`, capped at 60 iterations
    - Return `CrossingOutcome.unresolved` when no sign change is found inside the horizon or the iteration cap is hit without reaching tolerance
    - _Requirements: 4.3, 4.11, 5.5, 5.9_

  - [ ]* 9.2 Write `test/core/panchang/crossing_solver_test.dart`
    - Stub a non-crossing and a slowly-converging `f` and assert `unresolved` is returned rather than a wrong instant
    - Assert Brent converges in well under the 60-iteration cap for a realistic elongation bracket
    - _Requirements: 4.3, 4.11_

- [ ] 10. Panchang_Day and day-naming tithi
  - [ ] 10.1 Implement `lib/core/panchang/tithi_resolver.dart`
    - Panchang_Day selection: if a sunrise exists for the local date and `now < sunrise`, the boundary is the previous local date's sunrise, so a pre-dawn instant belongs to the Panchang_Day opened by the preceding sunrise
    - `idx = floor(elongation(boundary) / 12) + 1`; tithi end via `Crossing_Solver` to 12 × idx with a 48 h horizon, exposed in the same timezone as the bounding sunrises
    - A tithi end within 60 s of the opening sunrise advances to the following tithi and re-solves its end
    - Vriddhi when `end ≥ nextBoundary`; kshaya when `(idxNext − idx) mod 30 == 2`, exposing the skipped index with start and end instants to 1 s
    - Paksha Shukla for 1–15 and Krishna for 16–30; index 15 labelled Pournami and 30 Amavasya
    - `assert` the invariant that `(idxNext − idx) mod 30 ∈ {0, 1, 2}`
    - Unresolved tithi end keeps the index, reports the end as unavailable and attaches the notice naming the Panchang_Day
    - _Requirements: 4.1, 4.2, 4.3, 4.4, 4.5, 4.6, 4.7, 4.8, 4.9, 4.10, 4.11, 4.12_

  - [ ] 10.2 Write **Property 10** in `test/core/panchang/tithi_naming_property_test.dart`
    - **Property 10: Exactly one tithi names each Panchang_Day** — exactly one day-naming index whose start is at or before the opening boundary and whose end is strictly after it, at most one kshaya tithi, never both a spanning vriddhi and a kshaya, Shukla assigned when and only when the index is 1–15
    - **Validates: Requirements 4.2, 4.8, 4.10**

  - [ ] 10.3 Add **Property 11** to `test/core/panchang/tithi_naming_property_test.dart`
    - **Property 11: Vriddhi repeats and kshaya is skipped** — over generated windows of ≥60 consecutive Panchang_Day values, a vriddhi index names exactly two consecutive days, and a kshaya index names none while being exposed with start and end instants accurate to 1 minute and strictly inside its containing day
    - **Validates: Requirements 4.5, 4.6, 4.7, 18.7, 18.8**

  - [ ] 10.4 Add **Property 12** to `test/core/panchang/tithi_naming_property_test.dart`
    - **Property 12: Pre-dawn instants belong to the preceding Panchang_Day** — for instants at or after local midnight and strictly before that date's local sunrise, the returned boundary equals the preceding local date's sunrise
    - **Validates: Requirements 4.12**

  - [ ]* 10.5 Write `test/core/panchang/tithi_resolver_test.dart`
    - Stub a tithi end coinciding exactly with the opening sunrise and assert the following tithi names the day
    - Stub a non-converging elongation and assert the index is retained with the end reported unavailable and the notice naming the day
    - _Requirements: 4.4, 4.11_

- [ ] 11. Amanta masa resolution
  - [ ] 11.1 Implement `lib/core/panchang/masa_resolver.dart`
    - Half-open month `[A_start, A_end)` from the backward and forward Amavasya crossings around the Panchang_Day boundary; each Solar_Ingress attributed to the single month whose half-open interval contains it
    - Ingress count from `(rashiIndex(siderealSun(A_end − 1 ms)) − rashiIndex(siderealSun(A_start))) mod 12`, then the actual instants via `Crossing_Solver` on `wrap180(siderealSun(t) − 30k)` bracketed inside the month
    - `n == 1` names from the single ingress using the rashi→masa table; `n == 0` resolves the following month and prefixes "Adhika"; `n == 2` names from the earlier ingress and exposes the later ingress's name as `suppressedName` with its instant
    - Rashi→masa: Mesha→Chaitra, Vrishabha→Vaishakha, Mithuna→Jyeshtha, Karka→Ashadha, Simha→Shravana, Kanya→Bhadrapada, Tula→Ashwayuja, Vrischika→Kartika, Dhanu→Margashira, Makara→Pushya, Kumbha→Magha, Meena→Phalguna
    - `MasaInfo` exposes the name, both bounds as UTC and local wall-clock, the ingress count and both flags; unresolved returns no name with both flags left unset
    - _Requirements: 5.1, 5.2, 5.3, 5.4, 5.6, 5.7, 5.8, 5.9_

  - [ ] 11.2 Write `test/core/panchang/masa_property_test.dart`
    - **Property 13: Amanta months tile the timeline and are named consistently with their ingress count** — month end equals the next month's start, the opening boundary lies in exactly one interval, the name is one of the 12 with at most one "Adhika" prefix, the Adhika flag is set when and only when there is no ingress, and the Kshaya flag when and only when there are exactly two, with the suppressed name and instant exposed
    - **Validates: Requirements 5.1, 5.2, 5.3, 5.4, 5.6, 5.7, 5.8, 18.6**

  - [ ] 11.3 Add the masa accuracy assertions to `test/core/panchang/ephemeris_accuracy_test.dart`
    - Assert each computed Amavasya and Solar_Ingress instant is within 1 minute of the full-solution instant from Task 2.4's reference output
    - Add the external-data-free self-check: the elongation at the engine's own reported Amavasya instant must be within 0.01° of 0°
    - _Requirements: 5.5_

  - [ ]* 11.4 Write `test/core/panchang/masa_resolver_test.dart`
    - Assert the full 12-entry rashi→masa table
    - Stub an unresolvable Amavasya and assert the failure result emits no name and leaves both flags unset
    - _Requirements: 5.2, 5.9_

- [ ] 12. Panchang_Engine facade, models and fallbacks
  - [ ] 12.1 Implement the result models under `lib/core/panchang/models/`
    - `panchang_result.dart`: `Paksha`, `DayBoundarySource`, `PanchangNoticeCode` (all eight codes), `PanchangNotice`, `PanchangResult` with the always-present and may-be-absent field split from the design, and a constructor assert on the completeness invariant
    - `tithi_info.dart` (`TithiInfo`, `KshayaTithiInfo`), `masa_info.dart` (`MasaInfo` with `isUnresolved`), `sunrise_result.dart`
    - All value types extend `Equatable` so widget rebuilds stay suppressible and tests can assert structural equality
    - _Requirements: 11.5, 4.5, 4.7, 5.6, 5.8, 12.5, 12.6, 2.8_

  - [ ] 12.2 Implement `lib/core/panchang/panchang_engine.dart`
    - `forInstant({utc, latitude, longitude, timezoneId})` as the single public entry; never throws for an in-range instant; catches every `PanchangRangeException` from the pure subcomponents and converts it to a notice plus a substitution
    - `nextDayBoundary(...)` for the scheduler, with no network and no widget dependency
    - Fallback chain: no local sunrise within the local date → Reference_Location sunrise for that same date with `dayBoundarySubstitutedReference`; that also uncomputable → 06:00 Asia/Kolkata with `dayBoundarySubstitutedFixed`; `|lat| > 90` or `|lon| > 180` → compute from Reference_Location coordinates with `coordinatesOutOfRange`, without touching the persisted resolution; timezone absent from the database → all local times in Asia/Kolkata with `timezoneSubstituted`
    - Substituted boundaries compute tithi, paksha and masa with identical rules and tolerances; an existing local sunrise sets the flag false
    - Compute one ayanamsa value per result and thread it through every sidereal longitude
    - Call the engine synchronously; no `compute` isolate
    - _Requirements: 11.1, 11.2, 11.4, 11.5, 11.6, 11.7, 11.8, 12.2, 12.6, 2.8, 13.1_

  - [ ] 12.3 Write **Property 14** in `test/core/panchang/engine_totality_property_test.dart`
    - **Property 14: A complete panchang result is always produced** — for every generated instant and coordinate pair, including ±90 latitude and out-of-range pairs, the tithi index, paksha, masa, boundary instant and substituted flag are all populated with no unhandled error
    - **Validates: Requirements 11.5, 11.7, 18.12**

  - [ ] 12.4 Add **Property 15** to `test/core/panchang/engine_totality_property_test.dart`
    - **Property 15: Polar substitution is flagged and changes nothing downstream** — above 66.5° with no local sunrise, the boundary equals the Reference_Location sunrise for the same local date with the flag true and the source recorded, and the tithi, paksha and masa equal those computed from that boundary directly; at or below 60° the flag is false
    - **Validates: Requirements 11.1, 11.2, 11.4, 11.8**

  - [ ] 12.5 Write **Property 7** in `test/core/panchang/result_consistency_property_test.dart`
    - **Property 7: One ayanamsa and one timezone per result** — every sidereal longitude is reproducible from the result's single recorded ayanamsa with a difference of exactly 0, and every local wall-clock time from the result's single recorded identifier and its UTC instant to within 1 second
    - **Validates: Requirements 2.8, 12.1, 12.5**

  - [ ] 12.6 Add **Property 16** to `test/core/panchang/result_consistency_property_test.dart`
    - **Property 16: Panchang_Day boundaries follow the local calendar, not a fixed 24 hours** — consecutive boundaries fall on consecutive local dates 23 to 25 hours apart in DST-observing zones, and the two instants bounding a transition each carry the offset in effect at that instant
    - **Validates: Requirements 3.4, 12.2, 12.3**

  - [ ]* 12.7 Write `test/core/panchang/engine_failure_path_test.dart`
    - Inject a failing sunrise calculator to reach the 06:00 Asia/Kolkata double fallback and assert the result is still complete
    - Inject an unknown timezone identifier and assert all local times use Asia/Kolkata with the substituted flag set
    - Assert an out-of-range coordinate pair does not alter the previously stored resolution
    - _Requirements: 11.6, 11.7, 12.6_

  - [ ]* 12.8 Complete `test/core/panchang/engine_performance_test.dart`
    - Median `forInstant` under 50 ms and a sunrise/sunset request under 100 ms, with p99 reported
    - _Requirements: 1.13, 3.1_

- [ ] 13. Checkpoint - Ensure all tests pass
  - Ensure all tests pass, ask the user if questions arise.

- [ ] 14. Golden fixture harness (expected values blocked on user-supplied data)
  - [ ] 14.1 Build the fixture format, loader and comparison harness
    - Define the record schema from the design: `id`, `source` (publication, editionYear, page, retrievedBy, retrievedOn), `tags`, `date`, `location` (lat, lon, tzId, label), `expected` (tithiIndex, tithiName, paksha, masa, isAdhika, isKshaya, sunriseLocal, tithiEndLocal, sunriseAvailable)
    - Write `test/core/panchang/golden_fixture_test.dart` as a VM test loading `test/fixtures/panchang/golden_fixtures.json` with `dart:io`
    - Soft-assert accumulator, never fail-fast: every record is evaluated regardless of earlier failures, and the report ends with the evaluated, passed and failed counts
    - Tolerances: tithi index and paksha exact; masa name after trimming and case folding; tithi end within 120 s; sunrise within 120 s
    - Each mismatch reports the record id, the field name, the expected value, the computed value, and for time fields the signed difference in seconds
    - A record missing its citation or any of the three required expected values fails naming the record and the element, substituting no default
    - Also create `tool/panchang/fixture_template.json` for transcription; the tool must **never** compute an expected value, since a fixture generated from the engine would validate the engine against itself
    - _Requirements: 19.1, 19.8, 19.9, 19.10, 19.11, 19.12, 19.13_

  - [ ] 14.2 Add **Property 34** to `test/core/panchang/golden_fixture_test.dart`
    - **Property 34: Malformed golden fixtures fail loudly** — with the citation, expected tithi index, expected paksha or expected masa name removed, validation fails naming the record and the missing element, substituting no default
    - **Validates: Requirements 19.13**

  - [ ] 14.3 Populate `golden_fixtures.json` with at least 20 cited records — **BLOCKED ON USER-SUPPLIED DATA**
    - **This task must NOT be completed with invented expected values.** The entire purpose of these fixtures is to prove agreement with a published source; fabricated values would prove nothing and would silently certify a wrong engine.
    - Before starting, the user must name the authoritative edition (a specific Telugu panchangam such as Mulugu or Rasi Phalalu, or the Rashtriya Panchang from the Positional Astronomy Centre) and supply or approve the transcribed records
    - Required tag coverage, asserted by the harness rather than trusted to review: `adhika-masa` (a date inside an Adhika masa whose expected name *is* the Adhika month), `kshaya-tithi` and `vriddhi-tithi` (one each, with expected indices and published end instants at 1-second resolution), `amavasya` and `pournami` (one each, with index and paksha), `masa-boundary` (an Amanta boundary date carrying the expected masa for that date *and* the preceding date), `no-sunrise` (|lat| ≥ 66.5 with sunrise expected unavailable), `dst-transition` (a transition date with sunrise and tithi end each carrying its UTC offset)
    - Each record records publication and edition, page or date-entry reference, observer coordinates as published, transcriber initials and transcription date
    - _Requirements: 19.1, 19.2, 19.3, 19.4, 19.5, 19.6, 19.7_

- [ ] 15. Location_Resolver
  - [ ] 15.1 Implement `lib/core/services/location_resolver_service.dart`
    - `ChangeNotifier` singleton with a private constructor, matching the convention of the other 24 files in `lib/core/services/`
    - `resolve()`, `forceDeviceResolve()`, `onAppForegrounded()`, plus `current` and `isResolving`
    - The nine-step resolution order from the design, each branch tagged with a `LocationSource`: persisted and under 24 h → return unchanged with no position request; otherwise discard; one position request per foreground session; services disabled, denied, deniedForever, 10 s position timeout, position error, timezone unresolved → Reference_Location (17.3850, 78.4867), `Asia/Kolkata`, Hyderabad label
    - Device path: coordinates rounded to 4 decimals, identifier from `FlutterTimezone.getLocalTimezone()` validated against the `timezone` database, display name from `placemarkFromCoordinates()` with a 5 s timeout; on geocoding failure with coordinates in hand, retain them and format the display name as a hemisphere-tagged coordinate label
    - Persist `{lat, lon, tzId, displayName, source, resolvedAtMs}` to `shared_preferences` under `panchang_location_v1`
    - Record `timezoneOffsetSuspect` when the device zone offset differs from `lon / 15` by more than 3 hours — diagnostic only, never a fallback trigger
    - 15 s worst case holds by construction: the two unbounded operations are sequential with 10 s and 5 s ceilings
    - `LocationResolution` and the `LocationSource` / `DisplayNameSource` enums extend `Equatable`
    - _Requirements: 6.1, 6.2, 6.3, 6.4, 6.5, 6.6, 6.7, 6.8, 6.9, 6.10, 6.11, 6.12, 6.13, 6.14, 6.15_

  - [ ] 15.2 Write **Property 18** in `test/core/services/location_resolver_property_test.dart`
    - **Property 18: Location resolution is well formed, persisted and rate limited** — latitude and longitude in range at 4 decimals, exactly one identifier present in the database, exactly one display name of 1–64 characters, field-for-field persistence round trip, ages under 24 h returned unchanged with no position request, ages of 24 h or more discarded and re-resolved, and at most one position request per foreground session
    - **Validates: Requirements 6.1, 6.9, 6.10, 6.11, 6.13, 6.14**

  - [ ] 15.3 Add **Property 19** to `test/core/services/location_resolver_property_test.dart`
    - **Property 19: A failed reverse geocode degrades to a lossless coordinate label** — the coordinate pair and identifier are retained and the display name parses back to the same latitude and longitude at 4 decimals with correct hemisphere indicators
    - **Validates: Requirements 6.8**

- [ ] 16. Platform permission declarations and the permission checker fix
  - [ ] 16.1 Rewrite the location keys in `ios/Runner/Info.plist`
    - Delete `NSLocationAlwaysUsageDescription` (lines 54–58 currently declare two keys with a "nearby spiritual events" string that names the wrong purpose)
    - Replace the `NSLocationWhenInUseUsageDescription` value with: "Your location is used to calculate sunrise, sunset and panchang timings for where you are." — 103 characters, inside the 20–200 bound, naming sunrise, sunset and panchang timings, with no reference to nearby events
    - Do not add `NSLocationAlwaysAndWhenInUseUsageDescription`, so this becomes the only `NSLocation*` key in the file
    - _Requirements: 10.1, 10.2_

  - [ ] 16.2 Verify `android/app/src/main/AndroidManifest.xml`
    - Confirm `ACCESS_FINE_LOCATION` and `ACCESS_COARSE_LOCATION` remain declared (lines 17–18) and that `ACCESS_BACKGROUND_LOCATION` is absent
    - Confirm `geolocator_android` does not merge in a background-location permission, so no `tools:node="remove"` is needed
    - _Requirements: 10.3, 10.4_

  - [ ] 16.3 Remove `Permission.location` from `lib/core/utils/permission_checker.dart`
    - The file reads six statuses and routes on "at least half granted". With this feature location is legitimately optional, so a user who declines it must not be pushed to `/permission-screen` because the granted count fell below half
    - Leave the heuristic itself untouched; this is a one-line change to the permission list
    - _Requirements: 8.6, 9.6_

  - [ ] 16.4 Make the location tile in `lib/core/widgets/permission_screen.dart` status-display-only
    - Route its action to app settings rather than requesting the permission, since Requirement 8 places the onboarding ask on `all_permissions_screen.dart` and Requirement 9 places the later ask on the notifications page; a third ask would break the one-prompt-at-a-time rule
    - If the screen proves unreachable from the router, delete the location tile instead
    - _Requirements: 8.2_

  - [ ] 16.5 Write `test/audit/panchang_platform_declarations_test.dart`
    - Assert `Info.plist` has exactly one `NSLocation*` key whose value is 20–200 characters, names sunrise, sunset and panchang, and contains no "nearby"
    - Assert the manifest declares FINE and COARSE and does not declare `ACCESS_BACKGROUND_LOCATION`, so a later dependency bump cannot silently reintroduce it
    - _Requirements: 10.1, 10.2, 10.3, 10.4_

- [ ] 17. Permission sequence and the later re-ask
  - [ ] 17.1 Replace the navigation logic in `lib/features/auth/all_permissions_screen.dart` with the sequential state machine
    - Both `_checkPermissions()` (~line 104) and `_requestPermission()` (~line 160) currently call `context.go('/')` the instant notification permission is granted, which makes any location ask on this screen dead code on the happy path. Navigation moves to the end of the sequence.
    - Implement the 11 states from the design: `ReadingStatus`, `UnsupportedPlatform`, `RequestingNotification`, `NotificationSettled`, `NotificationErrored`, `RequestingLocation`, `LocationErrored`, `LocationBlocked`, `BothSettled`, `Skipped`, `Navigating`
    - Both items on one screen with no intermediate route change; the location prompt begins only after the notification prompt is dismissed, within 1000 ms; navigation occurs only from `BothSettled`, within 1000 ms; the purpose message renders before the location prompt; `LocationBlocked` renders "Open Settings" instead of re-prompting; two independent tri-state badges refreshed within 1000 ms of a status read; `didChangeAppLifecycleState(resumed)` re-reads both statuses and never navigates on notification alone; a 30 s `Future.any` watchdog treats a hung request as denied, names the failed permission and continues the sequence; `UnsupportedPlatform` short-circuits (replacing today's `if (kIsWeb) context.go('/')`)
    - Read location status through `geolocator` (`checkPermission`, `requestPermission`, `isLocationServiceEnabled`), not `permission_handler`, so one package owns the location lifecycle
    - Keep `_persistPermissionGranted`, `_setupOneSignalUser`, the `notification_permission_seen` flag, `PopScope` and `_skipPermission` as they are; only the control flow changes
    - _Requirements: 8.1, 8.2, 8.3, 8.4, 8.5, 8.6, 8.7, 8.8, 8.9, 8.10, 8.11, 8.12, 8.13_

  - [ ] 17.2 Write `test/features/auth/permission_sequence_property_test.dart`
    - **Property 20: The permission sequence never overlaps prompts and never navigates early** — across every outcome pair, every initial notification state including already-granted, and every resume point, the prompt log shows notification before location with no two prompts alive at once, no navigation until both requests complete, and each permission displaying exactly one of the three states
    - **Validates: Requirements 8.2, 8.3, 8.4, 8.8, 8.9, 8.11**

  - [ ]* 17.3 Write `test/features/auth/all_permissions_screen_test.dart`
    - Widget tests for the single-screen layout, the purpose message before the prompt, the "Open Settings" control when permanently denied, both platform branches, and the non-mobile short-circuit
    - _Requirements: 8.1, 8.5, 8.7, 8.10, 8.13_

  - [ ] 17.4 Add the location re-ask to `lib/features/notifications/notifications_page.dart`
    - Add `with WidgetsBindingObserver` and a `didChangeAppLifecycleState` that re-reads location permission and rebuilds the control
    - In `initState`, evaluate the gate (`not granted` and `now − declineAtMs ≥ 168 h`, read from `shared_preferences` key `panchang_location_decline_at_ms` so the window survives restarts) and render an **inline banner** within 2 seconds carrying the purpose message from the translation files, an accept control and a decline control — a banner, not a dialog, matching the notification-permission banner already on this page
    - Accept → `Geolocator.requestPermission()` while the OS still permits a prompt; render "Open Settings" when `deniedForever` on Android or `denied` on iOS after the single permitted prompt, using a persisted `panchang_location_prompted_once` flag because iOS reports `denied` both before and after its one prompt
    - Any non-granted ending, by decline control or OS prompt, writes `declineAtMs = now`
    - On granted: remove the banner and the settings control, clear `declineAtMs`, and call `LocationResolverService().forceDeviceResolve()`
    - _Requirements: 9.1, 9.2, 9.3, 9.4, 9.5, 9.7, 9.8_

  - [ ] 17.5 Write **Property 21** in `test/features/notifications/location_reask_property_test.dart`
    - **Property 21: The 168-hour decline backoff holds in both directions** — below 168 hours no request is displayed across any number of page opens and restarts; at or beyond 168 hours, and when no decline instant is persisted, the request is displayed with its purpose message and both controls, and any non-granted ending persists the new decline instant
    - **Validates: Requirements 9.1, 9.4, 9.6**

  - [ ] 17.6 Add **Property 22** to `test/features/notifications/location_reask_property_test.dart`
    - **Property 22: Granting location re-resolves immediately and clears the backoff** — regardless of how many position requests the session has already issued, granting discards the persisted Reference_Location resolution, issues a new position request inside the 10 s bound, clears the decline instant, and removes both controls
    - **Validates: Requirements 9.5, 9.8**

  - [ ]* 17.7 Write `test/features/notifications/notifications_page_location_test.dart`
    - Widget tests for the accept control presenting the OS prompt and for the settings control replacing it in the blocked states
    - _Requirements: 9.2, 9.3_

- [ ] 18. Checkpoint - Ensure all tests pass
  - Ensure all tests pass, ask the user if questions arise.

- [ ] 19. Translations and the label fallback chain
  - [ ] 19.1 Add the panchang keys to `assets/translations/te.json` and `assets/translations/en.json`
    - 44 label keys per language: `panchang_tithi_1` … `panchang_tithi_30` (15 = Pournami, 30 = Amavasya), `panchang_paksha_shukla`, `panchang_paksha_krishna`, `panchang_masa_chaitra` … `panchang_masa_phalguna`
    - Plus `panchang_prefix_adhika`, `panchang_qualifier_kshaya`
    - Plus `panchang_location_purpose` (shared by the onboarding screen and the notifications page, 20–200 characters in both languages), `panchang_location_default_notice`, `panchang_boundary_substituted_notice`, `panchang_label_unavailable`, `panchang_no_upcoming_sacred_days`
    - Both files must declare the identical key set with non-empty values
    - _Requirements: 16.2, 16.3, 10.5_

  - [ ] 19.2 Add the English fallback to `LocalizationService` and create `PanchangLabels`
    - In `lib/core/services/localization_service.dart`, add `Map<String, String>? _englishFallback`, `Future<void> _ensureEnglishFallback()` loading `en.json` lazily once, and `String translateWithEnglishFallback(String key)`. Leave `translate` itself unchanged so no existing screen's behaviour moves.
    - Create `lib/features/home/panchang/panchang_labels.dart` wrapping it with the three-step chain: active language → English → the `panchang_label_unavailable` placeholder
    - _Requirements: 10.6, 16.1, 16.7, 16.8_

  - [ ] 19.3 Write **Property 30** in `test/features/home/panchang/panchang_labels_property_test.dart`
    - **Property 30: Translation files declare matching, non-empty panchang keys** — every panchang key is present and non-empty in both entries, every purpose message is 20–200 characters, and the Telugu key set equals the English key set
    - **Validates: Requirements 10.5, 16.2, 16.6**

  - [ ] 19.4 Add **Property 31** to `test/features/home/panchang/panchang_labels_property_test.dart`
    - **Property 31: The label fallback chain never shows a key or a blank** — absent or empty in the active language shows the English value; absent or empty in both shows the placeholder; the raw key and a blank label are never shown; every remaining field continues to display
    - **Validates: Requirements 10.6, 16.7, 16.8**

- [ ] 20. Sacred days: cache fix, constants and service
  - [ ] 20.1 Add an optional `diskTtl` parameter to `DataCacheService.set`
    - `set` currently passes its own `_diskTtl` of 24 hours to the disk layer regardless of the `ttl` argument, so the disk copy's age cannot express Requirement 14 criterion 6's 6-hour window
    - Change to `void set<T>(String key, T data, {Duration? ttl, Duration? diskTtl})` with `_disk.set(key, data, ttl: diskTtl ?? _diskTtl)`, so every existing caller keeps the 24-hour disk TTL
    - _Requirements: 14.6_

  - [ ] 20.2 Fix the offline read in `ApiService.getSpiritualCalendarEvents`
    - The method currently reads memory-only cache and returns `{'success': false, 'events': []}` when offline, so after a restart with no network a response cached 10 minutes ago is unreachable
    - Use `DataCacheService().getWithDiskFallback(cacheKey, checkFreshness: true)` on the offline path, returning `{'success': false, 'events': []}` only on a miss
    - Write the cache with `ttl: 6 hours, diskTtl: 6 hours`
    - Do NOT lower dio's shared 30-second timeouts; the instance is shared by authentication, profile and audio calls
    - _Requirements: 14.6_

  - [ ] 20.3 Scaffold `lib/core/constants/sacred_days_fallback.dart` — **DATE VALUES BLOCKED ON USER-SUPPLIED DATA**
    - **This task must NOT be completed with invented festival dates.** The organisation's own calendar is the only valid source; fabricated dates would display wrong observances to devotees offline. Ask the user for the authoritative list covering at least three consecutive months before filling in entries.
    - Build the structure now: `class SacredDayConst` with `const` constructor and fields `year`, `month`, `day`, `titleTe`, `titleEn`, and optional `emoji`, `colorHex`, `type`
    - Declare `sacredDaysValidityStart`, `sacredDaysValidityEnd` and `const List<SacredDayConst> sacredDaysFallback`
    - Every value compile-time constant; no `DateTime.now()` anywhere in the file; every entry carries an absolute year, month and day; entries in strictly ascending date order with no duplicates; Telugu and English titles each 1–60 characters and non-empty
    - Coverage the supplied data must satisfy: 1–200 entries; the latest entry at least 92 days after the validity start; at least one entry in the first 31 days; at least one entry in each of the three consecutive calendar months from the validity start; the validity end at least 92 days after the start and not earlier than the latest entry
    - _Requirements: 15.1, 15.2, 15.3, 15.4, 15.5_

  - [ ] 20.4 Write `test/core/constants/sacred_days_fallback_property_test.dart`
    - **Property 28: The fallback constants satisfy their declared coverage and ordering** — absolute dates, Telugu and English titles of 1–60 characters, 1–200 entries in strictly ascending order with no duplicates, latest entry at least 92 days after the validity start, at least one entry in the first 31 days, at least one entry in each of the three months from the start, and a validity end at least 92 days after the start and not before the latest entry
    - **Validates: Requirements 15.2, 15.3, 15.4, 15.5**

  - [ ] 20.5 Implement `lib/core/services/sacred_days_service.dart`
    - `ChangeNotifier` singleton exposing `days`, `source` (`backend` | `cachedBackend` | `fallback`), `isLoading` and `load({languageCode, panchangDay})`
    - Exactly one request per build through `ApiService.getSpiritualCalendarEvents(lang: languageCode, days: 60)`, wrapped in `.timeout(const Duration(seconds: 10), onTimeout: () => const {'success': false, 'events': <dynamic>[]})` so a timeout lands on the same path as a failure response
    - Parse `date`, `emoji`, `title`, `colorHex`, `type` with `date` and `title` required; exclude an event missing or carrying an unparseable `date` or missing a non-empty `title` while retaining every other event of the same response; keep events whose optional fields are missing or unparseable with that attribute exposed as absent
    - Failure, missing list or zero events → `Sacred_Days_Fallback_Constants`, returning a list rather than an error
    - Offline → cached backend events when a cached response under 6 hours old exists, otherwise the fallback constants
    - Display entries from the current Panchang_Day through 30 days after it, ascending by date, backend before fallback on a shared date, limited to the first 50
    - A language change reissues one request with the new code and rebuilds from that response
    - `SacredDay` and `SacredDayOrigin` as the shared model for backend and fallback entries, extending `Equatable`
    - Derive no observance from `Panchang_Engine`; Pournami, Amavasya, Masa Shivaratri and Ekadashi are ordinary calendar entries
    - _Requirements: 14.1, 14.2, 14.3, 14.4, 14.5, 14.6, 14.7, 14.8, 14.9, 14.10, 14.11_

  - [ ] 20.6 Write **Property 25** in `test/core/services/sacred_days_service_property_test.dart`
    - **Property 25: Backend payload parsing keeps every valid event and drops only invalid ones** — every event with a parseable date and non-empty title is retained with all five fields mapped, every invalid event is excluded while the rest of the response survives, and every retained event with a missing or unparseable optional field is kept with that attribute absent
    - **Validates: Requirements 14.2, 14.3, 14.4, 14.10**

  - [ ] 20.7 Add **Property 26** to `test/core/services/sacred_days_service_property_test.dart`
    - **Property 26: The sacred days list is always a correctly ordered, bounded window** — only entries from the current Panchang_Day through 30 days after, ascending by date, backend before fallback on a shared date, at most 50 entries, and a list rather than an error for every failure shape
    - **Validates: Requirements 14.5, 14.7**

  - [ ] 20.8 Add **Property 27** to `test/core/services/sacred_days_service_property_test.dart`
    - **Property 27: The sacred days source follows connectivity and cache age** — exactly one request per language code with a 60-day horizon, a language change reissuing exactly one request and rebuilding from it, and offline reads using the cached events below 6 hours of age and the fallback constants otherwise
    - **Validates: Requirements 14.1, 14.6, 14.8**

  - [ ] 20.9 Write `test/audit/sacred_days_independence_test.dart`
    - Assert `sacred_days_service.dart` imports nothing from `lib/core/panchang/`, so no observance can be computed per device
    - Assert `sacred_days_fallback.dart` contains no `DateTime.now()`
    - _Requirements: 14.11, 15.1_

  - [ ]* 20.10 Write `test/core/services/sacred_days_service_test.dart`
    - A never-completing API mock reaching the 10-second ceiling and falling through to the fallback constants
    - _Requirements: 14.9_

- [ ] 21. Card, controller and rollover scheduler
  - [ ] 21.1 Implement `lib/features/home/panchang/rollover_scheduler.dart`
    - `scheduleFor(DateTime boundary)` replacing any pending timer, so exactly one pending recomputation exists at any time, targeting the earliest boundary strictly after the current instant
    - On the boundary: recompute for the Panchang_Day containing the current instant, display within 60 seconds, and schedule the following boundary
    - `onAppResumed(displayedBoundaryEnd)`: recompute and reschedule when the boundary has passed; otherwise retain the displayed values and leave the pending target untouched
    - A fire more than 60 seconds early retains the displayed values and reschedules one recomputation for that boundary
    - `cancel()` leaving no pending work and making no subsequent update
    - Every recomputation goes through the engine with zero network requests
    - _Requirements: 13.1, 13.2, 13.3, 13.5, 13.6, 13.7, 13.8_

  - [ ] 21.2 Implement `lib/features/home/panchang/panchang_controller.dart`
    - `ChangeNotifier` exposing `result`, `location`, `phase` (`resolvingLocation` | `ready` | `staleUpdateFailed`), with `load()`, `recompute()`, `onLocationGranted()`, `onAppResumed()` and `dispose()`
    - `load()` starts the sacred days load independently of location so the list renders while the location resolves, then resolves location, then calls the engine, then schedules the rollover
    - Memoise the result by `(dayBoundaryUtc, lat, lon, tzId)` so a language change recomputes nothing
    - A coordinate or timezone change cancels the pending recomputation, recomputes and redisplays within 2 seconds, and schedules the next boundary for the changed values
    - An incomplete recomputation retains the previous result, sets `staleUpdateFailed` and still schedules the next boundary
    - Listens to `LocalizationService` for language changes and to `LocationResolverService` for resolution changes; `dispose()` cancels the scheduler, so Requirement 13.5 holds by widget lifetime
    - _Requirements: 13.4, 13.9, 16.4, 7.8, 9.5_

  - [ ] 21.3 Write **Property 23** in `test/features/home/panchang/rollover_scheduler_property_test.dart`
    - **Property 23: Exactly one pending recomputation, and none after disposal** — across insertion, boundary reached, resume, coordinate change, timezone change and early fire, at most one pending recomputation exists targeting the earliest boundary strictly after now, every recomputation runs through the engine with zero network requests, a resume before the boundary changes nothing, an early fire reschedules without changing the display, and disposal leaves nothing pending
    - **Validates: Requirements 13.1, 13.4, 13.5, 13.6, 13.7, 13.8**

  - [ ] 21.4 Add **Property 24** to `test/features/home/panchang/rollover_scheduler_property_test.dart`
    - **Property 24: A boundary that has passed triggers recomputation on resume** — for every positive offset past the displayed boundary, resuming advances the displayed Panchang_Day within 2 seconds and schedules the following boundary
    - **Validates: Requirements 13.2, 13.3**

  - [ ] 21.5 Implement `panchang_card.dart` and `sacred_days_list.dart`
    - Extract the card from `home_page.dart` (`_buildSpiritualCalendar()` spans lines 1027–1358, its helpers another ~200 lines) into `lib/features/home/panchang/`
    - The card owns its `PanchangController`, created in `initState` and disposed in `dispose`, and registers **its own** `WidgetsBindingObserver` whose handler calls exactly one method, `PanchangController.onAppResumed()`. Do not touch `home_page.dart`'s `didChangeAppLifecycleState`, whose comment deliberately guards against re-triggering five network loads.
    - `build` has **no early return and no path yielding `SizedBox.shrink`**: the card container is always returned and only individual slot contents vary, which is how Requirement 7.5 is enforced structurally
    - Display the display name truncated to 40 characters, the Hyderabad label plus a default-location indication for every Reference_Location fallback source, a prompt control while permission is requestable, a settings control when permanently denied, no indication or control when a device resolution happens to carry the Hyderabad label, the sunrise wall-clock time to the minute, and the new name and recomputed sunrise within 5 seconds of a post-grant resolution
    - While a resolution is in progress, show the sacred days list and a resolving indication in place of the panchang values
    - Persistent, non-auto-dismissing in-card indication whenever the day boundary is substituted, held for as long as that Panchang_Day shows
    - An unavailable value renders an unavailable indicator in its own slot only, with no locally computed substitute
    - Sacred days rendering: exclude entries earlier than the current Panchang_Day, order ascending, show at most the 5 earliest fallback entries, drop entries past the validity end silently, and show the no-upcoming-sacred-days message when the filtered list is empty
    - All label text from `PanchangLabels`; no literal label strings, no date arithmetic and no astronomical calculation in the widget
    - _Requirements: 7.1, 7.2, 7.3, 7.4, 7.5, 7.6, 7.7, 7.8, 7.9, 11.3, 15.6, 15.7, 15.8, 15.9, 16.1, 17.4, 17.7_

  - [ ] 21.6 Write **Property 17** in `test/features/home/panchang/panchang_card_property_test.dart`
    - **Property 17: The card survives every location outcome** — across all nine outcomes including an in-progress resolution, the card is present with non-zero size and shows a display name of 1–120 characters, and every Reference_Location fallback shows the Hyderabad label and the default-location indication
    - **Validates: Requirements 6.16, 7.1, 7.2, 7.5, 18.9**

  - [ ] 21.7 Add **Property 29** to `test/features/home/panchang/panchang_card_property_test.dart`
    - **Property 29: Fallback rendering filters, orders and limits, and expires silently** — rendered fallback entries exclude earlier dates, are ascending, number at most 5 and each correspond to a declared constant; past the validity end nothing renders and no error is shown
    - **Validates: Requirements 15.6, 15.7, 15.8**

  - [ ] 21.8 Add **Property 33** to `test/features/home/panchang/panchang_card_property_test.dart`
    - **Property 33: An unavailable value degrades only its own slot** — for the tithi end instant, the masa name and the kshaya tithi, the card shows an unavailable indicator in that slot, no locally computed substitute, and every successfully produced field unchanged
    - **Validates: Requirements 17.7**

  - [ ] 21.9 Add **Property 32** to `test/features/home/panchang/panchang_labels_property_test.dart`
    - **Property 32: Language is a display concern only** — the tithi index, paksha, masa name and tithi end time to the displayed minute are identical in Telugu and English, and a language change redisplays every label within 1 second while issuing zero additional engine computations
    - **Validates: Requirements 16.4, 16.5**

  - [ ]* 21.10 Write `test/features/home/panchang/panchang_card_test.dart`
    - Widget tests for the single-state claims: the prompt and settings control matrix, the resolving state showing sacred days, the device-resolution-with-Hyderabad-label case, the polar indication surviving a 60-second pump, the timezone-change recomputation inside 2 seconds, the 5-second post-grant refresh, the empty sacred days message, and the "could not update" indication retaining previous values
    - _Requirements: 7.3, 7.6, 7.7, 7.9, 11.3, 12.4, 13.9, 15.9_

  - [ ] 21.11 Write `test/audit/panchang_card_purity_test.dart`
    - Assert `panchang_card.dart` performs no `DateTime` arithmetic, contains no inline translation call and no non-ASCII literal
    - _Requirements: 16.1, 17.4_

- [ ] 22. Home page integration and placeholder removal
  - [ ] 22.1 Wire `PanchangCard` into `lib/features/home/home_page.dart` and delete the placeholder code
    - Replace the `_buildSpiritualCalendar()` call site at line 430 with `const PanchangCard()`
    - Delete, per the design's line-numbered table: `_buildSpiritualCalendar()` (1027–1358), `_buildEventRow()` (1359–1456), `_getTithi()` and the `_TithiInfo` class (1493–1572, 3071), `_julianDay()` (1574–1589), `_getSpiritualEvents()` including both lunar loops and the inline static festival list (1590–1721), `_fromJulianDay()` (1722–1740), the `teluguMonths` list and the `(now.month + 10) % 12` expression (1038–1069), the `_SpiritualEvent` class (3054–3070), the `_backendCalendarEvents` field and `_loadCalendarEvents()` with its `initState` call (97, 132, 353–367), and the `synodicMonth` / `knownNewMoon` constants (1495, 1498, 1594, 1595)
    - Delete `_isSameDay()` (1457) only if no other caller remains
    - Leave `didChangeAppLifecycleState` (line 163) with its comment and empty body intact; the resume hook lives on the card
    - _Requirements: 17.1, 17.2, 17.3, 17.4, 17.6, 15.7_

  - [ ] 22.2 Write `test/audit/panchang_placeholder_removal_test.dart`
    - Assert `home_page.dart` contains none of `_getTithi`, `_julianDay`, `_fromJulianDay`, `teluguMonths`, `(now.month + 10) % 12`, `synodicMonth`, `knownNewMoon`, `_SpiritualEvent`, `_TithiInfo`, and no inline festival `DateTime(year, …)` literal
    - _Requirements: 17.1, 17.2, 17.3, 17.6, 15.7_

- [ ] 23. Final checkpoint - Ensure all tests pass
  - Ensure all tests pass, ask the user if questions arise.
  - Confirm the two data-blocked tasks (14.3 golden fixture values, 20.3 fallback dates) are either filled from user-supplied sources or still openly flagged as outstanding — neither may be closed with invented data.

## Notes

- Tasks marked with `*` are optional. Only supplementary unit tests, generator self-tests and benchmarks carry the marker. Requirements 18 and 19 are mandatory, so all 34 property tests and the golden fixture harness are **not** optional.
- Tasks 14.3 and 20.3 are **blocked on user-supplied data** and must not be completed with invented values. Everything around them — format, loader, harness, tolerances, failure reporting, coverage assertions — is built in the preceding tasks so the data can drop in and be validated immediately.
- Each property is implemented by exactly one property-based test, carrying the house tag comment naming the feature, the property number and the property statement.
- All property tests draw from the single shared `ExploreConfig(numRuns: 1000, random: Random(42))` in Task 3.2 so the iteration count and seed cannot drift.
- Property tests needing a `WidgetTester` (Properties 17, 20, 21, 22, 23, 24, 29, 32, 33) follow the repo's documented workaround: a single `testWidgets` drawing generated cases from the same `glados` generators in a seeded loop, as `text_scaling_property_test.dart` already does.
- Four checkpoints sit after the numeric primitives, after sunrise, after the engine facade, and at the end.
- The generator scripts in Task 2 run before the ephemeris code that consumes their `const` output, because the generators enforce the truncation residual bounds that make Requirements 1.5 and 1.6 provable.
- The purity audit (Task 1.3) lands before any engine code, so the "no `package:flutter` under `lib/core/panchang/`" rule is enforced during development rather than audited afterwards.

## Task Dependency Graph

```json
{
  "waves": [
    { "id": 0, "tasks": ["1.1", "1.2", "2.5", "16.1", "16.2", "16.3", "19.1"] },
    { "id": 1, "tasks": ["1.3", "1.4", "2.1", "2.2", "2.3", "3.1", "16.4", "16.5", "19.2"] },
    { "id": 2, "tasks": ["2.4", "2.6", "3.2", "3.4", "3.6", "19.3", "20.1"] },
    { "id": 3, "tasks": ["3.3", "3.5", "3.7", "5.1", "15.1", "19.4", "20.2"] },
    { "id": 4, "tasks": ["5.2", "6.1", "15.2", "20.3"] },
    { "id": 5, "tasks": ["5.3", "6.2", "7.1", "15.3", "20.4"] },
    { "id": 6, "tasks": ["5.4", "5.5", "5.6", "5.7", "5.8", "6.3", "6.4", "7.2", "9.1", "20.5"] },
    { "id": 7, "tasks": ["7.3", "7.4", "7.5", "7.6", "9.2", "10.1", "20.6"] },
    { "id": 8, "tasks": ["10.2", "10.5", "11.1", "17.1", "20.7"] },
    { "id": 9, "tasks": ["10.3", "11.2", "11.3", "11.4", "12.1", "17.2", "17.3", "20.8", "20.9"] },
    { "id": 10, "tasks": ["10.4", "12.2", "17.4", "20.10"] },
    { "id": 11, "tasks": ["12.3", "12.5", "12.7", "12.8", "14.1", "17.5", "21.1"] },
    { "id": 12, "tasks": ["12.4", "12.6", "14.2", "17.6", "17.7", "21.2"] },
    { "id": 13, "tasks": ["14.3", "21.3", "21.5"] },
    { "id": 14, "tasks": ["21.4", "21.6", "21.9", "21.11"] },
    { "id": 15, "tasks": ["21.7", "21.10"] },
    { "id": 16, "tasks": ["21.8"] },
    { "id": 17, "tasks": ["22.1"] },
    { "id": 18, "tasks": ["22.2"] }
  ]
}
```
