# Panchangam / Spiritual Calendar — Data Source Audit

Read-only investigation. No source file was edited, no build was run, no database was contacted.
Repo: `/Users/srinath/SKS Techlabs/SKS-mobile-V2` (branch at audit time: see `git status`). System date at audit time: **Tue 8 Dec 2026**.

---

## 1. ANSWER TO Q1 — Where does the app get its panchangam data?

**Verdict: (d) HYBRID — and the split is not what you would expect.**

The "Spiritual Calendar" card on the home page is assembled from **three** sources that are merged into one list:

| Part of the card | Source | DB-driven? |
|---|---|---|
| Today's **Tithi**, **Paksha**, **Masam** tiles | Computed on-device in Dart from a hardcoded lunar epoch | **No** |
| **Pournami / Amavasya / Masa Shivaratri / Ekadashi** entries | Computed on-device in Dart | **No** |
| Festivals, Gurudev events, anything admin-entered | HTTP `GET /api/spiritual-calendar` | **Yes** |
| Fallback festival list (5 entries) | Hardcoded Dart `DateTime(year, m, d)` literals, used **only** when the API returns zero events | No |

### Traced call chain

1. **UI entry** — `lib/features/home/home_page.dart:430`
   ```dart
   _buildSpiritualCalendar(), // Telugu Spiritual Calendar
   ```
2. **Card builder** — `lib/features/home/home_page.dart:1027-1029`
   ```dart
   Widget _buildSpiritualCalendar() {
     final now = DateTime.now();
     final events = _getSpiritualEvents(now);
   ```
3. **Network load, fired from `initState`** — `lib/features/home/home_page.dart:132` → `:353-367`
   ```dart
   Future<void> _loadCalendarEvents() async {
     final lang = _isTelugu ? 'te' : 'en';
     final response =
         await _apiService.getSpiritualCalendarEvents(lang: lang, days: 60);
     if (response['success'] == true && mounted) {
       setState(() {
         _backendCalendarEvents =
             List<Map<String, dynamic>>.from(response['events'] ?? []);
   ```
4. **API method** — `lib/core/services/api_service.dart:889-913`
   ```dart
   final cacheKey = 'spiritual_calendar_${lang}_$days';
   final cached = DataCacheService().get<Map<String, dynamic>>(cacheKey);
   if (cached != null) return cached;
   if (ConnectivityService().isOffline) {
     return {'success': false, 'events': []};
   }
   final response = await _client.get(
     '/api/spiritual-calendar',
     queryParameters: {'lang': lang, 'days': days},
   );
   ...
   DataCacheService().set(cacheKey, data, ttl: const Duration(hours: 6));
   ```
   Base URL comes from `API_BASE_URL` in the `.env.*.json` files — `https://app.sivakundalini.org` (`.env.local.json`, `.env.prod.json`).
5. **Merge point** — `lib/features/home/home_page.dart:1655-1669`
   ```dart
   // ── Backend / admin-managed events (festivals, Gurudev birthday etc.) ────
   for (final e in _backendCalendarEvents) {
     final dateStr = e['date']?.toString() ?? '';
     if (dateStr.isEmpty) continue;
     final date = DateTime.parse(dateStr);
     events.add(_SpiritualEvent(
       date: date,
       emoji: e['emoji']?.toString() ?? '🕉️',
       titleTe: e['title']?.toString() ?? '',
       color: _parseColor(e['colorHex']?.toString()),
       type: e['type']?.toString() ?? 'festival',
     ));
   ```
6. **On-device lunar generation (independent of the API)** — `lib/features/home/home_page.dart:1590-1653`, using
   ```dart
   const double synodicMonth = 29.53058867;
   const double knownNewMoon = 2459215.5;   // comment says "Jan 13 2021 new moon (JD)"
   ```
7. **Hardcoded fallback festivals** — `lib/features/home/home_page.dart:1672-1705`, guarded by `if (_backendCalendarEvents.isEmpty)`.

**Which source wins at runtime:** neither — they are *additive*. The lunar generator at step 6 runs unconditionally, on every build, regardless of what the API returned. The API events are appended on top. The hardcoded fallback is the only part that is suppressed when the API returns data.

**The backend API source code is NOT in this workspace.** The only occurrences of `spiritual-calendar` / `spiritual_calendar_events` anywhere in the repo are in `lib/core/services/api_service.dart` and the two copies of that file under `.worktrees/`. There is no `.csproj`, no `server.js`, no `package.json` server, no `Controllers/` or `routes/` directory. So the DB-column → JSON-key mapping could not be read; it is inferred from what Dart consumes (see §4 and §8).

