# Requirements — Login/Session, Footer, Header, iOS Identity, Offline-First Caching

Scope: `spiritual_app` (Flutter, Android + iOS), worktree `login-footer-offline-fixes`,
baseline `main@e9da8be`. Written after reading the actual current source (router,
auth/session stack, login screen, main scaffold, icon system, iOS Info.plist/app-icon
set, and every existing cache/preload service) — not from the stale prior-review notes
quoted in the task brief. Where this document's findings disagree with those notes,
the disagreement is called out explicitly under "Ambiguities & Decisions" and under
each item, with the actual current code as evidence.

## Summary

Seven work items, two of which (My Journey false-login, single persistent session)
share one root cause already located in `ApiService`. The rest are two UI redesigns
(login screen, bottom footer/nav), one iOS-only identity/icon fix, one header-text
clipping fix, and one new offline-first asset cache that must extend four pieces of
caching infrastructure that already exist rather than add a fifth, competing one.

## Cross-cutting finding: root cause of Items 1 and 2

`AuthState` (`lib/features/auth/auth_state.dart`) is already the single source of
truth for "logged in" — `isAuthenticated => _user != null`, persisted to
`SharedPreferences` (`cached_user_data`), read once at startup by `AuthState.initialize()`
and trusted by `SplashScreen`, `AuthGuard`, `LoginGate`, `MeditationJourneyPage`,
`MeditationHistoryPage` (dead code — no route points at it; `MeditationJourneyPage`
replaced it) and `MeditationSessionsPage`. All three meditation pages already read
`AuthState().isAuthenticated` and carry a comment explaining they were migrated off
`FirebaseAuth.instance.currentUser` for exactly the phone-login-has-no-Firebase-session
reason the task brief describes. **That specific fix already shipped in baseline** —
the task brief's "prior investigation" is confirmed stale on this point.

The live bug is in `ApiService._getStoredJwt()` (`lib/core/services/api_service.dart`,
~line 315): when no JWT is found in `SecureStorageService`, it unconditionally calls
`_forceLogoutDueToMissingToken()`, which deletes `cached_user_data` /
`cached_auth_token` from `SharedPreferences` — **for every caller**, not just phone
users recovering from a reinstall/KeyStore reset. `_getStoredJwt()` is reached from
`_getIdToken()`, which nearly every authenticated `ApiService` method calls
(`verifyToken()` — called by `AuthGuard` on *every* mount of Classes/Reminders/
Profile-edit; `getMeditationStats/Sessions/Leaderboard` — called by the My Journey
page itself; `getProfile`, etc.). A Google-authenticated user who has no JWT pair
yet (only `loginWithGoogle`'s response populates one, and only if the backend
returns one), or *any* user who is simply offline when Firebase's token refresh
fails, hits this path and has their on-disk session silently erased — while
`AuthState._user` (in memory) is untouched, so the bug is invisible until the app is
fully restarted, at which point `AuthState.initialize()` reads the now-empty
`SharedPreferences` key and the user lands back on the login screen, or any gated
screen (including My Journey) shows `LoginGate`/`AuthGuard`'s "please log in" even
though the user never logged out. **This is the actual mechanism behind Item 1's
report and the exact bypass Item 2 asks to re-investigate "fresh."** Fixing item 2's
`ApiService` defect is therefore also the fix for item 1; item 1's acceptance
criteria below are written to prove this end-to-end rather than re-apply the
already-shipped per-page fix.

## Functional Requirements

### Item 1 — My Journey false "please log in" (and its real cause)

1.1 No `ApiService` method may clear `cached_user_data` / `cached_auth_token` (or
    call anything that does) purely because a JWT is absent from secure storage.
    A missing JWT is expected and valid for: a Google-authenticated session that
    never received a JWT pair, and any session (phone or Google) while offline.
1.2 A local session (`AuthState().isAuthenticated == true`) may be cleared by
    exactly one caller: the user's explicit Logout action. No background API call,
    token refresh, or block-status check may clear it as a side effect.
1.3 `AuthGuard`'s existing per-mount `refreshBlockStatus()` call (which triggers
    `verifyToken()` → `_getIdToken()`) must not be able to log the user out as a
    side effect of that network call failing or finding no JWT.
1.4 The My Journey screen (`/meditation/history` → `MeditationJourneyPage`) must
    render its content (not `LoginGate`) for a logged-in user regardless of
    authentication provider (phone/OTP or Google) and regardless of whether that
    screen's own API calls (`getMeditationStats/Sessions/Leaderboard`) succeed,
    fail, or run offline.

### Item 2 — Single, persistent session

