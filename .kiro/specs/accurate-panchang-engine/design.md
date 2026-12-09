# Design Document: Accurate Panchang Engine

## Overview

This feature replaces the placeholder panchang on the home page's Spiritual Calendar card with a real astronomical engine. Three values are computed on device, offline, for any date from 1900 through 2100: the sunrise-anchored **tithi**, its **paksha**, and the **Amanta masa**. A fourth displayed value, the **upcoming sacred days list**, is deliberately *not* computed — it comes wholly from the organisation's own backend calendar with a compile-time const fallback, which is what makes observance dates identical for every devotee (Requirement 14 criterion 11, Requirement 17 criterion 3).

### What is being replaced

| Current code (`lib/features/home/home_page.dart`) | Line | Defect | Requirement |
|---|---|---|---|
| `_getTithi()` — mean synodic month ÷ 30, anchored to a hardcoded 2021 new moon, ignores sunrise | 1493 | Tithi drifts from printed panchangams by hours to a whole day; no kshaya/vriddhi handling | 17.1 |
| `teluguMonths[(now.month + 10) % 12]` | 1069 | Fixed two-month Gregorian offset; wrong roughly half the year, cannot express Adhika masa | 17.2 |
| `_getSpiritualEvents()` lunar loops `for (int i = -2; i < 15; i++)` and `for (int i = 0; i < 25; i++)` | 1590 | From the 2021 anchor these reach only ~2023, so the later `date.year == year` filter discards **every** lunar event in 2026 | 17.3 |
| Inline static festival list (`DateTime(year, 1, 14)` …) | 1672 | Hardcoded Gregorian dates for festivals whose Gregorian date moves each year | 15.7, 17.6 |
| `_julianDay()` / `_fromJulianDay()` | 1574 / 1722 | `_julianDay` truncates to whole hours; `_fromJulianDay` returns a date-only `DateTime` — no round trip | 17.1, 1.10, 1.11 |
| `didChangeAppLifecycleState` — empty by design | 163 | Nothing refreshes the card; an app left open overnight shows yesterday's tithi | 13.3 |

### Design shape

```
         ┌──────────────── pure Dart, no Flutter import ─────────────────┐
         │  lib/core/panchang/                                           │
         │                                                               │
  date,  │   Panchang_Engine ──┬── Ephemeris_Core ── ΔT, nutation,       │
  lat,   │        │            │                     VSOP87, ELP2000     │
  lon,   │        │            ├── Ayanamsa_Provider (Lahiri)            │
  tzId   │        │            ├── Sunrise_Calculator (Meeus rise/set)   │
────────▶│        │            ├── Crossing_Solver (bracket + Brent)     │
         │        │            └── Masa_Resolver (Amanta)                │
         │        ▼                                                      │
         │   PanchangResult (always complete, carries notices)           │
         └───────────────────────────┬───────────────────────────────────┘
                                     │
         ┌───────────────────────────▼───────────────────────────────────┐
         │  lib/features/home/panchang/                                  │
         │   PanchangController (ChangeNotifier) ── Rollover_Scheduler    │
         │        │                                                      │
         │        ▼                                                      │
         │   Panchang_Card ──── Sacred_Days_List                         │
         └───────┬───────────────────────┬──────────────────────────────┘
                 │                       │
    ┌────────────▼──────────┐   ┌────────▼──────────────────────────────┐
    │ Location_Resolver     │   │ Sacred_Days_Service                   │
    │ geolocator, geocoding │   │ ApiService.getSpiritualCalendarEvents  │
    │ flutter_timezone      │   │ + Sacred_Days_Fallback_Constants      │
    │ shared_preferences    │   │ + DataCacheService / Connectivity     │
    └───────────────────────┘   └───────────────────────────────────────┘
```

## Discovery Findings That Shape This Design

Two findings came out of reading the codebase and resolving dependencies. Both change what the design can assume, so they are recorded here rather than buried.

### Finding 1: the codebase has no blocs, cubits, or `get_it` registrations

`flutter_bloc` ^8.1.3, `equatable` ^2.0.5 and `get_it` ^7.6.4 are all declared in `pubspec.yaml`, but a search of `lib/` for `flutter_bloc`, `BlocProvider`, `Cubit`, `GetIt` and `get_it` returns **zero matches**. The actual, uniform convention across all 24 files in `lib/core/services/` is a **private-constructor singleton that extends `ChangeNotifier`**, obtained by calling the factory constructor directly at the point of use and consumed with `addListener` + `setState`:

```dart
// lib/core/services/connectivity_service.dart — the house pattern
class ConnectivityService extends ChangeNotifier {
  static final ConnectivityService _instance = ConnectivityService._internal();
  factory ConnectivityService() => _instance;
  ConnectivityService._internal();
  ...
}
```

`LocalizationService`, `DataCacheService`, `ApiService`, `PersistentCacheService` and `NotificationStorageService` all follow it; `home_page.dart` consumes them with `LocalizationService().addListener(_onLanguageChanged)` and `_audioService.addListener(...)`.

**Decision.** This design follows the convention that exists in the code, not the one declared in `pubspec.yaml`: `Location_Resolver` and `Sacred_Days_Service` are `ChangeNotifier` singletons in `lib/core/services/`, and `PanchangController` is a `ChangeNotifier` owned by the card's widget subtree. Introducing the feature's own bloc would make this the only bloc in the app, which is a larger and riskier change than the feature needs, and `get_it` registration would be the only registration in the app. `equatable` **is** used for the new value types, since it is a value-equality mixin rather than a state-management choice and the result models need structural equality for widget rebuild suppression and test assertions.

> If the intent is in fact to begin a bloc migration with this feature, that is a scope decision to make before implementation starts — it would add a `PanchangBloc`/`PanchangState` pair and a DI bootstrap, and it would leave this feature structurally unlike every other screen in the app. Flag it now if so.

### Finding 2: `geolocator` cannot be taken at its latest version — twice over

Verified by running `flutter pub add --dry-run` against the real workspace (no files were modified; `git status` on `pubspec.yaml`/`pubspec.lock` is clean afterwards). The installed toolchain is Flutter 3.38.5 / **Dart 3.10.4**.

1. `geolocator` **14.2.0** (latest) declares `sdk: ^3.12.0`, `flutter: >=3.44.0`. Incompatible with Dart 3.10.4.
2. `geolocator` **14.0.3 through 14.1.2** depend on `geolocator_linux ^0.2.6`, which depends on `package_info_plus ^10.0.0`. This app pins `package_info_plus: ^8.0.0`. Pub reports:

   ```
   Because geolocator >=14.0.3 <14.2.0 depends on geolocator_linux ^0.2.6 ...
   geolocator >=14.0.3 requires package_info_plus ^10.0.0.
   So, because spiritual_app depends on both package_info_plus ^8.0.0 and
   geolocator ^14.1.2, version solving failed.
   ```

So the version ceiling is set by a *transitive Linux-desktop* dependency, not by the SDK — a constraint that would have been easy to miss. `geolocator: 14.0.2` resolves cleanly. Raising `package_info_plus` to ^10 instead was rejected: it is used for version tracking in `version_migration_service.dart`, and a major bump there is unrelated risk for a Linux plugin this app never ships.

## Dependencies to Add

All four are additions to `pubspec.yaml`, commented in the same style the file already uses for `flex_color_scheme`, `lottie`, `smart_auth` and `flutter_native_splash`. Every licence was checked against Requirement 1 criterion 9 (no AGPL, no LGPL).

| Package | Version to declare | Declared SDK bound | Satisfied by Dart 3.10.4 | Licence | Role |
|---|---|---|---|---|---|
| `geolocator` | `14.0.2` (exact pin) | `^3.5.0` | Yes | MIT | Device position, permission status, service-enabled check (Req 6.12) |
| `geocoding` | `^5.0.1` | `>=3.3.0 <4.0.0` | Yes | MIT | Reverse geocoding for the display name (Req 6.2) |
| `flutter_timezone` | `^5.1.1` | `>=3.4.0 <4.0.0` | Yes | Apache-2.0 | Device IANA zone identifier (Req 6.13) |
| `timezone` | `^0.9.2` — **already present** | — | Yes | BSD-2-Clause | Named-zone offset lookup, DST (Req 12) |

Resolved transitive set from the dry run: `geolocator_android 5.2.1`, `geolocator_apple 2.4.4`, `geolocator_linux 0.2.3`, `geolocator_platform_interface 4.4.1`, `geolocator_web 4.1.4`, `geolocator_windows 0.2.5`, `geocoding_android 5.0.2`, `geocoding_darwin 1.0.3`, `geocoding_platform_interface 5.0.0`. `package_info_plus` stays at `8.3.1`. Nothing new pulls Swiss Ephemeris, and no new package is AGPL or LGPL.

The pubspec comment to add:

```yaml
  # Panchang engine — device position and reverse geocoding for sunrise /
  # tithi computation (accurate-panchang-engine, Requirements 6.12, 6.2).
  # geolocator is pinned EXACTLY to 14.0.2, two constraints below its latest
  # published version (14.2.0):
  #   • 14.2.0 requires Dart ^3.12.0 / Flutter >=3.44.0; this environment runs
  #     Dart 3.10.4 / Flutter 3.38.5.
  #   • 14.0.3 … 14.1.2 depend on geolocator_linux ^0.2.6, which requires
  #     package_info_plus ^10.0.0, conflicting with this app's
  #     package_info_plus ^8.0.0 (used by version_migration_service.dart).
  #     Version solving fails. 14.0.2 resolves geolocator_linux 0.2.3, which
  #     has no package_info_plus constraint.
  # Both packages are MIT, satisfying Requirement 1.9 (no AGPL / no LGPL).
  geolocator: 14.0.2
  geocoding: ^5.0.1

  # Panchang engine — reads the device's IANA timezone identifier, which the
  # already-present `timezone` package cannot derive from coordinates (it only
  # resolves offsets for a zone that is named for it). Apache-2.0.
  # See design.md "Coordinate-to-timezone resolution" for why this is used in
  # preference to an offline lat/lon→zone polygon table.
  flutter_timezone: ^5.1.1
```

### Coordinate-to-timezone resolution

Requirement 6 criterion 13 needs an IANA identifier *for the resolved coordinate pair*. `timezone` ^0.9.2 maps a zone **name** to offsets; it has no reverse geographic lookup. Three options were evaluated.

**Option A — read the device's IANA zone (`flutter_timezone`). Chosen.**
The coordinates we compute for are the device's *own* GPS coordinates, so the device's configured zone is the correct zone for those coordinates in every case except a user who has turned off automatic time zone and left it on a different continent's setting. It is a single platform channel call, no bundled data, actively maintained (5.1.1), Apache-2.0, and Dart-3.10-compatible. Residual inaccuracy is confined to *wall-clock rendering and the local-date anchor* — the sunrise UTC instant, the elongation and therefore the tithi index all come from coordinates and are unaffected.

**Option B — offline polygon lookup (`lat_lng_to_timezone`). Rejected.**
Exact by construction, MIT licensed, and needs no network. But version 0.2.0 was published **2021-04-03** and declares `environment: sdk: >=2.12.0 <3.0.0` — a pre-Dart-3 upper bound. Pub's Dart 3 leniency lets it resolve, which the dry run confirms, but the package has never been published against a Dart 3 SDK and is unmaintained; its generated polygon table is also a compiled-in code blob whose provenance (a shapefile derivation) would have to be re-licence-checked in full. Taking an unmaintained, never-Dart-3-tested dependency into the critical path of a card on the home page is a worse trade than Option A's narrow inaccuracy.

**Option C — derive a fixed offset from longitude. Rejected.**
A longitude-derived offset is not an IANA identifier, so it cannot satisfy Requirement 6 criterion 1's "exactly one IANA timezone identifier", and it gets DST wrong by construction, breaking Requirement 12.

**Consistency check, diagnostic only.** `Location_Resolver` compares the device zone's UTC offset at the current instant against the longitude-implied nominal offset (`lon / 15` hours) and records a `timezoneOffsetSuspect` flag when they differ by more than 3 hours. This flag is **not** a fallback trigger: Requirement 6 criterion 15 and Requirement 12 criterion 6 fire only when no identifier can be determined or the identifier is absent from the `timezone` database. Substituting Hyderabad for a traveller whose phone zone is stale would discard their correct coordinates and make the result worse, not better. The flag exists for diagnostics and for a future decision if real complaints appear.

**No Swiss Ephemeris.** Requirement 1 criteria 8 and 9 are satisfied by construction: `Ephemeris_Core` is Dart source in this repository, every coefficient is a `const` list compiled into the binary, and none of the four packages above has a native ephemeris dependency. Swiss Ephemeris is dual-licensed AGPL / paid commercial; both branches are excluded (AGPL by criterion 9, the paid branch by the decision to keep this closed-source commercial app free of per-seat licence obligations).

## Architecture

### File layout