---

## 2. ANSWER TO Q2 — Is correcting the SQL alone sufficient?

**Verdict: NO. Frontend changes are required, and they are not cosmetic.**

Three independent reasons, in order of severity:

### 2a. Four of your six `event_type` values are *also* generated on-device, so corrected rows will DUPLICATE, not replace

The Dart code generates its own Pournami, Amavasya, Masa Shivaratri and Ekadashi entries (`home_page.dart:1590-1653`) and then appends the API's events to the same list (`:1655-1669`). Your script inserts rows typed `'lunar'`, `'masa_sivaratri'`, `'ekadashi'`, `'pradosham'` — these collide head-on with the client's own generator. Nothing in `_getSpiritualEvents` de-duplicates: there is no key check, no `type` filter, no "skip computed if backend supplied one". The upcoming-events list would show two Ekadashi rows, two Amavasya rows, etc., on slightly different dates.

The *only* reason this is not visible today is bug 2b.

### 2b. The on-device lunar generator is currently DEAD CODE because `_fromJulianDay` is broken — and relying on the DB to fix it is exactly what you cannot do without a frontend change

`_fromJulianDay` (`home_page.dart:1722-1740`) is a mangled Meeus JD→calendar conversion with the **`+ 1524` term missing**:

```dart
final z = jd.floor() + 1;
final a = ((z - 1867216.25) / 36524.25).floor();
final b = z + a - (a ~/ 4) + 1;        // Meeus requires B = A + 1524
```

Porting that arithmetic exactly reproduces a **~1524-day (≈4.17-year) backward shift**:

```
fromjd(2459215.5)            -> 2016-10-30   (should be 2021-01-01)
fromjd(_julianDay(2026,12,8))-> 2022-10-07   (should be 2026-12-08)
```

Consequently the lunar loops, which iterate only `i = -2..14` (lunar) and `i = 0..24` (Ekadashi) from the 2021 epoch, produce dates in **2016–2018**:

```
lunar loop year coverage:    [2016, 2017]
ekadashi loop year coverage: [2016, 2017, 2018]
```

Both are then filtered by `if (fmDate.year == year || fmDate.year == year + 1)` (`:1606`, `:1616`, `:1625`) and `if (d.year == year)` (`:1642`) with `year = now.year = 2026`. **Nothing matches.** So right now the app renders **zero** computed lunar events — the upcoming list is fed entirely by the API, which is why the duplication in 2a has not been noticed.

This is a trap, not a reprieve. The moment anyone fixes `_fromJulianDay` or widens the loop bounds, every DB lunar/ekadashi/shivaratri row you are about to insert becomes a duplicate. The clean resolution — delete the on-device generator and let the DB own these days — **is a frontend change**.

### 2c. The Tithi / Paksha / Masam tiles ignore the DB entirely and are wrong

- `_getTithi` (`home_page.dart:1493-1572`) uses `knownNewMoon = 2459215.5`. That JD is **2021-01-01 00:00 UT**, not the 13 Jan 2021 new moon the comment claims (the real one is ≈ JD 2459227.7). The epoch is **~12.2 days off**, i.e. the displayed tithi is wrong by roughly 12 tithis — about 41% of a lunar month. `_julianDay` (`:1574-1589`) compounds this: it returns a noon-based JDN (`_julianDay(2021,1,13) = 2459228.0`, where true JD at 00:00 UT is 2459227.5), so another half-day of error is folded in.
- `Masam` is a pure month offset: `final teluguMonthIdx = (now.month + 10) % 12;` (`home_page.dart:1068`) with the comment "Approximate Telugu month (offset ~2 months from Gregorian)". No adhika-masa handling, no tithi awareness.
- Neither tile reads anything from `_backendCalendarEvents`.

So even with a flawless `spiritual_calendar_events` table, the panchang card's headline numbers stay wrong. Fixing them requires frontend work — which is precisely what the `accurate-panchang-engine` spec exists to do (§7).

---

## 3. REQUIRED FRONTEND CHANGES

Ordered by priority. All are in the Flutter app; none can be achieved from SQL.

1. **Remove the on-device lunar/ekadashi event generation, or make it yield to backend rows.**
   File: `lib/features/home/home_page.dart`, `_getSpiritualEvents()` lines 1590-1653.
   Why: without this, corrected `'lunar'` / `'masa_sivaratri'` / `'ekadashi'` / `'pradosham'` rows duplicate client-computed entries (§2a). Today the duplication is masked only by the `_fromJulianDay` bug (§2b).

