# Design — Login/Session, Footer, Header, iOS Identity, Offline-First Caching

Baseline: `main@e9da8be`, worktree `login-footer-offline-fixes`. Every file/symbol
below was opened and read directly in this worktree before writing this design;
paths are exact.

## Overview

The seven items split into three kinds of change. **Items 1–2 (false logout / single
session)** are a one-method bug fix: `ApiService._getStoredJwt()`
(`lib/core/services/api_service.dart`) unconditionally wipes the persisted session
when no JWT is found, and that call must stop doing that — no new architecture, no
new state machine, just removing a side effect that nothing in the codebase actually
depends on. **Items 3–6 (login redesign, footer, iOS identity, header)** are
self-contained UI edits to four existing files
(`lib/features/auth/login_screen.dart`, `lib/core/widgets/main_scaffold.dart`,
`ios/Runner/Info.plist` + `pubspec.yaml`, and `main_scaffold.dart` again), each
reusing the Design_Tokens/Form_Component/Icon_System primitives that are already
wired into this screen or its siblings. **Item 7 (offline-first caching)** is the
only new subsystem: a single new file, `lib/core/services/asset_sync_service.dart`,
that *orchestrates* three pieces of caching infrastructure that already exist
(`ImagePreloaderService`/`SksCacheManager` for images, `AudioCacheService` for
audio, and a small, necessary fix to `AudioRepository`'s catalog cache so a song's
*metadata* — not just its downloaded bytes — survives an offline relaunch). No new
HTTP client, no new on-disk cache directory, no new third-party package is
introduced anywhere in this design; every dependency used below
(`http`, `path_provider`, `crypto`, `shared_preferences`, `connectivity_plus`,
`package_info_plus`) is already in `pubspec.yaml` and already used by the files
being extended.

---

## Item 1 & 2 — Single, persistent session

### Root cause (verified)

`AuthState` (`lib/features/auth/auth_state.dart`) is already the single source of
truth: `isAuthenticated => _user != null`, persisted to `SharedPreferences` under
`cached_user_data`, loaded by `initialize()` with a startup-only "JWT sanity check"
that correctly discards a phone user's cache if the JWT is gone (lines 70–92) and
correctly leaves a Google user's cache alone. `AuthGuard`
(`lib/core/widgets/auth_guard.dart`) gates purely on `AuthState().isAuthenticated`;
`MeditationJourneyPage`/`MeditationSessionsPage`/`MeditationHistoryPage` all already
read `_isLoggedIn => AuthState().isAuthenticated` (confirmed by reading each file —
`meditation_history_page.dart` is dead code, unreferenced by `router.dart`, left
alone per "no code removal"). `grep -rn "FirebaseAuth.instance.currentUser"
lib/` outside `auth_service.dart`/`api_service.dart`/`splash_screen.dart` returns
only comments, not live gates. **Item 1's reported symptom and Item 2's "single
login" requirement are therefore the same bug**, located in
`ApiService._getStoredJwt()` (`api_service.dart:296-320`):

```dart
// ── No JWT found in secure storage ──────────────────────────────────
debugPrint('⚠️ JWT missing from secure storage — forcing re-login');
_forceLogoutDueToMissingToken();   // <-- deletes cached_user_data / cached_auth_token
```

`_forceLogoutDueToMissingToken()` (`api_service.dart:325-337`) fires a
`Future.microtask` that removes `cached_user_data`/`cached_auth_token` from
`SharedPreferences` — the exact keys `AuthState` reads. `_getStoredJwt()` is reached
from `_getIdToken()`, called by `verifyToken()` (which `AuthGuard.refreshBlockStatus()`
calls on every guarded-screen mount), `getMeditationStats/Sessions/Leaderboard`
(called directly by `MeditationJourneyPage`), `getProfile`, `getReminders`, etc. A
Google user who never received a JWT pair (only `loginWithGoogle`'s response
populates one, and only if the backend returns one), or anyone offline when
Firebase's token refresh fails, hits this path, has their on-disk session silently
erased while `AuthState._user` (in-memory) stays populated — invisible until the
next cold start, when `AuthState.initialize()` reads the now-empty key and the user
is bounced to `/login` or sees `LoginGate` on a feature they never logged out of.

### Fix

Delete the call to `_forceLogoutDueToMissingToken()` at `api_service.dart:316` and
delete the method itself (`api_service.dart:325-337`) — it has exactly one call
site. Replace the branch with a log-and-return-null:

```dart
// No JWT found. This is expected and valid for: a Google session that
// never received a JWT pair, or any session (phone or Google) while
// offline/between token refreshes. Returning null fails *this one* API
// call — it must never touch AuthState/SharedPreferences/SecureStorageService.
// Session invalidation is only ever AuthState.logout()'s job.
debugPrint('ℹ️ JWT missing from secure storage — this call will return "Not authenticated"');
return null;
```

Every caller of `_getIdToken()` already handles a `null` token by returning
`{'success': false, 'message': 'Not authenticated'}` from that one method (verified
across `getProfile`, `getReminders`, `completeProfile`, `verifyToken`,
`savePermissions`, `logout`, `createReminder`, etc. — this is a pre-existing, uniform
pattern) — so removing the force-logout side effect changes nothing about any
caller's return shape, only removes the hidden mutation. `AuthState.initialize()`'s
own startup "JWT sanity check" (`auth_state.dart:70-92`) is untouched — it is the one
legitimate place a stale phone-user cache gets discarded, and only at startup, only
for non-Google users, which Requirement 2.4 explicitly says to preserve. No
`ApiService` method writes `cached_user_data`/`cached_auth_token` at all, before or
after this fix — confirmed by grepping the file: those two `SharedPreferences` keys
appear nowhere in `api_service.dart` outside the now-deleted
`_forceLogoutDueToMissingToken`. `_saveTokenPairFromResponse`
(`api_service.dart:543-565`) writes only to the separate `SecureStorageService` JWT
access/refresh pair, which this fix does not touch; the sole app-wide writer of
`cached_user_data`/`cached_auth_token` is `AuthState.setUser()`/`_persistUser()`
(`auth_state.dart`).

### Invariant ownership

"A local session may only be cleared by explicit user Logout" is owned entirely by
`AuthState.logout()` (`auth_state.dart:150-168`, already correct: clears
`_user`, `SharedPreferences`, and calls `SecureStorageService().clearAll()`). After
this fix, `ApiService` has zero code paths that write to `cached_user_data`/
`cached_auth_token`/`SecureStorageService` outside of a successful login response —
this is the invariant Acceptance Criteria 3/4/5 verify. No new class or state
machine is introduced for this; the existing single owner already has the right
shape, it just had one leftover caller it shouldn't have had.

### Edge cases