2.1 `AuthState` remains the one source of truth app-wide for "is the user logged
    in." No new or existing call site may introduce a second check (e.g. a direct
    `FirebaseAuth.instance.currentUser != null` used as a gate) — grep confirms the
    only remaining direct `currentUser` reads are inside `AuthService`/`ApiService`
    token-retrieval internals, not gates, and must stay that way.
2.2 The session survives app restart, device reboot, and the app being fully
    killed (swiped from recents), until the user explicitly taps Logout.
2.3 `ApiService`'s token layer (`_getIdToken`/`_getStoredJwt`/`_getFreshIdToken`)
    may fail a single API call (returning `{'success': false, ...}`) without ever
    mutating `AuthState`/`SharedPreferences`/`SecureStorageService` session data.
    Session invalidation is only ever triggered explicitly by `AuthState.logout()`.
2.4 The one legitimate "stale session" case — the cached user exists in
    `SharedPreferences` but the JWT is provably gone for a *phone* user because
    secure storage itself was reset (reinstall / KeyStore wipe) — is already
    handled correctly at startup in `AuthState.initialize()`'s "JWT sanity check"
    (it discards the cache only in that specific case, only at startup, only for
    non-Google users). That logic is correct and must be preserved unchanged;
    the bug is the *separate, broader* mid-session trigger in `ApiService`
    described above, which must be removed/narrowed, not this one.

### Item 3 — Login screen redesign (`lib/features/auth/login_screen.dart`)

3.1 Exactly one authentication method is active/visible for input at a time.
    Today both the OTP flow (`_buildPhoneInputStep`/`_buildOtpInputStep`, switched
    by `AnimatedSwitcher`) **and** the Google button + its `or` divider are always
    rendered simultaneously below it — confirmed by reading the `build()` method.
    The redesign must pick a primary method up front and visually hide the other
    once a flow is in progress (e.g. while on the OTP-entry step).
3.2 Must reuse `AppFormField`/`AppOtpField` (already used for the OTP field) and
    `Design_Tokens` for all colors/spacing/radius — no new literal colors.
3.3 All existing behavior must be preserved: resend cooldown, SMS autofill
    (`OtpSmsRetriever`), Google sign-in retry logic, `_handleLoginResult` routing
    to profile-setup/onboarding/home, and the "Skip for now" link.

### Item 4 — Footer / bottom navigation (`lib/core/widgets/main_scaffold.dart`)

4.1 The bottom nav bar (`_buildBottomNav`) gets rounded corners on its top-left
    and top-right only (not bottom-left/bottom-right, which must stay flush/square
    against the screen edge) — currently it is an unrounded `Container`.
4.2 The bar must sit flush with the bottom of the screen with no visible gap,
    respecting the bottom safe-area inset (it already wraps in
    `SafeArea(top: false)` — this must be preserved, not re-implemented).
4.3 The centered meditation nav item (`nav.meditation`) renders inside a circular
    badge filled with a shade of the current theme's primary/accent token (from
    `Design_Tokens`, e.g. a darkened variant of `colors.primary`/`colors.secondary`)
    that is visibly darker than the bar background, so it reads as a raised,
    themed button rather than a bare icon floating above the bar.
4.4 **Correction to the task brief's prior-review note**: the `nav.meditation`
    icon is *not* currently a pre-rendered medallion/ring asset. Tracing
    `icon_registry.dart` shows it resolves to a bare Material-Icons placeholder
    (`Icons.spa`/`Icons.spa_outlined`) today, pending the real `phosphor_flutter`
    `flower-lotus` glyph wired in `app_icon_registry_init.dart`. There is currently
    no existing ring/circle to avoid duplicating — the circular badge described in
    4.3 is new, not a second ring around an existing one. (If, during
    implementation, the real glyph turns out to ship its own ring, the badge must
    not double it — re-verify at that point.)
4.5 No functionality regresses: tap targets, semantics labels/`sortKey` ordering,
    double-back-to-exit, and the mini audio player positioned above the nav bar
    must keep working exactly as today.

### Item 5 — iOS identity (iOS only)

5.1 `ios/Runner/Info.plist`: `CFBundleDisplayName` must change from `"Divine Path"`
    to `"SKS"`; `CFBundleName` must change from `"spiritual_app"` to `"SKS"`.
    (Android's `android:label` is already `"SKS"` — confirmed in
    `android/app/src/main/AndroidManifest.xml`; no Android change needed here.)
5.2 `pubspec.yaml`'s `flutter_launcher_icons` config currently has `ios: false`
    with `image_path: "assets/images/Guruji_logo.JPG"` (same source Android's
    adaptive icon already uses). Must flip to `ios: true` and run the generator so
    iOS gets an icon visually identical in source image to Android's.