2. **Fix or delete `_fromJulianDay`.**
   File: `lib/features/home/home_page.dart:1722-1740`. Missing `+ 1524`.
   Why: it is silently producing 2016-era dates. Leave it and item 1's decision is untested; fix it without item 1 and you get duplicates.

3. **Fix the `knownNewMoon` epoch and `_julianDay`, or replace the tithi/paksha/masam tiles with real calculations.**
   Files: `lib/features/home/home_page.dart:1497`, `:1574-1589`, `:1068`.
   Why: §2c. The DB cannot supply these — there is no tithi/paksha/masam column in `spiritual_calendar_events` and no Dart code reads one.

4. **Correct the hardcoded fallback festival dates, or delete the fallback.**
   File: `lib/features/home/home_page.dart:1672-1705`.
   Current literals, all relative to `now.year`: Makar Sankranti `DateTime(year, 1, 14)`, Ugadi `DateTime(year, 3, 30)`, Gurudev's Birthday `DateTime(year, 7, 22)`, Vinayaka Chavithi `DateTime(year, 8, 26)`, Diwali `DateTime(year, 10, 20)`.
   Why: these are fixed Gregorian dates applied to *every* year. Ugadi 2027 is not 30 Mar, Diwali 2027 is not 20 Oct. They render whenever the API returns zero events (offline first launch, API outage, or `days: 60` returning nothing). Also note the typo in the English label: `"Gurujdev's Birthday"` (`:1689`).

5. **Add de-duplication or widen the display window if you want the DB's full year to be visible.**
   File: `lib/features/home/home_page.dart:1031-1036`.
   ```dart
   final upcomingEvents = events
       .where((e) => e.date.isAfter(now) &&
                     e.date.isBefore(now.add(const Duration(days: 30))))
   ```
   The API is asked for `days: 60` (`:357`) but the UI only renders a **30-day** window. Half of what you fetch is discarded, and the Dec 2026 → Dec 2027 table will surface one month at a time. That is probably fine, but it means you cannot verify the 2027 rows from the app UI without waiting.

6. **(If you want the fetch to be configurable.)** The endpoint path, `lang`, and `days: 60` are hardcoded at `lib/core/services/api_service.dart:904-906` and `lib/features/home/home_page.dart:357`.

### Not required

- No cache-version/invalidation change is needed for the data to arrive (see §6).
- No new translation keys are needed; titles come from the DB (see §5 note on `title`).

---

## 4. SCHEMA CONTRACT — script columns vs what the client consumes

The client reads a **flat, camelCase, language-resolved** JSON shape. Your table is **snake_case with paired `_en`/`_te` columns**. Something server-side must transform, and that transformer is not in this workspace.

Client-consumed keys, all from `lib/features/home/home_page.dart:1659-1667`:

| JSON key the client reads | Dart usage | Nullable in Dart? | Likely source column | Status |
|---|---|---|---|---|
| `date` | `DateTime.parse(e['date'].toString())` | Row **skipped** if empty/missing; `DateTime.parse` throws on a bad format but is caught by the bare `catch (_) {}` at `:1668` | `event_date` | ⚠️ name mismatch — API must alias `event_date AS date` |
| `title` | `titleTe: e['title']?.toString() ?? ''` | Yes → empty string, renders a blank row | `title_te` **or** `title_en`, selected by the `lang` query param | ⚠️ API must pick one column per `lang`; the client has **no** `title_en`/`title_te` handling |
| `emoji` | `e['emoji']?.toString() ?? '🕉️'` | Yes → `🕉️` | `emoji` | ✓ name matches |
| `colorHex` | `_parseColor(e['colorHex']?.toString())` | Yes → `AppTheme.primary` | `color_hex` | ⚠️ name mismatch — API must alias |
| `type` | `type: e['type']?.toString() ?? 'festival'` | Yes → `'festival'` | `event_type` | ⚠️ name mismatch; **and the value is never read** (§5) |
| *(none)* | — | — | `description_en`, `description_te` | ❌ **Never consumed by the client.** `_buildEventRow` renders emoji, title and date only (`:1359-1456`). |
| *(none)* | — | — | `is_reminder`, `reminder_days`, `repeat_yearly` | ❌ **Never consumed.** Grepping `lib/` for `repeat_yearly`/`repeatYearly`/`reminder_days`/`reminderDays` returns nothing related to the calendar. |
| *(none)* | — | — | `is_active` (referenced by your verification queries but never INSERTed) | ❌ Not referenced in Dart at all; if the API filters on it, a column with no default and no INSERT value is a backend-side risk you must check |