```
lib/core/panchang/                        ← pure Dart; MUST NOT import package:flutter
  panchang_engine.dart                     Panchang_Engine — the public entry point
  ephemeris_core.dart                      Ephemeris_Core — apparent λ☉, λ☾, JD pair
  delta_t.dart                             Espenak–Meeus ΔT polynomials
  nutation.dart                            IAU 1980 nutation in longitude and obliquity
  ayanamsa_provider.dart                   Ayanamsa_Provider — Lahiri / Chitrapaksha
  sunrise_calculator.dart                  Sunrise_Calculator — Meeus rise/set
  crossing_solver.dart                     Crossing_Solver — bracket + Brent root finder
  masa_resolver.dart                       Masa_Resolver — Amanta month naming
  tithi_resolver.dart                      day-naming tithi, kshaya, vriddhi
  angles.dart                              normalize360 / wrap180 / degree helpers
  models/
    panchang_result.dart                   PanchangResult, PanchangNotice, enums
    tithi_info.dart                        TithiInfo, KshayaTithiInfo
    masa_info.dart                         MasaInfo
    sunrise_result.dart                    SunriseResult
    panchang_exceptions.dart               typed out-of-range exceptions
  data/
    vsop87d_earth_l.g.dart                 generated const VSOP87D Earth L0..L5
    elp2000_82b_lon.g.dart                 generated const ELP2000-82B Σl terms
    nutation_iau1980.g.dart                generated const 63-term nutation series

lib/core/services/
  location_resolver_service.dart           Location_Resolver (ChangeNotifier singleton)
  sacred_days_service.dart                 Sacred_Days_Service (ChangeNotifier singleton)

lib/core/constants/
  sacred_days_fallback.dart                Sacred_Days_Fallback_Constants (all const)

lib/features/home/panchang/
  panchang_controller.dart                 ChangeNotifier: owns result + location + rollover
  rollover_scheduler.dart                  Rollover_Scheduler
  panchang_card.dart                       Panchang_Card widget
  sacred_days_list.dart                    upcoming sacred days sub-widget
  panchang_labels.dart                     label lookup with en → placeholder fallback

tool/panchang/
  generate_vsop87.dart                     VSOP87D.ear  → vsop87d_earth_l.g.dart
  generate_elp2000.dart                    ELP2000-82B  → elp2000_82b_lon.g.dart
  generate_nutation.dart                   IAU 1980     → nutation_iau1980.g.dart
  generate_reference_data.dart             full-series reference values → test fixtures
  data/                                    source series files, tool-only, not bundled

test/core/panchang/                        unit + property tests per component
test/features/home/panchang/               card and controller widget tests
test/fixtures/panchang/
  golden_fixtures.json                     ≥20 Golden_Fixture records (Req 19)
  usno_sunrise.json                        USNO sunrise/sunset reference (Req 3.3)
  vsop87_reference.jsonl                   full-VSOP87 λ☉ samples (Req 1.5)
  elp2000_reference.jsonl                  full-ELP2000 λ☾ samples (Req 1.6)
test/audit/panchang_purity_test.dart        asserts lib/core/panchang/ imports no Flutter
```

**Why `lib/core/panchang/` rather than `lib/core/services/`.** Requirement 17 criterion 5 requires the engine to live outside `home_page.dart` and to be callable from a unit test without constructing a widget. Everything in `lib/core/services/` imports `package:flutter` (for `ChangeNotifier`, `rootBundle`, platform channels) and is a mutable global singleton — the wrong neighbourhood for a deterministic, instance-constructible, pure computation. A separate directory also makes the purity rule *mechanically enforceable*: `test/audit/panchang_purity_test.dart` greps every file under `lib/core/panchang/` for `package:flutter` and fails on a match, following the existing `test/audit/` convention in this repo. Engine classes are plain constructible classes (not singletons) so a test can hold two instances with different configuration.

### Component responsibilities

| Component | Location | Responsibility | Collaborators |
|---|---|---|---|
| **Panchang_Engine** | `lib/core/panchang/panchang_engine.dart` | Single public entry: `PanchangResult forInstant({DateTime utc, double lat, double lon, String tzId})`. Owns the Panchang_Day determination, assembles tithi + paksha + masa, applies every fallback, never throws for in-range input | all below |
| **Ephemeris_Core** | `ephemeris_core.dart` | Apparent geocentric ecliptic λ☉ and λ☾; JD ↔ UTC pair; per-instant memoisation | `delta_t`, `nutation`, `data/` |
| **Ayanamsa_Provider** | `ayanamsa_provider.dart` | Lahiri ayanamsa in degrees for an instant; tropical → sidereal conversion | — |
| **Sunrise_Calculator** | `sunrise_calculator.dart` | Sunrise and sunset for a local date and coordinate pair; no-crossing classification | `Ephemeris_Core`, `nutation`, `timezone` |
| **Crossing_Solver** | `crossing_solver.dart` | Generic "first instant where angle f(t) crosses target" with bracketing, Brent refinement, horizon and iteration caps | — |
| **Masa_Resolver** | `masa_resolver.dart` | Amanta month interval, ingress attribution and counting, Adhika / Kshaya naming | `Ephemeris_Core`, `Ayanamsa_Provider`, `Crossing_Solver` |
| **Location_Resolver** | `lib/core/services/location_resolver_service.dart` | Exactly one `LocationResolution` per request; seven fallback outcomes; 24-h persistence; one position request per foreground session | `geolocator`, `geocoding`, `flutter_timezone`, `shared_preferences` |
| **Permission_Coordinator** | `lib/features/auth/all_permissions_screen.dart` | Sequential notification-then-location prompt state machine on one screen | `permission_handler`, `geolocator`, `OneSignalService` |
| **Panchang_Card** | `lib/features/home/panchang/panchang_card.dart` | Renders tithi, paksha, masa, location name, sunrise, notices, sacred days. No date arithmetic of its own | `PanchangController`, `PanchangLabels` |
| **Rollover_Scheduler** | `lib/features/home/panchang/rollover_scheduler.dart` | Exactly one pending timer at the next Panchang_Day boundary; resume check; cancel on dispose | `PanchangController` |
| **Sacred_Days_Service** | `lib/core/services/sacred_days_service.dart` | Backend events with 10-s timeout, offline cache, const fallback, filter + sort + limit | `ApiService`, `DataCacheService`, `ConnectivityService`, fallback constants |
| **Sacred_Days_Fallback_Constants** | `lib/core/constants/sacred_days_fallback.dart` | ≥3 months of const entries, validity window, no runtime date derivation | — |

### Data flow for one card render

```mermaid
sequenceDiagram
    participant Card as Panchang_Card
    participant Ctrl as PanchangController
    participant Loc as Location_Resolver
    participant Eng as Panchang_Engine
    participant Sun as Sunrise_Calculator
    participant Eph as Ephemeris_Core
    participant Masa as Masa_Resolver
    participant Sacred as Sacred_Days_Service
    participant Roll as Rollover_Scheduler

    Card->>Ctrl: initState → load()
    Ctrl->>Sacred: load(lang)          %% independent of location (Req 7.6)
    Ctrl->>Loc: resolve()
    Note over Card: pending indication for panchang values only;<br/>card stays visible, sacred days render (Req 7.5, 7.6)
    Loc-->>Ctrl: LocationResolution(lat, lon, tzId, name, source)
    Ctrl->>Eng: forInstant(now, lat, lon, tzId)
    Eng->>Sun: sunriseFor(localDate) / previous day if now < sunrise
    Sun->>Eph: λ☉ at iterated instants (2–3 iterations)
    Eng->>Eph: elongation at boundary
    Eng->>Eng: Crossing_Solver → tithi end, kshaya / vriddhi
    Eng->>Masa: masaFor(boundary)
    Masa->>Eph: Amavasya + Solar_Ingress crossings
    Eng-->>Ctrl: PanchangResult (complete + notices)
    Ctrl->>Roll: schedule(nextBoundary)
    Ctrl-->>Card: notifyListeners()
```

## Algorithms

Everything in this section is specified so that an implementer reproduces it without re-deriving anything. Angle convention throughout: degrees; `normalize360(x)` returns `x mod 360` in `[0, 360)`; `wrap180(x)` returns the value in `(-180, 180]`.

### 1. Julian Day at millisecond resolution (Req 1.10, 1.11)

The existing helpers are replaced because neither is reversible: `_julianDay` builds `d = date.day + date.hour / 24.0`, discarding minutes, seconds and milliseconds, and `_fromJulianDay` returns `DateTime(year, month, day)` with the time of day thrown away.

```dart
const double unixEpochJd = 2440587.5;          // 1970-01-01T00:00:00Z
const int msPerDay = 86400000;

/// UTC calendar instant → Julian Day (UT). Millisecond-exact input.
double julianDayFromUtc(DateTime utc) {
  assert(utc.isUtc);
  return utc.millisecondsSinceEpoch / msPerDay + unixEpochJd;
}

/// Julian Day (UT) → UTC calendar instant, rounded to the nearest millisecond.
DateTime utcFromJulianDay(double jd) {
  final ms = ((jd - unixEpochJd) * msPerDay).round();   // round, never truncate
  return DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
}
```

**Round-trip proof for Requirement 1 criterion 11.** Over 1900–2100, `jd` lies in `[2415020, 2488070]`, so one double ULP is `2^-52 × 2^21.25 ≈ 5.4e-10` days `≈ 0.047 ms`. The division and multiplication each contribute at most one rounding, so the reconstructed millisecond count is within ~0.1 ms of the original before `.round()`, and `.round()` snaps it to the exact original integer. The round trip is therefore **exact**, comfortably inside the 1 ms requirement, and inside the 1 s tolerance of Requirement 18 criterion 4. `.round()` rather than `.floor()` is essential: truncation would lose the last millisecond roughly half the time.

Derived quantities used by the series: `T = (jd_tt - 2451545.0) / 36525` (Julian centuries TT from J2000).

### 2. ΔT, Universal Time to Terrestrial Time (Req 1.4)

`jd_tt = jd_ut + ΔT / 86400`. ΔT in seconds from the Espenak–Meeus piecewise polynomials, with `y = year + (month - 0.5) / 12`:

| Range | Substitution | Polynomial (seconds) |
|---|---|---|
| 1900 ≤ y < 1920 | `t = y - 1900` | `-2.79 + 1.494119 t - 0.0598939 t² + 0.0061966 t³ - 0.000197 t⁴` |
| 1920 ≤ y < 1941 | `t = y - 1920` | `21.20 + 0.84493 t - 0.076100 t² + 0.0020936 t³` |
| 1941 ≤ y < 1961 | `t = y - 1950` | `29.07 + 0.407 t - t²/233 + t³/2547` |
| 1961 ≤ y < 1986 | `t = y - 1975` | `45.45 + 1.067 t - t²/260 - t³/718` |
| 1986 ≤ y < 2005 | `t = y - 2000` | `63.86 + 0.3345 t - 0.060374 t² + 0.0017275 t³ + 0.000651814 t⁴ + 0.00002373599 t⁵` |
| 2005 ≤ y < 2050 | `t = y - 2000` | `62.92 + 0.32217 t + 0.005589 t²` |
| 2050 ≤ y ≤ 2100 | `u = (y - 1820)/100` | `-20 + 32 u² - 0.5628 (2150 - y)` |

The function is continuous to well under a second at each join. ΔT uncertainty beyond ~2040 is tens of seconds; the Moon moves 0.55″/s… no: the Moon moves ~0.55″ per second of time, so a 30 s ΔT error shifts λ☾ by ~16″ and a tithi boundary by ~2 s. Harmless against the 1-minute tolerances of Requirements 4.3 and 5.5, and it is a prediction limit of the physics rather than of this implementation — recorded here so nobody tries to "fix" it later.

### 3. Apparent solar longitude — truncated VSOP87 (Req 1.1, 1.3, 1.5)

1. Evaluate VSOP87D Earth heliocentric `L`, `B`, `R` series: `L = Σ_{k=0..5} τ^k Σ_i A_i cos(B_i + C_i τ)` with `τ = T/10`, amplitudes in units of 1e-8 radian.
2. Geometric geocentric longitude of the Sun: `Θ = normalize360(L_deg + 180)`, `β = -B_deg`.
3. FK5 correction (Meeus 25.9): `λ_fk5 = Θ - 0.09033″`, with the small `β` correction applied for completeness.
4. **Nutation in longitude** `Δψ` from the 63-term IAU 1980 series (section 5): `λ = λ_fk5 + Δψ`.
5. **Annual aberration** (Meeus 25.10): `λ_apparent = λ - 20.4898″ / R`, with `R` in AU.