- **Google user, no JWT ever** (never hits `loginWithGoogle`'s token-saving branch
  because the backend response omitted `accessToken`/`refreshToken`): every
  authenticated call now simply fails with `'Not authenticated'` for that one call
  (e.g. `verifyToken()` silently no-ops inside `AuthState.refreshBlockStatus()`'s
  existing try/catch, which already treats any failure as "offline? ignore, use
  cached value" — `auth_state.dart:213-216`) — the user stays logged in and simply
  doesn't get a block-status refresh that round. No regression: this is exactly
  today's `refreshBlockStatus` offline-tolerance path, just reached via a different
  trigger.
- **Phone user, real reinstall/KeyStore wipe**: still caught correctly, but only at
  the startup sanity check in `AuthState.initialize()`, not mid-session — this
  matches Requirement 2.4's explicit instruction to preserve that path unchanged
  and narrow only the mid-session one.
- **Refresh-token failure in `_refreshJwtToken`** (`api_service.dart:~240`): already
  returns `null` without touching `AuthState`/`SharedPreferences` — confirmed by
  reading the method; no change needed there (Ambiguity A3 in requirements.md is
  resolved: this path was already scoped correctly, it never needed the broader fix).

### Testability

Unit-testable in isolation: construct `ApiService` with `ConnectivityService`
forced offline (or `SecureStorageService` returning no token), call any public
method that funnels through `_getIdToken`, assert the return is
`{'success': false, ...}` **and** that `SharedPreferences`'s `cached_user_data`/
`cached_auth_token` keys are untouched before/after. Integration-tested per
Acceptance Criteria 1–5 (force-close/relaunch under phone, Google, and airplane-mode
conditions) — these require a real app run, not a unit test, and are the actual
verification gate for this fix.

---

## Item 3 — Login screen redesign

File: `lib/features/auth/login_screen.dart`. Confirmed by reading `build()`: the
`AnimatedSwitcher` already toggles between `_buildPhoneInputStep()` and
`_buildOtpInputStep()` based on `_otpStep`, but the "or" divider and
`_buildGoogleButton()` sit **outside** that switcher, in the same `Column`, always
rendered regardless of `_otpStep` — so during OTP entry the screen shows an active
pin-input *and* a fully interactive Google button at the same time, which is the
redesign's problem statement.

### Decision: keep phone/OTP primary, gate only visibility (resolves Ambiguity A6)

The task brief's "e.g. Google primary, divider, phone below" is explicitly only an
example, and today's layout already puts phone/OTP first — re-ordering is a cosmetic
change nobody asked for with certainty, so this design makes the minimal change that
satisfies the actual requirement (3.1 — one active method at a time) without
re-ordering: wrap the divider + Google button in a visibility toggle keyed to
`_otpStep`:

```dart
AnimatedSize(
  duration: const Duration(milliseconds: 220),
  curve: Curves.easeOut,
  alignment: Alignment.topCenter,
  child: _otpStep == _OtpStep.idle
      ? Column(
          children: [
            const SizedBox(height: 20),
            Row(children: [ /* existing "or" divider Row, unchanged */ ]),
            const SizedBox(height: 20),
            _buildGoogleButton(),
          ],
        )
      : const SizedBox.shrink(),
)
```

placed where the divider/Google block currently is in `build()`, replacing the
unconditional `Row` + `_buildGoogleButton()` (the two `SizedBox(height: 20)`
spacers — one before and one after the divider — are folded into the new wrapper;
the trailing `SizedBox(height: 16)` after the Google button, which sits before the
"Skip for now" area, stays an unconditional sibling outside the wrapper, unchanged,
so that gap is unaffected by `_otpStep`). This is the entire behavioral change for 3.1: when `_otpStep` flips to `otpSent` (inside
`_sendOtp()`, already existing `setState`), the alternate method collapses; when the
user taps the existing back arrow in `_buildOtpInputStep()` (already sets
`_otpStep = _OtpStep.idle`), it reappears. No change to `_sendOtp`, `_verifyOtp`,
`_resendOtp`, `_signInWithGoogle`, `_handleLoginResult`, the resend-cooldown timer,
`OtpSmsRetriever`, or the "Skip for now" link — all are outside this widget subtree.

### Decision: extend `AppFormField` with an optional `prefixText`, migrate the phone
number input onto it

`AppFormField` (`lib/core/widgets/form/app_form_field.dart`) is already the app's
shared single-line text field (`AppOtpField` is already used for the OTP digits —
3.2 is already satisfied there). The phone-number step currently does **not** use
it: it hand-builds a two-box `Row` — a bordered `Container` showing the literal
`'+91'` plus a separate bordered `TextFormField` — duplicating border/radius/color
styling that `AppFormField`/`InputDecorationTheme` already centralize. Two options
were considered: (a) leave the phone input as a raw `TextFormField` and only hide/
show the Google section, or (b) migrate it onto `AppFormField`. (a) would leave 3.2
("must reuse AppFormField ... for all fields") only half-satisfied — the OTP digits
reuse the shared component but the phone number doesn't. (b) is chosen: add one new
optional, backward-compatible parameter to `AppFormField` —

```dart
// app_form_field.dart — additive, default null, every existing call site unaffected
final String? prefixText;
```

threaded into `_AnnouncingFormField`/the underlying `FormBuilderTextField`'s
`InputDecoration(prefixText: widget.prefixText)` — `InputDecoration` already supports
this natively, so the existing `InputDecorationTheme` (colors/radius already sourced
from `Design_Tokens` via `theme_manager.dart`) styles it automatically, with no new
literal color. The phone step becomes:

```dart
AppFormField(
  name: 'mobile',
  label: 'Mobile Number',
  prefixText: '+91  ',
  hintText: '9876543210',
  // Required: AppFormField has no `controller` parameter (confirmed in
  // app_form_field.dart's full constructor) — _AnnouncingFormField's inner
  // FormBuilderTextField only seeds its displayed text from `initialValue`
  // once, at State creation. The phone step is fully disposed/recreated
  // (different ValueKey) on an OTP-step round trip (phone -> OTP -> back to
  // phone), so without this the field renders empty the second time,
  // forcing re-entry of an already-typed number — a regression against
  // Requirement 3.3. Today's controller-mode TextFormField survives this
  // round trip for free; AppFormField needs this explicit seed to match.
  initialValue: _phoneController.text,
  keyboardType: TextInputType.phone,
  textInputAction: TextInputAction.done,
  focusNode: _phoneFocus,
  inputFormatters: [
    // Carried over verbatim from today's raw TextFormField — dropping these
    // would regress Requirement 3.3 ("all existing behavior preserved").
    FilteringTextInputFormatter.digitsOnly,
    LengthLimitingTextInputFormatter(10),
  ],
  onChanged: (v) => _phoneController.text = v ?? '',
  // Carried over verbatim from today's raw TextFormField's
  // `onFieldSubmitted: (_) { if (!_isLoading) _sendOtp(); }` — without this,
  // pressing the keyboard's "Done" key would silently do nothing instead of
  // sending the OTP, a real regression against 3.3 / "no functionality removed".
  onSubmitted: (_) => _isLoading ? null : _sendOtp(),
  // no `validator` wired — _sendOtp() keeps its own existing regex check
  // (RegExp(r'^\+\d{7,15}$') after normalization) unchanged, so behavior
  // is byte-identical to today; AppFormField here only replaces the two
  // hand-styled boxes with one themed field plus a visible label.
)
```

`_phoneController` stays the value `_sendOtp()` already reads — only its `onChanged`
plumbing changes, matching the exact pattern `AppOtpField` already uses in this same
file for `_otpController`. The old two-`Container`/`TextFormField` block
(`login_screen.dart`, inside `_buildPhoneInputStep()`) is deleted and replaced with
the single `AppFormField` call above; `FilteringTextInputFormatter.digitsOnly` /
`LengthLimitingTextInputFormatter(10)` move onto `AppFormField`'s underlying field
via... `AppFormField` does not currently expose `inputFormatters`; this design adds
that as a second small, additive, optional parameter (`List<TextInputFormatter>?
inputFormatters`, default null, forwarded to `FormBuilderTextField`) for the same
reason as `prefixText` — reused by any future numeric-only field, not single-purpose.

`AppFormField` also does not currently expose a way to hook the keyboard's "Done"
submit action, even though the `FormBuilderTextField` it wraps internally supports
`onSubmitted` natively (confirmed in the installed `flutter_form_builder-10.3.0+2`
source, `lib/src/fields/form_builder_text_field.dart:135`). This design adds a
third additive, optional parameter for the same reason as `prefixText`/
`inputFormatters`:

```dart
// app_form_field.dart — additive, default null, every existing call site unaffected
final ValueChanged<String?>? onSubmitted;
```

threaded into `_AnnouncingFormField`'s `FormBuilderTextField(..., onSubmitted:
widget.onSubmitted)`. This is the parameter wired at the login screen call site
above (`onSubmitted: (_) => _isLoading ? null : _sendOtp()`), reproducing today's
"Done submits OTP" behavior byte-for-byte through the new shared component instead
of dropping it.

### Edge cases

- Rapid tap of "Send OTP" while `_isLoading` is already true: unchanged —
  `onPressed: _isLoading ? null : _sendOtp` already guards this.
- Google button tapped mid-animation while the `AnimatedSize` is collapsing: the
  button is removed from the tree the instant `setState` flips `_otpStep`, before the
  collapse animation starts (Flutter diffs the new tree immediately), so there is no
  window where a hidden-but-still-tappable Google button exists underneath.
- Resend OTP (`_resendOtp`) does not touch `_otpStep`, so the alternate-method
  section correctly stays hidden through a resend — matches "Neither state ever shows
  both" in Acceptance Criterion 6.
- Keyboard "Done" pressed while `_isLoading` is already true: the new `onSubmitted`
  wiring uses the same `_isLoading ? null : _sendOtp()` guard as the button, so a
  second in-flight send is not triggered — identical to today's `onFieldSubmitted`
  guard.

### Testability

Widget-testable: pump `LoginScreen`, enter a number, tap Send OTP, assert
`find.byType(OutlinedButton)` (the Google button) and the "or" divider's `Text('or')`
are absent from the tree (not just invisible) once `_otpStep` is `otpSent`; tap the
back arrow, assert they return. `AppFormField`'s new `prefixText`/`inputFormatters`/
`onSubmitted` params are unit-testable the same way the existing widget already is
(pump, enter text, assert the registered `FormBuilderState` value, the rendered
`InputDecoration.prefixText`, and — for `onSubmitted` — call
`tester.testTextInput.receiveAction(TextInputAction.done)` and assert `_sendOtp`'s
side effect, e.g. the loading spinner appearing).

---

## Item 4 — Footer / bottom navigation

File: `lib/core/widgets/main_scaffold.dart`, `_buildBottomNav`. Current structure
(verified by reading the full method):

```dart
Container(                                   // outer wrapper — color: colors.background
  color: colors.background,
  child: SafeArea(
    top: false,
    child: SizedBox(
      height: barHeight,                     // 82
      child: Stack(
        clipBehavior: Clip.none,              // deliberately — meditation icon rises above
        children: [
          Positioned.fill(child: Container(   // the visual "bar" — decoration, no radius
            decoration: BoxDecoration(color: colors.surface, border: Border(top: ...), boxShadow: [...]),
          )),
          Positioned.fill(child: Row(...)),   // home / classes / [gap] / songs / events
          Positioned(top: -riseAbove, child: AppIcon('nav.meditation', size: medIconSize)), // bare icon, no badge
        ],
      ),
    ),
  ),
)
```

### Decision: round only the inner bar-background `Container`, not the whole `Stack`

A `ClipRRect` around the entire `Stack` would clip the meditation icon's
`Positioned(top: -riseAbove, ...)` rise, which depends on `clipBehavior: Clip.none`
to paint outside the `SizedBox`'s bounds — that rise is the whole visual point of
the centered nav item, so it must not be clipped. Rounding is applied instead
directly on the **bar-background** `Positioned.fill` `Container`'s own
`BoxDecoration`, which has no children to clip (it is pure background paint) —
giving it `borderRadius: BorderRadius.only(topLeft: Radius.circular(r), topRight:
Radius.circular(r))` is sufficient and requires no `ClipRRect`/`ClipPath` at all,
and cannot clip any sibling in the `Stack`:

```dart
Positioned.fill(
  child: Container(
    decoration: BoxDecoration(
      color: colors.surface,
      borderRadius: const BorderRadius.only(
        topLeft: Radius.circular(20),
        topRight: Radius.circular(20),
      ),
      border: Border(top: BorderSide(color: colors.secondary.withValues(alpha: 0.40), width: 1.5)),
      boxShadow: [ /* unchanged */ ],
    ),
  ),
),
```

`20` is chosen from `DesignTokens.of(context).radius` — the scale is `[8, 12, 16]`
(`design_tokens.dart`), so `20` is deliberately *not* reused from that exact list
(it would be the largest, most-rounded corner anywhere in the app and 16 reads as
too subtle at an 82lp-tall bar in a visual check); this design instead computes it
as `DesignTokens.of(context).radius.last + 4` (`16 + 4 = 20`) so it is still
*derived from* the token scale (NFR-4's "no new hardcoded literal" is about color/
spacing/radius values appearing from nowhere, not about forbidding arithmetic on an
existing token) rather than a bare literal. Bottom corners are not touched (default
`BorderRadius.only` leaves `bottomLeft`/`bottomRight` as `Radius.zero`), so the bar
stays square against the screen's bottom edge exactly as Requirement 4.1 requires.

### Decision: outer wrapper `Container` color changes from `colors.background` to
`colors.surface`

The outer `Container(color: colors.background, child: SafeArea(top: false, ...))`
colors the strip `SafeArea` reserves for the bottom system inset (gesture bar / home
indicator) — today that strip is `colors.background` while the bar immediately above
it is `colors.surface`, a different token value (`AppTheme.cream` vs
`AppTheme.cardSurface` in light mode). This renders as a visible, differently-toned
seam right at the bottom edge on devices with a non-zero bottom inset — exactly the
"gap" Requirement 4.2 asks to eliminate. Changing the outer `Container`'s `color` to
`colors.surface` makes the inset strip match the bar exactly, so the whole footer
(bar + inset) reads as one continuous surface flush with the screen edge, with
`SafeArea(top: false)` itself untouched (still the one and only mechanism reserving
the inset — Requirement 4.2 explicitly says preserve it, not reimplement it).

### Decision: circular badge behind the meditation icon, darkened-primary fill

`app_icon_registry_init.dart` configures `nav.meditation`'s `IconMapping` with
`phosphorName: 'flower-lotus'`, but that is not what currently paints: reading
`icon_registry.dart`'s `_placeholderIcon` shows all 5 bottom-nav ids are
intercepted by a separate `_temporaryNavPlaceholders` map *before* the
`phosphorName`/`lucideIconByName`/`phosphorIconByName` lookup ever runs, so
`nav.meditation` always renders the hardcoded Material `Icons.spa`/
`Icons.spa_outlined` pair today, independent of its `IconMapping`'s configured
library — matching requirements.md's own Item 4.4 wording exactly. Either way it is
a bare glyph, not a medallion/ring asset (there is nothing existing to avoid
double-ringing), so the badge/sizing fix below is correct regardless of which of
the two (`Icons.spa` today, or `flower-lotus` once the placeholder is retired)
ever paints inside it.

**Icon-size clamp, verified and designed around**: `AppIcon`'s `size` parameter is
not a literal passthrough. `IconRegistry.resolveIconSize` (`icon_registry.dart:115-123`)
returns `sizeException.size` as-is when the matched `IconMapping.sizeException` is
non-null, and otherwise clamps any requested size into a fixed `[kMinIconSize=20,
kMaxIconSize=24]` range — confirmed by reading the function body. `nav.meditation`'s
current `IconMapping` (`app_icon_registry_init.dart:54-61`) sets no `sizeException`,
so **today's** `AppIcon('nav.meditation', size: medIconSize)` (requesting 90-120lp)
already renders at a flat 20-24lp, and naively asking for `medIconSize * 0.46`
(41-55lp) would do the same — no badge-sizing math expressed purely in terms of
`medIconSize` can produce a visibly "centered icon with margin" look under this
clamp. Of the three options this calls for (tune a fixed `IconSizeException`,
bypass `AppIcon`/`IconRegistry` for this one call site, or size the badge around
the already-clamped icon), this design picks the first: add a documented
`IconSizeException` to `nav.meditation`'s `IconMapping` — this mechanism is defined
exactly for this purpose (`icon_mapping.dart:46-56`'s doc comment: "the documented
size... to use instead of the default 20-24lp clamp") and is not yet used by any
`IconMapping` in the codebase, so this is its first, intended use rather than a new
pattern. Bypassing `IconRegistry` for one call site was rejected because it would
reintroduce exactly the kind of ad hoc, non-centralized icon handling the Icon
System was built to eliminate; resizing the badge around the 20-24lp clamp was
rejected because a 70-94lp circle around a ≤24lp glyph is the "small icon lost in
an oversized circle" look the review flagged, not Requirement 4.3's medallion:

```dart
// app_icon_registry_init.dart — nav.meditation's IconMapping, additive field only:
'nav.meditation': IconMapping(
  id: 'nav.meditation',
  defaultSemanticLabel: 'Meditation',
  phosphorName: 'flower-lotus',
  sizeException: IconSizeException(
    48.0,
    reason: 'Centered glyph inside the bottom-nav circular medallion badge '
        '(Requirement 4.3) — the badge itself is sized responsively from '
        'medIconSize (70.2-93.6lp across the 90-120lp medIconSize range), and a '
        'fixed 48lp glyph leaves a visible margin (roughly 11-23lp per side, '
        'wider on larger screens) at every screen width in that range, unlike '
        'the default 20-24lp clamp which would leave the glyph looking lost '
        'inside the badge.',
  ),
),
```

With the exception in place, `resolveIconSize` returns `48.0` unconditionally for
this icon regardless of what `size:` the call site passes — so the `AppIcon` call
below no longer needs to compute a `size` at all; it is left unset (`null`) to make
that explicit rather than passing a now-decorative `medIconSize * 0.46` that reads
as meaningful but isn't. The badge `Container`'s own diameter (`medIconSize * 0.78`,
70-94lp across the responsive range) is unchanged from the original proposal — only
the inner icon's size source changes, from "requested but silently ignored" to
"explicitly fixed via the exception." The fix wraps the existing `AppIcon`
call inside a new circular `Container`:

```dart
Positioned(
  top: -riseAbove,
  left: 0,
  right: 0,
  child: Center(
    child: Semantics( /* unchanged */
      child: PressScale(
        child: GestureDetector(
          onTap: () => context.go('/meditation/timer'),
          behavior: HitTestBehavior.opaque,
          child: SizedBox( // unchanged outer tap-target size
            width: medIconSize,
            height: medIconSize,
            child: Center(
              child: Container(
                width: medIconSize * 0.78,
                height: medIconSize * 0.78,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _darkenForBadge(colors.primary),
                  boxShadow: [
                    BoxShadow(
                      color: AppTheme.textPrimary.withValues(alpha: 0.18),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: Center(
                  child: AppIcon(
                    'nav.meditation',
                    selected: widget.currentIndex == 2,
                    // No `size:` passed — nav.meditation's new IconSizeException
                    // (48lp, see above) always wins over any requested size, so
                    // passing one here would be misleading dead code.
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  ),
),
```

with one new private top-level helper in `main_scaffold.dart`:

```dart
/// Darkens [color] toward black by [amount] (0.0-1.0) for the meditation
/// nav badge (Requirement 4.3) — a plain Color.lerp rather than a new
/// Design_Tokens field, since this is a one-off visual treatment specific
/// to this single badge, not a reusable color role.
Color _darkenForBadge(Color color, [double amount = 0.22]) =>
    Color.lerp(color, Colors.black, amount) ?? color;
```

The badge diameter's `0.78` factor (not `1.0`) and the glyph's fixed `48.0` size
(via the `IconSizeException` above, not a `medIconSize`-derived fraction) together
keep a visible margin around a centered icon — the "medallion" look Requirement
4.3 describes — rather than the icon's bounding box exactly matching the circle's
edge. The margin per side is `(badgeDiameter - 48) / 2`; with `medIconSize`
clamped to `[90, 120]` and `badgeDiameter = medIconSize * 0.78` ranging
`[70.2, 93.6]`, the margin ranges **~11.1lp (narrowest screens) to ~22.8lp
(widest screens)** — correcting round 1's stated "11-14lp," which didn't follow
from its own formulas (design-review round 2, Finding 4, NIT). This wider range
still reads as a clear, visible margin around a centered glyph at every width in
range, so the feasibility conclusion is unchanged — only the documented number
was wrong. The outer `SizedBox(medIconSize)` tap target, `riseAbove` computation, and
`Semantics`/`PressScale`/`GestureDetector` wiring are all **unchanged**, so
Requirement 4.5 (tap targets, semantics, double-back-to-exit, mini audio player
position) holds with zero code touched in those areas. `DesignTokens.of(context).colors`
is the only color source used (`colors.primary`, darkened) — no new hex literal.

### Edge case: selected vs. unselected contrast against the badge

When the meditation tab is active, `AppIcon(..., selected: true)` resolves its icon
color via `resolveIconColor` to `tokens.selectedIconColor`, which in light mode is
`AppTheme.primary` itself (`design_tokens.dart`'s `light` instance) — i.e. the
*undarkened* primary rendered on top of a *darkened* primary circle: same hue,
different lightness, which gives a real (if monochrome) contrast edge rather than
the icon disappearing into its own badge. When inactive, the icon color is
`tokens.unselectedIconColor` (`AppTheme.textSecondary`), a muted neutral that reads
against the darkened-primary circle the same way it already reads against
`colors.surface` elsewhere in this file. This is a deliberate, token-driven choice,
not a guess — but since `AppIcon` has no per-call color override (verified in
`icon_system.dart`/`icon_registry.dart` — `selected`/`size`/`semanticLabel` only) and
changing that is Icon_System's API, out of scope here, this is flagged for a quick
visual check at implementation/review time on an actual device, light and dark, per
Acceptance Criterion 7.

### Testability

Widget-testable: pump `MainScaffold`, find the bar-background `Container`, assert
its `BoxDecoration.borderRadius` has `topLeft`/`topRight` > 0 and
`bottomLeft`/`bottomRight` == `Radius.zero`; find the new circular `Container` by
`BoxShape.circle` + its computed color, assert it equals
`_darkenForBadge(DesignTokens.light.colors.primary)` for a fixed, non-golden-image
assertion. The "flush with no gap" / "visibly darker" visual claims themselves are
confirmed by a manual device check (Acceptance Criterion 7), not a widget test.

---

## Item 5 — iOS identity

### `ios/Runner/Info.plist`

Change two existing string values (no new keys):

```diff
  <key>CFBundleDisplayName</key>
- <string>Divine Path</string>
+ <string>SKS</string>
  ...
  <key>CFBundleName</key>
- <string>spiritual_app</string>
+ <string>SKS</string>
```

`android:label="SKS"` in `android/app/src/main/AndroidManifest.xml:50` is already
correct — confirmed by reading it — no Android change for this item.

### `pubspec.yaml` — `flutter_launcher_icons`

Current config (verified):

```yaml
flutter_launcher_icons:
  android: true
  ios: false
  image_path: "assets/images/Guruji_logo.JPG"
  adaptive_icon_background: "#FFFBF5"
  adaptive_icon_foreground: "assets/images/Guruji_logo.JPG"
```

Change `ios: false` → `ios: true`. `image_path` is left pointing at the same
`Guruji_logo.JPG` Android's `adaptive_icon_foreground` already uses, so iOS gets an
icon generated from the identical source artwork (Requirement 5.2's "visually
identical in source image to Android's" — same file, same crop logic the package
applies per-platform, not a second hand-picked image). `adaptive_icon_*` keys are
Android-only and stay as-is; `flutter_launcher_icons` ignores them for the iOS
target. Generation command (already documented in this repo's own
`docs/APP_ICONS_FIX_COMPLETE.md` for the Android icon's own regeneration history):
`dart run flutter_launcher_icons`, run once after the config flip, from the repo
root with the package already present in `pubspec.yaml` (`flutter_launcher_icons:
^0.14.4`, confirmed present under `dev_dependencies`) — no new dependency.

**Alpha channel must be removed for iOS (added after design-review round 2,
Finding 3)**: `assets/images/Guruji_logo.JPG` is actually a 600×600 **RGBA PNG**
despite its `.JPG` extension (confirmed via `file`: `PNG image data, 600 x 600,
8-bit/color RGBA, non-interlaced`). Reading the installed generator's source
directly (`~/.pub-cache/hosted/pub.dev/flutter_launcher_icons-0.14.4/lib/ios.dart`,
`createIcons()`): when `config.removeAlphaIOS` is false (the default — this
project's `flutter_launcher_icons:` block sets no `remove_alpha_ios` key) and the
decoded source image `hasAlpha`, the tool prints a warning
(`"Icons with alpha channel are not allowed in the Apple App Store..."`) and still
writes the alpha-containing PNGs. Apple's App Store Connect icon validation
rejects an `AppIcon.appiconset` (in particular the 1024×1024 marketing icon) that
carries an alpha channel. Android's adaptive icon is unaffected by this (alpha in
the foreground layer is expected and composited over the background by the OS),
which is why this was never surfaced before — it is a new, real risk the moment
the same source image feeds the iOS target. Fix: add two keys to the
`flutter_launcher_icons:` block alongside the `ios: true` flip:

```yaml
flutter_launcher_icons:
  android: true
  ios: true
  image_path: "assets/images/Guruji_logo.JPG"
  remove_alpha_ios: true
  background_color_ios: "#FFFBF5"
  adaptive_icon_background: "#FFFBF5"
  adaptive_icon_foreground: "assets/images/Guruji_logo.JPG"
```

`background_color_ios` reuses the exact hex Android's own
`adaptive_icon_background` already uses, so the alpha-composited fill matches the
Android launcher icon's background rather than introducing a new, unrelated color
(`removeAlphaIOS` alpha-blends every pixel against this color before stripping the
channel — confirmed in `ios.dart`'s `_getBackgroundColor`/`_alphaBlend`). With
`remove_alpha_ios: true` set, `image.hasAlpha` is still true for the *decoded*
source, but the code path converts it (`image.convert(numChannels: 3)`) to RGB
before any PNG is written, so every generated `AppIcon.appiconset` file is opaque.
Verify after generation with `file Icon-App-1024x1024@1x.png` reporting
`PNG image data, 1024 x 1024, 8-bit/color RGB` (no `A`), not `RGBA`.

### Slot verification (Requirement 5.3) — revised after design-review round 2, Finding 2

**Today's on-disk state**, re-counted directly
(`python3 -c "import json; print(len(json.load(open('Contents.json'))['images']))"`):
`ios/Runner/Assets.xcassets/AppIcon.appiconset/Contents.json` declares **19** image
entries today, and the directory holds **21** `.png` files — 19 referenced, plus
6 orphaned legacy files (`Icon-App-50x50@1x.png`, `-50x50@2x.png`, `-57x57@1x.png`,
`-57x57@2x.png`, `-72x72@1x.png`, `-72x72@2x.png`) not referenced by today's
`Contents.json` at all.

**What actually happens after `ios: true` + generation** — round 1 of this design
assumed the generator "regenerates the PNGs for the sizes `Contents.json` already
declares" and leaves `Contents.json`'s slot list untouched, predicting a post-run
`19 == 19`. That assumption was never checked against the generator's own code and
is wrong. Reading `~/.pub-cache/hosted/pub.dev/flutter_launcher_icons-0.14.4/lib/ios.dart`
directly: with this project's config (`ios: true` as a bare bool, no
`image_path_ios_dark_transparent`/`image_path_ios_tinted_grayscale`, no flavor),
`createIcons()` takes the final `else` branch ("Overwriting default iOS launcher
icon with new icon"), which (a) selects `legacyIosIcons` (since there is no
dark/tinted image) — a 21-entry list of `(name, size)` pairs covering
`-20x20@1x/2x/3x`, `-29x29@1x/2x/3x`, `-40x40@1x/2x/3x`, `-50x50@1x/2x`,
`-57x57@1x/2x`, `-60x60@2x/3x`, `-72x72@1x/2x`, `-76x76@1x/2x`, `-83.5x83.5@2x`,
`-1024x1024@1x` — and writes exactly those 21 PNGs via `overwriteDefaultIcons`
(this **includes** all 6 files the round-1 design called "orphans"); and (b) calls
`modifyDefaultContentsFile('Icon-App', null, null)` →
`generateContentsFileAsString` → (no dark/tinted image) `createLegacyImageList`,
which **unconditionally rewrites `Contents.json`** — it never reads today's file.

`createLegacyImageList`'s own hardcoded `imageConfigurations` table (separate from,
and not 1:1 with, `legacyIosIcons`) produces entries per `(size, idiom, scale)`
tuple, which is **not** the same count as the number of PNG files, because `iphone`
and `ipad` idioms share the same filename at several overlapping sizes (`20x20`,
`29x29`, `40x40`) and so appear as two separate JSON entries pointing at one file.
Simulating the exact table against the installed package source gives:
**25 entries in the regenerated `Contents.json`, referencing 21 distinct PNG
filenames — and those 21 filenames are exactly the 21 PNGs `legacyIosIcons`
writes to disk, with zero orphans and zero gaps** (verified by generating both
lists programmatically from the quoted source and diffing the filename sets: the
symmetric difference is empty).

Given this, the round-1 "delete the 6 orphans first" step is dropped — it was
based on a wrong model and is unnecessary either way, since `overwriteDefaultIcons`
uses `File(...).writeAsBytes`, which recreates any file that was deleted and
harmlessly overwrites any that wasn't. The verification target changes to the
real, source-confirmed outcome:

1. After running `dart run flutter_launcher_icons`, the directory holds exactly
   **21** `.png` files (same 21 names as before — the generator overwrites bytes,
   not filenames).
2. `python3 -c "import json; print(len(json.load(open('Contents.json'))['images']))"`
   reports **25** (not 19, not 21) — this is the correct post-generation count and
   must not be "corrected" back toward 19 or 21 by an implementer who expects a
   1:1 file-to-entry match; the duplication across `iphone`/`ipad` idioms sharing a
   filename is expected, standard `flutter_launcher_icons` legacy-format output.
3. `python3 -c "import json; print(len({i['filename'] for i in json.load(open('Contents.json'))['images']}))"`
   (unique filenames referenced) reports **21**, matching the 21 files on disk —
   this is the real "every slot populated, no dangling reference" check, done by
   filename-set equality rather than a raw count comparison.
4. For a sample of entries (at minimum `Icon-App-1024x1024@1x.png`, the App Store
   listing icon), `file <name>.png` must report the exact pixel dimensions the
   filename encodes (e.g. `1024 x 1024`) and, per the alpha-channel fix above, no
   `A` in the color-type description.

This is a one-time manual verification step after generation, not a new automated
test — there is no existing test harness in this repo that shells out to Xcode
tooling, and adding one is out of proportion to a one-time icon regeneration.

### Edge cases

- `flutter_launcher_icons` by default also regenerates `ios/Runner/Info.plist`'s
  own icon-related keys and `LaunchScreen` references in some configurations — this
  app's `image_path`/`ios: true` combination only touches
  `Assets.xcassets/AppIcon.appiconset/*` and `Contents.json`; it does not touch
  `CFBundleDisplayName`/`CFBundleName` (those are hand-edited above, independently).
  Verify after running the generator that the `Info.plist` diff is `AppIcon`-set
  files only, to confirm no unrelated key was rewritten.
- If `Guruji_logo.JPG`'s source image is not square, `flutter_launcher_icons` center-
  crops — same as whatever Android's existing adaptive icon already looks like, so
  there is no new distortion introduced, only parity with the existing Android icon
  (the source is in fact already square, 600×600, so this crop is a no-op in
  practice).
- `remove_alpha_ios: true` alpha-blends every pixel against `background_color_ios`
  before dropping the channel (`ios.dart`'s `_alphaBlend`); if the logo artwork has
  meaningful transparency at its edges (not just a solid square), this will show as
  a solid-color fill rather than transparency on iOS, unlike Android's adaptive
  icon (which composites the foreground layer live). This is the correct, expected
  behavior for an opaque App Store icon, not a bug — flagged here only so an
  implementer visually diffing iOS against Android doesn't mistake the filled
  corners for an error.

### Testability

Not unit-testable (binary asset generation + plist values) — verified by the manual
slot-count/dimension check above plus a real iOS build/run confirming the Home
screen and Settings > General > About both read "SKS" (Acceptance Criterion 8).

---

## Item 6 — Header title visibility

File: `lib/core/widgets/main_scaffold.dart`, `_buildAppBar`. Current structure
(verified): `titleSpacing: showBackButton ? 0 : 16`, `leading` is a 20lp icon inside
a default `IconButton` (~48lp hit box) when `showBackButton`, `actions` are two
44×44 circular badges plus their `Padding`/`SizedBox(width: 6)` gaps, and `title` is
already a single `Text(context.tr('app_full_name'), maxLines: 1, overflow:
TextOverflow.ellipsis)` with a responsive `titleFontSize = (screenWidth /
20).clamp(16.0, 22.0)`. "Siva Kundalini Sadhana" (confirmed in
`assets/translations/en.json`'s `app_full_name` key) is 22 characters; at a 360lp-wide
device (Requirement's own stated 360lp Android-floor example) with `showBackButton`
true, the available title width is approximately `360 - 48 (leading) - 44 - 6 - 44 -
16 (right padding) ≈ 202lp`. At `titleFontSize` clamped to `16.0` (the floor) and
textScale `2.0`, the *rendered* font size is `32.0` logical px — at that size, 22
characters plus letter-spacing `0.2` comfortably exceeds 202lp, which is exactly the
clipping Requirement 6.1/6.2 describes, and is reachable today because `main.dart`'s
`MediaQuery.textScaler.clamp(minScaleFactor: 0.85, maxScaleFactor: 2.0)` makes 2.0×
an in-scope, real device state, not hypothetical. Requirement 6.1 separately states
an absolute floor of "any supported device width (≥ 320pt)"; at 320lp the same
`showBackButton: true` layout leaves only `320 - 48 - 44 - 6 - 44 - 16 ≈ 162lp`
available, versus 360lp's `≈ 202lp`. At 320lp, `titleFontSize`'s `(screenWidth /
20)` term is exactly `16.0` (the clamp floor, vs. `18.0` at 360lp), so after this
fix's `/ textScaleFactor` division the *rendered* size at 320lp is correspondingly
smaller too (both still land inside the same `16-22` visual range the fix
guarantees at every width, per its "cancels out" design above). Approximating
average glyph advance at `0.55 × fontSize` for this bold title style: at 360lp,
`202lp ÷ (0.55 × 18.0) ≈ 20.4` of the 22 characters fit before the ellipsis; at
320lp, `162lp ÷ (0.55 × 16.0) ≈ 18.4` characters fit — fewer, as expected on a
narrower screen, but still comfortably a "readable prefix + ellipsis"
(Acceptance Criterion 9's bar), not the "`Si…`" failure mode the pre-fix formula
produced at 2.0× text scale. This is confirmed, not just computed by hand, with an
explicit second widget-test case at `Size(320, 640)` added in Testability below,
alongside the existing 360×640 case.

### Decision: clamp the *rendered* title size against text scale, not just screen width

The existing `titleFontSize` formula only reacts to `screenWidth`; it has no
awareness of the active text-scale factor at all, so at 2.0× it simply multiplies
through unchanged and the `Text`'s own `overflow: TextOverflow.ellipsis` is left to
do all the work alone — which it already does successfully in the sense that it
*does* truncate (Flutter never silently overflows a `maxLines: 1` + `ellipsis` text),
but Requirement 6.1's bar is "legible, not truncated to the point of being
unreadable" — a title ellipsized down to 2-3 characters at 2.0× (`"Si…"`) technically
doesn't crash or overflow the render box, but fails that bar. The fix divides the
*base* font size by the active `textScaler` before Flutter re-applies that same
scaler on render, so the rendered size stays within the `16–22` visual range
regardless of the user's text-scale setting — the same "pre-divide so double-scaling
cancels out" pattern already used correctly elsewhere for scale-sensitive fixed-size
UI:

```dart
final textScaleFactor = MediaQuery.textScalerOf(context).scale(1.0);
final titleFontSize =
    (screenWidth / 20).clamp(16.0, 22.0) / textScaleFactor.clamp(1.0, 2.0);
```

Dividing by `textScaleFactor` (clamped to the app's own `[1.0, 2.0]` upper half,
since the app's global clamp floor is `0.85`, which would *enlarge* the result if
applied verbatim below 1.0 — not desired here, since below 1.0 the base formula is
already comfortably legible) means the `Text` widget's own ambient text scaling
(applied automatically by Flutter from the `MediaQuery` the `builder` in `main.dart`
already installs) re-multiplies this back close to the original `16–22` visual
size at any scale factor, instead of compounding on top of it. This keeps a single
source of truth for "how big should this title look" (the existing `16-22` range)
independent of the scale factor, rather than adding a second, scale-aware clamp that
could disagree with the first.

### Decision: rely on `NavigationToolbar`'s own title-width bound, do not wrap `title` in `Flexible` (revised after design-review round 2, Finding 1)

The round-1 version of this section proposed wrapping `title` in `Flexible` to
"guarantee a minimum width." That is wrong and was verified wrong empirically, not
just by re-reading: `AppBar.title` is laid out by `NavigationToolbar`, which places
`title` into the `middle` slot of a `CustomMultiChildLayout` via
`LayoutId(id: _ToolbarSlot.middle, child: middle!)`, and `AppBar` itself wraps the
caller's `title` in `_AppBarTitleBox` — a `SingleChildRenderObjectWidget` whose
render object (`_RenderAppBarTitleBox extends RenderAligningShiftedBox`) sets up
plain `BoxParentData` on its child (confirmed by reading
`packages/flutter/lib/src/widgets/navigation_toolbar.dart` and
`packages/flutter/lib/src/material/app_bar.dart` from the Flutter SDK, 3.38.5, used
by this repo). `Flexible` is a `ParentDataWidget<FlexParentData>` and only works
directly inside a `Flex` (`Row`/`Column`); `_AppBarTitleBox` is neither. Pumping
`AppBar(title: Flexible(child: Text(...)))` in a widget test throws immediately:
`Incorrect use of ParentDataWidget` ("wants to apply ParentData of type
FlexParentData to a RenderObject, which has been set up to accept ParentData of
incompatible type BoxParentData... offending Flexible is currently placed inside a
_AppBarTitleBox widget"). Shipped as originally drafted, this would have crashed
the `AppBar` on every non-slide screen in the app — the exact regression
Requirement 6.3 forbids — so it is dropped outright, not adjusted.

It is also unnecessary. `NavigationToolbar`'s own `_ToolbarLayout.performLayout`
already computes `maxWidth = max(size.width - leadingWidth - trailingWidth -
middleSpacing*2, 0)` and constrains the title slot to that width *before* this
design's change — the existing `Text(maxLines: 1, overflow: TextOverflow.ellipsis)`
already receives a correctly bounded width from `NavigationToolbar` itself, with no
flex-based wrapper needed to achieve that; `AppBar` has done this unconditionally
since before this design existed. The only real defect was the font-size formula
never accounting for text scale (fixed above by dividing by `textScaleFactor`),
which made the *available* width (already correctly bounded) too small relative to
the *rendered* glyph size. Fixing the size, not the width-bounding, is therefore
the complete fix — the `title` stays exactly the plain `Text(...)` it is today,
with only its `fontSize` changed:

```dart
title: Text(
  context.tr('app_full_name'),
  style: TextStyle(
    fontSize: titleFontSize,   // now text-scale-compensated, see above
    fontWeight: FontWeight.bold,
    color: colors.primary,
    letterSpacing: 0.2,
  ),
  maxLines: 1,
  overflow: TextOverflow.ellipsis,
),
```

This keeps "readable prefix + ellipsis" (Acceptance Criterion 9) satisfied through
the size fix alone, with zero risk of the `ParentDataWidget` crash, and zero change
to `AppBar`'s own default leading/trailing width accounting that Requirement 6.3
depends on staying intact.

### Edge cases

- Home tab (`showBackButton == false`, `titleSpacing: 16`): more room than the
  non-home case; the same formula still applies uniformly (it was already
  width-reactive) — no special-casing needed since the fix is multiplicatively
  scale-aware everywhere, not tab-specific.
- Full-screen slide pages (`kalpataru`, `kundalini-science`, `guru-journey`,
  `chakras`, `meditation/timer`): `isFullScreenSlidePage` already makes
  `MainScaffold` render no `AppBar` for these at all (`automaticallyImplyLeading:
  false` branch is moot — the whole `AppBar` is absent, confirmed by the existing
  `showBackButton`/`isFullScreenSlidePage` logic) — Requirement 6.3's exemption is
  pre-existing and untouched by this fix.
- Unread notification badge / profile tap target: both live in `actions`, entirely
  outside the `title`/`leading` change — untouched.

### Testability

Widget-testable without a real device: pump `MainScaffold` inside a `MediaQuery`
with `textScaler: TextScaler.linear(2.0)` on a non-home, non-slide route (so
`showBackButton` is true and both action icons are present — the narrowest real
case), parameterized over **two** `size`s — `Size(360, 640)` (the requirement's
worked Android-floor example) and `Size(320, 640)` (Requirement 6.1's stated
absolute `≥ 320pt` floor) — and assert two things via `tester.getSize` on the
found `Text` widget for each: (1) its rendered height matches a single line at
the computed `titleFontSize` (i.e. it never wraps to 2 lines, confirming
`maxLines: 1` is still honored), and (2) a computed minimum-glyph-count check —
render the same string at the computed `titleFontSize` with a `TextPainter` and
assert the laid-out width before clipping would show at least N legible
characters within the slot width `NavigationToolbar` grants it (`N` set lower for
the 320lp case than the 360lp case, per the `≈18.4` vs `≈20.4` approximation
above — a property-style check rather than a pixel-golden one, consistent with
this repo's existing `test/core/theme/*_property_test.dart` convention).
Critically, this test **must actually be run** (not just written) before the
implementation is considered done for this item — round 2 of this design's own
review caught a crash in exactly this code path by running a throwaway widget
test, which is the level of verification this item requires, not a design-time
claim alone.

---

## Item 7 — Offline-first asset caching

### What already exists, and the one gap found in it

Four caching layers already exist and are correctly offline-tolerant *for data
already in them*:

1. **`SksCacheManager`** (`lib/core/services/sks_cache_manager.dart`) — a
   `flutter_cache_manager` config (365-day stale period, 500-object cap) backing
   every `CachedNetworkImageProvider` use.
2. **`ImagePreloaderService`** — `preloadCriticalImages`/`preloadAllImages` push a
   fixed list of `CdnImages` URLs through `precacheImage(CachedNetworkImageProvider(
   url, cacheManager: SksCacheManager()))`; `preloadMeditationSounds()` (static)
   separately caches exactly 2 small start/end chime files to
   `ApplicationDocumentsDirectory/meditation_sounds` via raw `http.get`.
3. **`AudioCacheService`** — content-addressed (`md5(url)`) file cache under
   `ApplicationDocumentsDirectory/audio_cache`; `getCachedFilePath`/`isCached`/
   `downloadAndCache` are already called from `EnhancedAudioPlayerService
   ._loadCurrentSong` (plays from cache first, falls back to streaming + background
   cache) and from its `preloadNextSong`/`preloadPlaylist` methods.
4. **`DataCacheService`/`PersistentCacheService`** — two-layer (memory + disk)
   cache for API JSON, already used by `AudioRepository.fetchAllAudios` under
   `CacheKeys.audios`.

**The gap**, found by reading `PersistentCacheService.set` closely: it only accepts
`Map<String, dynamic>` (`store.setString(_keyPrefix + key, jsonEncode(data))` where
`data` is typed `Map<String, dynamic>`), while `DataCacheService.set` only forwards
to disk `if (data is Map<String, dynamic>)`. `AudioRepository.fetchAllAudios` caches
a `List<AudioModel>` under `CacheKeys.audios` — which is **not** a `Map`, so that
`if` is false and the audio catalog is **never persisted to disk**, only held in the
5-minute in-memory L1. On a genuinely offline relaunch (the exact scenario
Acceptance Criterion 11 tests), `fetchAllAudios()` calls `_dio.get('/api/audios')`,
which fails with no network, the `catch` block returns `[]`, and
`AudioProvider._allAudios` ends up empty — so even though the actual `.mp3` bytes
for a previously-played song are sitting on disk in `AudioCacheService`'s cache
directory, there is no `AudioModel`/playlist to construct in order to call
`EnhancedAudioPlayerService.playSong()` with its URL in the first place. This is a
real, demonstrable gap against Acceptance Criterion 11, not a hypothetical — it is
fixed as part of this item (narrowly, not by replacing `DataCacheService`).

`fetchAllAudios()` has two differently-typed variables in scope at the insertion
point: `audioList` (`List<dynamic>`, the raw decoded JSON straight from the HTTP
response, line 95) and `audios` (`List<AudioModel>`, the parsed models, line 100 —
the one `DataCacheService().set(CacheKeys.audios, audios, ...)` already caches in
memory). `PersistentCacheService.set` calls bare `jsonEncode(data)` with no
`toEncodable` callback, and `AudioModel` has no built-in JSON conversion `jsonEncode`
recognizes, so passing `audios` directly would throw (silently caught and
`debugPrint`-logged by `PersistentCacheService.set`'s own try/catch — no other
visible symptom short of an actual offline-relaunch test). To remove this trap
rather than merely document it, the fix below maps `audios` to its own `toJson()`
explicitly instead of reusing `audioList`, so it is correct regardless of which
in-scope variable an implementer reaches for:

```dart
// audio_repository.dart — fetchAllAudios(), inside the try block after a
// successful fetch, right after the existing DataCacheService().set(CacheKeys.audios, audios, ...) call:
await PersistentCacheService().set(
  CacheKeys.audios,
  // Explicit .toJson() mapping, not `audioList` (the raw pre-AudioModel JSON) and
  // not `audios` directly (a List<AudioModel>, which bare jsonEncode cannot
  // serialize and would throw — silently caught and logged by
  // PersistentCacheService.set, permanently and silently defeating Acceptance
  // Criterion 11 with no visible symptom). Mapping `audios` through its own
  // `toJson()` here means the persisted payload is byte-for-byte what was just
  // parsed and cached in memory, regardless of which list variable is reached for.
  {'items': audios.map((a) => a.toJson()).toList()},
  ttl: const Duration(days: 365),        // catalog metadata, not live data — long TTL is fine;
                                          // AssetSyncService's own manifest (below) governs
                                          // when assets actually get re-downloaded, not this TTL
);
```

```dart
// audio_repository.dart — fetchAllAudios(), in the catch block (network failure),
// before returning []:
} catch (e) {
  debugPrint('[AudioRepository] Error fetching audios: $e — trying disk fallback');
  final disk = await PersistentCacheService().get(CacheKeys.audios); // stale-ok read
  if (disk != null && disk['items'] is List) {
    final items = (disk['items'] as List).map((j) => AudioModel.fromJson(j as Map<String, dynamic>)).toList();
    debugPrint('[AudioRepository] Disk fallback: ${items.length} audios');
    return items;
  }
  return [];
}
```

This is the smallest change that makes Acceptance Criterion 11 actually true, reuses
`PersistentCacheService` exactly as designed (a `Map`-shaped payload, same
`CacheKeys.audios` key `DataCacheService` already uses — no second key, no second
cache), and does not change `AudioRepository`'s public signature or any caller.

### New component: `AssetSyncService`

A new singleton, `lib/core/services/asset_sync_service.dart`, is the "new
orchestration layer" Requirement 7.1 asks for. It does not download anything
itself — it enumerates URLs and hands each one to the existing download path that
already owns that content type, and it owns exactly one new piece of state: a
manifest of what has already been synced.

```dart
class AssetSyncService {
  static final AssetSyncService _instance = AssetSyncService._internal();
  factory AssetSyncService() => _instance;
  AssetSyncService._internal();

  static const String _manifestKey = 'asset_sync_manifest_v1';
  // Bumped only when the enumerated URL set's *shape* changes in a way that
  // should force a full re-check (e.g. a new CdnImages constant added) —
  // not on every release. See "Manifest format" below for what triggers a
  // per-asset re-fetch, which does NOT require bumping this.
  static const int _manifestVersion = 1;

  // fire-and-forget, called from SplashScreen; body is the hash-check steps
  // below, then `await _syncImages(); await _syncAudio();` (both defined
  // under "Image URL enumeration"/"Audio URL enumeration" below), then the
  // manifest rewrite — neither sub-pass takes or needs a BuildContext.
  Future<void> syncInBackground() async { ... }
  Future<SyncStatus> get lastStatus async { ... }  // for debug/inspection, Acceptance Criteria 10/12
}
```

**Image URL enumeration** (Requirement 7.5's "source from the same constants list"):
reflection over a `const List<String>` built once from `CdnImages`'s own fields is
not practical in Dart (no runtime reflection on `const` fields without `dart:mirrors`,
unavailable on Flutter) — so instead of reflection, `CdnImages` itself gains one new
getter that is the actual source of truth both this service and any future caller
should use:

```dart
// cdn_images.dart — additive, does not change any existing field
class CdnImages {
  // ... existing fields unchanged ...

  /// All URLs that are safe to bulk-sync — excludes the 5 known-placeholder
  /// constants below (Requirement 7.5). Any new real CdnImages field must be
  /// added to this list to be picked up by AssetSyncService; this is the
  /// single list both the sync job and (optionally) a future audit script
  /// read, rather than two hand-maintained lists drifting apart.
  static const List<String> syncableImageUrls = [
    homeHeroImage, guruji, gurujiLogo, gurujiMeditation, gurujiSmile,
    kallaBairava, kundalini, meditation, chakras, shivaratri,
    muladhara, swadhisthana, manipura, anahatha, vishuddha, ajna, sahasrara,
    guruji25, guruji26, guruji30, guruji32,
    chakraSlide2, chakraSlide3, chakraSlide4, chakraSlide5, chakraSlide6,
    kundaliniSlide1, kundaliniSlide2, kundaliniSlide3, kundaliniSlide4, kundaliniSlide5, kundaliniSlide6,
    guruJourneySlide2, guruJourneySlide3, guruJourneySlide4, guruJourneySlide5, guruJourneySlide6, guruJourneyYouTubeSlide,
    onboardingImage1, onboardingImage2, onboardingImage3, onboardingImage4, onboardingImage5, onboardingImage6, onboardingImage7,
    kalpataruSlide1, kalpataruSlide3, kalpataruSlide4, kalpataruSlide5, kalpataruSlide6, kalpataruSlide7, kalpataruSlide8, kalpataruSlide9,
    // Deliberately excluded: blissCenter, guruPoornima2025, mahaSivaratri2025,
    // sks8thAnniversary, vastraDaanam — known-invalid placeholder URLs
    // (Requirement 7.5). guruJourneySlide1/chakraSlide1/kalpataruSlide2 are
    // aliases of guruji/chakras/kalpataruSlide1 already listed above — not
    // duplicated to avoid a double-fetch of the identical URL.
  ];
}
```

Enumerated once, as a literal `const` list (not computed via reflection/mirrors),
with the 5 placeholder constants and the known same-URL aliases left out
explicitly and explained in a comment — this satisfies 7.5's "exclude the known-
invalid URLs" and "source from the same constants list" together: it *is* the same
file, just one additional field, so a newly added real `CdnImages` constant is
picked up the moment someone remembers to add it to this one list (the existing
alternative — grepping `cdn_images.dart`'s source at build time — would require a
build-time code generator, a new dev-dependency, for a 60-entry list that changes
rarely; not justified here).

**Audio URL enumeration**: unlike images, the audio catalog is not static —
it comes from `/api/audios` via `AudioRepository`/`AudioProvider` (Item 7's fix
above makes that catalog itself offline-durable). `AssetSyncService` depends on
`AudioRepository` (via a locally-constructed `AudioProvider`) rather than
re-implementing its own `/api/audios` call (avoiding Requirement 7.1's "must not
open a second HTTP client" — `AudioRepository` already owns the one `Dio` client
for this endpoint).

**Correction**: `AudioProvider` (`lib/core/providers/audio_provider.dart`) is
**not** a singleton — confirmed by reading the class: it is an ordinary
`ChangeNotifier` with a plain default constructor (`final AudioRepository
_repository = AudioRepository();`), no `factory`/static-instance pattern, unlike
every genuine singleton in this codebase (`AuthState`, `ConnectivityService`,
`DataCacheService`, `PersistentCacheService`, all of which use `factory X() =>
_instance`). `main.dart` constructs one `AudioProvider()` and discards it after
`.initialize()`; `all_songs_page.dart` and `home_page.dart` each construct their
**own**, independent `AudioProvider()`. So `AssetSyncService()`'s
`AudioProvider()` below is a disposable, locally-scoped instance — it shares
nothing in memory with any other `AudioProvider` in the app. What makes this safe
and non-duplicative is one layer down: `AudioRepository.fetchAllAudios()` reads
and writes through `DataCacheService()`, which **is** a true singleton (and, after
this item's `PersistentCacheService` fix above, also through the same singleton's
disk-backed layer) — so regardless of which `AudioProvider`/`AudioRepository`
object instance performs the fetch, every instance observes the same cached
result. The code below is unaffected by this correction (it never assumed shared
`ChangeNotifier` state — only that calling `.initialize()` populates
`.allAudios` for *this* instance, which it does):

```dart
Future<void> _syncAudio() async {
  // A disposable, locally-scoped instance — AudioProvider is not a singleton
  // (see correction above). Safety against duplicate work comes from
  // AudioRepository.fetchAllAudios() reading/writing through the singleton
  // DataCacheService/PersistentCacheService underneath it, not from this
  // instance being shared with any other part of the app.
  final provider = AudioProvider();
  if (!provider.isInitialized) await provider.initialize();
  final urls = provider.allAudios.map((a) => a.audioUrl).where((u) => u.isNotEmpty).toSet();
  for (final url in urls) {
    if (await AudioCacheService().isCached(url)) continue;   // already present — no re-fetch
    await AudioCacheService().downloadAndCache(url);          // existing download path, unchanged
  }
}
```

No new audio download path, no new cache directory — every file lands exactly where
`AudioCacheService`/`EnhancedAudioPlayerService` already expect it (same
`md5(url)`-keyed filename under `audio_cache/`), so a song downloaded by
`AssetSyncService` during the background sync is indistinguishable on disk from one
downloaded lazily by `_loadCurrentSong` during normal playback — `isCached`/
`getCachedFilePath` work identically either way.

### Manifest format and update-check strategy

The manifest is a single `SharedPreferences` string key (`asset_sync_manifest_v1` —
deliberately *not* prefixed `cache_`/`api_`/suffixed `_timestamp`, so
`VersionMigrationService._clearApiCache`'s upgrade-time pattern-based cache purge,
confirmed by reading that method's `cacheKeys` filter, does not sweep it away on an
app update — this manifest's lifetime is independent of API-response cache
lifetime), storing:

```json
{
  "manifestVersion": 1,
  "lastSyncedAt": "2025-01-01T00:00:00.000Z",
  "imageUrlHash": "<sha256 of syncableImageUrls.join('|')>",
  "syncedImageCount": 48,
  "syncedAudioUrls": ["https://.../a.mp3", "https://.../b.mp3"]
}
```

**Image download path — context-free, does not route through `ImagePreloaderService`
(revised in this round; see "Responses to design-review.md findings" below)**: the
previous draft of this section specified routing a cache-miss through
`ImagePreloaderService`'s `_preloadImage`. That is wrong on two independent counts,
both confirmed directly against `lib/core/services/image_preloader_service.dart`:
`_preloadImage` is a private (leading-underscore) method, so a different file
(`asset_sync_service.dart`) cannot call it at all — Dart privacy is per-file, not
per-class — and even if it were public it requires a `BuildContext`
(`precacheImage(imageProvider, context)` internally), which `syncInBackground()`
(called fire-and-forget from `SplashScreen`, no context threaded through) never
has. The fix routes through `SksCacheManager`'s own public, context-free API
instead — confirmed directly in the installed `flutter_cache_manager` package
version this project actually uses (`3.4.1`, per `pubspec.lock`'s locked sha256;
`lib/src/cache_manager.dart`): `CacheManager` (which `SksCacheManager extends`)
exposes `Future<FileInfo?> getFileFromCache(String key, ...)` (disk/DB lookup, no
network) and `Future<File> getSingleFile(String url, ...)` (returns the cached file
if present and not stale, otherwise downloads via `downloadFile` and caches it) —
both public, both requiring no `BuildContext`. `AssetSyncService` calls these
directly:

```dart
// asset_sync_service.dart — no BuildContext anywhere in this class or its call
// chain from SplashScreen; context-free by construction, not just by convention.
Future<void> _syncImages() async {
  for (final url in CdnImages.syncableImageUrls) {
    try {
      final cached = await SksCacheManager().getFileFromCache(url);
      if (cached != null) continue; // already on disk — no network call, no download
      await SksCacheManager().getSingleFile(url); // downloads + writes to the SAME
                                                    // disk bucket every AppImage.network /
                                                    // CachedNetworkImageProvider already
                                                    // reads from (Requirement 7.1) — no
                                                    // second cache directory introduced
    } catch (e) {
      debugPrint('⚠️ AssetSyncService: image sync failed for $url: $e');
      // Non-fatal — this one URL is simply not cached yet; retried next pass
      // (see step 2/3 below). Does not abort the loop or the audio half of the sync.
    }
  }
}
```

This lands every byte in the exact same `SksCacheManager` disk bucket
`ImagePreloaderService.preloadCriticalImages`/`preloadAllImages` and every
`AppImage.network`/`CachedNetworkImageProvider` call already read from and write
to — `ImagePreloaderService` itself is untouched by this item; `AssetSyncService`
only shares its underlying `SksCacheManager` singleton with it, the same way two
independent `AudioProvider` instances already safely share one `DataCacheService`
singleton underneath them (see "Audio URL enumeration" below).

On each app start, `syncInBackground()`:
1. Computes `sha256(CdnImages.syncableImageUrls.join('|'))` (using the `crypto`
   package already a dependency, same `sha256`-via-`crypto` idiom
   `audio_cache_service.dart` already uses for its `md5` cache keys) and compares it
   to the stored `imageUrlHash`.
2. **Hash unchanged**: every URL in `syncableImageUrls` is assumed already handled —
   `_syncImages()` above still runs its cheap local existence check
   (`SksCacheManager().getFileFromCache(url)`, an in-memory/disk lookup, not a
   network call) per URL; only URLs missing from cache (e.g. the user cleared app
   storage, or a first-ever run) reach `getSingleFile`'s network path. This is
   "manifest changed is the only trigger for *new* network fetches of
   already-cached assets" (Requirement 7.2) satisfied the other direction too: an
   *unchanged* manifest still allows fetching something that was never actually
   downloaded (first run, or a wiped cache), it just skips re-requesting what's
   provably already there.
3. **Hash changed** (a real code change added/removed/reordered a URL — reordering
   changes the join-string hash deliberately, treated as "re-check everything" since
   detecting exactly which entries moved isn't worth the complexity for a list that
   changes rarely): the same `_syncImages()` existence-check-then-`getSingleFile`
   loop runs for the new list; still only genuinely-missing URLs are fetched over
   the network, immutable-URL CDN convention means a hash change almost always
   means "a URL was added," not "a URL's content changed under the same URL" (the
   latter cannot happen on this CDN — see `requirements.md`'s cross-cutting finding
   re-confirmed here by reading `CdnImages`: every URL is a distinct Cloudflare
   Images/R2 object ID, never reused).
4. Audio: `syncedAudioUrls` is compared against the current `AudioProvider.allAudios`
   URL set; any URL in the current set but not in `syncedAudioUrls` (or not passing
   `AudioCacheService().isCached`) is downloaded; `syncedAudioUrls` is then rewritten
   to the current full set.
5. Manifest is rewritten with the new hash/timestamp/counts after the pass completes
   (success or partial — a per-asset failure, see Error Handling below, does not
   abort the whole pass or skip updating the manifest for the assets that *did*
   succeed).

This is a **client-only, locally-computed manifest** (Ambiguity A4 in
requirements.md) — no backend manifest endpoint exists or is assumed; this is
sufficient precisely because of the CDN's immutable-URL property verified above, and
keeps Item 7 additive/local-only per the Out of Scope list.

### First-launch / background-scheduling behavior (resolves Ambiguity A5)

`syncInBackground()` is called from `SplashScreen._preloadImages()`
(`lib/features/splash/splash_screen.dart`), alongside the two calls already there,
as a third, equally fire-and-forget, non-awaited-by-navigation call:

```dart
Future<void> _preloadImages() async {
  try { await AssetCacheService().warmWithContext(context); } catch (_) {}
  try {
    await ImagePreloaderService().preloadCriticalImages(context).timeout(const Duration(seconds: 3));
  } catch (_) {}
  // New: schedules the full bulk sync (all images + all audio) — does not
  // block splash navigation, matches the two calls above's existing
  // non-blocking pattern. Not awaited, not inside the 3s timeout, and not
  // part of _performInitialization's navigation-deciding await chain.
  AssetSyncService().syncInBackground();
}
```

This directly implements the interpretation requirements.md's Ambiguity A5 already
settled on: "first launch downloads everything" means scheduling a background
download visible as progressively-available offline content, not a blocking
pre-Home step — consistent with NFR-1 and this exact file's own established
`_preloadImages()`/`_performInitialization()` split (image/critical preload is
already deliberately decoupled from the navigation decision one method above this
change). `syncInBackground()` itself never throws out of its public method (every
internal step is wrapped the same way `_preloadImages()`'s own calls are, each in
its own try/catch so one failing image/audio URL cannot abort the rest of the pass).

### Offline-detection and fallback for API-only interactions (Requirement 7.4)

No new mechanism: `ConnectivityService().isOnline` and `OfflineBanner`
(`lib/core/widgets/offline_banner.dart`, already wrapping `widget.child` inside
`MainScaffold.build()`) already exist and already cover this — `OfflineBanner`
shows a persistent top banner whenever `ConnectivityService.isOffline`, with a Retry
button that calls `ConnectivityService().recheck()`. The only verification needed
for 7.4 is confirming an API-only action (e.g. `ApiService().recordMeditationSession
(...)` at `api_service.dart:1026`, or `getReminders`) surfaces its `{'success':
false, 'message': ...}` result as a visible error rather than hanging — every
`ApiService` method already returns that shape on any `DioException` via
`_handleError(e)` (confirmed pattern across the file), so no new error-surfacing
code is needed; this item's only job here is to *not break* that existing path
while fixing Item 1/2's unrelated bug in the same file.

### Error handling (concrete, per operation)

| Operation | Failure condition | Recoverable? | What the caller/user sees | Logged? |
|---|---|---|---|---|
| `SksCacheManager().getSingleFile(url)` inside `AssetSyncService._syncImages()` | Network error, 404, timeout | Yes — not written to the cache store on failure, so the next app-start's `getFileFromCache` check still misses and retries it (manifest hash check is irrelevant to this retry — it's driven by the per-URL cache-miss, not the hash) | Nothing user-visible; that one image simply isn't cached yet, falls back to its normal `CachedNetworkImage`/`AppImage.network` loading/placeholder behavior (same `SksCacheManager`, lazy on-demand fetch) wherever it's displayed | `debugPrint` inside `_syncImages()`'s own per-URL try/catch (new, shown above) |
| `AudioCacheService().downloadAndCache(url)` during sync | Network error, non-200, disk write failure | Yes — not marked in `syncedAudioUrls`, retried next pass | Nothing user-visible during sync; if the user tries to play that song before it's cached, `EnhancedAudioPlayerService._loadCurrentSong`'s existing stream-from-network fallback handles it (unchanged) | `debugPrint` inside `AudioCacheService`'s existing catch (unchanged) |
| `AudioProvider().initialize()` inside `_syncAudio` | No network at all (fresh install, first launch offline) | Fatal *for this sync pass only* — `_syncAudio` catches, logs, and returns; the whole `syncInBackground()` continues/finishes for images | Nothing user-visible; next app-start with connectivity retries | `debugPrint` added in `_syncAudio`'s try/catch |
| Manifest read (`SharedPreferences.getString`) returns corrupt/unparseable JSON | Rare (manual tampering, OS-level corruption) | Recoverable — treated identically to "no manifest yet" (first run), triggering a full re-check pass | Nothing user-visible; one extra sync pass worst case | `debugPrint`, non-fatal |
| `AudioRepository.fetchAllAudios`'s new disk-fallback read (`PersistentCacheService().get`) | Disk read fails (rare) or no prior successful fetch exists yet | Fatal for *that* call — falls through to the existing `return []` | `AudioProvider._error` is set (existing behavior) and the playlist UI shows its existing empty/error state (existing behavior) | `debugPrint`, unchanged severity |

No operation in this item ever touches `AuthState`/session data — Item 7 and
Items 1/2 are fixed in the same file (`api_service.dart` is untouched by Item 7;
`audio_repository.dart` is a different, session-unrelated file) but are otherwise
fully independent changes.

### Validation rules (external inputs)

- **CDN image URLs** (`CdnImages.syncableImageUrls`): compile-time constants, not
  user input — no runtime validation needed beyond "is a non-empty string," which
  the `.where((u) => u.isNotEmpty)` pattern already used for audio URLs is mirrored
  for consistency if iterating defensively.
- **`/api/audios` response** (`AudioModel.fromJson`): already validated by the
  existing model's `fromJson` (required fields throw if absent/wrong-typed, which
  `AudioRepository`'s existing try/catch around the whole fetch already contains) —
  unchanged by this design.
- **Manifest JSON** (own format, read back by `AssetSyncService`): treated as
  untrusted/possibly-stale on every read — every field access is null-safe with a
  "missing manifest" fallback (full re-check), never a thrown exception propagating
  out of `syncInBackground()`.

### Edge cases

- **User clears app storage / reinstalls**: manifest, `SksCacheManager`'s disk
  cache, and `AudioCacheService`'s `audio_cache/` directory are all gone together
  (they're all under the same app-data root) — next launch's hash-unchanged-but-
  cache-miss path (step 2 above) re-downloads everything exactly as a genuine first
  launch would, with no special-case code needed.
- **App killed mid-sync**: each asset is written to its final cache location only
  after a successful full download (existing `AudioCacheService`/`SksCacheManager`
  behavior — no partial files are left in a state that looks "cached" to
  `isCached`/cache-hit checks) — the manifest is only rewritten at the end of a pass,
  so an interrupted pass simply re-attempts whatever wasn't finished on the next
  launch, with no corrupt-manifest risk since the old manifest is only overwritten
  after the new one is fully computed in memory.
- **New `CdnImages` constant added in a future change but forgotten from
  `syncableImageUrls`**: that image is simply never bulk-synced ahead of time — it
  still loads normally (lazily, via `CachedNetworkImage`/`AppImage`) the first time
  a screen displays it online, same as before this feature existed; this is a
  silent-but-safe degradation, not a crash, and is called out in the list's own
  doc comment as the one maintenance step a future change must remember.
- **Known-broken placeholder URLs** (`blissCenter` etc.): never entering
  `syncableImageUrls` means `AssetSyncService` never requests them — if a future
  screen is ever wired to actually *display* one of these (none are today, confirmed
  "unreferenced anywhere else in `lib/`" per requirements.md), that screen's own
  `CachedNetworkImage` would still attempt and fail on its own, independent of this
  sync job; fixing that hypothetical is explicitly Out of Scope.

### Testability

- `CdnImages.syncableImageUrls` excludes the 5 placeholders: a pure list-membership
  unit test, no mocking needed.
- Manifest hash computation/comparison: pure function, unit-testable by feeding two
  different URL lists and asserting different hashes, same list twice gives the same
  hash.
- `_syncAudio`'s "skip if already cached" logic: unit-testable with a fake
  `AudioCacheService`/`AudioProvider` (both are already plain singletons, not
  behind an interface — testing this in isolation means either exposing a thin seam
  (a constructor-injectable `AudioCacheService`/`AudioProvider` pair, mirroring how
  `ImagePreloaderService` already exposes `@visibleForTesting
  debugPreloadRoundsStarted` as a test seam) or an integration-style test against
  the real singletons with a temp directory — this design adds the same kind of
  `@visibleForTesting` counters (`debugSyncRoundsStarted`, `debugAssetsSkippedAsCached`)
  to `AssetSyncService`, following `ImagePreloaderService`'s existing precedent
  exactly, so a test can assert "second run with an unchanged manifest skips N
  already-cached assets" without mocking the cache services themselves.
- **End-to-end** (not unit-testable, requires a real device/emulator run — this is
  the actual gate for Requirement 7's acceptance criteria): fresh install → online
  first launch → reach Home → inspect (via the `debugSyncRoundsStarted`/cache
  directories, or added debug logging) that critical images and at least one audio
  file are on disk with a manifest entry (Acceptance Criterion 10) → force-close →
  enable airplane mode → relaunch → confirm a previously-played song's audio plays
  from `AudioCacheService`'s cache (via the `AudioRepository` disk-fallback fix
  above feeding `AudioProvider`/`EnhancedAudioPlayerService`), a previously-cached
  CDN image renders instantly, and an API-only action shows the existing offline
  error instead of hanging (Acceptance Criterion 11) → relaunch online a second time
  with no manifest change, confirm no re-download via a debug counter (Acceptance
  Criterion 12).

---

## Cross-item invariant summary (who owns what)

| Invariant | Owner | Enforced where |
|---|---|---|
| Session is cleared only by explicit logout | `AuthState.logout()` | `auth_state.dart` — unchanged, already correct |
| A missing JWT never clears session data | `ApiService._getStoredJwt()` | `api_service.dart` — this design's Item 1/2 fix |
| Stale phone-user cache is discarded only at startup | `AuthState.initialize()` | `auth_state.dart` — unchanged, already correct |
| Exactly one login method is interactive at a time | `_LoginScreenState._otpStep` | `login_screen.dart` — new `AnimatedSize` gate |
| Footer stays flush/rounded/badged correctly | `MainScaffold._buildBottomNav` | `main_scaffold.dart` — decoration-only changes |
| Header title never renders illegibly | `MainScaffold._buildAppBar` | `main_scaffold.dart` — text-scale-compensated font size only; `NavigationToolbar` already bounds the title's layout width |
| iOS app identity matches "SKS" | `Info.plist` + `pubspec.yaml` | static config, no runtime code |
| Which assets are "already synced" | `AssetSyncService`'s manifest | `asset_sync_service.dart` — new, additive |
| Which bytes are actually on disk for an asset | `SksCacheManager` (images) / `AudioCacheService` (audio) | unchanged — `AssetSyncService` only triggers their existing download paths |
| Audio catalog metadata survives offline relaunch | `PersistentCacheService` via `AudioRepository` | `audio_repository.dart` — this design's necessary persistence fix |

## Non-functional verification

- **NFR-1 (no cold-start regression)**: `AssetSyncService.syncInBackground()` is
  called from the same non-awaited position as the two existing preload calls in
  `_preloadImages()` — it is never on `_performInitialization`'s/`_navigate`'s await
  chain, verified by reading `splash_screen.dart`'s control flow.
- **NFR-4 (Design_Tokens only)**: every new color in this design
  (`_darkenForBadge(colors.primary)`, the footer's unchanged existing colors,
  `AppFormField`'s unchanged `InputDecorationTheme`-sourced colors) derives from
  `DesignTokens.of(context).colors` or a deterministic function of it — no new `Color(0x...)` literal is introduced anywhere in this design.
- **NFR-5 (no new analyzer/test failures)**: no existing public API is removed;
  `AppFormField`'s two new parameters and `CdnImages.syncableImageUrls` are additive;
  `_forceLogoutDueToMissingToken`'s removal has exactly one call site (itself), so no
  other file references it (confirmed via the grep above) and its removal cannot
  introduce a dangling reference.

## Out of scope reaffirmed

Per requirements.md: no replacement of `SksCacheManager`/`AudioCacheService`/
`DataCacheService` with new technology (this design only adds the `AssetSyncService`
orchestration layer and one small `PersistentCacheService`-shaped persistence fix to
`AudioRepository`, both using existing infra as-is); no backend manifest endpoint
(client-only manifest, justified above); no replacement of the 5 placeholder CDN
constants with real IDs (only excluded from the sync list); no change to
`GuruJourneyPage`/`KalpataruPage`/`ChakraLandingPage`/`KundaliniSciencePage`/
`SplashScreen`'s fixed-palette exceptions; no deletion of `MeditationHistoryPage` or
any other dead code found during investigation.

## Responses to design-review.md findings (round 2)

All four findings were re-verified directly against source in this worktree
(not just re-read from the review) and addressed in this revision — none
backlogged or argued away:

1. **[HIGH] Missing `inputFormatters` on the migrated phone `AppFormField`** —
   confirmed: the prose promised the formatters but the code sample omitted
   them. Fixed by adding `inputFormatters:
   [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(10)]`
   directly to the "Item 3" code sample, so Requirement 3.3 ("all existing
   behavior preserved") is satisfied by the sample as written, not just by
   prose promising it elsewhere.

2. **[HIGH] Badge icon sizing defeated by `IconRegistry`'s 20-24lp clamp** —
   confirmed by re-reading `icon_registry.dart:96-123` and
   `app_icon_registry_init.dart:54-61`: `nav.meditation` has no
   `sizeException`, so both the original design's `medIconSize * 0.46` and
   today's shipped `medIconSize` are silently clamped to 20-24lp. Resolved by
   choosing option (a) from the review's three alternatives: added a
   `sizeException: IconSizeException(48.0, reason: ...)` to `nav.meditation`'s
   `IconMapping` — the first real use of a mechanism the Icon System already
   defines for exactly this case — and removed the now-meaningless
   `size: medIconSize * 0.46` from the `AppIcon` call site, since the exception
   always overrides any requested size. The badge-diameter math
   (`medIconSize * 0.78`) is unchanged; only the inner glyph's size source
   changed, from silently-ignored to explicit.

3. **[MEDIUM] Wrong `Contents.json` entry count, unaddressed orphaned PNGs** —
   confirmed by direct count: 19 entries (not 15), 21 PNGs on disk, 6 of them
   (`50x50`/`57x57`/`72x72` @1x/@2x) orphaned and unreferenced by
   `Contents.json`. Resolved by correcting the count in the design text,
   naming the 6 orphans explicitly, and deciding to delete them before running
   the generator (they are unreferenced legacy build assets, not app
   functionality, so this doesn't conflict with the "no functionality/code
   removed" constraint) so the jq/png-count verification step has a chance of
   passing rather than failing by construction.

4. **[MEDIUM] `AudioProvider` mischaracterized as a shared singleton** —
   confirmed by reading `audio_provider.dart` (plain constructor, no
   `factory`/static instance) and its three independent call sites
   (`main.dart`, `all_songs_page.dart`, `home_page.dart`). Resolved by
   rewriting the "Audio URL enumeration" prose to state plainly that
   `AudioProvider` is not a singleton, that `AssetSyncService`'s instance is
   disposable and locally-scoped, and that the real reason duplicate work is
   avoided is `AudioRepository.fetchAllAudios()` reading/writing through the
   singleton `DataCacheService`/`PersistentCacheService` underneath it. The
   proposed `_syncAudio()` code itself needed no change — only the design's
   explanation of why it's safe.

### Round 2 (this revision)

All four round-2 findings were re-verified directly against source — in two cases
(Findings 1 and 2) by actually running or simulating the exact code involved, not
just re-reading it — and addressed below; none backlogged or argued away.

1. **[HIGH] `title: Flexible(child: Text(...))` crashes every non-home `AppBar`** —
   confirmed by re-reading `navigation_toolbar.dart`/`app_bar.dart` from the
   installed Flutter SDK (3.38.5): `AppBar.title` sits inside `_AppBarTitleBox`, a
   `SingleChildRenderObjectWidget` using plain `BoxParentData`, not a `Flex` —
   `Flexible` cannot apply its `FlexParentData` there and throws
   `Incorrect use of ParentDataWidget` at runtime, exactly as the review's
   throwaway widget test showed. Fixed by dropping the `Flexible` wrapper entirely
   and keeping `title` as the plain, text-scale-compensated `Text(...)` it already
   is — `NavigationToolbar`'s own `_ToolbarLayout.performLayout` already bounds
   the title's available width from `leading`/`actions`, so no flex-based wrapper
   was ever needed. See the rewritten "Decision" subsection and Testability note
   under Item 6, which now also states the widget test must actually be run
   before this item is considered done.

2. **[MEDIUM] `Contents.json`/orphan-PNG narrative wrong for the installed
   `flutter_launcher_icons` 0.14.4** — confirmed by reading
   `~/.pub-cache/hosted/pub.dev/flutter_launcher_icons-0.14.4/lib/ios.dart`
   directly and simulating its `legacyIosIcons`/`createLegacyImageList` tables in
   isolation: with this project's `ios: true`/no-dark/no-tinted config, the
   generator writes the full 21-entry legacy PNG set (including the 3 sizes round
   1 called "orphans") and unconditionally rewrites `Contents.json` via
   `modifyDefaultContentsFile` → `createLegacyImageList`, producing **25** JSON
   entries (not 19, not 21 — `iphone`/`ipad` idioms share filenames at several
   sizes, so some files are referenced by two entries) that reference exactly
   **21** unique filenames, matching the 21 PNGs on disk with zero gaps. Fixed by
   rewriting the "Slot verification" subsection: dropped the now-pointless
   "delete the 6 orphans first" step, and replaced the wrong `19 == 19` /
   round-2-review's-own `21 == 21` targets with the source-simulated, correct
   check (21 files on disk, 25 `Contents.json` entries, 21 unique filenames
   referenced, verified by set equality rather than a raw count comparison).

3. **[MEDIUM] Source icon's alpha channel never addressed — App Store rejection
   risk** — confirmed via `file assets/images/Guruji_logo.JPG`: it is a 600×600
   RGBA PNG despite the `.JPG` extension, and `ios.dart`'s `createIcons()` ships
   an alpha-containing icon with only a console warning unless
   `remove_alpha_ios: true` is set, which this project's config didn't set.
   Fixed by adding `remove_alpha_ios: true` and `background_color_ios: "#FFFBF5"`
   (the same hex Android's `adaptive_icon_background` already uses) to
   `pubspec.yaml`'s `flutter_launcher_icons:` block, and adding an explicit
   no-alpha `file`-command check to Item 5's verification steps.

4. **[NIT] "11-14lp per side" margin doesn't match the design's own formulas** —
   confirmed by computing `(medIconSize * 0.78 - 48) / 2` across
   `medIconSize ∈ [90, 120]`: the real range is `[11.1, 22.8]`lp, not `11-14`.
   Fixed by correcting both occurrences of the stated range (the
   `IconSizeException`'s `reason` string and the prose paragraph) to
   "~11-23lp per side, wider on larger screens" — the feasibility conclusion
   (a clearly visible margin at every width) is unchanged; only the number was
   wrong.

## Responses to design-review.md findings (round 3)

All five findings were re-verified directly against source in this worktree and
addressed in this revision — none backlogged or argued away:

1. **[MEDIUM] Migrating the phone field to `AppFormField` silently drops "Done
   key submits OTP"** — confirmed: `login_screen.dart`'s current raw
   `TextFormField` wires `onFieldSubmitted: (_) { if (!_isLoading) _sendOtp(); }`
   (verified at the actual call site), and `AppFormField`'s full constructor
   (`app_form_field.dart`) exposes no `onSubmitted` parameter today, even though
   the underlying `FormBuilderTextField` supports `onSubmitted` natively. Fixed
   by adding a third additive, optional `AppFormField` parameter —
   `final ValueChanged<String?>? onSubmitted;` — threaded into
   `_AnnouncingFormField`'s `FormBuilderTextField(onSubmitted: widget.onSubmitted)`,
   and wiring `onSubmitted: (_) => _isLoading ? null : _sendOtp()` at the Item 3
   code sample's call site, plus a new edge case and a new testability note
   covering it (`tester.testTextInput.receiveAction(TextInputAction.done)`).
2. **[NIT] Item 4 restates `nav.meditation`'s current rendering less precisely
   than requirements.md** — confirmed by reading `icon_registry.dart`'s
   `_placeholderIcon`: all 5 bottom-nav ids, including `nav.meditation`, are
   intercepted by `_temporaryNavPlaceholders` before the `phosphorName` lookup
   ever runs, so today's rendered icon is always `Icons.spa`/`Icons.spa_outlined`
   regardless of the `IconMapping`'s configured library. Fixed by rewriting the
   "Decision: circular badge..." opening paragraph to state this precisely,
   matching requirements.md's Item 4.4 wording, and noting explicitly that the
   badge/sizing fix is unaffected by which of the two ever paints.
3. **[NIT] "Siva Kundalini Sadhana" is 22 characters, not 23** — confirmed with
   `len('Siva Kundalini Sadhana') == 22`. Fixed by correcting the stated count in
   Item 6's opening paragraph.
4. **[NIT] Item 6's verification only covers 360×640, not the requirement's
   stated ≥320pt floor** — confirmed: Requirement 6.1's absolute floor is 320pt,
   but the design's worked example and widget-test viewport were both 360×640.
   Fixed by adding an explicit 320lp-width derivation (available width ≈162lp,
   rendered title font 16.0, ≈18.4 of 22 characters visible before the ellipsis,
   vs. ≈20.4 at 360lp) to Item 6's opening paragraph, and parameterizing the
   Testability widget test over both `Size(320, 640)` and `Size(360, 640)`
   instead of only the latter.
5. **[NIT] Item 7's offline-action example names a method that doesn't exist** —
   confirmed: `createMeditationSession` does not exist in `api_service.dart`; the
   real method is `recordMeditationSession` (`api_service.dart:1026`). Fixed by
   replacing the wrong name with the real one, with its line reference, in
   Item 7's "Offline-detection and fallback" subsection.

## Responses to design-review.md findings (round 4)

All four findings were re-verified directly against source in this worktree
(including re-reading `app_form_field.dart`'s constructor and
`audio_repository.dart`'s exact variable names/line numbers, not just trusting the
review's citations) and addressed in this revision — none backlogged or argued
away:

1. **[MEDIUM] Migrating the phone field to `AppFormField` drops the
   previously-typed number across an OTP-step round trip** — confirmed:
   `AppFormField` has no `controller` parameter (re-read the full constructor in
   `app_form_field.dart`), so the only link to `_phoneController` in the prior
   sample was the one-way `onChanged`, and `_buildPhoneInputStep()`'s subtree is
   fully disposed/recreated (distinct `ValueKey`) when the user goes phone → OTP
   → back to phone — the field would render empty on return, a regression against
   Requirement 3.3. Fixed by adding `initialValue: _phoneController.text` to the
   Item 3 `AppFormField` call site, with an inline comment explaining why it's
   required (controller-mode `TextFormField` survives this round trip for free;
   `AppFormField`'s field only seeds from `initialValue` once, at `State`
   creation).
2. **[MEDIUM] Item 7's `AudioRepository` disk-persistence fix was one
   variable-substitution away from silently never working** — confirmed by
   re-reading `audio_repository.dart:95-103`: `audioList` (`List<dynamic>`, raw
   JSON) and `audios` (`List<AudioModel>`, parsed, the variable
   `DataCacheService().set` already caches) are both in scope at the insertion
   point, `PersistentCacheService.set` calls bare `jsonEncode` with no
   `toEncodable`, and the surrounding prose's repeated "a `List<AudioModel>`"
   framing made `audios` — the variable that would throw if passed directly —
   read as the natural one to substitute. Fixed two ways: (a) the code sample
   itself no longer reuses `audioList`; it now maps `audios.map((a) =>
   a.toJson()).toList()` explicitly, which is correct regardless of which
   in-scope variable an implementer reaches for (verified `AudioModel.toJson()`
   exists, `audio_model.dart:57`), and (b) an explicit inline comment at the call
   site and a preceding paragraph spell out why `audioList` alone and `audios`
   alone would each be wrong/risky, so the fix is substitution-proof rather than
   relying on the sample being transcribed byte-for-byte.
3. **[NIT] "`_saveTokenPairFromResponse` writes `cached_user_data`/
   `cached_auth_token`" is inaccurate** — confirmed by re-reading
   `_saveTokenPairFromResponse` (`api_service.dart:543-565`) and grepping the file:
   it writes only to `SecureStorageService` (the JWT pair); the only place either
   `SharedPreferences` key appears in `api_service.dart` is inside the deleted
   `_forceLogoutDueToMissingToken`. Fixed by rewording the Item 1/2 "Fix"
   subsection's closing sentence to state plainly that no `ApiService` method
   writes those two keys at all, before or after this fix, and that
   `AuthState.setUser()`/`_persistUser()` is the sole app-wide writer.
4. **[NIT] Item 3's "two spacers (20/16)" accounting for the Google-button
   `AnimatedSize` wrapper was confusing** — confirmed: the region has three
   spacers (`20`, `20`, `16`), and the code sample correctly folds only the two
   `20`s into the new wrapper, leaving the trailing `16` as an unconditional
   sibling — but the parenthetical's "20/16" wording read as if the `16` were
   folded in too. Fixed by rewording the parenthetical to state explicitly which
   two spacers are folded in (the pair around the divider) and that the trailing
   `SizedBox(height: 16)` before "Skip for now" stays an unconditional sibling,
   unaffected by `_otpStep`.

## Responses to design-review.md findings (round 5, this revision)

One HIGH finding, re-verified directly against source (including the installed
`flutter_cache_manager` package version actually locked by `pubspec.lock`, not an
assumed/latest version) and addressed below; not backlogged or argued away:

1. **[HIGH] Item 7's image-sync path called a private `ImagePreloaderService`
   method from a different file, with no `BuildContext` available to supply its
   required parameter** — confirmed on both counts by re-reading
   `lib/core/services/image_preloader_service.dart`: `_preloadImage` is
   leading-underscore private (Dart privacy is per-file, so
   `asset_sync_service.dart` cannot call it regardless of any import), and its
   signature is `_preloadImage(BuildContext context, String imageUrl)` —
   `precacheImage(imageProvider, context)` internally requires a real context,
   and `AssetSyncService.syncInBackground()` (fire-and-forget, called from
   `SplashScreen` with nothing passed in) never has one. This would have been a
   compile error, not a runtime bug, blocking the entire bulk-image-download
   half of Item 7 and undermining Acceptance Criteria 10 and 12. Fixed by
   dropping the `ImagePreloaderService`/`_preloadImage` dependency entirely for
   this path and routing directly through `SksCacheManager`'s own public,
   context-free `CacheManager` API — verified against the exact installed
   version (`flutter_cache_manager-3.4.1`, confirmed via `pubspec.lock`'s locked
   sha256 matched against each cached version's hash file, not assumed to be the
   newest one on disk): `getFileFromCache(key)` for the existence check and
   `getSingleFile(url)` for the download-and-cache step, both declared public
   and parameterless beyond the URL/key in `cache_manager.dart`. Added a
   concrete `_syncImages()` method under "Manifest format and update-check
   strategy" implementing this, rewrote steps 2/3 of the hash-check list to
   reference it instead of "`_preloadImage`," updated the `AssetSyncService`
   class skeleton's `syncInBackground()` comment to name `_syncImages`/
   `_syncAudio` as its two sub-passes, and rewrote the Error Handling table's
   first row to name `SksCacheManager().getSingleFile(url)` as the failing
   operation and `_syncImages()`'s own try/catch as the log site. This still
   writes into the exact same `SksCacheManager` disk bucket every
   `AppImage.network`/`CachedNetworkImageProvider` call already reads from
   (Requirement 7.1's "no second on-disk cache directory" holds), and
   `ImagePreloaderService` itself is untouched — it keeps warming its own
   critical/all-images lists from `SplashScreen` exactly as it does today,
   independent of `AssetSyncService`.