**Good news on robustness:** every field except `date` is null-tolerant with a sensible default, and the whole per-row mapping is wrapped in `try { ... } catch (_) {}` (`:1657`, `:1668`). So a NULL column or an extra column will not crash the app — a bad row is silently dropped. There are no non-nullable `fromJson` assertions anywhere, because **there is no model class**: backend events live as raw `List<Map<String, dynamic>>` (`home_page.dart:97`) until they are converted to the private `_SpiritualEvent` (`:3054-3067`).

**Two notes specific to your script:**
- **Missing `N` prefix.** You already identified this. It bites the frontend twice over: `title` would render as `?????` in the list, and `emoji` would become `?` inside the coloured circle at `:1404`. Note also that `_buildEventRow` treats an `emoji` value starting with `http` as an image URL (`:1372-1393`), so that column can hold either an emoji or a CDN URL.
- **`color_hex` and `emoji` are genuinely used from the DB, not overridden client-side.** `_parseColor` (`:1712-1720`) accepts `#RRGGBB` or `RRGGBB` and falls back to `AppTheme.primary` on a parse failure. So those two columns are real, not dead weight — unlike `event_type`, `description_*`, `is_reminder`, `reminder_days` and `repeat_yearly`, which are.

---

## 5. EVENT_TYPE MAPPING

**The Dart code recognises NO `event_type` value. There is no switch, no map, no `if` on it anywhere.**

`type` is stored on the model (`home_page.dart:3058`, `:3066`) and assigned from the API row (`:1666`), but grepping `lib/features/home/home_page.dart` for `.type` / `type ==` finds **zero reads**. `_buildEventRow` (`:1359-1456`) branches only on `event.emoji.startsWith('http')` and on `daysLeft <= 3`. Icon and colour come from `emoji` and `color` (i.e. from `colorHex`), never from `type`.

| `event_type` in your script | Handled by Dart? | Also generated on-device? |
|---|---|---|
| `lunar` | No (ignored) | **Yes** — Pournami `:1609-1615`, Amavasya `:1627-1633`, both tagged `type: 'lunar'` |
| `masa_sivaratri` | No (ignored) | **Yes** — `:1618-1624`, but tagged `type: 'shivaratri'` (different string) |
| `ekadashi` | No (ignored) | **Yes** — `:1644-1651`, tagged `type: 'ekadashi'` |
| `pradosham` | No (ignored) | No |
| `festival` | No (ignored) — also the default when `type` is absent (`:1666`) | Yes, in the hardcoded fallback `:1674-1702` |
| `guruji` | No (ignored) | Fallback uses `type: 'gurudev'` (`:1691`) — again a different string |

Strings the on-device code emits that your script never inserts: `shivaratri`, `gurudev`. Strings your script inserts that the on-device code never emits: `masa_sivaratri`, `pradosham`, `guruji`.

