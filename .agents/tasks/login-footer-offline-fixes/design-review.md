# Design Review — login-footer-offline-fixes (fresh review, round 6)

Reviewed cold, without relying on the document's own self-reported history of
five prior review rounds. Every factual claim below was re-derived directly
against the source in this worktree (`main@e9da8be`), the installed package
sources actually resolved by `.dart_tool/package_config.json`/`pubspec.lock`
(`flutter_cache_manager-3.4.1`, `flutter_form_builder-10.3.0+2`,
`flutter_launcher_icons-0.14.4`), and the Flutter SDK, not taken on the
document's word — including re-simulating the iOS icon generator's
`legacyIosIcons`/`createLegacyImageList` tables and recomputing the 25-entries/
21-files arithmetic independently.

**Headline finding: the document is correct.** Essentially every claim I
independently re-checked — the `ApiService._getStoredJwt`/
`_forceLogoutDueToMissingToken` root cause and exact line ranges, `AuthState`'s
startup JWT sanity check, `AuthGuard`/`MeditationJourneyPage`'s gating,
`login_screen.dart`'s current unconditional Google-button rendering,
`AppFormField`'s missing `controller`/`prefixText`/`inputFormatters`/
`onSubmitted`, `AppOtpField`'s standalone (no-`FormBuilder`) usage precedent,
`IconRegistry`/`IconMapping`'s 20-24lp clamp and `nav.meditation`'s
`_temporaryNavPlaceholders` interception, `main_scaffold.dart`'s current
`_buildBottomNav`/`_buildAppBar` structure, the iOS `Info.plist`/
`pubspec.yaml`/`AppIcon.appiconset` byte-for-byte state (19 declared entries,
21 PNGs, RGBA-despite-`.JPG`), the `flutter_launcher_icons` generator's exact
branch logic and the 21-templates/25-JSON-entries/21-unique-filenames
arithmetic, `PersistentCacheService`/`DataCacheService`'s `Map`-only disk
persistence gap and `AudioRepository.fetchAllAudios`'s exact variable names at
lines 95-103, `AudioModel.toJson()` at line 57, `AudioProvider`'s non-singleton
status, `SksCacheManager`/`ImagePreloaderService`/`AudioCacheService`'s public
vs. private APIs, `ConnectivityService`/`OfflineBanner`'s existing behavior,
`VersionMigrationService._clearApiCache`'s key-prefix filter, `main.dart`'s
text-scale clamp, and `CdnImages`'s full constant list (including which
entries are aliases of others and which 5 are known-invalid placeholders) —
checks out exactly as written. The five rounds of prior self-review this
document logs are themselves verifiable against source, not just asserted.

No HIGH or MEDIUM finding survived this pass. The items below are
documentation-quality gaps (stale cross-references, one unused/undefined
type, a couple of narrative/code mismatches) that don't block a correct
implementation, plus one real but non-blocking testability-seam gap.

## Findings

### 1. [NIT] `AssetSyncService.lastStatus`'s return type (`SyncStatus`) is referenced but never defined

**Location**: `design.md`, Item 7, `AssetSyncService` class skeleton:

```dart
Future<SyncStatus> get lastStatus async { ... }  // for debug/inspection, Acceptance Criteria 10/12
```

`SyncStatus` does not appear anywhere else in the document — no field list, no
class definition. It is also never referenced again; the document's own
Testability section for Item 7 verifies Acceptance Criteria 10/12 through a
different, fully-specified mechanism instead (`debugSyncRoundsStarted`/
`debugAssetsSkippedAsCached`, mirroring `ImagePreloaderService`'s existing
`debugPreloadRoundsStarted` precedent). So this getter is both unspecified and
unused elsewhere in the design — it reads as leftover scaffolding from an
earlier draft rather than a load-bearing part of the plan. Doesn't block
implementation (the real AC10/12 verification path is fully specified without
it), but leaves a dangling, half-specified public API in the one new class
this item introduces.

**Fix**: either remove `lastStatus`/`SyncStatus` from the skeleton entirely
(since the two debug counters already cover the verification need), or, if
it's meant to stay, give `SyncStatus` a concrete shape mirroring the
already-specified manifest fields, e.g.:

```dart
class SyncStatus {
  const SyncStatus({
    required this.lastSyncedAt,
    required this.syncedImageCount,
    required this.syncedAudioCount,
  });
  final DateTime? lastSyncedAt;
  final int syncedImageCount;
  final int syncedAudioCount;
}
```

### 2. [NIT] `manifestVersion` is written but never read or compared

The manifest JSON schema includes `"manifestVersion": 1` and the class
skeleton declares `static const int _manifestVersion = 1;` with a comment
explaining when it *should* be bumped ("only when the enumerated URL set's
*shape* changes..."). But the 5-step "On each app start" algorithm never
reads this field back or compares it against the stored value — only
`imageUrlHash` drives the re-check decision. The field is therefore dead
data: written on every manifest rewrite, consulted nowhere. Harmless (no
incorrect behavior results), but it's unclear from the document whether an
implementer should wire up a version-mismatch check (e.g., "manifest schema
changed → treat as missing") or whether the field is aspirational/for a future
use that hasn't arrived yet.

**Fix**: either add a step 0 to the algorithm — "if the stored
`manifestVersion` != `_manifestVersion`, treat the manifest as missing and
run a full re-check" — or drop the field until it has an actual consumer, so
the schema doesn't imply a check that doesn't exist.

### 3. [NIT] Stale changelog entry contradicts the document's own final decision on the iOS icon orphan files

**Location**: `design.md`'s "Responses to design-review.md findings (round
2)", Finding 3, vs. the "Slot verification (Requirement 5.3)" subsection
under Item 5 (itself labeled "revised after design-review round 2, Finding
2" — the round numbering here is confusing on its own, since two different
sections both claim to be "round 2"'s resolution of two different findings).

The retrospective Finding-3 entry states the resolution was "...and deciding
to delete them [the 6 orphaned PNGs] before running the generator...". The
"Slot verification" subsection, however, explicitly reverses this: "the
round-1 'delete the 6 orphans first' step is dropped — it was based on a
wrong model and is unnecessary either way, since `overwriteDefaultIcons`
uses `File(...).writeAsBytes`, which recreates any file that was deleted and
harmlessly overwrites any that wasn't." I confirmed the "Slot verification"
section's reasoning against the installed generator source
(`overwriteDefaultIcons` in `ios.dart`) — it's correct, and deletion is
genuinely a no-op either way since the generator rewrites all 21 filenames
regardless. So the end state is identical whichever an implementer follows,
but a fresh reader hitting the retrospective section first could reasonably
believe a manual deletion step is still required.

**Fix**: update the round-2 retrospective's Finding-3 text to match the final
decision ("no deletion needed; `overwriteDefaultIcons` recreates/overwrites
every file regardless of whether it previously existed") so the two sections
don't disagree.

### 4. [NIT] `_syncImages()`'s explicit cache pre-check duplicates `getSingleFile`'s own internal check

**Location**: `design.md`, Item 7, `_syncImages()` and the "Manifest format"
section's steps 2/3.

The proposed code is:

```dart
final cached = await SksCacheManager().getFileFromCache(url);
if (cached != null) continue; // already on disk — no network call, no download
await SksCacheManager().getSingleFile(url); // downloads + caches, no BuildContext needed
```

I read `getSingleFile`'s actual implementation in the installed
`flutter_cache_manager-3.4.1` (`cache_manager.dart`):

```dart
Future<File> getSingleFile(String url, {String? key, Map<String, String>? headers}) async {
  key ??= url;
  final cacheFile = await getFileFromCache(key);
  if (cacheFile != null && cacheFile.validTill.isAfter(DateTime.now())) {
    return cacheFile.file;
  }
  return (await downloadFile(url, key: key, authHeaders: headers)).file;
}
```

`getSingleFile` already performs the identical `getFileFromCache` check
internally and only downloads when there is no valid cached entry. The
explicit pre-check in `_syncImages()` is therefore redundant — it doesn't
change behavior, it just performs the same disk lookup twice per URL. Not a
bug (no double network calls, no incorrect skip), just unnecessary work, and
the surrounding prose ("the cheap local existence check... decides whether
to actually call `getSingleFile`'s network path") slightly overstates what
the explicit check buys, since `getSingleFile` alone already has this
property.

**Fix**: simplify to `await SksCacheManager().getSingleFile(url);` with no
separate pre-check, and reword the "Manifest format" steps 2/3 prose
accordingly (the "no network call for already-cached assets" property comes
from `getSingleFile` itself, not from `AssetSyncService` checking first).

### 5. [NIT] `_syncAudio()`'s decision logic never reads the `syncedAudioUrls` manifest field it's described as comparing against

**Location**: `design.md`, Item 7, "Manifest format and update-check
strategy", step 4, vs. the `_syncAudio()` code sample.

Step 4's prose: "`syncedAudioUrls` is compared against the current
`AudioProvider.allAudios` URL set; any URL in the current set but not in
`syncedAudioUrls` (or not passing `AudioCacheService().isCached`) is
downloaded." The actual `_syncAudio()` code, however, never reads
`syncedAudioUrls` at all — it decides purely via
`AudioCacheService().isCached(url)` per URL. This is actually the safer of
the two mechanisms (it reflects real on-disk state rather than a
possibly-stale manifest list), so there's no functional problem, but the
prose and the code disagree about what drives the decision, and
`syncedAudioUrls` ends up being a write-only field (recorded for the
manifest/debug record, never read back to decide anything).

**Fix**: reword step 4 to say `syncedAudioUrls` is maintained for
inspection/debugging only, and that the actual skip-or-download decision is
driven solely by `AudioCacheService().isCached()`, matching the code as
written.

### 6. [NIT] The "unit-testable in isolation" claim for Item 1/2 names a seam that doesn't exist on either singleton

**Location**: `design.md`, Item 1 & 2, "Testability".

"Unit-testable in isolation: construct `ApiService` with `ConnectivityService`
forced offline (or `SecureStorageService` returning no token), call any
public method that funnels through `_getIdToken`, assert the return is
`{'success': false, ...}`..." I checked all three classes:
`ApiService`/`ConnectivityService`/`SecureStorageService` are each a bare
`factory X() => _instance` singleton with no constructor parameter, no
`@visibleForTesting` state setter, and no way to inject a fake connectivity
state or a fake token store. "Construct `ApiService` with `ConnectivityService`
forced offline" isn't actually achievable with today's classes as described
— there is no seam to force `ConnectivityService`'s `_isOnline` flag in a unit
test. The `SecureStorageService` half of the "or" is more feasible (its real
public `clearAll()` — already used by `AuthState.logout()` — could empty the
token store before a call), but that still mutates real singleton/platform
secure-storage state rather than an isolated fake, which stretches "in
isolation." The document's own next sentence already defers the *actual*
verification gate to the integration-style Acceptance Criteria 1-5 run on a
real app, so nothing here is relied upon as the sole verification — but the
claim as written overstates what a `flutter test` unit test can actually
exercise today.

**Fix**: either name the concrete seam this would require (e.g., a
`@visibleForTesting` setter on `ConnectivityService._isOnline`, mirroring the
`debugPreloadRoundsStarted` pattern already used elsewhere in this design), or
reword the Testability note to state plainly that the missing-JWT path is
exercisable via `SecureStorageService().clearAll()` and the offline path is
not unit-testable without a new seam — deferring both to the integration-level
Acceptance Criteria, which is what actually gates this fix per the document's
own framing.

## Verified Assumptions

All independently re-derived from source/installed-package code in this
session:

- `ApiService._getStoredJwt()` (`api_service.dart:278-324`) unconditionally
  calls `_forceLogoutDueToMissingToken()` (`:328-341`) when no JWT is found,
  which clears `cached_user_data`/`cached_auth_token` from `SharedPreferences`
  — the sole call site, confirmed via a repo-wide grep.
- `AuthState` (`auth_state.dart`) is the single source of truth
  (`isAuthenticated => _user != null`); its `initialize()` JWT-sanity-check
  discards a cached user only for non-Google users at startup; `logout()` is
  the only other writer of `cached_user_data`/`cached_auth_token`.
- `/meditation/history` routes to `MeditationJourneyPage` (`router.dart:346-
  348`); `MeditationHistoryPage` exists but is unreferenced — confirmed dead
  code.
- `login_screen.dart`'s `build()` renders the "or" divider + Google button
  unconditionally below the phone/OTP `AnimatedSwitcher`, exactly as
  described; `_OtpStep` has exactly the two values (`idle`, `otpSent`) the
  design's gating logic assumes.
- `AppFormField` (`app_form_field.dart`) has no `controller`, `prefixText`,
  `inputFormatters`, or `onSubmitted` parameter; `initialValue` seeds the
  underlying `FormBuilderTextField` only once at `State` creation.
- `AppOtpField` is already used standalone (no `FormBuilder` ancestor) on
  this exact screen today, confirming `AppFormField` can be used the same
  way without a new wrapper.
- `FormBuilderTextField` (`flutter_form_builder-10.3.0+2`,
  `form_builder_text_field.dart:135,136`) natively exposes both
  `onSubmitted` and `inputFormatters` — confirmed in the exact installed
  package version (`.dart_tool/package_config.json` resolves to
  `flutter_form_builder-10.3.0+2`).
- `IconRegistry.resolveIconSize`/`kMinIconSize`/`kMaxIconSize`
  (`icon_registry.dart`) clamp to `[20,24]` unless `IconMapping.sizeException`
  is set; `nav.meditation`'s current mapping sets none; no `IconMapping` in
  the codebase uses `sizeException` yet.
- `icon_registry.dart`'s `_temporaryNavPlaceholders` intercepts all 5
  bottom-nav ids (including `nav.meditation`) before the `phosphorName`
  lookup runs, so today's rendered icon is always `Icons.spa`/
  `Icons.spa_outlined` regardless of the configured library.
- `AppIcon` (`icon_system.dart`) exposes only `id`/`selected`/`size`/
  `semanticLabel` — no per-call color override.
- `DesignTokens`'s light tokens set `selectedIconColor: AppTheme.primary`;
  `defaultRadius = [8, 12, 16]`.
- `main_scaffold.dart`'s current `_buildBottomNav`/`_buildAppBar` match the
  design's quoted structure line-for-line (unrounded bar `Container`, outer
  `colors.background` wrapper, bare `AppIcon` with no badge, `titleFontSize`
  formula with no text-scale compensation); `nav.meditation` is referenced
  exactly once in the whole app (the footer), so giving it a fixed
  `IconSizeException` cannot regress any other call site.
- `ios/Runner/Info.plist` currently has `CFBundleDisplayName="Divine Path"`/
  `CFBundleName="spiritual_app"`; `android:label="SKS"` already correct;
  `pubspec.yaml`'s `flutter_launcher_icons:` block has `ios: false`;
  `assets/images/Guruji_logo.JPG` is actually a 600×600 RGBA PNG;
  `AppIcon.appiconset/Contents.json` declares 19 entries against 21 PNG
  files on disk — all confirmed byte-for-byte (`file`, `python3 -c
  "...json.load..."`).
- Independently re-simulated `flutter_launcher_icons-0.14.4`'s `ios.dart`
  against this project's exact config: with `ios: true` (bare bool, no
  dark/tinted image), `createIcons()` takes the final `else` branch, uses
  `legacyIosIcons` (21 templates), calls `overwriteDefaultIcons` for all 21
  (recreating any deleted file), and `modifyDefaultContentsFile` →
  `createLegacyImageList` unconditionally rewrites `Contents.json` via its
  own hardcoded `imageConfigurations` table, which I hand-counted to **25**
  entries referencing exactly **21** unique filenames (iphone/ipad idioms
  share filenames at `20x20`/`29x29`/`40x40`) — matching the design's
  claimed counts exactly.
- `removeAlphaIOS`/`backgroundColorIOS` (`remove_alpha_ios`/
  `background_color_ios` in YAML) are real, valid `Config` fields in the
  installed package; the alpha-blend-then-strip code path (`ios.dart:118-
  135`) matches the design's description exactly.
- `PersistentCacheService.set` only accepts `Map<String, dynamic>` and calls
  bare `jsonEncode`; `DataCacheService.set` only forwards to disk `if (data
  is Map<String, dynamic>)`; `AudioRepository.fetchAllAudios`
  (`lib/core/repositories/audio_repository.dart:95-103` — exact lines)
  caches a `List<AudioModel>` (not a `Map`) under `CacheKeys.audios`,
  confirming the disk-persistence gap and the `audios.map((a) =>
  a.toJson())` fix are both real and correctly specified; round-trip via
  `AudioModel.fromJson`/`.toJson()` (`audio_model.dart:35,57`) uses
  consistent key names and recovers an equivalent model.
- `AudioProvider` (`audio_provider.dart`) is confirmed not a singleton
  (plain constructor); its `initialize()`/`fetchAllAudios()`/`allAudios`
  API matches what `_syncAudio()` depends on.
- `AudioCacheService` (`audio_cache_service.dart`) exposes `isCached`/
  `downloadAndCache`/`getCachedFilePath` as public, context-free, md5-keyed
  methods under `ApplicationDocumentsDirectory/audio_cache` — matches the
  design's claims; it also already exposes a ready-made `preloadAudios`
  convenience method with equivalent check-then-download logic (not used by
  the new `_syncAudio()`, which reimplements the same loop — functionally
  fine, just not reusing what's already there).
- `SksCacheManager` (`sks_cache_manager.dart`) is a 365-day/500-object
  `CacheManager` singleton; the installed `flutter_cache_manager` version is
  confirmed **3.4.1** via `.dart_tool/package_config.json` (not just
  `pubspec.lock`'s sha256), and its `cache_manager.dart` exposes public,
  context-free `getFileFromCache`/`getSingleFile`/`downloadFile` exactly as
  claimed; `ImagePreloaderService._preloadImage` is confirmed private and
  `BuildContext`-requiring, confirming the round-5 fix away from it was
  necessary and is correctly implemented as written now.
- `ConnectivityService`/`OfflineBanner` (`connectivity_service.dart`,
  `offline_banner.dart`) already provide `isOnline`/`isOffline`/`recheck()`
  and a persistent top banner with retry, already wrapped around
  `widget.child` in `MainScaffold.build()` (`main_scaffold.dart:141`).
- `recordMeditationSession` exists at `api_service.dart:1026` (not
  `createMeditationSession`, the name an earlier draft used); its one call
  site in `meditation_timer_page.dart` already shows a `SnackBar` with the
  server's error message on failure — Requirement 7.4's example is already
  satisfied with no new code, as claimed.
- `VersionMigrationService._clearApiCache`'s key filter matches exactly:
  `key.startsWith('cache_') || key.startsWith('api_') ||
  key.endsWith('_timestamp')` (plus a substring block-list including
  `version`) — the proposed manifest key `asset_sync_manifest_v1` doesn't
  match any of these, confirming it survives an app-update cache purge.
- `main.dart`'s `MediaQuery.textScaler.clamp(minScaleFactor: 0.85,
  maxScaleFactor: 2.0)` and `assets/translations/en.json`'s
  `"app_full_name": "Siva Kundalini Sadhana"` (22 characters, confirmed by
  direct count) match exactly; `SplashScreen._preloadImages()` is called
  without `await` from `_performInitialization()` (fire-and-forget, as
  claimed), and its own body sequentially awaits the two existing preload
  calls before where the new `AssetSyncService` call would be added.
- `CdnImages`'s full constant list was checked field-by-field against the
  design's proposed `syncableImageUrls`: every alias (`chakraSlide1 ==
  chakras`, `guruJourneySlide1 == guruji`, `kalpataruSlide2 ==
  kalpataruSlide1`) is correctly excluded to avoid a duplicate fetch of the
  identical URL, and all 5 TODO-placeholder constants (`blissCenter`,
  `guruPoornima2025`, `mahaSivaratri2025`, `sks8thAnniversary`,
  `vastraDaanam`) are correctly excluded; `AppConstants`'s own image fields
  are themselves just aliases of `CdnImages` constants, so enumerating only
  `CdnImages` has no completeness gap against Requirement 7.1's "CdnImages/
  AppConstants" wording.

## Unverified/Wrong Assumptions

None found that affect correctness. The imprecisions located (Findings
1-6 above) are documentation/specification gaps — an undefined debug-only
type, a dead manifest field, a stale retrospective paragraph, one redundant
cache pre-check, one narrative/code mismatch about what drives a skip
decision, and one overstated unit-testability claim — not incorrect
technical claims about the actual source or package behavior.

## Verdict

Zero HIGH or MEDIUM findings → **APPROVED**. Six NIT-level documentation gaps
are listed above for cleanup; none block implementation.