**Truncation rule and error budget for the ≤1.0″ bound.** The generator `tool/panchang/generate_vsop87.dart` reads the public-domain `VSOP87D.ear` file (IMCCE / VizieR VI/81) and retains every term with amplitude ≥ **3e-8 rad (0.0062″)**, emitting the **sum of the magnitudes of all discarded terms** as a compile-time comment and as a `const double vsop87TruncationBoundArcsec` in the generated file. The generator **fails** if that sum exceeds 0.20″. This gives a worst-case truncation residual an order of magnitude below the requirement, rather than relying on a published term count whose quoted accuracy ("about 1″" for Meeus's Appendix III abridgement) would leave zero margin against a requirement of exactly 1.0″. Expected retained counts are roughly L0 ≈ 220, L1 ≈ 130, L2 ≈ 50, L3 ≈ 12, L4 ≈ 5, L5 ≈ 1 (≈420 terms); the generator records the actual numbers.

Error budget: truncation ≤ 0.20″, nutation series ≤ 0.01″, FK5 and aberration formulae ≤ 0.01″, ΔT-induced ≤ 0.001″ (the Sun moves 0.041″/s), double-precision accumulation ≤ 0.001″. Total ≤ 0.23″ against a 1.0″ requirement.

### 4. Apparent lunar longitude — truncated ELP2000-82B (Req 1.2, 1.3, 1.6)

1. Fundamental arguments at TT (Meeus Ch. 47): `L'` (Moon's mean longitude), `D` (mean elongation), `M` (Sun's mean anomaly), `M'` (Moon's mean anomaly), `F` (argument of latitude), each a quartic in `T`.
2. Eccentricity factor `E = 1 - 0.002516 T - 0.0000074 T²`, applied as `E^|coefficient of M|` to every term containing `M`.
3. `Σl = Σ_i A_i × E^|m_i| × sin(d_i D + m_i M + m'_i M' + f_i F)` in units of 1e-6 degree.
4. Additive terms (Venus, Jupiter and flattening perturbations) with `A1 = 119.75 + 131.849 T`, `A2 = 53.09 + 479264.290 T`, `A3 = 313.45 + 481266.484 T`: `+3958 sin A1 + 1962 sin(L' - F) + 318 sin A2` (units of 1e-6 degree).
5. Geometric geocentric longitude: `λ = normalize360(L' + Σl / 1e6)`.
6. **Nutation in longitude**: `λ += Δψ`.
7. **Light-time (planetary) aberration of the Moon**: `λ -= 0.70″`. *This is deliberately not the solar annual-aberration term.* Requirement 1 criterion 3 asks for aberration on each apparent longitude; the Moon is a geocentric body, so the physically correct analogue of annual aberration is the 0.70″ light-time displacement over the ~1.26 s Earth–Moon light travel, not the `-20.4898″/R` heliocentric term. Applying the solar term to the Moon would inject a 20″ error — twice the entire tolerance of criterion 6. Recorded here so the reviewer does not read criterion 3 literally and "correct" it.

**Truncation rule and error budget for the ≤10.0″ bound.** `tool/panchang/generate_elp2000.dart` retains every main-problem `Σl` term with amplitude ≥ **0.01″ (2.8e-6 degree)**, again emitting the discarded-magnitude sum and failing if it exceeds **2.0″**. Meeus's Table 47.A (60 terms) is quoted at ~10″ in longitude, which leaves no margin against a requirement of exactly 10.0″; the threshold above retains several hundred terms and holds the truncation residual to a fifth of the tolerance. Budget: truncation ≤ 2.0″, nutation ≤ 0.01″, light-time formula ≤ 0.05″, ΔT-induced ≤ 20″ at the 2100 extreme of ΔT uncertainty — note this last one is a *prediction* uncertainty in UT↔TT, not a series error, and Requirement 1 criterion 6 is a comparison *against the full ELP2000-82B solution evaluated at the same TT instant*, so it is excluded from this budget by construction. Series-vs-series total ≤ 2.1″ against 10.0″.

### 5. Nutation and obliquity (Req 1.3)

The 63-term IAU 1980 series (Meeus Table 22.A) gives `Δψ` and `Δε` to better than 0.01″; the abridged 0.5″ formula is rejected because 0.5″ would consume half the solar error budget. Mean obliquity from the Laskar polynomial (Meeus 22.3), true obliquity `ε = ε₀ + Δε`, used by the sunrise calculation for the λ→(α, δ) conversion.

`Δψ` is added to **both** λ☉ and λ☾, so it cancels exactly in the elongation and therefore has **no effect on the tithi index or tithi end instant**. It matters only for the sidereal solar longitude used for Solar_Ingress, and for the right ascension and declination used for sunrise.

### 6. Lahiri (Chitrapaksha) ayanamsa (Req 2.1, 2.2, 2.3)

```
ayanamsa(T) = A0 + pA(T) / 3600            degrees
A0  = 23.853056°                           (= 23°51′11.0″, Lahiri at J2000.0)
pA(T) = 5028.796195 T + 1.1054348 T²
        + 0.00007964 T³ - 0.000023857 T⁴   arcseconds, T = Julian centuries TT from J2000
```

`pA` is the IAU accumulated general precession in longitude; `A0` anchors the series to the value adopted for the Lahiri / Chitrapaksha ayanamsa by the Government of India Calendar Reform Committee.

**Check against Requirement 2 criterion 2** (within 1′ of 24°13′ at epoch 2026.0): `T = 0.26`, `pA = 5028.796195 × 0.26 + 1.1054348 × 0.0676 = 1307.4870 + 0.0747 = 1307.5617″ = 0.3632116°`. `ayanamsa = 23.853056 + 0.363212 = 24.216268° = 24°12′58.6″`. Deviation from 24°13′00″ is **1.4″**, against a 60″ allowance.

**Check against Requirement 2 criterion 3** (50.3″/yr ± 0.5): `d(pA)/dT = 5028.796 + 2.211 T` arcsec/century. Over 1900–2100 (`T ∈ [-1, +1]`) the mean annual rate ranges from 50.266″/yr to 50.310″/yr, so every pair separated by ≥10 years yields a mean annual change within **0.034″/yr** of 50.3″/yr. Returned with 1e-6 degree resolution, finer than the 0.0001° the criterion asks for.

**Known limit, recorded deliberately.** True Chitrapaksha (Spica pinned to exactly 180°) differs from this polynomial by up to roughly 1–2′ at the extremes of the range. The Sun moves ~2.46″ per minute of time, so 1′ of ayanamsa displaces a Solar_Ingress instant by about 24 minutes. That only changes a masa *name* when an ingress sits within ~24 minutes of an Amavasya — rare, and exactly the case Requirement 19 criterion 5 forces into the golden fixtures. It does **not** affect Requirement 5 criterion 5, whose comparison is against the full VSOP87/ELP2000 solutions evaluated with *the same ayanamsa*, nor the tithi, which Requirement 2 criterion 6 keeps ayanamsa-free.

**Sidereal conversion (Req 2.4, 2.8, 2.9).** `sidereal = normalize360(apparent - ayanamsa(instant))`, so an exact 360° result is reported as 0° and nothing negative is returned. One ayanamsa value is computed per `PanchangResult` instant and threaded through every sidereal longitude in that result, making the criterion-8 difference exactly zero by construction. Boundary snapping (criterion 9): before flooring, if `value mod segment` is within 1e-4° of `segment`, add 1e-4° so the value is assigned to the segment *beginning* at that boundary.

### 7. Sunrise and sunset (Req 3.1 – 3.6)

Iterative Meeus rise/set at the standard altitude `h₀ = -0.833°` (refraction plus solar semi-diameter — the same value USNO uses, which is why 60-second agreement is attainable).

```
Input: localDate (in tzId), φ = latitude, L = longitude, tzId
1. t ← the UTC instant of 12:00 local wall-clock time on localDate in tzId
2. repeat up to 10 times:
     λ, β  ← Ephemeris_Core.apparentSun(t)
     ε     ← trueObliquity(t)
     α, δ  ← eclipticToEquatorial(λ, β, ε)
     transit ← UTC instant where the Sun's local hour angle = 0, from
                apparent sidereal time at Greenwich and longitude L
     cosH₀ ← (sin h₀ - sin φ sin δ) / (cos φ cos δ)
     if |cosH₀| > 1 → no crossing; break to step 5
     H₀ ← acos(cosH₀)  in degrees, 0..180
     rise_new ← transit - H₀ / 15 hours
     set_new  ← transit + H₀ / 15 hours
     if |rise_new - rise_prev| < 0.5 s and |set_new - set_prev| < 0.5 s → converged
     t ← rise_new                      (refine δ, α at the rise instant)
3. Converged to < 0.5 s, typically in 2–3 iterations; declination changes by at
   most 0.4°/day so each iteration contracts the error by roughly 1e-3.
4. Verify the rise and set instants fall inside [localMidnight, nextLocalMidnight)
   of localDate in tzId. If not → treat as no crossing for THIS date (step 5).
5. No crossing: compute the Sun's altitude at transit (daily maximum) and at
   antitransit (daily minimum).
     max < h₀ → continuously below  (polar night)
     min > h₀ → continuously above  (midnight sun)
   Report "no sunrise, no sunset" plus which of the two (Req 3.5, 3.6); return
   no substitute instants.
```

Two notes. First, the iteration refines `δ` and `α` separately for the rise and the set instants rather than sharing one noon value, which is what buys agreement with USNO to a few seconds against the 60-second requirement of criterion 3 (USNO itself publishes only to the minute, so the test tolerance absorbs USNO's own rounding). Second, step 4 matters near the polar circles: `|cosH₀| ≤ 1` can hold while the computed rise lands outside the requested *local calendar date*, which is the window Requirement 11 criterion 1 keys on. Testing `cosH₀` alone would miss that case.

Each result carries the UTC instant, the local wall-clock time via `timezone`, and the UTC offset in effect at that instant (criterion 4). Input validation (criterion 8) rejects `|φ| > 90`, `|L| > 180`, or a date outside 1900–2100 with a typed exception naming the offending input, and computes nothing.

### 8. Crossing_Solver — the one root finder (Req 4.3, 4.11, 5.5, 5.9)

Tithi end, Amavasya and Solar_Ingress are all "first instant at or after `from` where an increasing angle reaches `target`". One solver serves all three.

```dart
/// f(t) must be continuous and sign-changing at the crossing. Callers pass
/// f(t) = wrap180(angle(t) - target), which is negative before the crossing
/// and positive after it.
CrossingOutcome findCrossing({
  required double Function(DateTime) f,
  required DateTime from,
  required Duration step,        // bracketing step
  required Duration horizon,     // give up after this much time
  Duration tolerance = const Duration(seconds: 1),
  int maxIterations = 60,
});
```

**Bracketing.** March forward from `from` in `step` increments until `f` changes sign from negative to positive, or until `horizon` is exhausted. Step sizes are chosen so the angle advances far less than 180° per step, which is what keeps `wrap180` unambiguous:

| Event | `step` | angle advance per step | `horizon` | Requirement |
|---|---|---|---|---|
| Tithi end | 6 h | elongation +2.7° … +3.6° | **48 h** | 4.3, 4.11 |
| Amavasya (elongation → 0°) | 6 h | same | 32 d each direction | 5.5 |
| Solar_Ingress (sidereal λ☉ → 30k°) | 24 h | λ☉ +0.95° … +1.02° | 40 d | 5.5 |

**Monotonicity, which makes the bracket sound.** The Moon's apparent longitude advances 11.8–15.4°/day and the Sun's 0.953–1.019°/day, so the elongation rate is always in **[10.8, 14.5]°/day** — strictly positive, never stationary. Consequently a 12° tithi segment lasts between 19.9 h and 26.7 h (matching the 21.5–26 h range the requirements quote for typical cases), the crossing inside a 48 h horizon is unique, and the "≥ 0.4° per hour" clause of Requirement 18 criterion 2 follows directly from the 10.8°/day floor (10.8/24 = 0.45°/h). The sidereal solar longitude is likewise strictly increasing, so ingress crossings are unique too.

**Refinement.** Brent's method on the bracket (inverse quadratic interpolation with bisection fallback) to `|b - a| ≤ 1 s`, capped at 60 iterations. Bisection alone would need ~15 iterations from a 6 h bracket to reach 1 s, which is also acceptable; Brent typically needs 5–7. Converging to 1 s against requirements stated in minutes leaves 60× headroom for the 120-second golden-fixture tolerances of Requirement 19 criteria 9 and 10.

**Failure.** No sign change inside `horizon`, or the iteration cap is hit without reaching tolerance → `CrossingOutcome.unresolved`. Callers map that to:

- Tithi end unresolved → keep the day-naming tithi index, report tithi end as unavailable, attach `PanchangNotice.tithiEndUnresolved` naming the Panchang_Day (Req 4.11).
- Amavasya or ingress unresolved → `MasaInfo.unresolved`, no month name, both flags left unset, `PanchangNotice.masaUnresolved` (Req 5.9).

In both cases the rest of the result is still returned, which is what keeps Requirement 11 criterion 5 and Requirement 17 criterion 7 satisfiable.

### 9. Panchang_Day and day-naming tithi (Req 4.1 – 4.12)

**Panchang_Day selection, including Requirement 4 criterion 12.**

```
localDate ← calendar date of `now` in tzId
sr_today  ← Sunrise_Calculator.sunrise(localDate)
if sr_today exists and now < sr_today:
      boundary ← Sunrise_Calculator.sunrise(localDate - 1 day)   # pre-dawn
else: boundary ← sr_today
nextBoundary ← sunrise of the day after `boundary`'s local date
```

An instant at 04:30 local therefore belongs to the Panchang_Day that opened at the *previous* morning's sunrise, which is the behaviour every printed panchangam uses.

**Day-naming tithi.**

```
e        ← elongation(boundary)                       # normalize360(λ☾ - λ☉)
idx      ← floor(e / 12) + 1                          # 1..30   (Req 4.1)
end      ← findCrossing(elongation → 12 × idx, from: boundary, step: 6h, horizon: 48h)

# Req 4.4 — a tithi that ends exactly at the opening sunrise does not name the day
if end is resolved and |end - boundary| ≤ 60 s:
      idx ← (idx % 30) + 1
      end ← findCrossing(elongation → 12 × idx, from: boundary, step: 6h, horizon: 48h)

paksha   ← idx ≤ 15 ? Shukla : Krishna                # Req 4.8
label    ← idx == 15 ? Pournami : idx == 30 ? Amavasya : tithiName[idx]   # Req 4.9
```

**Vriddhi (Req 4.5).** `end ≥ nextBoundary` → this tithi is prevailing at two consecutive sunrises; set `isVriddhi`, and the *next* Panchang_Day computed independently will arrive at the same `idx`, so both days are named with it without any cross-day state.

**Kshaya (Req 4.6, 4.7).** Let `idxNext = floor(elongation(nextBoundary) / 12) + 1`. If `(idxNext - idx) mod 30 == 2`, the intermediate index `(idx % 30) + 1` began after `boundary` and ended before `nextBoundary`, so it names no day. Expose it with start and end instants, each from `Crossing_Solver` to 1 s, as `PanchangResult.kshayaTithi`.

**Why Requirement 4 criterion 10 holds, by construction.** Elongation advances between 10.8°/day and 14.5°/day, so across one Panchang_Day (23.9–24.1 h of real time) it gains at most ~14.6° — more than one 12° boundary but always less than two. Therefore `(idxNext - idx) mod 30 ∈ {0, 1, 2}`: 0 is vriddhi, 1 is the ordinary case, 2 is exactly one kshaya tithi. Three or more skipped indices is arithmetically impossible, a vriddhi day (gain 0) can never also be a kshaya day (gain 2), and exactly one day-naming index is always emitted. No defensive branch is needed, but a `assert` plus a property test (Property 10) pins the invariant.

### 10. Amanta masa resolution (Req 5.1 – 5.9)

```
sunrise ← the Panchang_Day boundary instant
A_start ← last instant ≤ sunrise where elongation crosses 0°     # backward search
A_end   ← next instant > sunrise where elongation crosses 0°     # forward search
month   ← [A_start, A_end)                                        # half-open (Req 5.1)

# Count Solar_Ingress instants in the half-open month
r_start ← rashiIndex(siderealSun(A_start))        # floor(λ_sid / 30) + 1, snapped
r_end   ← rashiIndex(siderealSun(A_end - 1 ms))
n       ← (r_end - r_start) mod 12                # 0, 1 or 2 (month is 29.3–29.8 d,
                                                  #  rashi transit is 29.4–31.5 d)

n == 1 → ordinary month, named from the rashi entered at its single ingress
n == 0 → Adhika_Masa: resolve the FOLLOWING month [A_end, A_end2) and its single
         ingress; name = "Adhika" + name(thatRashi)                   (Req 5.3)
n == 2 → Kshaya_Masa: name from the EARLIER ingress; expose the name from the
         later ingress as suppressedMonthName with its instant   (Req 5.4, 5.8)
```

Rashi → masa mapping (Req 5.2): Mesha→Chaitra, Vrishabha→Vaishakha, Mithuna→Jyeshtha, Karka→Ashadha, Simha→Shravana, Kanya→Bhadrapada, Tula→Ashwayuja, Vrischika→Kartika, Dhanu→Margashira, Makara→Pushya, Kumbha→Magha, Meena→Phalguna.

The ingress *instants* themselves come from `Crossing_Solver` on `wrap180(siderealSun(t) - 30k)` bracketed inside the month interval; the index arithmetic above only tells the resolver how many to look for and where. `MasaInfo` exposes the name, both month bounds as UTC and as local wall-clock in `tzId`, the ingress count, and the two flags (Req 5.6).

Adhika resolution needs a second Amavasya search, roughly doubling the masa cost — accounted for in the performance budget below.

## Components and Interfaces

### Panchang_Engine

```dart
class PanchangEngine {
  PanchangEngine({EphemerisCore? ephemeris, AyanamsaProvider? ayanamsa,
                  SunriseCalculator? sunrise, MasaResolver? masa});

  /// The single public entry point. Never throws for a `utc` inside
  /// 1900-01-01 .. 2100-12-31; out-of-range coordinates are handled per
  /// Requirement 11.7 rather than rejected. Always returns a complete result
  /// (Req 11.5) with any degradation described in `result.notices`.
  PanchangResult forInstant({
    required DateTime utc,
    required double latitude,
    required double longitude,
    required String timezoneId,
  });

  /// Boundary of the Panchang_Day after the one containing `utc`. Used by
  /// Rollover_Scheduler; no network, no widgets (Req 13.1, 13.6).
  DateTime nextDayBoundary({
    required DateTime utc,
    required double latitude,
    required double longitude,
    required String timezoneId,
  });
}
```

### Ephemeris_Core

```dart
class EphemerisCore {
  static final DateTime minInstant = DateTime.utc(1900, 1, 1);
  static final DateTime maxInstant = DateTime.utc(2100, 12, 31, 23, 59, 59);

  double julianDayFromUtc(DateTime utc);
  DateTime utcFromJulianDay(double jd);

  /// Throws PanchangRangeException outside [minInstant, maxInstant] (Req 1.12).
  EphemerisSample sample(DateTime utc);   // λ☉, λ☾, β☉, β☾, R, Δψ, ε
  double apparentSunLongitude(DateTime utc);
  double apparentMoonLongitude(DateTime utc);
  double elongation(DateTime utc);        // normalize360(λ☾ - λ☉)
}
```

`sample` is the memoised primitive (section "Performance"); the three convenience getters read from it, so `λ☉` and `λ☾` for one instant are always one series evaluation, satisfying Requirement 1 criterion 13's combined budget and making repeated evaluation bit-identical as criterion 7 requires (pure arithmetic over `const` tables, no clock read, no network).

### Location_Resolver

```dart
class LocationResolverService extends ChangeNotifier {
  static final LocationResolverService _i = LocationResolverService._();
  factory LocationResolverService() => _i;
  LocationResolverService._();

  LocationResolution? get current;        // null until the first resolve completes
  bool get isResolving;

  /// Exactly one resolution per call, within 15 s (Req 6.1). Returns the
  /// persisted resolution unchanged while it is < 24 h old (Req 6.10), and
  /// issues at most one device position request per foreground session (6.11).
  Future<LocationResolution> resolve();

  /// Called when permission transitions to granted (Req 9.5). Discards the
  /// persisted Reference_Location resolution and bypasses the one-request-per-
  /// session limit.
  Future<LocationResolution> forceDeviceResolve();

  /// Called from the app lifecycle observer; re-arms the per-session budget.
  void onAppForegrounded();
}
```

Resolution order, with every branch traceable to a criterion:

```
1. persisted resolution readable and age < 24 h          → return it      (6.10)
   else discard it                                                        (6.14)
2. session already used its one position request         → return `current` or
                                                            fall through to
                                                            Reference_Location (6.11)
3. Geolocator.isLocationServiceEnabled() == false        → fallback servicesDisabled (6.5)
4. permission denied                                     → fallback denied           (6.3)
5. permission deniedForever                              → fallback permanentlyDenied (6.4)
6. getCurrentPosition().timeout(10 s)
      timeout                                            → fallback positionTimeout  (6.6)
      error                                              → fallback positionError     (6.7)
7. timezone id ← FlutterTimezone.getLocalTimezone()
      absent, or not in `timezone` database              → fallback timezoneUnresolved (6.15)
8. placemarkFromCoordinates().timeout(5 s)
      success                                            → displayName = locality, admin area
      error or timeout                                   → displayName = "17.3850°N, 78.4867°E"
                                                            style coordinate label        (6.8)
9. persist {lat, lon, tzId, displayName, source, resolvedAtMs} to
   shared_preferences under `panchang_location_v1`                           (6.9)
```

Every fallback branch writes `source` so the card can tell a device resolution from a Hyderabad default without re-deriving anything, which is what Requirement 7 criteria 2, 3 and 9 need.

### Sacred_Days_Service

```dart
class SacredDaysService extends ChangeNotifier {
  static final SacredDaysService _i = SacredDaysService._();
  factory SacredDaysService() => _i;
  SacredDaysService._();

  List<SacredDay> get days;             // already filtered, sorted and limited
  SacredDaysSource get source;          // backend | cachedBackend | fallback
  bool get isLoading;

  /// One request per build (Req 14.1), 10 s ceiling (Req 14.9), language-keyed
  /// (Req 14.8). Never returns an error to the caller (Req 14.5).
  Future<void> load({required String languageCode, required DateTime panchangDay});
}
```

### Rollover_Scheduler

```dart
class RolloverScheduler {
  RolloverScheduler({required Future<void> Function() onRollover,
                     required DateTime Function() now});

  void scheduleFor(DateTime boundary);  // replaces any pending timer (Req 13.1)
  void onAppResumed(DateTime displayedBoundaryEnd);   // Req 13.3, 13.7
  void cancel();                                       // Req 13.5
}
```

### PanchangController

```dart
class PanchangController extends ChangeNotifier {
  PanchangResult? result;               // null only before the first computation
  LocationResolution? location;
  PanchangPhase phase;                  // resolvingLocation | ready | staleUpdateFailed

  Future<void> load();                  // location → engine → schedule
  Future<void> recompute();             // engine only, no network (Req 13.6)
  Future<void> onLocationGranted();     // Req 7.8, 9.5
  void onAppResumed();                  // Req 13.3
  @override void dispose();             // cancels the scheduler (Req 13.5)
}
```

The controller is created in `Panchang_Card`'s `initState` and disposed in its `dispose`, so Requirement 13 criterion 5 is satisfied by widget lifetime rather than by a manual flag. It listens to `LocalizationService` for language changes (Req 14.8, 16.4) and to `LocationResolverService` for resolution changes (Req 13.4).

## Data Models

All value types use `equatable` for structural equality, matching the convention this feature introduces for new models and keeping widget rebuilds suppressible.

```dart
// lib/core/panchang/models/panchang_result.dart

enum Paksha { shukla, krishna }

enum DayBoundarySource { localSunrise, referenceLocationSunrise, fixed0600Kolkata }

enum PanchangNoticeCode {
  dayBoundarySubstitutedReference,   // Req 11.1, 11.2
  dayBoundarySubstitutedFixed,       // Req 11.6
  timezoneSubstituted,               // Req 12.6
  coordinatesOutOfRange,             // Req 11.7
  tithiEndUnresolved,                // Req 4.11
  masaUnresolved,                    // Req 5.9
  vriddhiTithi,                      // Req 4.5  (informational)
  kshayaTithi,                       // Req 4.7  (informational)
}

class PanchangNotice extends Equatable {
  final PanchangNoticeCode code;
  final String detail;               // e.g. the Panchang_Day identifier
  final DateTime? instant;
}

class PanchangResult extends Equatable {
  // ── always present (Requirement 11.5 defines "complete") ──
  final int tithiIndex;              // 1..30
  final Paksha paksha;
  final MasaInfo masa;               // .isUnresolved covers Req 5.9
  final DateTime dayBoundaryUtc;
  final bool dayBoundarySubstituted;
  final DayBoundarySource dayBoundarySource;
  final bool timezoneSubstituted;
  final String timezoneId;           // the single id every local time derives from (12.5)
  final double latitude;
  final double longitude;
  final double ayanamsaDegrees;      // the one value applied to this result (2.8)

  // ── may be absent ──
  final DateTime? tithiEndUtc;       // null ⇒ unresolved (Req 4.11)
  final bool isVriddhiTithi;         // Req 4.5
  final KshayaTithiInfo? kshayaTithi;// Req 4.6, 4.7
  final DateTime? sunsetUtc;

  final List<PanchangNotice> notices;

  bool get isComplete => true;       // invariant, asserted in the constructor
}

class KshayaTithiInfo extends Equatable {
  final int tithiIndex;
  final DateTime startUtc;
  final DateTime endUtc;
}

class MasaInfo extends Equatable {
  final String? canonicalName;       // 'Chaitra' … null ⇒ unresolved
  final bool isAdhika;
  final bool isKshaya;
  final String? suppressedName;      // Req 5.8, Kshaya only
  final DateTime? suppressedIngressUtc;
  final DateTime? startUtc;
  final DateTime? endUtc;
  final int ingressCount;
  bool get isUnresolved => canonicalName == null;
}

class SunriseResult extends Equatable {
  final DateTime? sunriseUtc;        // null ⇒ no crossing (Req 3.5)
  final DateTime? sunsetUtc;
  final Duration? utcOffset;         // offset in effect at sunrise (Req 3.4)
  final NoCrossingKind? noCrossing;  // continuouslyAbove | continuouslyBelow (3.6)
  final bool timezoneFallbackApplied;// Req 3.7
}
```

```dart
// lib/core/services/location_resolver_service.dart

enum LocationSource {
  device,                            // Req 6.2
  fallbackPermissionDenied,          // 6.3
  fallbackPermissionPermanentlyDenied, // 6.4
  fallbackServicesDisabled,          // 6.5
  fallbackPositionTimeout,           // 6.6
  fallbackPositionError,             // 6.7
  fallbackTimezoneUnresolved,        // 6.15
}

enum DisplayNameSource { reverseGeocoded, coordinateLabel, hyderabadLabel }

class LocationResolution extends Equatable {
  final double latitude;             // 4 decimal places
  final double longitude;            // 4 decimal places
  final String timezoneId;
  final String displayName;          // 1..64 chars (Req 6.1)
  final LocationSource source;
  final DisplayNameSource displayNameSource;
  final DateTime resolvedAt;
  final bool timezoneOffsetSuspect;  // diagnostic only, see Option A above

  bool get isReferenceFallback => source != LocationSource.device;
}
```

```dart
// lib/core/constants/sacred_days_fallback.dart  — every value const (Req 15.1, 15.3)

class SacredDayConst {
  const SacredDayConst({
    required this.year, required this.month, required this.day,
    required this.titleTe, required this.titleEn,
    this.emoji, this.colorHex, this.type,
  });
  final int year, month, day;        // absolute, never derived from DateTime.now()
  final String titleTe, titleEn;     // 1..60 chars, both non-empty (Req 15.4)
  final String? emoji, colorHex, type;
}

const sacredDaysValidityStart = (year: 2026, month: 1, day: 1);
const sacredDaysValidityEnd   = (year: 2026, month: 12, day: 31);   // ≥ 92 days later
const List<SacredDayConst> sacredDaysFallback = [ /* strictly ascending dates */ ];
```

```dart
// the model shared by backend events and const fallback entries (Req 14.3, 14.10)

enum SacredDayOrigin { backend, fallback }

class SacredDay extends Equatable {
  final DateTime date;               // required
  final String title;                // required, non-empty
  final String? emoji;               // absent ⇒ null (Req 14.10)
  final Color? color;
  final String? type;
  final SacredDayOrigin origin;      // drives the same-date tie-break (Req 14.7)
}
```

## Performance

### Measured cost model

One `PanchangEngine.forInstant` call issues roughly:

| Work | Ephemeris evaluations |
|---|---|
| Sunrise for the day (3 iterations, Sun only) | 3 |
| Sunrise for the adjacent day (boundary / next boundary) | 3 |
| Elongation at the boundary | 1 |
| Tithi end: bracket (≤8 steps) + Brent (≈7) | ≈15 |
| Next-boundary elongation for the kshaya test | 1 |
| Amavasya start and end: 2 × (bracket ≈10 + Brent ≈7) | ≈34 |
| Solar_Ingress: 1–2 crossings | ≈20 |
| Adhika only: one extra Amavasya plus one ingress | +≈27 |
| **Total** | **≈80, worst case ≈110** |

One evaluation is ≈420 VSOP87 terms plus ≈350 ELP2000 terms ≈ 770 sine/cosine calls. On a mid-range phone that is 30–60 µs, so a full `forInstant` is **3–7 ms**, and a single λ☉+λ☾ pair is well under 0.1 ms against the 50 ms of Requirement 1 criterion 13. A sunrise request is 3 solar evaluations plus trigonometry — far inside the 100 ms of Requirement 3 criterion 1.

### Isolate decision

**Computation runs synchronously on the UI isolate.** At 3–7 ms a `forInstant` call fits inside a single 16.7 ms frame. Moving it to `compute` would add 50–150 ms of isolate spawn plus message serialisation, make the result arrive asynchronously, and burn a meaningful share of the 2-second resume budget in Requirement 13 criterion 3 to avoid a cost smaller than one frame. The call is therefore made directly, from `PanchangController.recompute()`, before `notifyListeners()`.

Three guards keep that decision honest:

1. A benchmark test (`test/core/panchang/engine_performance_test.dart`) asserts a single `forInstant` under 50 ms and a single `sample` pair under 10 ms on CI, so a regression in term count or solver iterations is caught rather than shipped.
2. `Ephemeris_Core` memoises `sample` results in a 512-entry LRU keyed on `millisecondsSinceEpoch`. Within one `forInstant` the solvers revisit instants often (bracket endpoints become Brent endpoints), so the LRU typically cuts evaluations by 25–35%.
3. `PanchangController` memoises the `PanchangResult` by `(dayBoundaryUtc, lat, lon, tzId)`, so a rebuild from a language change recomputes **nothing** — which is precisely what Requirement 16 criterion 4 demands ("without recomputing the panchang values") and Requirement 16 criterion 5 checks (identical values across languages).

If a future feature needs a month grid (≈30 × 7 ms = 210 ms), that batch call is the case for `compute`; the engine's purity makes it isolate-safe already, since it holds no `ChangeNotifier`, no platform channel and no clock dependency beyond the instants passed in.

### Location and resume budgets

The 15-second ceiling of Requirement 6 criterion 1 is met by construction: the only unbounded operations are the position request (hard 10 s timeout) and reverse geocoding (hard 5 s timeout), and they are sequential, so 15 s is the arithmetic worst case. The card does not wait on it — it renders immediately with the pending indication and the sacred days list (Req 7.5, 7.6).

For Requirement 13 criterion 3 the resume path is `onAppResumed → compare now against dayBoundaryEnd → recompute (3–7 ms) → notifyListeners`, with no network and no location request, so the 2-second bound has three orders of magnitude of margin.

## Integration Points

### `lib/features/auth/all_permissions_screen.dart` — Permission_Coordinator

**The blocking defect.** Both `_checkPermissions()` (line ~104) and `_requestPermission()` (line ~160) call `context.go('/')` the instant notification permission is granted:

```dart
if (granted) {
  await _persistPermissionGranted();
  await _setupOneSignalUser();
  if (mounted) context.go('/');     // ← no location ask is reachable past here
  return;
}
```

So a location prompt added anywhere on this screen would be dead code on the happy path. The navigation has to move to the *end of the sequence*, which means an explicit state machine.

```mermaid
stateDiagram-v2
    [*] --> ReadingStatus
    ReadingStatus --> UnsupportedPlatform: not Android and not iOS
    ReadingStatus --> RequestingNotification: notification requestable
    ReadingStatus --> NotificationSettled: notification already granted / permanently denied

    RequestingNotification --> NotificationSettled: prompt dismissed (granted / denied / permanently denied)
    RequestingNotification --> NotificationErrored: error or 30 s elapsed

    NotificationErrored --> NotificationSettled: treat as denied, show which permission failed
    NotificationSettled --> RequestingLocation: within 1000 ms, only now
    NotificationSettled --> LocationBlocked: location permanently denied

    RequestingLocation --> BothSettled: prompt dismissed (any outcome)
    RequestingLocation --> LocationErrored: error or 30 s elapsed
    LocationErrored --> BothSettled: treat as denied, show which permission failed

    LocationBlocked --> BothSettled: user returns from app settings
    BothSettled --> Navigating: persist "seen", go('/') within 1000 ms
    UnsupportedPlatform --> Navigating: persist "seen", no OS prompt at all
    Navigating --> [*]

    ReadingStatus --> Skipped: skip control
    RequestingNotification --> Skipped: skip control
    NotificationSettled --> Skipped: skip control
    Skipped --> Navigating: persist "seen", no further prompt
```

| State / transition | Requirement |
|---|---|
| Both items on one screen, no route change between them | 8.1 |
| `RequestingNotification` must reach `NotificationSettled` before `RequestingLocation` begins — at most one OS prompt alive | 8.2 |
| `NotificationSettled → RequestingLocation` within 1000 ms, screen not left | 8.3 |
| `BothSettled → Navigating` within 1000 ms after both complete | 8.4 |
| Purpose message rendered while in `ReadingStatus`/`NotificationSettled`, before the location prompt | 8.5 |
| `Skipped` from any pre-navigation state | 8.6 |
| `LocationBlocked` renders "Open Settings" instead of re-prompting | 8.7 |
| Two independent tri-state badges, refreshed within 1000 ms of a status read | 8.8 |
| `didChangeAppLifecycleState(resumed)` re-reads both statuses; navigation is gated on `BothSettled`, never on notification alone | 8.9 |
| Machine identical on both platforms | 8.10 |
| `ReadingStatus → NotificationSettled` when already granted, then still `RequestingLocation` before any navigation | 8.11 |
| `NotificationErrored` / `LocationErrored` with a 30 s watchdog, keep the other permission's status, continue the sequence | 8.12 |
| `UnsupportedPlatform` short-circuit (replaces today's `if (kIsWeb) context.go('/')`) | 8.13 |

Implementation notes. Keep `_persistPermissionGranted`, `_setupOneSignalUser` and the existing `notification_permission_seen` flag exactly as they are; only the control flow changes. Location status is read through `geolocator` (`checkPermission`, `requestPermission`, `isLocationServiceEnabled`) rather than `permission_handler`, so one package owns the location permission lifecycle and the resolver and the screen cannot disagree. The 30-second watchdog is a `Future.any([request, Future.delayed(30 s)])`. The existing `PopScope`/`_skipPermission` behaviour is retained.

### `lib/features/notifications/notifications_page.dart` — the later re-ask

`_NotificationsPageState` currently tracks notification permission only (`_hasPermission`, `_checkNotificationPermission`) and is a plain `State` with no lifecycle observer. Changes:

- Add `with WidgetsBindingObserver` and a `didChangeAppLifecycleState` that re-reads location permission and rebuilds the control (Req 9.7).
- In `initState`, evaluate the location re-ask gate and, when it passes, render an **inline banner** within 2 seconds (Req 9.1) carrying the purpose message from `Translation_Files`, an accept control and a decline control. A banner rather than a dialog: the page already shows a notification-permission banner, so this matches the screen and cannot trap the user.
- Gate: `locationPermission is not granted` **and** `now - declineAtMs ≥ 168 h` (Req 9.6). `declineAtMs` is read from `shared_preferences` key `panchang_location_decline_at_ms`, so the window survives restarts and foreground sessions.
- Accept → `Geolocator.requestPermission()` when the OS still permits a prompt (Req 9.2); when `deniedForever` on Android, or `denied` on iOS after the one permitted prompt, render "Open Settings" instead (Req 9.3). The iOS case needs a persisted `panchang_location_prompted_once` flag, because iOS reports `denied` both before and after its single prompt.
- Any non-granted ending, whether by the decline control or by the OS prompt, writes `declineAtMs = now` (Req 9.4).
- On granted: remove the banner, clear `declineAtMs`, and call `LocationResolverService().forceDeviceResolve()`, which deletes the persisted Reference_Location resolution and takes a device position inside the 10 s bound notwithstanding the one-request-per-session rule (Req 9.5, 9.8).

### `lib/features/home/home_page.dart`

**The card becomes its own widget file.** `home_page.dart` is 3,075 lines; `_buildSpiritualCalendar()` alone spans lines 1027–1358 and its helpers another ~200 lines. The whole block is extracted to `lib/features/home/panchang/panchang_card.dart` and the call site at line 430 becomes:

```dart
const PanchangCard(),        // was: _buildSpiritualCalendar()
```

Deletions, each one closing a Requirement 17 criterion:

| Delete | Lines | Replaced by | Req |
|---|---|---|---|
| `_buildSpiritualCalendar()` | 1027–1358 | `PanchangCard` | 17.4 |
| `_buildEventRow()` | 1359–1456 | `SacredDaysList` row builder | 17.3 |
| `_getTithi()` and the `_TithiInfo` class (3071) | 1493–1572 | `PanchangResult.tithiIndex` + `PanchangLabels` | 17.1 |
| `_julianDay()` | 1574–1589 | `EphemerisCore.julianDayFromUtc` | 17.1 |
| `_getSpiritualEvents()` incl. both lunar loops and the static festival list | 1590–1721 | `SacredDaysService.days` | 17.3, 17.6 |
| `_fromJulianDay()` | 1722–1740 | `EphemerisCore.utcFromJulianDay` | 17.1 |
| `teluguMonths` list and `(now.month + 10) % 12` | 1038–1069 | `MasaInfo.canonicalName` + `PanchangLabels` | 17.2 |
| `_SpiritualEvent` class | 3054–3070 | `SacredDay` | 17.3 |
| `_backendCalendarEvents` field, `_loadCalendarEvents()`, its `initState` call | 97, 132, 353–367 | `SacredDaysService` | 17.3 |
| `_isSameDay()` | 1457 | retained **only if** another caller remains; otherwise deleted | 17.4 |
| `const double synodicMonth`, `const double knownNewMoon` | 1495, 1498, 1594, 1595 | — | 17.1 |

The card owns its own `PanchangController`, so no panchang state is lifted into `_HomePageState` and the card can be widget-tested in isolation. It still reads `LocalizationService` for labels, matching how the rest of the page works.

**`didChangeAppLifecycleState` (line 163).** The existing method is intentionally empty:

```dart
// Removed aggressive reload on resume - cache handles data freshness
// Only specific user actions (pull-to-refresh, explicit refresh button) will force refresh
```

That comment is guarding against re-triggering `_loadEvents` / `_loadGatherings` / `_loadQuotes` / `_loadAudios` — five network loads — on every resume. Requirement 13 criterion 3 does not need any of that. The resume hook is therefore **not** added here at all: `PanchangCard` registers its own `WidgetsBindingObserver`, and its handler calls exactly one method, `PanchangController.onAppResumed()`, which compares `now` against the displayed `dayBoundaryEnd` and, only if the boundary has passed, recomputes locally (Req 13.6 forbids a network request on this path). `home_page.dart`'s own `didChangeAppLifecycleState` keeps its comment and its empty body, so the guard the comment describes stays in force.

### `lib/core/services/api_service.dart`

`getSpiritualCalendarEvents({lang, days})` already does what Requirement 14 criterion 1 needs. Two surgical changes:

**1. The 10-second ceiling (Req 14.9) is applied by `Sacred_Days_Service`, not by dio.** The dio instance is shared by every endpoint with 30-second connect/receive/send timeouts; lowering those would change behaviour for authentication, profile and audio calls that have nothing to do with this feature. Per-request `Options(receiveTimeout: ...)` would be narrower but still would not bound the *total* call, which includes the cache read and the connect phase. So:

```dart
// sacred_days_service.dart
final response = await ApiService()
    .getSpiritualCalendarEvents(lang: languageCode, days: 60)
    .timeout(const Duration(seconds: 10),
             onTimeout: () => const {'success': false, 'events': <dynamic>[]});
```

A timeout thereby lands on the same code path as a failure response, which is exactly what criterion 9 asks for ("apply the failure behaviour of criterion 5").

**2. Offline reads need the disk layer with a 6-hour age test (Req 14.6).** Today the method reads `DataCacheService().get<...>(cacheKey)` — memory only, lost on restart — and returns `{'success': false, 'events': []}` when `ConnectivityService().isOffline`. So after a restart with no network, a response cached 10 minutes ago is unreachable. Also, `DataCacheService.set` always writes disk with its own `_diskTtl` of 24 hours regardless of the `ttl` argument, so the disk copy's age cannot express the 6-hour window.

Minimal, backwards-compatible fix:

```dart
// data_cache_service.dart — add an optional parameter, default unchanged
void set<T>(String key, T data, {Duration? ttl, Duration? diskTtl}) {
  ...
  _disk.set(key, data, ttl: diskTtl ?? _diskTtl);   // was: ttl: _diskTtl
}
```

```dart
// api_service.dart — getSpiritualCalendarEvents
if (ConnectivityService().isOffline) {
  final cached = await DataCacheService()
      .getWithDiskFallback(cacheKey, checkFreshness: true);   // honours disk TTL
  return cached ?? const {'success': false, 'events': <dynamic>[]};
}
...
DataCacheService().set(cacheKey, data,
    ttl: const Duration(hours: 6), diskTtl: const Duration(hours: 6));
```

Every existing caller keeps the 24-hour disk TTL because `diskTtl` defaults to it. When the offline read misses, the `{'success': false}` shape flows to the const fallback through criterion 5.

### `ios/Runner/Info.plist`

Current state (lines 54–58) declares two keys with a purpose string that names the wrong purpose:

```xml
<key>NSLocationWhenInUseUsageDescription</key>
<string>We need location access to show nearby spiritual events</string>
<key>NSLocationAlwaysUsageDescription</key>
<string>We need location access to show nearby spiritual events</string>
```

Replace both with exactly one key (Req 10.1, 10.2):

```xml
<key>NSLocationWhenInUseUsageDescription</key>
<string>Your location is used to calculate sunrise, sunset and panchang timings for where you are.</string>
```

103 characters, inside the 20–200 bound; it names location as the input to sunrise, sunset and panchang timings; and it carries no reference to nearby events. `NSLocationAlwaysUsageDescription` is deleted and `NSLocationAlwaysAndWhenInUseUsageDescription` is not added, so `NSLocationWhenInUseUsageDescription` becomes the only `NSLocation*` key in the file. Removing the "Always" key is also what keeps App Store review from asking for a background-location justification this app has no use for.

### `android/app/src/main/AndroidManifest.xml`

Lines 17–18 already declare what is needed:

```xml
<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION"/>
<uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION"/>
```

No change (Req 10.3). `ACCESS_BACKGROUND_LOCATION` is absent and must stay absent (Req 10.4) — note `geolocator_android` does **not** add it, so nothing needs a `tools:node="remove"`. An audit test asserts both facts so a later dependency bump cannot silently reintroduce it.

### `assets/translations/te.json` and `en.json`

44 label keys per language (Req 16.2) plus the Adhika and Kshaya qualifiers (16.3) plus the location purpose message keys (10.5):

```
panchang_tithi_1 … panchang_tithi_30        30 keys (15 = Pournami, 30 = Amavasya)
panchang_paksha_shukla, panchang_paksha_krishna   2
panchang_masa_chaitra … panchang_masa_phalguna   12
panchang_prefix_adhika, panchang_qualifier_kshaya
panchang_location_purpose          (Permission_Coordinator and Notifications_Page)
panchang_location_default_notice   (Req 7.2)
panchang_boundary_substituted_notice (Req 11.3)
panchang_label_unavailable         (Req 16.8 placeholder)
panchang_no_upcoming_sacred_days   (Req 15.9)
```

`LocalizationService` holds only the active language's map, so an English fallback needs a second map. Add:

```dart
// localization_service.dart
Map<String, String>? _englishFallback;
Future<void> _ensureEnglishFallback();        // lazily loads en.json once
String translateWithEnglishFallback(String key);  // active → en → '' (caller decides)
```

`PanchangLabels` wraps it and supplies the placeholder, giving the three-step chain Requirements 10.6, 16.7 and 16.8 describe: active language → English → `panchang_label_unavailable`. `LocalizationService.translate` itself is unchanged, so no existing screen's behaviour moves.

### `lib/core/widgets/permission_screen.dart` and `lib/core/utils/permission_checker.dart`

Both reference `Permission.location` today without any code ever reading coordinates, which is how the app ended up shipping an unused location permission and a misleading iOS purpose string.

- **`permission_checker.dart`** requests nothing — it reads six statuses and routes on "at least half granted", including `Permission.location` in that tally. Leave the heuristic alone (it is not this feature's concern) but **remove `Permission.location` from the list**: with this feature, location is legitimately optional, so a user who declines it must not be pushed to `/permission-screen` because the granted count fell below half. One-line change, noted here so it is not forgotten.
- **`permission_screen.dart`** keeps its location tile but must not be the place location is requested, because Requirement 8 puts the onboarding ask on `all_permissions_screen.dart` and Requirement 9 puts the later ask on the notifications page. Two asks in a third location would violate Requirement 8 criterion 2's one-prompt-at-a-time rule if the screens were ever shown together. The tile is therefore made **status-display-only**, with its action routed to app settings. If the screen turns out to be unreachable from the router, delete the location tile instead; that is a check for implementation, not a design decision.

## Error Handling

The requirements define a lot of failure paths, and ad-hoc nulls would not keep them distinguishable. Three mechanisms cover all of them.

### 1. Typed exceptions at the arithmetic boundary only

```dart
class PanchangRangeException implements Exception {
  final String input;          // 'instant' | 'latitude' | 'longitude' | 'date'
  final String message;
}
```

Thrown by `Ephemeris_Core` (Req 1.12), `Ayanamsa_Provider` (Req 2.7) and `Sunrise_Calculator` (Req 3.8), each naming the offending input and computing nothing. These are programming errors at the boundary of a pure component, so an exception is the right Dart idiom — and crucially they are thrown *only* outside 1900–2100, which is outside the generated domains of Requirement 18, so Requirement 18 criterion 12's "no unhandled error" is not in tension with them.

`Panchang_Engine.forInstant` is the single place that catches them, converting each to a notice plus a substitution so that the engine's own contract — never throw, always return a complete result (Req 11.5) — holds.

### 2. A complete result that carries its own degradation

`PanchangResult` always populates `tithiIndex`, `paksha`, `masa`, `dayBoundaryUtc` and `dayBoundarySubstituted`; optional fields go absent, and `notices` explains why. The card reads notices, never exception state.

| Failure | Engine behaviour | Notice | Card behaviour | Req |
|---|---|---|---|---|
| No sunrise at the resolved coordinates within the local date | Use Reference_Location sunrise for the same local date as the boundary; compute tithi, paksha and masa from it with identical rules and tolerances | `dayBoundarySubstitutedReference`, `dayBoundarySource = referenceLocationSunrise` | Persistent in-card indication, no auto-dismiss, visible for as long as that Panchang_Day shows | 11.1–11.4 |
| Reference_Location sunrise also uncomputable | Use 06:00 Asia/Kolkata on that date | `dayBoundarySubstitutedFixed` | Same indication | 11.6 |
| `abs(lat) > 90` or `abs(lon) > 180` | Compute from Reference_Location coordinates; do **not** touch the persisted resolution | `coordinatesOutOfRange` + substituted flag | Indication; location display name still shows the stored resolution | 11.7 |
| Timezone id absent from the `timezone` database | All local times in Asia/Kolkata | `timezoneSubstituted` | Indication | 12.6 |
| Tithi end crossing unresolved within 48 h | Keep the tithi index; `tithiEndUtc = null` | `tithiEndUnresolved` with the Panchang_Day | Unavailable marker in the tithi-end slot only | 4.11, 17.7 |
| Masa unresolved | `MasaInfo.isUnresolved`, no name, both flags unset | `masaUnresolved` | Unavailable marker in the masa slot only | 5.9, 17.7 |
| Sunrise exists | — | none | Substituted-boundary indication omitted, flag false | 11.8 |
| Recomputation returns an incomplete result | Controller keeps the previous `result` | `phase = staleUpdateFailed` | "Could not update" indication; previous values stay on screen; next boundary still scheduled | 13.9 |

Spring-forward and fall-back wall-clock bounds (Req 12.7, 12.8) are resolved inside the `timezone` conversion helper — skipped local times take the first existing instant after the gap, repeated local times take the earlier instant — and need no notice, because the result is well defined rather than degraded.

### 3. Fallback-by-construction for location, labels and sacred days

- **Location**: seven fallback branches each produce a *valid* `LocationResolution` with a `source` tag. There is no null-resolution outcome, so `Panchang_Card` always has a display name of 1–120 characters (Req 18.9) and a coordinate pair to compute with.
- **Labels**: active language → English → `panchang_label_unavailable` placeholder, with all other fields still rendered (Req 16.7, 16.8, 10.6).
- **Sacred days**: failure, missing list, zero events or a 10-second timeout all route to the const fallback; `load()` returns a list and never an error (Req 14.5). Entries past `sacredDaysValidityEnd` are dropped silently with no error shown (Req 15.6), and an empty final list renders the "no upcoming sacred days" message with the rest of the card intact (Req 15.9).

### The card is never hidden

Requirement 7 criterion 5 is the invariant that ties the error model together, so it is enforced structurally rather than by inspection: `PanchangCard.build` has **no early return and no conditional that can yield `SizedBox.shrink`**. It always returns the card container; only the *contents of individual slots* vary (pending indication, values, or unavailable marker). Three widget tests cover a device resolution, each of the seven fallback sources, and an in-progress resolution, asserting the card's root finder is present in all of them, and Property 13 generalises it across every `LocationSource`.

## Design Decisions and Rationale

Settled during discovery; recorded so they are not reopened.

| Decision | Alternative rejected | Why |
|---|---|---|
| Pure-Dart Meeus ephemeris in-repo, coefficients as `const` | Swiss Ephemeris bindings | Swiss Ephemeris is AGPL or paid-commercial; AGPL is excluded by Requirement 1 criterion 9 and the paid branch imposes licence obligations on a closed-source commercial app. It also ships multi-megabyte data files, against Requirement 1 criterion 8's "compiled into the application binary". |
| On-device computation | Backend panchang endpoint | Works offline for any date (Requirement 1 criterion 7), needs no backend work, no per-request latency on the home page, and no divergence between app versions and server versions. |
| GPS location, with reverse geocoding only for the label | Timezone-derived or IP-derived approximation | Explicitly chosen for exact per-location accuracy. A zone-centroid approximation can move sunrise by 30+ minutes within one zone, which is enough to name the wrong tithi on a boundary day. |
| Device IANA zone via `flutter_timezone` | `lat_lng_to_timezone` polygon table | Exact-but-unmaintained (last published 2021, pre-Dart-3 SDK bound) versus maintained-and-correct-in-all-but-one-edge-case. The edge case affects only wall-clock rendering, never the tithi. See "Coordinate-to-timezone resolution". |
| Hyderabad as a **labelled** fallback, card always visible | Hiding the card without location | A devotee who declines location still gets a usable panchang and can see which place it is for; hiding the card would remove working content as a punishment for a declined permission. Requirement 7 criterion 5 makes this non-negotiable. |
| Sacred days wholly from the organisation's calendar or the const fallback | Deriving Pournami, Amavasya, Shivaratri and Ekadashi from the engine | Engine-derived observances are computed per device, so two devotees at different locations could see different dates for the same observance. Sourcing them from the organisation's calendar makes the dates organisation-anchored by construction (Requirements 14.11, 17.3), which matters more for a shared observance than astronomical precision does. |
| `ChangeNotifier` singletons plus a widget-owned controller | A `PanchangBloc` | Matches the only state pattern the codebase actually uses. See Finding 1. |
| Synchronous computation on the UI isolate | `compute` for every call | 3–7 ms fits in one frame; isolate spawn costs 50–150 ms and would complicate the 2-second resume path to avoid a sub-frame cost. Guarded by a benchmark test. |
| Amplitude-threshold truncation with a generator-enforced residual bound | Fixed published term counts (Meeus Appendix III, Table 47.A) | The published abridgements are quoted at ~1″ and ~10″, exactly the requirement values, leaving zero margin. Thresholding plus a build-time check on the discarded-magnitude sum gives a 5× margin and makes the bound auditable in the generated source. |
| Moon gets the 0.70″ light-time term, not `-20.4898″/R` | Applying the solar aberration term to both bodies | The solar term is heliocentric; applying it to a geocentric body would add a 20″ error, twice the entire tolerance of Requirement 1 criterion 6. |
| `Sacred_Days_Service` wraps the 10 s timeout | Lowering dio's shared timeouts | The dio instance is shared by every endpoint; a global change would alter auth, profile and audio behaviour for an unrelated requirement. |

## Correctness Properties

*A property is a characteristic or behavior that should hold true across all valid executions of a system — essentially, a formal statement about what the system should do. Properties serve as the bridge between human-readable specifications and machine-verifiable correctness guarantees.*

The set below is the result of classifying every acceptance criterion and then consolidating. Criteria that are structural source claims, accuracy comparisons against external published data, timing bounds, injected-stub failure paths, or single widget states are covered by audit, fixture, benchmark and example tests instead — see Testing Strategy for the full routing.

### Property 1: Every emitted angle and segment index is in range

*For all* instants in the generated instant domain, the apparent solar longitude, the apparent lunar longitude, the elongation and every sidereal longitude are each in the half-open interval [0, 360), the rashi index is an integer in 1 through 12, and the tithi index is an integer in 1 through 30.

**Validates: Requirements 1.1, 1.2, 2.4, 2.5, 4.1, 18.1**

### Property 2: Julian Day round trip

*For all* instants in the generated instant domain, converting the instant to a Julian Day and back reproduces the original instant exactly, and in no case differs from it by more than 1 millisecond.

**Validates: Requirements 1.11, 18.4**

### Property 3: Determinism

*For all* instants in the generated instant domain, two successive evaluations of the ephemeris at that instant return solar and lunar longitudes that are identical to the last represented digit.

**Validates: Requirements 1.7**

### Property 4: Out-of-range inputs are rejected and compute nothing

*For all* instants strictly outside 1900-01-01T00:00:00Z through 2100-12-31T23:59:59Z, and *for all* latitudes outside −90 to +90 degrees and longitudes outside −180 to +180 degrees, the ephemeris, the ayanamsa provider and the sunrise calculator each raise a range error naming the offending input and return no computed value.

**Validates: Requirements 1.12, 2.7, 3.8**

### Property 5: Ayanamsa is monotonic and precesses at the Lahiri rate

*For all* ordered pairs of instants in the generated instant domain, the ayanamsa at the later instant is greater than the ayanamsa at the earlier instant, and *for all* such pairs separated by at least 10 years the mean annual change is within 0.5 arcseconds per year of 50.3 arcseconds per year.

**Validates: Requirements 2.1, 2.3**

### Property 6: The tithi index is independent of the ayanamsa

*For all* instants in the generated instant domain and *for all* ayanamsa offset values in the half-open range 0 degrees through 360 degrees, the tithi index computed with that arbitrary offset substituted for the ayanamsa provider equals the tithi index computed with the provider's own value for that instant.

**Validates: Requirements 2.6, 18.3**

### Property 7: One ayanamsa and one timezone per result

*For all* instants and coordinate pairs in the generated domains, every sidereal longitude in the returned result is reproducible from that result's single recorded ayanamsa value with a difference of exactly 0, and every local wall-clock time in that result is reproducible from that result's single recorded IANA timezone identifier and its corresponding Universal Time instant to within 1 second.

**Validates: Requirements 2.8, 12.1, 12.5**

### Property 8: Elongation increases strictly and fast enough to bracket a crossing

*For all* ordered pairs of instants lying within the same interval between two consecutive Amavasya instants, the elongation at the later instant is greater than or equal to the elongation at the earlier instant, the tithi index at the later instant is greater than or equal to the tithi index at the earlier instant, and for every such pair separated by at least 1 hour the elongation increases by at least 0.4 degrees.

**Validates: Requirements 18.2**

### Property 9: Sunrise precedes sunset, or neither exists

*For all* local calendar dates in the generated date domain and *for all* coordinate pairs in the generated coordinate domain with absolute latitude at or below 60 degrees, the computed sunrise instant is strictly earlier than the computed sunset instant and the interval between them is greater than 0 seconds and less than 24 hours; and *for all* coordinate pairs with absolute latitude above 66.5 degrees, either both instants are present and so ordered, or both are withheld and exactly one of continuously-above or continuously-below is reported.

**Validates: Requirements 3.1, 3.5, 3.6, 18.5**

### Property 10: Exactly one tithi names each Panchang_Day

*For all* instants and coordinate pairs in the generated domains, the result carries exactly one day-naming tithi index whose start instant is at or before the opening Panchang_Day boundary and whose end instant is strictly after it, carries at most one kshaya tithi, never reports both a vriddhi tithi spanning its two bounding boundaries and a kshaya tithi, and assigns Shukla Paksha when and only when that index is 1 through 15.

**Validates: Requirements 4.2, 4.8, 4.10**

### Property 11: Vriddhi repeats and kshaya is skipped

*For all* generated windows of at least 60 consecutive Panchang_Day values, every tithi index flagged as vriddhi names exactly two consecutive Panchang_Day values in that window, and every tithi index reported as kshaya names no Panchang_Day in that window while being exposed, with start and end instants each accurate to 1 minute and strictly inside its containing Panchang_Day, on exactly the day that contains it.

**Validates: Requirements 4.5, 4.6, 4.7, 18.7, 18.8**

### Property 12: Pre-dawn instants belong to the preceding Panchang_Day

*For all* local calendar dates in the generated date domain, *for all* coordinate pairs in the generated coordinate domain, and *for all* instants at or after local midnight and strictly before that date's local sunrise, the returned Panchang_Day boundary equals the local sunrise instant of the preceding local calendar date.

**Validates: Requirements 4.12**

### Property 13: Amanta months tile the timeline and are named consistently with their ingress count

*For all* Amanta lunar months whose opening Amavasya instant falls within the generated date domain, the month's end instant equals the next month's start instant, the Panchang_Day's opening boundary lies in exactly one month interval, the resolved name is exactly one of the 12 Amanta names carrying at most one "Adhika" prefix, the Adhika flag is set when and only when the month contains no Solar_Ingress, and the Kshaya flag is set when and only when the month contains exactly two Solar_Ingress instants with both the suppressed name and its ingress instant exposed.

**Validates: Requirements 5.1, 5.2, 5.3, 5.4, 5.6, 5.7, 5.8, 18.6**

### Property 14: A complete panchang result is always produced

*For all* instants in the generated instant domain and *for all* coordinate pairs in the generated coordinate domain, including latitudes of exactly ±90 degrees and coordinate pairs outside the valid ranges, the engine returns a result whose tithi index, paksha, masa, Panchang_Day boundary instant and day-boundary-substituted flag are all populated, and terminates with no unhandled error.

**Validates: Requirements 11.5, 11.7, 18.12**

### Property 15: Polar substitution is flagged and changes nothing downstream

*For all* local calendar dates in the generated date domain and *for all* coordinate pairs with absolute latitude above 66.5 degrees on which no local sunrise exists within the local calendar date, the Panchang_Day boundary equals the Reference_Location sunrise instant for that same local calendar date, the day-boundary-substituted flag is true with Reference_Location recorded as the boundary source, and the tithi, paksha and masa equal the values obtained by computing from that substituted boundary directly; and *for all* coordinate pairs with absolute latitude at or below 60 degrees the flag is false.

**Validates: Requirements 11.1, 11.2, 11.4, 11.8**

### Property 16: Panchang_Day boundaries follow the local calendar, not a fixed 24 hours

*For all* generated windows of consecutive Panchang_Day values in a timezone that observes daylight saving time, consecutive boundary instants fall on consecutive local calendar dates in that timezone and are separated by between 23 and 25 hours, and the two instants bounding a daylight saving transition are each reported with the UTC offset in effect at that instant.

**Validates: Requirements 3.4, 12.2, 12.3**

### Property 17: The card survives every location outcome

*For all* Location_Resolver outcomes, being a resolved device position, denied permission, permanently denied permission, disabled location services, a position lookup timeout, a lookup error, a reverse geocoding failure, a timezone that cannot be determined, and a resolution still in progress, the Panchang_Card is present in the rendered tree with non-zero size and displays a location display name of at least 1 and at most 120 characters; and whenever the outcome is a Reference_Location fallback, the Hyderabad label and the default-location indication are both displayed.

**Validates: Requirements 6.16, 7.1, 7.2, 7.5, 18.9**

### Property 18: Location resolution is well formed, persisted and rate limited

*For all* Location_Resolver outcomes, the returned resolution carries a latitude in −90 to 90 and a longitude in −180 to 180 each rounded to 4 decimal places, exactly one IANA timezone identifier present in the timezone database, and exactly one display name of 1 to 64 characters; persisting and reloading that resolution reproduces it field for field; *for all* persisted ages below 24 hours it is returned unchanged with no device position request issued; *for all* persisted ages of 24 hours or more it is discarded and re-resolved; and *for all* numbers of resolve calls within one foreground session at most one device position request is issued.

**Validates: Requirements 6.1, 6.9, 6.10, 6.11, 6.13, 6.14**

### Property 19: A failed reverse geocode degrades to a lossless coordinate label

*For all* device coordinate pairs in the generated coordinate domain, when reverse geocoding fails or exceeds 5 seconds, the resolution retains that coordinate pair and its timezone identifier, and the display name parses back to the same latitude and longitude at 4 decimal places with the correct north/south and east/west hemisphere indicators.

**Validates: Requirements 6.8**

### Property 20: The permission sequence never overlaps prompts and never navigates early

*For all* pairs of notification and location permission outcomes drawn from granted, denied and permanently denied, *for all* initial notification states including already-granted, and *for all* points in the sequence at which the application returns to the foreground, the recorded prompt log contains the notification prompt before the location prompt with no two prompts alive at the same time, no navigation to the home route occurs until both permission requests have completed, and each permission's displayed state is exactly one of granted, denied or permanently denied.

**Validates: Requirements 8.2, 8.3, 8.4, 8.8, 8.9, 8.11**

### Property 21: The 168-hour decline backoff holds in both directions

*For all* elapsed durations since the most recent persisted decline instant that are below 168 hours, and *for all* numbers of Notifications_Page opens and application restarts within that window, no location permission request is displayed; and *for all* elapsed durations of 168 hours or more, and when no decline instant has been persisted, the location permission request is displayed with its purpose message, an accept control and a decline control, and any non-granted ending persists that instant as the new decline instant.

**Validates: Requirements 9.1, 9.4, 9.6**

### Property 22: Granting location re-resolves immediately and clears the backoff

*For all* numbers of device position requests already issued in the current foreground session, when location permission becomes granted the persisted Reference_Location resolution is discarded, a new device position request is issued within the 10 second bound notwithstanding the one-request-per-session limit, the persisted decline instant is cleared, and the request and settings controls are removed from the page.

**Validates: Requirements 9.5, 9.8**

### Property 23: Exactly one pending recomputation, and none after disposal

*For all* scheduler trigger sequences drawn from insertion, boundary reached, application resumed, coordinate change, timezone change, and early timer fire, at most one pending recomputation exists at any time and its target is the earliest Panchang_Day boundary strictly after the current instant; every recomputation is performed through the engine with zero network requests; a resume before the displayed boundary leaves both the displayed values and the pending target unchanged; an early fire more than 60 seconds before the boundary leaves the displayed values unchanged and reschedules one recomputation; and after the card is removed from the tree no pending recomputation exists and no further update is made.

**Validates: Requirements 13.1, 13.4, 13.5, 13.6, 13.7, 13.8**

### Property 24: A boundary that has passed triggers recomputation on resume

*For all* positive offsets past the Panchang_Day boundary that ends the displayed Panchang_Day, when the application returns to the foreground the displayed Panchang_Day advances to the one containing the current instant within 2 seconds and the following boundary is scheduled.

**Validates: Requirements 13.2, 13.3**

### Property 25: Backend payload parsing keeps every valid event and drops only invalid ones

*For all* generated backend responses containing any mixture of valid and invalid events, every event carrying a parseable date and a non-empty title is retained with its date, title, emoji, colorHex and type mapped, every event missing or carrying an unparseable date or missing a non-empty title is excluded while every remaining event of the same response is retained, and every retained event whose emoji, colorHex or type is missing or unparseable is kept with that attribute exposed as absent.

**Validates: Requirements 14.2, 14.3, 14.4, 14.10**

### Property 26: The sacred days list is always a correctly ordered, bounded window

*For all* generated mixtures of backend and fallback entries, including duplicate dates and more than 50 entries, the displayed list contains only entries dated from the current Panchang_Day through 30 days after it, is ordered by ascending date, places backend entries before fallback entries on any shared date, contains at most 50 entries, and is a list rather than an error for every failure shape of the backend response.

**Validates: Requirements 14.5, 14.7**

### Property 27: The sacred days source follows connectivity and cache age

*For all* request language codes, exactly one request is issued with that code and a 60 day horizon, and a language change reissues exactly one request with the new code and rebuilds the list from that response; and *for all* cached response ages while the device is offline, the cached backend events are used when the age is below 6 hours and the fallback constants are used otherwise.

**Validates: Requirements 14.1, 14.6, 14.8**

### Property 28: The fallback constants satisfy their declared coverage and ordering

*For all* entries in the fallback constants, the entry carries an absolute year, month and day, a Telugu title of 1 to 60 characters and an English title of 1 to 60 characters; the list holds between 1 and 200 entries in strictly ascending date order with no duplicate dates; the latest entry date is at least 92 calendar days after the validity start date; at least one entry falls within the first 31 calendar days from the validity start date; each of the three consecutive calendar months beginning at the validity start date contains at least one entry; and the validity end date is at least 92 calendar days after the validity start date and not earlier than the latest entry date.

**Validates: Requirements 15.2, 15.3, 15.4, 15.5**

### Property 29: Fallback rendering filters, orders and limits, and expires silently

*For all* current Panchang_Day values within the validity window, the rendered fallback entries exclude every entry dated earlier than that day, are ordered by ascending date and number at most 5, and every rendered entry corresponds to a declared constant entry; and *for all* current Panchang_Day values after the validity end date, no fallback entry is rendered and no error indication is displayed.

**Validates: Requirements 15.6, 15.7, 15.8**

### Property 30: Translation files declare matching, non-empty panchang keys

*For all* panchang label keys, being the 30 tithi names, the 2 paksha names, the 12 masa names, the Adhika prefix, the Kshaya qualifier and the location purpose message keys, the key is present with a non-empty value in both the Telugu entry and the English entry, every purpose message value is between 20 and 200 characters, and the set of panchang keys in the Telugu entry equals the set in the English entry.

**Validates: Requirements 10.5, 16.2, 16.6**

### Property 31: The label fallback chain never shows a key or a blank

*For all* panchang label keys, when the key is absent or empty in the active-language entry the English value is displayed; when it is absent or empty in both entries the unavailable placeholder is displayed; in neither case is the raw key name or a blank label displayed; and every remaining panchang field continues to be displayed unchanged.

**Validates: Requirements 10.6, 16.7, 16.8**

### Property 32: Language is a display concern only

*For all* instants and coordinate pairs in the generated domains, the tithi index, the paksha, the masa name and the tithi end time to the displayed minute are identical when the active language is Telugu and when it is English, and a language change redisplays every label in the newly active language within 1 second while issuing zero additional engine computations.

**Validates: Requirements 16.4, 16.5**

### Property 33: An unavailable value degrades only its own slot

*For all* panchang result fields that the requirements permit to be absent, being the tithi end instant, the masa name and the kshaya tithi, the card displays an unavailable indicator in that field's slot, displays no locally computed substitute value, and continues to display every field that was produced successfully.

**Validates: Requirements 17.7**

### Property 34: Malformed golden fixtures fail loudly

*For all* golden fixture records with the source citation, the expected tithi index, the expected paksha or the expected masa name removed, the fixture validation fails and reports which record and which missing element caused the failure, and substitutes no default expected value.

**Validates: Requirements 19.13**

## Testing Strategy

Property-based testing applies squarely to this feature: `Panchang_Engine` and its subcomponents are pure functions of an instant and a coordinate pair over an effectively infinite input space, which is the ideal case for universal properties. It does **not** apply to the platform permission declarations, the source-replacement claims, the accuracy comparisons against published data, or the timing bounds, so those are tested by other means. The routing below is complete: every acceptance criterion lands in exactly one lane.

### Lane 1: Property tests with `glados`

`glados` ^1.1.7 is already a `dev_dependency` and the repo already has an established house style for it, which this feature follows exactly:

```dart
// `glados` re-exports the whole of `package:test`, which collides with the
// leak-tracking-aware group/expect/setUp/tearDown/test that flutter_test
// defines — see test/core/widgets/text_scaling_property_test.dart.
import 'package:glados/glados.dart' hide group, expect, setUp, tearDown, test;
```

For engine properties (Properties 1–16, 18, 19, 25–32, 34) `Glados(...).test(...)` is used directly, because none of them needs a `WidgetTester`. For card and permission properties (Properties 17, 20–24, 33) the repo's documented workaround applies: `Glados(...).test()` registers a bare `package:test` test whose body can never obtain a `WidgetTester`, so each of those is a single `testWidgets` that draws its generated cases from the same `glados` generators in a seeded loop — the pattern used by `text_scaling_property_test.dart`, `scrollable_overflow_property_test.dart` and `animation_asset_property_test.dart`.

**Iteration count and domains (Req 18.10).** One shared constant, used by every property test so the count cannot drift:

```dart
// test/core/panchang/panchang_generators.dart
const panchangExplore = ExploreConfig(numRuns: 1000, random: /* seeded */);
```

Generators, matching the domains Requirement 18 criterion 10 specifies:

| Generator | Domain |
|---|---|
| `any.panchangInstant` | UTC instants 1900-01-01T00:00:00Z … 2100-12-31T23:59:59Z, uniform in milliseconds, with the range endpoints and each ΔT piece join explicitly `choose`n |
| `any.panchangDate` | local calendar dates 1900-01-01 … 2100-12-31 |
| `any.panchangCoordinate` | latitude −90 … +90 inclusive, longitude −180 inclusive … +180 exclusive, with ±90, ±66.5, ±60, 0 and ±180 `choose`n as boundary values |
| `any.panchangTimezone` | identifiers drawn from the `timezone` database, biased toward DST-observing zones and India |
| `any.locationOutcome` | the nine outcomes of Property 17 |
| `any.backendCalendarPayload` | event maps with independently present, absent and malformed fields |
| `any.permissionOutcomePair` | granted × denied × permanentlyDenied, with the resume point as a third axis |

Boundary values are `choose`n alongside the continuous generator rather than left to chance, following the existing `any.supportedTextScale` pattern in this repo — `doubleInRange` treats its max as exclusive, so ±90 latitude and the exact segment boundaries of Requirement 2 criterion 9 would otherwise never be generated.

**Reproducibility (Req 18.11).** `glados` shrinks automatically and prints the shrunk counterexample; the seed is fixed (`Random(42)`, `glados`'s own default, matching every existing property test in this repo) so a CI failure reproduces locally without a seed hunt. A dedicated test asserts that a deliberately false property fails with both a shrunk input and a seed in the message.

**Tagging.** Every property test carries the house tag comment:

```dart
// Feature: accurate-panchang-engine, Property 6: For all instants in the
// generated instant domain and all ayanamsa offset values in [0, 360), the
// tithi index computed with that offset equals the index computed with the
// provider's own value for that instant.
```

One property is implemented by exactly one property-based test.

### Lane 2: Reference-data fixtures for the accuracy bounds

Requirements 1.5 and 1.6 compare against the **full** VSOP87 and ELP2000-82B solutions, which are deliberately not in the app — so the expected values cannot be generated at test time and PBT does not apply. The reference-data approach:

1. `tool/panchang/generate_reference_data.dart` is a **tool-only** script that loads the complete series files (`VSOP87D.ear` from IMCCE / VizieR VI/81, and the ELP2000-82B series from IMCCE), both public domain, kept under `tool/panchang/data/` and never added to the Flutter asset bundle.
2. It evaluates the full series at a deterministic sample grid — every 10 days from 1900 through 2100 (≈7,300 points), plus perihelion/aphelion and lunar perigee/apogee dates where truncation error peaks — and writes `test/fixtures/panchang/vsop87_reference.jsonl` and `elp2000_reference.jsonl` as `{"jdTt": …, "lambdaDeg": …}` records.
3. `test/core/panchang/ephemeris_accuracy_test.dart` loads both files and asserts `max |Δλ| ≤ 1.0″` for the Sun and `≤ 10.0″` for the Moon, reporting the worst offender's instant and signed difference on failure.
4. The script is re-runnable and its output is committed, so CI needs no network and the comparison is stable across machines.

A secondary cross-check of about 20 dates against JPL Horizons apparent geocentric longitudes is recorded in the same directory. It is a *cross-check*, not the assertion of record: Horizons is DE440-based, a different and stricter baseline than the requirement's wording, so a disagreement there is a signal to investigate rather than a test failure.

The same mechanism serves Requirement 5 criterion 5: full-solution Amavasya and Solar_Ingress instants go into the reference file and the test asserts the 1-minute bound. A self-check backs it up and needs no external data — evaluating the elongation at the engine's own reported Amavasya instant must land within 0.01° of 0°.

### Lane 3: USNO sunrise comparison (Req 3.3)

USNO's data service is online and CI must run offline, so `test/fixtures/panchang/usno_sunrise.json` holds transcribed records from the USNO Astronomical Applications "Sun and Moon Data for One Day" and "Rise/Set/Transit Times" tables: at least 24 records spanning latitudes from 0° to 60° in both hemispheres, all four solstice and equinox weeks, and a few mid-season dates, each citing the query parameters used. The test asserts `|Δ| ≤ 60 s` for both sunrise and sunset. USNO publishes to the whole minute, so up to 30 s of the budget is their rounding — the engine's own convergence is under 1 s, leaving ample room. Each record carries its retrieval date so a future refresh is auditable.

### Lane 4: Golden fixtures (Req 19)

`test/fixtures/panchang/golden_fixtures.json` — a JSON array, loaded with `dart:io` in a VM test:

```json
[
  {
    "id": "GF-001",
    "source": {
      "publication": "Mulugu Subhathidi Telugu Panchangam",
      "editionYear": 2026,
      "page": "14",
      "retrievedBy": "<initials>",
      "retrievedOn": "2026-01-18"
    },
    "tags": ["pournami", "ordinary-masa"],
    "date": "2026-02-01",
    "location": { "lat": 17.3850, "lon": 78.4867, "tzId": "Asia/Kolkata", "label": "Hyderabad" },
    "expected": {
      "tithiIndex": 15,
      "tithiName": "Pournami",
      "paksha": "shukla",
      "masa": "Magha",
      "isAdhika": false,
      "isKshaya": false,
      "sunriseLocal": "2026-02-01T06:47:00+05:30",
      "tithiEndLocal": "2026-02-01T21:12:00+05:30",
      "sunriseAvailable": true
    }
  }
]
```

**Required coverage**, each tagged so the test can assert the tag exists rather than trusting a reviewer:

| Tag | Content | Req |
|---|---|---|
| `adhika-masa` | a date inside an Adhika masa whose expected masa name *is* the Adhika month | 19.2 |
| `kshaya-tithi`, `vriddhi-tithi` | one date each, carrying the expected index or indices and the published end instants at 1-second resolution | 19.3 |
| `amavasya`, `pournami` | one date each, carrying the expected tithi index and paksha | 19.4 |
| `masa-boundary` | an Amanta boundary date, carrying the expected masa for that date *and* for the preceding date | 19.5 |
| `no-sunrise` | a date and coordinate pair with \|lat\| ≥ 66.5 on which no sunrise occurs, expecting sunrise unavailable | 19.6 |
| `dst-transition` | a date whose resolved zone observes a transition, with sunrise and tithi end each carrying its UTC offset | 19.7 |

At least 20 records in total (Req 19.1).

**How values are sourced.** Transcribed by hand from the cited publication — an authoritative Telugu panchangam (Mulugu, Rasi Phalalu, or similar) or the Rashtriya Panchang published by the Positional Astronomy Centre — into `tool/panchang/fixture_template.json`. The tool script **never computes** an expected value: a fixture generated from the engine would validate the engine against itself and pass no matter how wrong both were. The review checklist on each record is: publication and edition recorded, page or date-entry reference recorded, observer coordinates recorded as published (most Telugu panchangams publish for a named city — that city's coordinates and label go in the record), transcriber initials and transcription date recorded.

**Test behaviour.** The test is a soft-assert accumulator, not fail-fast: every record is evaluated regardless of earlier failures, and the report ends with the evaluated, passed and failed counts (Req 19.12). Tolerances: tithi index and paksha compared for exact equality, masa name compared after trimming leading and trailing whitespace and case folding (Req 19.8); tithi end within 120 s of the published value (Req 19.9); sunrise within 120 s of the published value (Req 19.10). Each mismatch reports the record id, the field name, the expected value, the computed value, and, for time fields, the signed difference in seconds (Req 19.11). A record missing its citation or any of the three required expected values fails with a message naming the record and the element, with no default substituted (Req 19.13, Property 34).

### Lane 5: Audit tests (structural claims)

Under `test/audit/`, following the existing convention in that directory:

| Test | Asserts | Req |
|---|---|---|
| `panchang_purity_test.dart` | no file under `lib/core/panchang/` imports `package:flutter`, `dio`, `http` or `shared_preferences`; coefficient files declare `const` lists and read no asset | 1.7, 1.8, 17.5 |
| `panchang_placeholder_removal_test.dart` | `home_page.dart` contains none of `_getTithi`, `_julianDay`, `_fromJulianDay`, `teluguMonths`, `(now.month + 10) % 12`, `synodicMonth`, `knownNewMoon`, `_SpiritualEvent`, `_TithiInfo`, and no inline festival `DateTime(year, …)` literal | 17.1, 17.2, 17.3, 17.6, 15.7 |
| `panchang_card_purity_test.dart` | `panchang_card.dart` performs no `DateTime` arithmetic, contains no `_t('…','…')` call and no non-ASCII literal | 16.1, 17.4 |
| `panchang_licence_test.dart` | no dependency in `pubspec.lock` is AGPL or LGPL; the recorded licence table matches | 1.9 |
| `panchang_platform_declarations_test.dart` | `Info.plist` has exactly one `NSLocation*` key, 20–200 chars, naming sunrise/sunset/panchang, without "nearby"; `AndroidManifest.xml` declares FINE and COARSE and does not declare `ACCESS_BACKGROUND_LOCATION` | 10.1–10.4 |
| `sacred_days_independence_test.dart` | `sacred_days_service.dart` imports nothing from `lib/core/panchang/`; `sacred_days_fallback.dart` contains no `DateTime.now()` | 14.11, 15.1 |
| `panchang_dependency_pins_test.dart` | `pubspec.yaml` pins `geolocator` to exactly `14.0.2` and carries the rationale comment | — (guards Finding 2) |

### Lane 6: Benchmarks

`test/core/panchang/engine_performance_test.dart` asserts, as medians over a few hundred generated instants with the p99 reported: a solar-plus-lunar longitude pair under 50 ms (Req 1.13), a sunrise/sunset request under 100 ms (Req 3.1), and a full `forInstant` under 50 ms. Thresholds are the requirement values, not the expected values (3–7 ms), so the test is a regression guard rather than a flaky CI tripwire.

### Lane 7: Example, edge-case and widget tests

Example-based unit tests are kept deliberately few, since the properties cover input breadth. They exist for:

- **Published anchor values**: ΔT at known epochs, ayanamsa at 2026.0 (Req 2.2), JD at J2000 and the Unix epoch (Req 1.10), the rashi→masa table (Req 5.2), the Pournami and Amavasya labels (Req 4.9), the Adhika and Kshaya qualifiers (Req 16.3), the −0.833° constant (Req 3.2).
- **Injected-stub failure paths** that real astronomy cannot produce: a non-converging elongation for the unresolved tithi end (Req 4.11) and the unresolved masa (Req 5.9), a failing sunrise calculator for the 06:00 Asia/Kolkata double fallback (Req 11.6), a failing engine for the retain-previous-values path (Req 13.9), a never-completing API mock for the 10-second timeout (Req 14.9), an unknown timezone id (Req 3.7, 6.15, 12.6), and the nutation/aberration magnitude deltas (Req 1.3).
- **Edge-case enumerations** over finite boundary sets rather than sampled: all 12 rashi and 30 tithi segment boundaries at ±1e-4 and ±1e-5 (Req 2.9), a tithi end stubbed to coincide exactly with the opening sunrise (Req 4.4), and every spring-forward and fall-back transition in a chosen set of zones (Req 12.7, 12.8).
- **Widget tests** for the single-state rendering claims: the prompt and settings controls and their matrix (Req 7.3, 7.6, 7.7, 7.9, 8.5, 8.7, 9.2, 9.3), the single-screen layout and the platform branches (Req 8.1, 8.10, 8.13), the persistent polar indication across a 60-second pump (Req 11.3), the timezone-change recomputation inside 2 seconds (Req 12.4), the 5-second post-grant refresh (Req 7.8), and the empty sacred days message (Req 15.9).

### Test file layout

```
test/core/panchang/
  panchang_generators.dart              shared glados generators + ExploreConfig
  julian_day_property_test.dart         Property 2
  angle_range_property_test.dart        Property 1
  determinism_property_test.dart        Property 3
  range_rejection_property_test.dart    Property 4
  delta_t_test.dart                     ΔT joins and published anchors
  ayanamsa_property_test.dart           Properties 5, 6
  ayanamsa_test.dart                    Req 2.2 anchor, Req 2.9 boundaries
  elongation_monotonicity_property_test.dart   Property 8
  sunrise_property_test.dart            Property 9
  sunrise_usno_test.dart                Lane 3
  tithi_naming_property_test.dart       Properties 10, 11, 12
  masa_property_test.dart               Property 13
  engine_totality_property_test.dart    Properties 14, 15
  result_consistency_property_test.dart Properties 7, 16
  ephemeris_accuracy_test.dart          Lane 2
  engine_performance_test.dart          Lane 6
  golden_fixture_test.dart              Lane 4 + Property 34
  engine_failure_path_test.dart         injected stubs
test/core/services/
  location_resolver_property_test.dart  Properties 18, 19
  sacred_days_service_property_test.dart Properties 25, 26, 27
test/core/constants/
  sacred_days_fallback_property_test.dart Property 28
test/features/home/panchang/
  panchang_card_property_test.dart      Properties 17, 29, 33
  panchang_card_test.dart               widget-state examples
  rollover_scheduler_property_test.dart Properties 23, 24
  panchang_labels_property_test.dart    Properties 30, 31, 32
test/features/auth/
  permission_sequence_property_test.dart Property 20
test/features/notifications/
  location_reask_property_test.dart     Properties 21, 22
test/audit/                             Lane 5
```

## Open Questions for Review

1. **State management.** Finding 1 shows the codebase has no blocs or `get_it` registrations despite both being declared in `pubspec.yaml`. This design follows the `ChangeNotifier` singleton pattern that every existing service uses. Confirm that is wanted, or say so now if this feature is meant to start a bloc migration — that changes the controller, the DI bootstrap and several test files.
2. **`geolocator` pin.** `14.0.2` is the highest version that resolves against `package_info_plus ^8.0.0`. The alternative is raising `package_info_plus` to ^10, which touches `version_migration_service.dart`. The pin is recommended; confirm it is acceptable to sit three minor versions behind.
3. **Fallback constants validity window.** The design assumes a 2026 calendar year window. Confirm who supplies the authoritative list of sacred days for that window, since Requirement 15 requires real dates and the const file cannot be generated from the engine.
4. **Golden fixture sourcing.** Requirement 19 criterion 1 requires 20+ records citing a named publication. Confirm which panchangam edition the organisation treats as authoritative, so the fixtures cite the same source the ashram announces from.