5.3 Every required slot in `ios/Runner/Assets.xcassets/AppIcon.appiconset/` must
    be populated with a non-distorted, correctly-sized PNG after generation —
    verified by counting files against `Contents.json`'s declared sizes (today's
    set already has one entry per declared size/scale/idiom; the generator output
    must preserve that 1:1 coverage, not add gaps).

### Item 6 — Header title visibility (`lib/core/widgets/main_scaffold.dart`, `_buildAppBar`)

6.1 The title `context.tr('app_full_name')` → "Siva Kundalini Sadhana" (confirmed
    in `assets/translations/en.json`) must never be visually truncated to the
    point of being unreadable, at any supported device width (≥ 320pt) and at any
    text scale factor the app allows — `main.dart` clamps `MediaQuery.textScaler`
    to **0.85×–2.0×**, so 2.0× is an in-scope, reachable state, not a hypothetical.
6.2 On non-home tabs the leading back button sets `titleSpacing: 0`, pushing the
    title directly against it, while two 44×44 action icons (notifications,
    profile) sit on the trailing side — at narrow widths + large text scale this
    squeezes the title into a sliver before it ellipsizes. The fix must guarantee
    the title keeps a legible minimum width (or gracefully shortens/wraps)
    regardless of which side-elements are present.
6.3 No existing header functionality may regress: back-button-to-home navigation,
    the full-screen slide pages' (`kalpataru`, `kundalini-science`, `guru-journey`,
    `chakras`, `meditation/timer`) exemption from this `AppBar` entirely, the
    notification unread badge, and the profile tap target.

### Item 7 — Offline-first asset caching (largest item)

**Existing infrastructure to extend, not duplicate** (confirmed by reading each file):
- `SksCacheManager` (`flutter_cache_manager`, 365-day stale period, 500-object disk
  cache) — already backs every `AppImage.network`/`CachedNetworkImageProvider` call;
  this is the on-disk image store and must stay the single image cache.
- `ImagePreloaderService` — already eagerly warms a "critical" image list and an
  "all images" list through `SksCacheManager`, plus a separate
  `preloadMeditationSounds()` that caches 2 small fixed audio files
  (start/end chimes) directly to `ApplicationDocumentsDirectory/meditation_sounds`.
- `AudioCacheService` — already a content-addressed (MD5-of-URL) on-disk cache for
  arbitrary remote audio URLs under `ApplicationDocumentsDirectory/audio_cache`,
  already wired into `EnhancedAudioPlayerService` (lazy cache-on-play, preload-next,
  preload-first-N-of-playlist).
- `DataCacheService` / `PersistentCacheService` — already a two-layer (memory +
  `SharedPreferences`) stale-while-revalidate cache for API JSON responses (events,
  reminders, classes, quotes, etc.), already offline-tolerant.

None of the above currently (a) runs a bulk "download everything" pass on first
launch, or (b) tracks a manifest/version/hash to know when to re-fetch — they rely
on the fact that this app's CDN URLs (Cloudflare Images / R2) are immutable per
asset (a changed image gets a new URL, never an overwritten old one), so "same URL
→ already cached → never re-fetch" has been sufficient so far.

7.1 A new orchestration layer must enumerate the full set of known remote asset
    URLs (images from `CdnImages`/`AppConstants`, meditation/song audio URLs from
    the audio API) and, on first launch, drive them through the **existing**
    `ImagePreloaderService`/`SksCacheManager` (images) and `AudioCacheService`
    (audio) download paths — it must not open a second HTTP client or a second
    on-disk cache directory for content either of those already own.
7.2 The orchestration layer owns a manifest (versioned list of asset
    URLs + a version/hash token) persisted locally. On every launch after the
    first, it compares the persisted manifest against the current one; assets
    already present (per `AudioCacheService.isCached`/`SksCacheManager`'s own
    hit-check) are not re-requested, and only genuinely new/changed entries are
    fetched. "Manifest changed" is the only trigger for new network fetches of
    assets that are already cached locally.
7.3 Already-downloaded meditation/song audio must be playable with no network
    connection (verified via `EnhancedAudioPlayerService`/`AudioCacheService`'s
    existing `getCachedFilePath`).
7.4 Any API-dependent interaction attempted while offline (login, posting a
    meditation session, fetching the leaderboard, etc.) must fail with a clear,
    user-facing message rather than hang or crash — `ConnectivityService` and
    `OfflineBanner` already exist for this; reuse them rather than add a parallel
    offline-detection mechanism.