**Practical implication:** since nothing reads `type`, no DB value can break the UI, and you do not need to align the vocabularies today. But the three-way inconsistency (`masa_sivaratri` / `shivaratri`, `guruji` / `gurudev`) means `type` cannot be used for de-duplication (required change #1) or for section grouping until it is normalised. Pick one vocabulary now, while you are rewriting the seed data.

**Titles are NOT translated client-side.** Grepping `assets/translations/en.json` and `te.json` for `panchang|tithi|ekadashi|pradosham|sivaratri|amavasya|purnima|pournami` returns a single unrelated hit (`en.json:361`, a `guru_journey_para5` prose paragraph). There are no `ekadashi`/`pournami`/`ugadi` translation keys. The card's static chrome is translated inline with the `_t('తెలుగు', 'English')` helper, and event names come straight from the DB's `title`. So your `title_en` / `title_te` columns genuinely drive the display — this is the one part of the contract that works as you'd hope.

---

## 6. CACHING AND STALENESS — would corrected SQL actually reach a device?

**Yes, within 6 hours of app foregrounding, with no app update and no cache-version bump needed.**

- `getSpiritualCalendarEvents` reads **memory only**: `DataCacheService().get<Map<String, dynamic>>(cacheKey)` (`api_service.dart:891-893`). `DataCacheService.get` is the synchronous L1 accessor (`data_cache_service.dart:31-39`) and returns `null` once the entry is past `expiresAt`.
- The write sets a **6-hour** memory TTL: `DataCacheService().set(cacheKey, data, ttl: const Duration(hours: 6))` (`api_service.dart:908`).
- L1 is a plain in-memory `Map` (`data_cache_service.dart:25`) and is **lost on every app restart**.
- `DataCacheService.set` *does* also write to SharedPreferences with a fixed 24-hour disk TTL (`data_cache_service.dart:84-93`, `_diskTtl = Duration(hours: 24)` at `:24`), **but `getSpiritualCalendarEvents` never calls `getWithDiskFallback`**, so that disk copy is written and never read. It is dead storage for this key.
- Worst-case staleness is therefore **6 hours** (a session kept in the foreground), or **until the next cold start**, whichever comes first.
- There is **no** sqflite / Hive / Drift store for calendar events. `sqflite_common_ffi` appears only as a `dev_dependency` for `flutter_cache_manager` in widget tests (`pubspec.yaml`, dev_dependencies block). No persistent calendar table exists.
- `VersionMigrationService._clearApiCache` only removes SharedPreferences keys starting `cache_`/`api_` or ending `_timestamp` (`version_migration_service.dart:149-167`), whereas `PersistentCacheService` prefixes with `pcache_v1_` / `pcache_meta_v1_` (`persistent_cache_service.dart:21-22`). So the disk copy survives an app upgrade — harmless here, since it is never read, but worth knowing if anyone later switches this endpoint to `getWithDiskFallback` (which the panchang spec proposes, see §7).

**One staleness gap that IS a frontend bug:** offline returns `{'success': false, 'events': []}` unconditionally (`api_service.dart:895-897`), so an offline user gets the **hardcoded fallback festivals with their wrong dates** (`home_page.dart:1672`) rather than their last-good API data. That is required change #4's motivation.

**Also note:** `_loadCalendarEvents` is called once, from `initState` (`home_page.dart:132`). There is no pull-to-refresh and no app-resume refetch for this endpoint, so within one long-lived session the 6-hour TTL is the only refresh trigger.

---

## 7. STATUS OF THE `accurate-panchang-engine` SPEC

**Not started. 0 of 122 task checkboxes are ticked.**

```
$ grep -oE "^\s*- \[[ x]\]" .kiro/specs/accurate-panchang-engine/tasks.md | sort | uniq -c
  99   - [ ]        (sub-tasks)
  23 - [ ]          (top-level tasks)
```
Zero `- [x]`. And the directory the spec creates does not exist:
```
$ ls lib/core/panchang
ls: lib/core/panchang: No such file or directory
```

### Does it conflict with, or supersede, the DB-driven approach?

**It supersedes the on-device computation and KEEPS the DB as the source of festivals.** This is the key point for your decision — the spec and your SQL work are complementary, not competing.

- It explicitly deletes the broken placeholder code. `tasks.md:580-582`, Task 22.1: wire `PanchangCard` into `home_page.dart` and delete `_buildSpiritualCalendar()` (1027-1358), `_buildEventRow()` (1359-1456), `_getTithi()` and `_TithiInfo`, `_julianDay()`, `_getSpiritualEvents()` "including both lunar loops and the inline static festival list" (1590-1721), `_fromJulianDay()` (1722-1740), the `teluguMonths` list and the `(now.month + 10) % 12` expression, `_SpiritualEvent`, `_backendCalendarEvents`, `_loadCalendarEvents()`, and the `synodicMonth` / `knownNewMoon` constants.
- `tasks.md:85` confirms the engine's own conversions "replace `_julianDay` and `_fromJulianDay` in `home_page.dart`, which truncate to whole hours and to a date-only value respectively."
- It **retains** `/api/spiritual-calendar`. `design.md:220` describes a `Sacred_Days_Service` at `lib/core/services/sacred_days_service.dart` whose job is "Backend events with 10-s timeout, offline cache, const fallback, filter + sort + limit", depending on `ApiService`. `design.md:930` states plainly that `getSpiritualCalendarEvents({lang, days})` "already does what Requirement 14 criterion 1 needs" and proposes only two surgical changes: a 10-second total timeout and an offline disk read with a 6-hour age test (including the `diskTtl` parameter addition to `DataCacheService.set` that §6 shows is currently missing).
- It locks in the **same JSON contract** the client uses today. `requirements.md:270`: the service "SHALL read the `date`, `emoji`, `title`, `colorHex`, and `type` fields of each backend event, treating `date` and `title` as required fields and `emoji`, `colorHex`, and `type` as optional fields." So your API's output shape does not need to change for the spec, and vice versa.
- It replaces the hardcoded festival literals with a const fallback table — and that table is **explicitly blocked on data you must supply**. `tasks.md:11`: "Sacred days fallback data (Task 20.3): **blocked on user-supplied data.** Structure and tests are built; real dates must come from the organisation's calendar." Same for the golden fixtures (`tasks.md:12`). `design.md:760-761` shows the placeholder validity window `sacredDaysValidityStart = (2026,1,1)` / `End = (2026,12,31)`.

**Decision guidance:** your corrected Dec 2026 → Dec 2027 Panchangam is exactly the "user-supplied data" the spec is blocked on. Getting the dates right in SQL is therefore useful work either way. But it does not deliver a correct panchang card on its own, because the tithi/paksha/masam tiles and the duplicate lunar entries live in Dart, and only this spec removes them.

---

## 8. OPEN QUESTIONS

Things I could not verify from this workspace, and what would be needed:

1. **The backend's DB→JSON mapping.** The API source is not in this repo (verified: only `lib/core/services/api_service.dart` and its two `.worktrees/` copies mention `spiritual-calendar`; no `.csproj`, `server.js`, `app.js`, `package.json` server, `Controllers/` or `routes/` anywhere outside `build/`). I cannot confirm that the endpoint aliases `event_date AS date`, `color_hex AS colorHex`, `event_type AS type`, or that it selects `title_te` vs `title_en` from the `lang` parameter. **Need:** the repo or deployed source for `https://app.sivakundalini.org/api/spiritual-calendar`. Until then, treat the §4 "likely source column" entries as inference from the client side.
2. **Whether the API filters on `is_active`.** Your verification queries reference it but the INSERT never supplies it. If the API has `WHERE is_active = 1` and the column has no DEFAULT (or defaults to 0), **every corrected row would be invisible to the app** and the user would see the hardcoded fallback instead. This is the single highest-risk unknown. **Need:** the table DDL and the endpoint's SELECT.
3. **Whether `days` is honoured server-side.** The client sends `days: 60`. If the API ignores it and returns the full table, the client's own 30-day window (`home_page.dart:1032-1036`) still protects the UI, so this is low-risk — but unverified.
4. **Whether `repeat_yearly` is expanded server-side.** Nothing in Dart expands recurrences. If the API does not either, your one `repeat_yearly = 1` row only ever appears on its literal `event_date`. **Need:** the endpoint's SELECT.
5. **Collation / Unicode storage.** I did not connect to SQL Server. Whether the `title_te` / `emoji` columns are `NVARCHAR` and whether the existing rows already contain `?` placeholders is unverified. **Need:** read access to `sivoham_dev`, or the output of `SELECT TOP 5 title_te, emoji FROM spiritual_calendar_events`.
6. **Live API response shape.** I did not issue a network request. A single `curl 'https://app.sivakundalini.org/api/spiritual-calendar?lang=te&days=60'` would settle open questions 1-4 at once and is the cheapest next step.

---

## Recommendation (nothing implemented)

1. **Before writing any SQL:** `curl` the endpoint and read the response. That answers whether `is_active` gates your rows and confirms the key names. One command, highest information gain.
2. **Fix the SQL as planned** — correct dates, `N'...'` prefixes on every Telugu/emoji literal, and supply `is_active` explicitly in the INSERT column list. Normalise `event_type` to one vocabulary while you are in there (`shivaratri` not `masa_sivaratri`, and pick one of `guruji`/`gurudev`), since the de-duplication work in step 3 will key off it.
3. **Then do the frontend work**, which is unavoidable. Either the minimal patch (required changes #1-#4 in §3: delete the lunar generator, fix or remove `_fromJulianDay`, fix the tithi epoch, correct the fallback dates) or the full `accurate-panchang-engine` spec, which does all four properly and is already designed against the API contract you have. The minimal patch touches one file; the spec is 122 tasks. Given that the spec is blocked precisely on the Panchangam data you are producing, finishing the SQL first and then running the spec is the coherent sequence.
4. **Do not expect SQL-only to fix the visible panchang.** The Tithi, Paksha and Masam tiles — the most prominent part of the card — are computed on-device from a 12-day-wrong epoch and read nothing from your table.