7.5 The manifest/sync job must permanently exclude the five placeholder CDN
    constants in `lib/core/constants/cdn_images.dart` that are dead, known-invalid
    URLs — `blissCenter`, `guruPoornima2025`, `mahaSivaratri2025`,
    `sks8thAnniversary`, `vastraDaanam` (each literally commented
    `// TODO: Add actual ID` and pointing at a non-UUID placeholder path like
    `bliss-center-id`, confirmed unreferenced anywhere else in `lib/`). The sync
    must never retry these, and ideally the orchestration's URL enumeration should
    source from the same constants list so newly added real URLs are picked up
    automatically without a second hand-maintained list falling out of sync.
7.6 First-launch bulk download must not block the splash screen's navigation
    decision (`SplashScreen._performInitialization`) or the time-to-interactive —
    it runs in the background exactly like today's `_preloadImages()` /
    `AssetCacheService.scheduleWarmup()` already do.

## Non-Functional Requirements

- NFR-1 (Performance): app cold-start-to-home time must not regress; bulk asset
  sync is background work, never on the critical startup path (ties to 7.6).
- NFR-2 (Reliability): no network failure anywhere in the token/session layer may
  ever mutate persisted session state (ties to 2.3) — this is the most important
  non-functional constraint in this set, since its violation is the root cause
  being fixed.
- NFR-3 (Accessibility): header title fix (Item 6) must hold at text scale up to
  the app's existing 2.0× clamp, not just default scale.
- NFR-4 (Consistency): all new/changed UI must source color/spacing/radius from
  `Design_Tokens` (`lib/core/theme/design_tokens.dart`'s `radius: [8, 12, 16]`
  scale and the existing color roles) — no new hardcoded hex literals.
- NFR-5 (No regression): `flutter analyze` and `flutter test` must show no new
  failures beyond the one pre-existing, known, unrelated analyzer error in
  `lib/test_audio_infrastructure.dart` (per task brief — do not fix it).

## Acceptance Criteria

1. Log in via phone/OTP, force-close the app (swipe from recents), relaunch →
   lands on Home, not Login. Repeat for Google sign-in.
2. Log in, navigate to Profile → My Journey, confirm stats/history render (not
   `LoginGate`). Then navigate through at least 3 other screens that make
   authenticated API calls (Classes, Reminders, Profile edit), return to My
   Journey, confirm it still renders content — proving no background call
   silently logged the user out.
3. With a debugger/log check: confirm `_forceLogoutDueToMissingToken` (or its
   replacement) is never invoked for a session that has `authProvider == 'google'`
   or for any session while `ConnectivityService().isOnline == false`.
4. Put the device in airplane mode after a successful login, force-close, relaunch
   → still on Home with cached user, not Login (proves 2.2/2.3 under the specific
   offline condition the bypass used to mishandle).
5. Explicit Logout, force-close, relaunch → lands on Login (proves Logout is still
   the only path that clears the session — no accidental "can never log out" bug
   introduced while fixing the above).
6. On the login screen: tapping "Send OTP" hides the Google button/divider while
   the OTP-entry step is active; tapping back from OTP-entry restores the original
   single-primary-method view. Neither state ever shows both an active OTP input
   and the Google button at once.
7. Visual check (both platforms, light + dark theme): bottom nav bar has rounded
   top-left/top-right corners only, sits flush with the bottom edge with no gap
   above the home-indicator/gesture-nav area, and the meditation icon sits inside
   a circular badge visibly darker than the bar's background.
8. iOS build: Settings/Home-screen app name reads "SKS"; app icon matches
   Android's launcher icon (same source artwork, no stretching/cropping
   difference beyond platform corner-radius masking); every slot in
   `AppIcon.appiconset` has a generated file.
9. On the main app bar, at default text scale and at 2.0× text scale, on a
   360×640 logical-pixel viewport (smallest commonly supported Android width),
   "Siva Kundalini Sadhana" remains legible (readable prefix + ellipsis, not
   clipped behind/under the notification or profile icon) on every non-slide tab.
10. Fresh install, first launch online: after reaching Home, confirm (via cache
    inspection or a debug log) that the known critical images and at least one
    meditation/song audio file have been downloaded to local storage with a
    manifest entry recorded.
11. Relaunch the same app with airplane mode on: previously-cached meditation/song
    audio plays; a CDN image already downloaded on the first launch renders from
    cache; an API-only action (e.g. posting a meditation session) shows a clear
    offline error instead of hanging.
12. Second online relaunch with no manifest change: no re-download of
    already-cached assets occurs (verified via network log / debug counter).
13. `flutter analyze` and `flutter test` run clean except the one pre-existing
    `lib/test_audio_infrastructure.dart` failure.
14. Grep confirms no functionality/code was deleted: `FirebaseAuth`,
    `AuthState`, `SecureStorageService`, `AudioCacheService`, `ImagePreloaderService`,
    `DataCacheService` call sites all still present and still called from the same
    features as before, net additions only around the defect fix and new
    orchestration layer.

## Out of Scope

- Rewriting `ApiService`'s general retry/interceptor logic beyond removing the
  session-clearing side effect (Item 2) — its Dio interceptor, retry-on-timeout
  logic, and refresh-token flow are otherwise unchanged.
- Replacing `SksCacheManager`/`AudioCacheService`/`DataCacheService` with a new
  cache technology — Item 7 is additive orchestration on top of them.
- Backend/API changes (e.g. adding a real manifest endpoint) are out of scope
  unless a client-only manifest (locally enumerated URL list + version constant)
  proves insufficient during design; if a server endpoint turns out to be
  required, that is a design-time escalation, not assumed here.
- Replacing the currently-TODO placeholder CDN constants (`blissCenter`,
  `guruPoornima2025`, etc.) with real asset IDs — out of scope; only excluding
  them from the sync retry loop is in scope.
- Any change to the already-correct Android app label/package id.
- Migrating `GuruJourneyPage`/`KalpataruPage`/`ChakraLandingPage`/
  `KundaliniSciencePage`/`SplashScreen`'s documented fixed-palette exceptions to
  `Design_Tokens` — explicitly out of scope per their own in-code checkpoints.
- Deleting dead code found during investigation (e.g. `MeditationHistoryPage`,
  now unreferenced by any route) — flagged here for awareness, not removed,
  since the task constraints prohibit removing code/functionality unless
  explicitly requested.

## Ambiguities & Decisions

A1. **Prior-review claim "3 pages check FirebaseAuth directly"** — found false for
    the current baseline; those 3 pages already use `AuthState`. Decision: treat
    Item 1 as already partially fixed, and focus verification on the real,
    still-live defect in `ApiService` (see cross-cutting finding above) rather
    than re-doing a fix that already shipped.

A2. **Prior-review claim "meditation nav icon is a pre-rendered medallion with its
    own ring"** — found false for the current baseline; it currently resolves to a
    bare Material-Icons placeholder. Decision: Item 4's circular badge is a new
    decoration, built fresh, with no existing ring to avoid duplicating — but flag
    for a quick re-check at implementation time in case the real `phosphor_flutter`
    glyph (still pending wiring) ships with an intrinsic ring, since that lookup
    wasn't itself in scope to change here.

A3. **"Single login" / "never allow logout except explicit"** — could be read as
    forbidding *any* server-side session expiry too. Decision: scope this to the
    client: the client must never self-initiate a logout outside the explicit
    Logout action. If the backend itself ever rejects a token as truly invalid
    (not just "missing locally"), that is a distinct, already-separately-handled
    case (`_refreshJwtToken` failure path) and not addressed by this change unless
    it's found to *also* trigger a forced client-side wipe — re-verify during
    design/implementation.

A4. **Manifest format for Item 7** — the task says "manifest/version/hash check"
    without specifying mechanism. Decision: a locally-computed manifest (hash or
    simple incrementing version embedded in app code/config, keyed by the existing
    `CdnImages`/audio-URL lists) is sufficient given this app's immutable-URL CDN
    convention; no backend manifest endpoint is assumed necessary (see Out of
    Scope A4/last bullet) — the design phase should confirm this is viable before
    building against it.

A5. **"Download all assets on first launch"** literally — downloading every CDN
    image and every meditation/song audio file (including large guided-meditation
    tracks) before the user reaches Home would hurt first-launch time badly on slow
    connections. Decision: interpret "first launch downloads everything" as
    "first launch *schedules* a background download of everything, visible to the
    user as progressively-available offline content," not as a blocking pre-Home
    step — consistent with NFR-1 and the existing non-blocking preload pattern
    already in `SplashScreen`/`AssetCacheService`. Flag for user confirmation if a
    literal blocking-splash-screen bulk download was actually intended.

A6. **Login redesign's "primary method"** — the task says "e.g. primary Continue
    with Google, divider, phone entry below" as an example, not a mandate.
    Decision: keep phone/OTP as the primary flow at the top (matches current
    layout order and `AppOtpField`'s existing wiring) with Google as the
    alternative below the divider, only changing the *visibility* behavior
    (3.1) — not which method is visually primary — since the task's own wording
    says "e.g." Flag for user confirmation if Google must actually be promoted
    above phone.
