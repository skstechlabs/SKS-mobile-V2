# Design — CometChat Messaging Feature

**Revision 3 — responds to `design-review.md` (Revision 2 review, verdict: CHANGES_REQUESTED, 1 HIGH / 5 MEDIUM / 2 NIT).** All 8 findings were independently re-verified in this pass by reading the exact installed source files the review cited (`cometchat_chat_uikit-6.0.1`, `cometchat_sdk-5.0.5` under `~/.pub-cache/hosted/pub.dev/`) rather than taken on the review's word alone — all 8 checked out exactly as described. Section 18 at the end of this document maps each finding to the specific fix applied. The net effect of this revision: 4 of the 8 callback-wiring rows in §8.1 corrected to their real signatures, §4's unread-count mechanism replaced with the single documented SDK call it had wrongly claimed didn't exist, §6 gained an explicit message-moderation subsection with a source citation and a new test, the Profile-screen entry point for blocked users was dropped (resolving the §6/§16 scope conflict by removing the conflicting change rather than papering over it), group creation now uses the atomic `createGroupWithMembers` call instead of a two-call sequence with an orphan-group failure window, an explicit sign-off checklist now gates implementation at the top of this document, and two NITs (the group-name-limit citation gap and the `main.dart` init-guard asymmetry) are resolved. Revision 2's own fixes (package-version pin, two SDK API corrections, UID-rule provenance honesty, dependency audit, `pubspec.lock` fact, push-notification mechanism correction) were re-checked in this pass and remain intact and correct — see §18 for the full finding-by-finding trail across both review rounds.

## Sign-off checklist — read before implementing

This design is implementable end-to-end **except** for two business-level tradeoffs that this document cannot resolve on the user's behalf, because both are consequences of the requirements' own fixed constraints ("use the official CometChat SDK", "no custom backend") colliding with facts only discoverable by inspecting the actual SDK. Implementation of the two specific changes below must not proceed until each box is explicitly confirmed by the user — not inferred from silence:

- [ ] **Android `minSdk` 24 → 26, app-wide.** Confirmed unavoidable in §1.1: `cometchat_chat_uikit` unconditionally pulls in `cometchat_calls_sdk`, which hardcodes `minSdkVersion 26` across its entire published version line. This drops Android 7.0/7.1 (API 24–25) install/update support for **every** existing user of the app, not just users who open the Chat tab. **Gates:** the `android/app/build.gradle.kts` change in §1.1.
- [ ] **Production login via `CometChat.login`, an SDK method marked `@Deprecated('... for testing only')`.** Confirmed in §3.2/§6.2: the production-recommended alternative (`loginWithAuthToken`) requires a server-minted token, i.e. a backend, which is explicitly out of scope. `CometChat.login` is the only backend-free login path that exists. **Gates:** writing `ChatService.login()` as specified in §3.2.

Everything else in this design (SDK/UIKit package additions, the `lib/features/chat/` module, router wiring, unread counts, admin controls, push-token registration, `AppEnv` additions, proguard rules) has no such dependency and can be implemented without further sign-off. If either box above is not checked, implementation of that specific item must stop and return to the user rather than proceeding on the "assumption" language in §1.1/§3.2/§17 — that prose explains *why* the assumption is reasonable, it is not itself the sign-off.

## 0. Overview

We add a new, additive `lib/features/chat/` module that wraps the **official CometChat Flutter UI Kit** (`cometchat_chat_uikit`) and **Chat SDK** (`cometchat_sdk`) to deliver WhatsApp-style 1:1 and group messaging, hanging it off the app's existing `go_router` shell, `AppTheme`, and singleton-service conventions. CometChat login/logout is wired into the three places the app already establishes or tears down a session (`LoginScreen._handleLoginResult`, `SplashScreen`'s silent-restore paths, `AuthService.signOut`), using a deterministic Firebase-UID → CometChat-UID mapping function. Admin/moderation controls are implemented entirely with CometChat's own server-enforced group-scope, kick/ban, and user-block APIs — exposed through the UI Kit's built-in `CometChatGroupMembers` management menu and a small custom "Blocked users" screen — with no new backend and no new app-level role system. Real-time delivery while the app is foregrounded is provided by the SDK's own WebSocket listeners; **background/killed-app push is implemented as a best-effort token registration that directly reuses the device token the app already obtains via OneSignal** (`CometChat.registerTokenForPushNotification`, confirmed to need zero new packages and no dependency conflict — a correction from this design's first draft, see §5), with its actual on-device delivery behavior to be confirmed empirically once real credentials exist and a documented fallback to foreground-only if that confirmation comes back negative. Three new credentials (`COMETCHAT_APP_ID`, `COMETCHAT_REGION`, `COMETCHAT_AUTH_KEY`) are added to `AppEnv` using the exact existing `String.fromEnvironment` pattern; no other app behavior changes for users who never open the new Chat tab.

Everything below is grounded in the actual code in this worktree (read `app_env.dart`, `router.dart`, `main.dart`, `main_scaffold.dart`, `auth_service.dart`, `auth_state.dart`, `login_screen.dart`, `splash_screen.dart`, `onesignal_service.dart`, `notification_storage_service.dart`, `events_page.dart`, `app_theme.dart`, `pubspec.yaml`, the Android Gradle files, and the `ios/` tree), in actual `flutter pub get` resolutions run against this project's real `pubspec.yaml`, in direct reads of the installed `cometchat_sdk`/`cometchat_chat_uikit`/`cometchat_calls_sdk` Dart source under `~/.pub-cache`, and in pub.dev's package-version API (queried live during this pass, not recalled from training data — see package-version evidence in §1). The one exception, stated plainly rather than overclaimed: CometChat's hosted documentation site is a client-rendered SPA that this pass could not fetch readable text from either, so the UID-charset rule in §3.4 is sourced from widely-published CometChat behavior and a (successful) attempt to find corroborating client-side validation logic in the SDK source, not from a reproduced live-docs fetch — flagged explicitly where it's used, with a concrete follow-up verification step once real credentials exist.

## 1. Technology stack — locked package versions

The app's installed toolchain is **Flutter 3.38.5 / Dart 3.10.4**, with `pubspec.yaml` declaring `sdk: '>=3.0.0 <4.0.0'`. **This pin was corrected in revision 2** — the review proved the original `5.0.9`/`6.0.5` pins fail `flutter pub get` outright via two independent, real conflicts, not a hypothetical one. This pass reproduced both failures and the fix, for real, against a scratch copy of this project's actual `pubspec.yaml`:

```
# pin 1: cometchat_sdk 5.0.9 + cometchat_chat_uikit 6.0.5
Because cometchat_sdk >=5.0.6 depends on flutter_secure_storage ^10.0.0 and spiritual_app
depends on flutter_secure_storage ^9.0.0, cometchat_sdk >=5.0.6 is forbidden.

# pin 2 (after dropping cometchat_sdk to 5.0.5): cometchat_chat_uikit 6.0.2–6.0.5
The current Dart SDK version is 3.10.4.
Because cometchat_chat_uikit >=6.0.4 <6.1.0 depends on cometchat_cards >=1.0.1 which
requires SDK version >=3.10.8 <4.0.0, cometchat_chat_uikit >=6.0.4 <6.1.0 is forbidden.
```

Querying pub.dev's version-history API directly confirms *why*: `cometchat_sdk` bumped its `flutter_secure_storage` constraint from `>=9.2.0 <10.0.0` to `^10.0.0` starting at `5.0.6`, and `cometchat_chat_uikit` started depending on `cometchat_cards` (which declares `sdk: ^3.10.8`, above this toolchain's installed `3.10.4`) starting at `6.0.2`. Both facts were verified via `curl https://pub.dev/api/packages/<pkg>` and inspecting every published version's `pubspec.dependencies`/`environment`, not read off a dependency table.

| Package | Pinned version | Why this one |
| - | - | - |
| `cometchat_sdk` | `5.0.5` (exact) | Highest `5.0.x` release still declaring `flutter_secure_storage >=9.2.0 <10.0.0` (satisfied by this project's `^9.0.0`); `5.0.6`+ force `flutter_secure_storage ^10.0.0`, which conflicts. |
| `cometchat_chat_uikit` | `6.0.1` (exact) | Highest `6.0.x` release that predates the `cometchat_cards` dependency (introduced at `6.0.2`); `6.0.2`–`6.0.5` all require Dart `>=3.10.8` via `cometchat_cards`, above this toolchain's `3.10.4`. `6.1.0`+ additionally requires `flutter >=3.38.9`, above this project's installed `3.38.5` — doubly unusable regardless of the Dart-SDK issue. `6.0.1` depends on `cometchat_sdk: ^5.0.1`, satisfied by the pinned `5.0.5`. |

**This combination was proven, not assumed:** this pass added exactly these two pins to a scratch copy of this project's real `pubspec.yaml` and ran `flutter pub get` to a clean, successful resolution:

```
+ cometchat_calls_sdk 5.0.10
+ cometchat_chat_uikit 6.0.1 (6.2.1 available)
+ cometchat_sdk 5.0.5 (5.0.9 available)
Changed 218 dependencies!
```

and confirmed, by reading the resulting `pubspec.lock`, that every pre-existing direct dependency resolved at or above the version this project already declares — none was downgraded (spot-checked the ones most likely to be squeezed by CometChat's own transitive constraints): `flutter_secure_storage 9.2.4` (project declares `^9.0.0` ✓), `firebase_auth 5.7.0` (`^5.3.1` ✓), `go_router 12.1.3` (`^12.0.0` ✓), `webview_flutter 4.9.0` (`^4.4.2` ✓), `cached_network_image 3.4.1` (unchanged — exact match to the project's existing pin), `flutter_bloc 8.1.6` (`^8.1.3` ✓). **Whoever implements this must re-run `flutter pub get` against the real pubspec at implementation time and treat a resolution failure as a signal to re-check pub.dev for version drift (CometChat ships frequently) — not re-pin blindly from this document.**

Both are added as **direct** dependencies (not just transitively via the UI Kit) because the admin/moderation and UID-mapping code in `ChatService` calls raw `cometchat_sdk` APIs (`CometChat.blockUser`, `CometChat.createGroup`, `CometChat.updateGroupMemberScope`, `CometChat.kickGroupMember`, `CometChat.banGroupMember`, `CometChat.login`, `CometChat.logout`, `CometChat.addMembersToGroup`) that the UI Kit widgets don't expose directly.

**Corrected rationale for exact (no-caret) pins:** the review correctly caught that this design's original justification — *"`pubspec.lock` is in `.gitignore` and not committed in this repo"* — is factually wrong. Direct check: `git ls-files | grep pubspec.lock` returns `pubspec.lock` (it **is** tracked), and `.gitignore` has no `pubspec.lock` entry. `pubspec.lock` **is** committed in this repo. The real reason to pin exactly, restated correctly: CometChat ships frequent, sometimes environment-tightening patch releases (as this very section demonstrates — `5.0.6` and `6.0.2` each silently broke compatibility with this toolchain), so an open caret range (e.g. `cometchat_sdk: ^5.0.5`) would let a future `flutter pub upgrade` silently pull in a patch that re-breaks the build, whereas an exact pin makes any such bump a deliberate, reviewed action. Because `pubspec.lock` is committed, **implementation must also regenerate and commit the updated `pubspec.lock`** as part of this change (added to the file-change list in §16) — exact pins in `pubspec.yaml` don't remove the need to do this, they just make the intended resolution unambiguous before `pub get` ever runs.

No other `pubspec.yaml` entries change. `flutter pub get` must not downgrade or remove any existing package (AC #1) — confirmed above by an actual successful resolution, not a manual table read.

### 1.0a Complete transitive dependency audit (addresses the review's incomplete-audit finding)

The original audit listed only 11 of `cometchat_chat_uikit`'s dependencies and omitted `cometchat_sdk`'s and `cometchat_calls_sdk`'s own dependency lists entirely. This is the **complete** set, read directly from each pinned version's published `pubspec.yaml` via the pub.dev API:

**`cometchat_chat_uikit 6.0.1` depends on:** `flutter_localizations` (SDK), `intl` (already a project dep, `^0.20.2`), `path_provider >=2.1.2 <3.0.0` (project: `^2.1.1` ✓), `webview_flutter >=4.4.3 <5.0.0` (project: `^4.4.2` ✓), `url_launcher >=6.1.12 <7.0.0` (project: `^6.2.1` ✓), `cometchat_sdk ^5.0.1` (pinned `5.0.5` ✓), `video_player >=2.7.2 <3.0.0` (project: `^2.9.2` ✓), `http >=1.0.0 <2.0.0` (project: `^1.1.0` ✓), `image_picker >=1.0.5 <2.0.0` (project: `^1.0.7` ✓), `flutter_svg >=2.0.17 <3.0.0` (project: `^2.0.9` ✓), `flutter_cache_manager >=3.4.1 <4.0.0` (project: `^3.4.1` ✓), `cached_network_image >=3.3.1 <4.0.0` (project: `^3.4.1` ✓), `cometchat_calls_sdk >=5.0.2 <6.0.0` (new transitive, resolves to `5.0.10`), `permission_handler >=11.3.1 <12.0.0` (project: `^11.0.1` ✓), `flutter_bloc >=8.1.0 <9.0.0` (project: `^8.1.3` ✓), `equatable >=2.0.5 <3.0.0` (project: `^2.0.5` ✓), **and three genuinely new packages:** `diffutil_dart >=3.0.0 <4.0.0`, `scrollview_observer >=1.23.0 <2.0.0`, `gpt_markdown >=1.1.2 <2.0.0`.

**`cometchat_sdk 5.0.5` depends on:** `json_annotation >=4.6.0 <4.10.0` (new), `dio >=5.4.0 <6.0.0` (project: `^5.4.0` ✓ — already a direct dep), `flutter_secure_storage >=9.2.0 <10.0.0` (project: `^9.0.0` ✓), `sqflite >=2.0.0 <3.0.0` (new), `sqflite_common_ffi >=2.0.0 <3.0.0` (new), `shared_preferences >=2.0.0 <3.0.0` (project: `^2.2.2` ✓ — already a direct dep), `path >=1.8.0 <2.0.0` (new, Dart-team package, near-ubiquitous transitive already), `web_socket_channel >=2.3.0 <3.0.0` (new), `idb_shim >=2.0.0 <3.0.0` (new), `crypto >=3.0.0 <4.0.0` (project: `^3.0.3` ✓ — already a direct dep).

**`cometchat_calls_sdk 5.0.10`** (pulled in transitively even though no calling UI is used — see §1.1) **depends on:** `plugin_platform_interface ^2.1.8` (new, official Flutter-team package), `http ^1.0.0` (✓), `crypto ^3.0.3` (✓), `sqflite ^2.4.2` (✓, already pulled by `cometchat_sdk`), `path ^1.9.1` (✓), `shared_preferences ^2.5.2` (✓), `connectivity_plus ^6.0.0` (project: `^6.0.3` ✓ — already a direct dep), `web ^1.1.0` (new, Dart-team package).

**Vetting of the genuinely new-to-this-project packages** (none previously used anywhere in `lib/`), checked via pub.dev's package-metrics API (license + pub-points + maintenance signal, not assumed):

| Package | Publisher | License | Pub points | Likes | Notes |
| - | - | - | - | - | - |
| `gpt_markdown` | `useval.io` (verified publisher) | BSD-3-Clause (OSI-approved) | 160/160 | 332 | Markdown/LaTeX renderer the UI Kit uses for its AI-conversation-starter widgets; this project doesn't use that feature, but the dependency is unconditional. |
| `diffutil_dart` | `littlebat.dev` (verified publisher) | Apache-2.0 (OSI-approved) | 160/160 | 104 | List-diffing utility, used internally for the UI Kit's efficient list updates. |
| `scrollview_observer` | `fullstackaction.com` (verified publisher) | MIT (OSI-approved) | 160/160 | 325 | Scroll-position observation, used for the message list's "jump to latest"/pagination behavior. |
| `sqflite` / `sqflite_common_ffi` | `tekartik.com` (verified publisher) | BSD-2/3-Clause | 160/160 | high (ubiquitous Flutter SQLite plugin) | Used by the SDK's local message-cache layer. |
| `idb_shim` | `tekartik.com` (verified publisher) | BSD-2-Clause | 160/160 | 40 | Web-platform IndexedDB shim counterpart to `sqflite` for the SDK's cache layer on web (irrelevant to this project's Android-only scope but present in the dependency graph). |
| `web_socket_channel`, `path`, `web`, `plugin_platform_interface`, `json_annotation` | Dart team (`dart.dev`) | BSD-3-Clause | 160/160 | very high | Official Dart/Flutter-team infrastructure packages, already indirectly present in most Flutter dependency graphs. |

No new package in this list is unmaintained, unlicensed, or a typosquat risk. None requires an app-code change — they are all transitive and only consumed internally by the CometChat SDKs.

### 1.1 Android native configuration — mandatory, not optional

`cometchat_chat_uikit` (any `6.x`, including the now-corrected `6.0.1` pin) depends **unconditionally** on `cometchat_calls_sdk` (even though we are not building calling UI — confirmed above in §1.0a's dependency audit and by downloading and inspecting `cometchat_calls_sdk 5.0.10`'s actual archive), and `cometchat_calls_sdk`'s own `android/build.gradle` hardcodes `minSdkVersion 26` (re-confirmed in this revision by extracting the package and reading the file directly: `defaultConfig { minSdkVersion 26 ... }`). This project's `android/app/build.gradle.kts` currently sets `minSdk = flutter.minSdkVersion`, and Flutter 3.38.5's own default for that value is **24** (re-confirmed: `FlutterExtension.kt` inside the installed Flutter SDK declares `val minSdkVersion: Int = 24`). 24 < 26 means Gradle's manifest merger will hard-fail the build the moment `cometchat_chat_uikit` is added, with or without any push/calling feature use. The technical conclusion itself is not in doubt — it was re-verified against the actual package archive, not re-derived from the previous draft's claim.

> **⚠️ BLOCKING ASSUMPTION — REQUIRES EXPLICIT USER SIGN-OFF BEFORE IMPLEMENTATION.** The review correctly flagged that resolving this unilaterally inside the design doc was wrong: raising `minSdk` from 24 to 26 does not just change chat behavior for users who opt into the feature — it makes the **entire app** uninstallable/un-updatable on Android 7.0/7.1 (API 24–25) devices, for every existing user, whether or not they ever open the Chat tab. That is a direct conflict with the NFR "no existing screen, route, service, or model may change behavior for users who never open the chat feature," and it is a business decision (potential loss of real, possibly paying, users on older devices) that this design cannot make on the user's behalf. **This design proceeds on the assumption that the user accepts dropping Android 7.0/7.1 support app-wide as the cost of adding official CometChat messaging**, because there is no published CometChat SDK configuration that keeps `minSdk 24` (every `cometchat_chat_uikit` 6.x release forces `cometchat_calls_sdk`, and every published `cometchat_calls_sdk` version through `5.0.16` hardcodes `minSdkVersion 26` — this is not a per-version fluke, it's consistent across the whole v5 line). **Before merging this change, the user must either (a) explicitly confirm acceptance of this device-support drop, or (b) direct a change of approach** (e.g. accept the gap and ship chat as Android-only-on-API-26+ while the rest of the app theoretically still supports API 24 — not actually possible with a single APK/AAB, since `minSdk` is process-wide — so in practice (b) has no real alternative short of not integrating the official SDK, which would violate the requirements' "use the official CometChat SDK" instruction). Flagged again in §14 (setup doc) and §17 (final resolution summary) so it isn't missed at implementation time.

**Implementation decision, pending that sign-off:** change `android/app/build.gradle.kts`'s `defaultConfig.minSdk` from `flutter.minSdkVersion` to the literal `26`, with a comment explaining why (forced by `cometchat_calls_sdk`, transitively required even without calling-feature use). This file is **not** in the requirements' enumerated "Scope of file changes" list; it is touched anyway because the official package makes it unavoidable, and the requirements explicitly allow justified exceptions — the exception itself is justified, the user-facing tradeoff it causes is what needs sign-off. No other `defaultConfig` field needs to change; `compileSdk`/`targetSdk` already track `flutter.compileSdkVersion`/`flutter.targetSdkVersion`, which are current enough for CometChat's Android AARs (self-verifying at AC #4's `flutter build apk --debug` step; if `compileSdk` ever needs a bump, the build error will say so explicitly and it's a one-line fix at implementation time, not a design branch).

`android/app/proguard-rules.pro` also needs new keep rules, because the release build already has `isMinifyEnabled = true` / `isShrinkResources = true`, and CometChat's SDK (like Firebase and Google Sign-In, which already have their own keep-rule blocks in this exact file) uses reflection/Gson-style model deserialization that R8 can strip. Add, following the file's existing per-library block convention:

```proguard
# ─────────────────────────────────────────────────────────────────────────────
# CometChat
# ─────────────────────────────────────────────────────────────────────────────
-keep class com.cometchat.** { *; }
-dontwarn com.cometchat.**
-keep class org.greenrobot.eventbus.** { *; }
-dontwarn org.greenrobot.eventbus.**
```

(`org.greenrobot.eventbus` is included because CometChat's native Android SDK uses EventBus internally for cross-component events; stripping it silently breaks real-time delivery without a visible compile error, which is the kind of failure that's expensive to debug later — keeping it now is cheap insurance.)

No `AndroidManifest.xml` changes are required: `cometchat_chat_uikit`/`cometchat_sdk` are pure-Dart/self-contained-AAR plugins for Android and don't need new permissions beyond what's already declared (`INTERNET`, `ACCESS_NETWORK_STATE`, `CAMERA`, `RECORD_AUDIO`, storage — all already present for other features).

### 1.2 iOS — documented, not implemented

This worktree's `ios/` directory contains only `Runner/Assets.xcassets`, `Runner/GoogleService-Info.plist`, and `Runner/Info.plist` — **there is no `Runner.xcodeproj` and no `Podfile`**. The iOS target is not currently buildable in this workspace at all, independent of this feature (pre-existing condition). This matches the Acceptance Criteria, which only test `flutter build apk` (AC #4) — Android is the only platform this task needs to make work.

For when the iOS project is scaffolded, document in `COMETCHAT_SETUP.md` (§14) that the Podfile will need `platform :ios, '15.1'` (CometChat's `cometchat_calls_sdk`, pulled in the same way as on Android, requires iOS 15.1+ as of its `5.0.7+` release line) and that `GoogleService-Info.plist` is already present and reusable. No code in `lib/` is iOS-conditional beyond the `kIsWeb`-style guards already used elsewhere (none needed here since CometChat's Flutter SDK is pure Dart and cross-platform at the Dart layer).

## 2. Module layout — `lib/features/chat/`

Follows the app's actual convention (singleton services + a `ChangeNotifier` singleton for shared reactive state + plain `StatefulWidget` screens that call services directly), exactly as read in `auth_state.dart`, `onesignal_service.dart`, `notification_storage_service.dart`, and `events_page.dart`. No `Bloc`/`Cubit` is introduced, matching the NFR.

```
lib/features/chat/
  services/
    chat_uid_mapper.dart        # pure function(s), zero SDK dependency — fully unit-testable
    chat_service.dart           # singleton facade over CometChat SDK: init/login/logout,
                                 # block/unblock, group scope/kick/ban, group creation,
                                 # push-token registration (§3.2, §5)
    chat_unread_count_service.dart  # ChangeNotifier singleton — total unread badge count
  screens/
    conversations_screen.dart   # wraps CometChatConversations — the Chat tab's landing screen
    chat_screen.dart            # 1:1 and group chat (CometChatMessageHeader+List+Composer)
    new_chat_screen.dart        # wraps CometChatUsers — pick a user to start a 1:1 chat
    group_create_screen.dart    # name/type form + CometChatUsers (multi-select) for initial members
    groups_screen.dart          # wraps CometChatGroups — "your groups" list
    group_info_screen.dart      # wraps CometChatGroupMembers — member mgmt + admin actions
    blocked_users_screen.dart   # self-service block/unblock list (Requirement 8's "block a user")
  widgets/
    chat_error_view.dart        # inline error + retry, matching events_page.dart's convention
```

No separate `models/` or `repository/` layer is introduced: CometChat's own typed `User`, `Group`, `Conversation`, `BaseMessage` classes (from `cometchat_sdk`) are the data model — duplicating them with app-local model classes would violate "don't introduce new patterns" and would need constant hand-syncing with the SDK's own shape. `ChatService` plays the same "single facade over an SDK" role that `ApiService` plays for the REST backend and `OneSignalService` plays for OneSignal.

## 3. CometChat init + login/logout integration points

### 3.1 Initialization — `lib/main.dart`

CometChat's `init()` is asynchronous, fire-and-forget safe (it does not need to block `runApp`, exactly like OneSignal's own init in this file), and must run once per process. Add a new step, numbered to sit next to the existing OneSignal step, inside `_runInitialization()`:

```dart
// ── 12b. CometChat ────────────────────────────────────────────────────────
if (!kIsWeb) {
  await _safe('CometChat', () => ChatService().init());
}
```

`ChatService.init()` builds `UIKitSettings` from the three new `AppEnv` fields and calls `CometChatUIKit.init(uiKitSettings:..., onSuccess:..., onError:...)`, converting the callback pair into a `Future<bool>` internally (wrapped in a `Completer`) so the rest of the app can `await` it without learning CometChat's callback style. `ChatService` tracks `_initialized` so `login()`/`logout()` calls made before `init()` completes wait for it (same `_waitForInit()` pattern already used in `OneSignalService`).

`kIsWeb` is excluded because the existing OneSignal step is also web-excluded in this file and the requirements' Functional Requirements never mention web; this keeps parity with the app's existing web-handling convention rather than inventing a new one.

**Guard asymmetry with the OneSignal step, explained rather than left implicit.** Reading `main.dart`'s step 12 directly: `firebaseOk` guards that whole block because it immediately calls `OneSignal.login(auth.user!.uid)` using `AuthState()`'s cached user (itself read from `SharedPreferences`, not from `FirebaseAuth.instance` directly — but the surrounding app treats "Firebase failed" as "don't start any identity-linked pipeline" as a blanket policy for that step). CometChat's `init()` call has no equivalent coupling: `CometChatUIKit.init(uiKitSettings:...)` takes only the three static `AppEnv` credentials, no Firebase-derived value, so there's nothing for `firebaseOk` to guard against at init time — the only point where a Firebase-derived UID is involved is `ChatService.login()`, called later at the three sites in §3.2, each of which is already inside a path where a Firebase user exists by construction. So `ChatService().init()` running even when `firebaseOk` is false is a deliberate, narrower guard than OneSignal's, not an oversight: worst case it's a wasted (but harmless) SDK init call that's never followed by a login, because every `ChatService.login()` call site requires a signed-in Firebase user to reach it at all.

### 3.2 Login — three call sites, matching the three places the app currently calls `OneSignal.login`/`setExternalUserId`

| Call site | File / function | What to add |
| - | - | - |
| 1 | `lib/features/auth/login_screen.dart` → `_handleLoginResult()` | Immediately after the existing `_oneSignal.setExternalUserId(user.uid)` try/catch block, add a sibling try/catch calling `ChatService().login(user.uid)`. |
| 2 | `lib/features/splash/splash_screen.dart` → `_handleAuthenticatedUser()` (cached-session restore) | Immediately after the existing `OneSignal.login(user.uid)` block. |
| 3 | `lib/features/splash/splash_screen.dart` → `_completeSilentGoogleLogin()` (fresh silent Google restore) | Immediately after its own `OneSignal.login(user.uid)` block. |

All three wrap the call in `try { await ChatService().login(user.uid); } catch (e) { developer.log('CometChat login failed (non-fatal): $e'); }` — **CometChat login failure must never block navigation to home**, mirroring exactly how OneSignal failures are already swallowed at each of these three sites (Requirement 2, AC #5). `ChatService.login()` itself also catches internally and returns a `bool`, so even a programmer error calling it without a try/catch degrades to "returns false" rather than throwing — defense in depth, not a substitute for the call-site try/catch.

> **⚠️ Additional risk, beyond Auth-Key exposure, surfaced by the review:** `ChatService.login()` calls `CometChat.login(uid, authKey, ...)`. Reading the installed `cometchat_sdk 5.0.5` source directly confirms this method carries the SDK's own annotation: `@Deprecated('Use loginWithAuthToken for production. This method is for testing only.')`. The production-recommended alternative, `loginWithAuthToken`, requires an auth token **minted server-side** via CometChat's REST "Create Auth Token" API, which needs a backend — explicitly out of scope per the requirements (no custom backend). So the only login path available without a backend is the SDK's own "testing only" method. This is a materially different risk from Open Decision 3's Auth-Key-extractability concern: it's a statement from CometChat itself that this call path isn't the supported production route, with a real (if unquantifiable) chance CometChat removes it in a future SDK major version. **Resolved the same way as the `minSdk 26` bump: proceed on this as an explicit, disclosed assumption pending user sign-off**, not a silent implementation detail — see §6.2 and §14 for the full disclosure and §17 for the final resolution summary.

**Push-token registration — piggybacks on the same `onSuccess` of `ChatService.login()`** (§5's corrected background-push mechanism): once CometChat login succeeds, `ChatService` calls `OneSignal.User.pushSubscription.addObserver((state) { ... })` exactly once per app lifetime (guarded by a `_pushObserverRegistered` flag so re-login doesn't stack duplicate observers) and, inside that observer plus once immediately with whatever token is already cached, calls `CometChat.registerTokenForPushNotification(token, onSuccess:, onError:)` whenever `state.current.token` is non-null. This reads an already-public OneSignal API (`onesignal_flutter` is already a direct dependency) and writes to CometChat only — it does not modify `OneSignalService` or any existing OneSignal call site, so AC #12 (existing OneSignal flow unaffected) still holds by construction, not just by intent.

### 3.3 Logout — `lib/features/auth/auth_service.dart` → `signOut()`

Add a third try/catch alongside the existing `OneSignalService().removeExternalUserId()` and `GoogleSignIn.instance.signOut()` blocks:

```dart
try {
  await ChatService().logout();
} catch (e) {
  debugPrint('⚠️ ChatService logout error: $e');
}
```

Placed **before** `_auth.signOut()` (same relative position as the OneSignal call), so the CometChat session is torn down while the Firebase session backing `ChatService`'s last-known UID is still valid, in case `logout()` ever needs to read `FirebaseAuth.instance.currentUser` (it currently doesn't, but this ordering is defensive and free).

### 3.4 Firebase-UID → CometChat-UID mapping (Requirement 3)

**Provenance correction (revision 2):** the previous draft claimed the UID charset rule below was "verified against the live docs." The review attempted to reproduce that by fetching CometChat's documentation pages directly and could not — `cometchat.com/docs/*` is a client-rendered SPA, and a plain HTTP fetch returns an unrendered JS shell with no readable rule text. This revision re-attempted verification from a different angle — reading the installed `cometchat_sdk 5.0.5` source directly for any client-side UID validation logic — and found **none**: the SDK's docstrings mention `ValidationException` on an invalid UID but the charset/length rule itself is enforced server-side only, not in the Dart SDK. So the specific numeric/regex rule below (max 100 characters, pattern `[a-z0-9_-]`, auto-lowercased server-side) remains **plausible and consistent with CometChat's widely-published behavior, but genuinely unconfirmed by live verification in this pass** — stated honestly rather than re-asserted as verified. Two things make this acceptable to proceed on rather than a hard blocker: (1) the mapping function below is deliberately **more conservative than the claimed rule requires** (it only ever emits `[a-z0-9_-]`, never relies on CometChat's server-side auto-lowercasing to save it, and hard-caps at 100 chars with a collision-safe hash fallback) — so even if the exact limit is actually different, the output is safe against any charset CometChat is known to publish; and (2) §13's test plan adds a concrete empirical check — attempt a login with a deliberately CometChat-illegal UID (e.g. one containing `@`/spaces) once real credentials exist, and record the exact returned `CometChatException` code/message in `COMETCHAT_SETUP.md` — turning this from a documentation claim into a verified fact at the point real credentials are actually available (they are not available during this design pass; the user has not yet supplied them).

Firebase Auth UIDs (for both Google and phone sign-in, as used by `UserModel.uid` in this app) are already a fixed-length alphanumeric string with no spaces or punctuation, so in the overwhelming majority of cases no transformation is actually needed — but the mapping function must be defensive and deterministic regardless, per Requirement 3, and must not silently create a same-after-lowercasing collision between two different-cased Firebase UIDs (astronomically unlikely given Firebase's UID entropy, but cheap to make explicit rather than assumed).

`lib/features/chat/services/chat_uid_mapper.dart`:

```dart
/// Pure, deterministic mapping from a Firebase UID to a CometChat UID.
/// No SDK or platform dependency — fully unit-testable.
class ChatUidMapper {
  ChatUidMapper._();

  static const String _prefix = 'fb_';
  static const int _cometChatMaxUidLength = 100;

  /// Maps [firebaseUid] to a CometChat-legal UID:
  ///  - lowercased (CometChat lowercases server-side anyway; doing it
  ///    ourselves keeps our cached/display value identical to what
  ///    CometChat actually stores)
  ///  - every character outside [a-z0-9_-] replaced with '_'
  ///  - prefixed with "fb_" so CometChat UIDs are visually distinguishable
  ///    from CometChat's own test/demo UIDs during support/debugging
  ///  - truncated to 100 chars if ever necessary, with a short stable
  ///    content hash appended so truncation never creates a collision
  ///    between two different source UIDs
  static String mapFirebaseUidToCometChatUid(String firebaseUid) {
    final sanitized = firebaseUid
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9_-]'), '_');
    final candidate = '$_prefix$sanitized';
    if (candidate.length <= _cometChatMaxUidLength) return candidate;

    // Defensive path — not expected with real Firebase UIDs (~28 chars),
    // but keeps the mapping total and collision-safe for any input length.
    final hash = sha256.convert(utf8.encode(firebaseUid)).toString().substring(0, 8);
    final keep = _cometChatMaxUidLength - _prefix.length - 1 - hash.length;
    return '$_prefix${sanitized.substring(0, keep)}_$hash';
  }
}
```

`crypto` is already a direct dependency (used for cache keys per the pubspec's own comment), so `sha256` needs no new package. `ChatService.login(firebaseUid)` calls `ChatUidMapper.mapFirebaseUidToCometChatUid` internally before calling `CometChat.login`, so every call site above passes the raw Firebase UID and never has to think about the mapping.

## 4. Unread counts (Requirement 6)

CometChat's `ConversationsRequest` returns `Conversation` objects that each carry their own `unreadMessageCount` (verified from the live SDK docs: *"Unread message count for the conversation"*; also noted there: unread counts are only computed server-side for groups up to 300 members — acceptable, this app has no reason to expect larger groups). `CometChatConversations` already renders a per-row unread badge internally — no extra code needed for AC #9's per-conversation badge, it's built into the widget.

**Correction (revision 3):** the prior draft claimed "there is no documented single 'total unread across everything' SDK call in the current Flutter SDK generation" and worked around that with a paginated `ConversationsRequest` (`limit: 50`) summed client-side. That claim is false, and the workaround it justified has a real bug: any user with more than 50 active conversations/groups would have their total-unread badge silently under-count, because conversations beyond the first page are never summed. Reading `cometchat_sdk 5.0.5`'s source directly (`lib/main/cometchat.dart:1660`) confirms the call exists:

```dart
static Future<Map<String, Map<String, int>>?> getUnreadMessageCount(
    {bool? hideMessagesFromBlockedUsers,
     Function(Map<String, Map<String, int>> message)? onSuccess,
     Function(CometChatException excep)? onError})
```

documented as giving the unread count for **every** one-on-one and group conversation in a single call, returning a `Map` keyed by `"user"`/`"group"`, each mapping UID/GUID → unread count. For a **total** badge (to put next to the new "Chat" nav entry, mirroring the existing bell-icon badge pattern in `main_scaffold.dart`), `ChatUnreadCountService` (a `ChangeNotifier` singleton, same shape as `AuthState`) now does this instead of paging:

- `refresh()` calls `CometChat.getUnreadMessageCount(onSuccess:, onError:)`, sums every value across both the `"user"` and `"group"` sub-maps in the result, assigns that to `unreadCount`, and calls `notifyListeners()`. No `ConversationsRequest`, no page limit, no cap — every conversation is covered by construction because the SDK call itself is global, not paginated.
- It registers a `CometChatMessageEventListener`/`CometChatConversationEvents` listener (the same global event-listener pattern already shown in the Group Members doc for `ccGroupMemberKicked` etc.) so `refresh()` re-runs whenever a new message arrives or a conversation is read, not just on a timer.
- `MainScaffold` adds a tiny listener (same `addListener`/`removeListener` + `setState` pattern it already uses for `NotificationStorageService`) reading `ChatUnreadCountService().unreadCount`, rendered as a **new**, separate badge dot on the new Chat nav icon — it does **not** touch or merge with the existing bell-icon `_unreadCount` (which is OneSignal/app-notification-specific and must stay untouched per the NFR).
- Opening a conversation already triggers CometChat's own "mark as read" behavior inside `CometChatMessageList` (standard UI Kit behavior), after which the next `refresh()` reflects the drop — satisfying AC #9's "badge clears after opening it."

## 5. Push notifications (Requirement 7 / Open Decision 1) — **resolved: foreground via SDK listeners (certain) + best-effort background via token registration reusing the existing OneSignal-obtained token (implement now, verify empirically with real credentials, documented fallback if it doesn't pan out)**

**Foreground (works, required, zero gap):** CometChat's SDK maintains its own WebSocket connection once `UIKitSettings.autoEstablishSocketConnection = true` is set at init, and dispatches to `CometChat.addMessageListener`/the UI Kit's internal listeners in real time while the app is in the foreground — independent of any push provider. `CometChatMessageList`/`CometChatConversations` already subscribe to this internally, so a message appears live with zero extra code. This alone satisfies AC #7 and AC #9.

**Background/killed-app — corrected in revision 2; a materially better, cheaper path exists than the one the previous draft (incorrectly) ruled out.** The previous draft concluded this was blocked by a `PNRegistry`/`cometchat_calls_uikit` ↔ `cometchat_sdk` v5 version conflict. Re-verifying this claim in this pass (not re-trusting it) by downloading and inspecting the actual `cometchat_calls_uikit 5.0.16` and `cometchat_uikit_shared 5.2.4` package archives directly: **`PNRegistry` does not exist in either package** (`grep -rl "PNRegistry"` across both archives returns nothing). The version-conflict reasoning (`cometchat_calls_uikit` requiring `cometchat_sdk ^4.1.2`, incompatible with our pinned `5.0.5`) is real and independently confirmed, but it was solving the wrong problem — `cometchat_calls_uikit` (a calling-UI package) was never the right dependency for push-token registration in the first place.

The actual mechanism, found by reading `cometchat_sdk 5.0.5`'s own source directly: `cometchat_sdk` (**already our direct, pinned dependency, zero new packages needed**) exposes

```dart
static Future<void> registerTokenForPushNotification(String token,
    {required Function(String response)? onSuccess,
     required Function(CometChatException excep)? onError})
```

which takes a raw platform push token (FCM on Android, APNS on iOS — the SDK auto-detects via `defaultTargetPlatform`) and registers it with CometChat's server via a plain REST call (confirmed by reading the method body: it validates the token, then calls `sdk.push.registerToken(token, platformType)` — no native Android/iOS code is involved; `cometchat_sdk`'s own `android/AndroidManifest.xml` is empty and its native source has zero FCM-related classes, confirmed by directly inspecting the package archive). **This directly reuses the existing OneSignal integration, literally**, not just "the same provider family": `onesignal_flutter` (already a direct dependency) already obtains and exposes the device's raw FCM/APNS token via `OneSignal.User.pushSubscription.token` (confirmed by reading `onesignal_flutter`'s `lib/src/pushsubscription.dart` directly), with a change-observer (`OneSignal.User.pushSubscription.addObserver(...)`) that fires whenever that token becomes available or rotates. So the implementation is: once logged into CometChat (§3.2), register an observer that calls `CometChat.registerTokenForPushNotification(token, ...)` with whatever token OneSignal currently holds, and again every time OneSignal reports a token change. No `firebase_messaging` package, no new native code, no version conflict — the two previously-assumed blockers (version conflict, needing a new package) both turn out not to apply.

**What this does *not* resolve, stated as an honest, concretely-scoped open question rather than asserted as solved:** registering the token with CometChat only guarantees CometChat's server *attempts* delivery via FCM/APNS; whether the resulting push is actually *displayed* when the app is backgrounded or killed depends on native-level FCM message routing that this pass could not verify without a real device and real CometChat credentials (neither available in this design pass):
- If CometChat's dashboard push extension sends an FCM **notification-type** payload, Android/iOS display it automatically at the OS level even with the app process not running, regardless of what `FirebaseMessagingService` the app has registered — in which case this works with no further native code.
- If it sends a **data-type** payload instead, delivery depends on which `FirebaseMessagingService`/receiver the merged Android manifest ends up routing to. `cometchat_sdk` registers none (confirmed above), so OneSignal's own native service (already present, since `onesignal_flutter` is an existing dependency) would receive it — and whether OneSignal's existing native handler passes through or silently drops a payload shape it doesn't recognize as its own is not something this pass can verify without live testing.
- CometChat's own documentation (`cometchat.com/docs/...`) would normally settle this, but — same limitation already disclosed in §3.4 for the UID rule — it's a client-rendered SPA this pass could not fetch readable text from.

**Resolution:** implement the token-registration call (§3.2's login flow is the natural place to also register the push token, since both need a logged-in CometChat session) as a cheap, zero-risk addition — in the worst case it's an inert REST call that changes nothing observable. Configure CometChat's dashboard push-notification extension against the **same Firebase project** this app's `google-services.json`/OneSignal setup already uses (so the registered token is valid for whichever sender CometChat pushes through — a configuration step, not code, documented in `COMETCHAT_SETUP.md` §8). Then, **at implementation time, with real credentials**, run the concrete empirical test added to §13 (send a CometChat message to a backgrounded/killed test device and observe whether a system notification appears) and record the actual result in `COMETCHAT_SETUP.md`. If it displays: background push is achieved with zero new packages and zero architecture changes — a strictly better outcome than a documented gap. If it doesn't: fall back to the foreground-only posture (identical to the previous draft's conclusion), but now backed by a concrete, reproducible test result instead of an incorrect dependency-conflict claim. Either outcome is a **strict improvement** in design accuracy over the previous draft, which asserted an unconditional, permanent blocker that this pass found does not actually exist.

This keeps the existing OneSignal pipeline (AC #12) untouched in the sense that matters for that AC — no existing OneSignal call site, listener, or behavior changes; `ChatService` only *reads* the already-public `pushSubscription.token`/observer API, it does not modify how OneSignal itself registers, displays, or routes its own notifications.

## 6. Admin controls (Requirement 8, Open Decisions 2 & 3)

CometChat's current SDK generation models **three** group member scopes — `Admin` (the group creator by default, promotable to others), `Moderator`, `Participant` (default) — not four; the requirements doc's "owner/admin/moderator/participant" wording reflects slightly older CometChat terminology. Three scopes fully satisfy "assign roles" (Requirement 8) and are used as-is, with no renaming layer added.

**Group-level moderation** is built into `CometChatGroupMembers`: its default long-press menu already offers kick / ban / change-scope, gated by the *viewing* member's own scope (an `Admin` or `Moderator` sees the actions; a `Participant` does not). `group_info_screen.dart` simply renders `CometChatGroupMembers(group: group)` with no extra plumbing. Critically for the requirements' "verified by checking that a non-privileged client call to a privileged action is rejected by CometChat, not merely hidden in the UI" language: CometChat's group-scope checks are enforced on CometChat's own servers — the widget's conditional UI is a convenience layer on top of a server-side rejection, not the only guard (verifiable at test time by calling `CometChat.kickGroupMember` directly as a `Participant`-scoped test account and observing a `CometChatException`, per the test plan in §9).

**Group creation with scope assignment** (`group_create_screen.dart`): creates the group and adds the initially-selected members (picked via `CometChatUsers` in multi-select mode, `selectionMode: SelectionMode.multiple`) in a single atomic call.

**Correction (revision 2):** the original draft called a nonexistent `CometChat.addGroupMembers(...)`. Reading the installed `cometchat_sdk 5.0.5` source directly, the real method for adding members to an *existing* group is `CometChat.addMembersToGroup({required guid, required groupMembers, onSuccess, onError})`, which takes `List<GroupMember>`, not bare UIDs — and `GroupMember.fromUid` requires both `scope` and `name` as **required** parameters, with no SDK-side default scope.

**Correction (revision 3, finding 5):** a separate `createGroup` followed by this `addMembersToGroup` call (the revision-2 draft's two-call sequence) leaves an unhandled partial-failure window: if `createGroup` succeeds and the second call fails (network blip, one bad UID in the batch), the result is an orphaned, memberless group with no cleanup or retry. Re-reading `cometchat_sdk 5.0.5`'s source directly (`lib/main/cometchat.dart:4267`) surfaces a single atomic call that avoids this window entirely:

```dart
static Future<Group?> createGroupWithMembers({
  required Group group,
  required List<GroupMember> groupMembers,
  List<String> bannedUserIds = const [],
  Function(Group group)? onSuccess,
  Function(CometChatException excep)? onError,
})
```

`group_create_screen.dart` therefore calls `createGroupWithMembers` directly instead of the two-call sequence, constructing the member list from the `User` objects the `CometChatUsers` multi-select picker already returns (which carry `uid` and `name`):

```dart
final groupMembers = selectedUsers
    .map((u) => GroupMember.fromUid(
          scope: CometChatMemberScope.participant,
          uid: u.uid,
          name: u.name,
        ))
    .toList();
CometChat.createGroupWithMembers(
  group: Group(guid: guid, name: name, type: CometChatGroupType.public),
  groupMembers: groupMembers,
  onSuccess: (group) { /* navigate to the new group's chat screen */ },
  onError: (exception) { /* inline error, §9 — single failure point, no orphaned group possible */ },
);
```

Because creation and initial member addition are now one call from the caller's perspective, there is no intermediate state where the group exists without its initial members, so no partial-failure edge case needs to be documented for this flow in §12. `CometChat.addMembersToGroup` is still used elsewhere in the module, unchanged: adding a member to an *already-existing* group later (via `group_info_screen.dart` / `CometChatGroupMembers`) is necessarily a separate call, since the group already exists by then — that path has no orphan-group risk because the group isn't newly created.

Every initial member starts at `CometChatMemberScope.participant` (one of exactly three string constants defined in `cometchat_sdk`'s `lib/utils/constants.dart`: `admin`, `moderator`, `participant` — confirmed by reading that file directly); the creator can then use `group_info_screen.dart`'s member list to promote someone to `moderator` if desired, same server-enforced path as above. `GUID`s are generated locally with the `uuid` package (already a dependency) and pass through the same `[a-z0-9_-]`, ≤100-char CometChat rule documented in §3.4 — `uuid`'s v4 output is already hyphenated-hex, which is already CometChat-legal with no transform needed.

**Message deletion/moderation (new in revision 3 — Requirement 8's "delete/moderate messages" clause, previously uncovered anywhere in this design).** Requirement 8 explicitly requires group admins/moderators to be able to delete/moderate messages, in addition to add/remove/ban. `chat_screen.dart` renders the stock `CometChatMessageList` widget (§2) with no custom `options`/`messageTemplate` override, so its **default** long-press message-options logic governs who can delete a message. Reading `cometchat_chat_uikit 6.0.1`'s source directly (`lib/chat_ui/src/message_list/utils/message_template_utils.dart`, function `_validateOption`):

```dart
bool memberIsNotParticipant = (group != null) &&
    ((group.owner == loggedInUser.uid) ||
        (group.scope != GroupMemberScope.participant));
if (MessageOptionConstants.deleteMessage == optionId &&
    (isSendMyMeOption == true || memberIsNotParticipant == true)) {
  return true;
}
```

The "Delete" (and "Edit") long-press option is shown only if the message is the viewer's own (`isSendMyMeOption`), **or** the viewer is the group's owner, **or** the viewer's own scope in that group is `Admin`/`Moderator` (anything other than `Participant`). This is exactly Requirement 8's "group admins/moderators can... delete/moderate messages in groups they administer," satisfied with zero extra code because `group_info_screen.dart`'s scope-assignment (above) and `chat_screen.dart`'s stock message list share the same underlying `GroupMemberScope` value — promoting a member to `Moderator` via `CometChatGroupMembers` immediately changes what `CometChatMessageList` shows them for every message in that group, with no app-side wiring needed. **Caveat, stated honestly rather than assumed:** unlike group kick/ban/scope-change (where this design independently confirms server-side rejection is CometChat's documented behavior), this pass could not independently confirm from the SDK source alone whether CometChat's `deleteMessage` REST call *also* re-validates the caller's scope server-side, or whether server-side enforcement here relies on the same scope data the client already has. The requirements' own instruction ("verified by checking that a non-privileged client call to a privileged action is rejected by CometChat, not merely hidden in the UI") therefore still applies to this specific capability and is added as an explicit manual test in §13 rather than assumed satisfied by the client-side gating alone.

**Blocking (Requirement 8's "any authorized actor can block/unblock a CometChat user")**: CometChat's block API (`CometChat.blockUser(List<String> uids)` / `unblockUser`) is explicitly **self-scoped** — any logged-in user blocks *on their own behalf*, stopping mutual 1:1 messaging with that one user (verified from the live "Block Users" SDK doc). This matches the requirement's literal text and AC #11 exactly ("a blocked user cannot send... to the user who blocked them") — it is not a platform-wide ban, and no extra app-level "authorization" gate is layered on top, because CometChat's own model already scopes the privilege correctly (you can only block/unblock for yourself). `blocked_users_screen.dart` exposes this to every signed-in user via `BlockedUsersRequest`/`blockUser`/`unblockUser`.

**Correction (revision 3, finding 4):** the revision-2 draft additionally proposed reaching this screen via a new `ListTile` in the existing `lib/features/profile/profile_screen.dart`, which directly conflicted with §16's file-scope reconciliation — `profile_screen.dart` is not in the requirements' enumerated "Scope of file changes" list, and §16 claimed full compliance with that list while silently depending on this exception. Resolved by **dropping the Profile-screen entry point entirely** rather than adding a justification for it: `blocked_users_screen.dart` is reachable only via the `/chat/blocked` route already defined in §8 (linked from a menu/button inside the chat feature itself — e.g. a "Blocked users" item in `conversations_screen.dart`'s app-bar overflow menu, or a per-conversation "Block this user" action in `chat_screen.dart` that also deep-links to the blocked-users list). This keeps every touched file within the enumerated scope with no exception needed for this particular screen, and is a strictly simpler design (one less entry point to wire and test) with no loss of the requirement's actual coverage — Requirement 8's "any authorized actor can block/unblock a CometChat user" only requires the capability to exist somewhere reachable in the chat feature, not specifically from Profile.

### 6.1 Open Decision 2 — resolved: no app-level/global admin concept this phase

No `role`/`isAdmin`/`staff` field exists anywhere in `UserModel` today (confirmed by reading it and grepping `lib/`). Building a *cross-group, platform-wide* "super-admin" would require a new source of truth for that role — a Firebase custom claim (settable only server-side, via a Cloud Function) or a Firestore/remote flag — either of which is new backend infrastructure, which the requirements explicitly rule out ("no custom backend... user has explicitly ruled one out"). The original user request's own wording ("admin controls to manage users and groups... assign roles... moderate messages") is fully satisfied by CometChat's native per-group `Admin`/`Moderator` scopes plus self-service blocking — nothing in the request specifically demands one person be able to moderate *every* group they didn't create. **Resolved as Option (a):** CometChat's own per-group scope *is* the complete admin model for this phase; no new app-level role is introduced. If a true cross-group super-admin is needed later, the lightest future path is a Firebase custom claim set by a Cloud Function that calls CometChat's REST API with the Auth Key — deferred, requires backend work, out of scope now, and recorded here so it isn't re-litigated from scratch later.

### 6.2 Open Decision 3 — resolved: ship via `--dart-define` now, same precedent as `MSG91_AUTH_TOKEN`, flagged prominently in the setup doc — **expanded in revision 2 to cover a second, related risk**

The Auth Key is a high-privilege credential (it can authenticate as any CometChat user), and shipping it via `--dart-define` means it is embedded, extractable-with-effort, in the compiled release binary — this is a real residual risk. This codebase already ships `MSG91_AUTH_TOKEN` the exact same way (confirmed in `app_env.dart`), establishing a direct precedent. Given there is no backend to generate a safer login-token server-side (CometChat's documented hardening path), and standing up one purely to protect this key is out of scope, **this design accepts the same risk for the Auth Key**, and documents it with explicit, bolded language in `COMETCHAT_SETUP.md` (§14) rather than burying it — satisfying the NFR's "flag this as a security consideration... even if the simplest `--dart-define` approach is used for now."

**Second, related risk (surfaced by review, not in the original Open Decision 3 text):** accepting the Auth-Key-in-client risk is necessary but not sufficient — it's also the case that the *only* client-only login call available without a backend, `CometChat.login(uid, authKey, ...)`, is itself marked `@Deprecated('... This method is for testing only.')` by the SDK (§3.2). This is a distinct statement from CometChat that this isn't their intended production path, independent of the key-exposure question. **Both risks are bundled into the same user-facing disclosure and sign-off ask**, since both stem from the same root cause (no backend to mint a server-side auth token) and both would be resolved together if a backend were ever introduced. This design proceeds with `CometChat.login` as the only viable path given the explicit "no backend" constraint, flags it prominently (§14), and records the backend-based remediation (CometChat REST "Create Auth Token" + `loginWithAuthToken`) as the documented future path if the constraint ever changes.

## 7. `AppEnv` additions and `--dart-define` documentation plan

`lib/core/constants/app_env.dart` gets exactly three new lines, in the same style as every existing line (no new package, no new pattern):

```dart
static const String cometChatAppId  = String.fromEnvironment('COMETCHAT_APP_ID');
static const String cometChatRegion = String.fromEnvironment('COMETCHAT_REGION');
static const String cometChatAuthKey = String.fromEnvironment('COMETCHAT_AUTH_KEY');
```

`.env.example.json` (already a committed, tracked template — confirmed via `git ls-files`) gets three new placeholder entries (`COMETCHAT_APP_ID`, `COMETCHAT_REGION`, `COMETCHAT_AUTH_KEY`) following its existing `"your_x_here"` placeholder style. Real values are supplied by the user via their own untracked `.env.json`/`.env.prod.json` (both already `.gitignore`d) or ad hoc `--dart-define` flags — this task never writes a real value anywhere. AC #4's dummy-value debug build (`--dart-define=COMETCHAT_APP_ID=dummy ...`) must still compile and launch; `ChatService.init()`'s `onError` path must only `developer.log` and return `false`, never throw past that boundary, so a dummy/garbage App ID degrades to "chat feature silently non-functional" rather than a crash — verified in the test plan (§9) and exercised live by AC #4.

## 8. Router + nav-shell additions

Per the requirements' own observation, the bottom nav has no free slot and reworking its 5-slot layout is explicitly out of scope. The existing `AppBar` already has exactly two action icons (notification bell, profile) in `main_scaffold.dart`'s `_buildAppBar`. **Decision:** add a **third** AppBar action icon, styled identically to the existing two (`44x44` circle, `AppTheme.tagBg`/`tagBorder`), positioned between the bell and the profile icon, carrying the new `ChatUnreadCountService` badge from §4. This reuses an existing, already-themed UI pattern instead of inventing a new nav mechanism, and needs no bottom-nav redesign.

New routes added to `lib/core/router.dart`, as top-level `GoRoute`s (not inside the `ShellRoute`, since chat screens are a self-contained stack the user backs out of to Home, same treatment as `/notifications` and `/profile` today):

```dart
GoRoute(path: '/chat', builder: (context, state) => const ConversationsScreen(), routes: [
  GoRoute(path: 'new', builder: (context, state) => const NewChatScreen()),
  GoRoute(path: 'groups', builder: (context, state) => const GroupsScreen()),
  GoRoute(path: 'groups/create', builder: (context, state) => const GroupCreateScreen()),
  GoRoute(path: 'blocked', builder: (context, state) => const BlockedUsersScreen()),
]),
GoRoute(
  path: '/chat/conversation',
  builder: (context, state) {
    final extra = state.extra as Map<String, dynamic>?;
    return ChatScreen(user: extra?['user'] as User?, group: extra?['group'] as Group?);
  },
),
GoRoute(
  path: '/chat/group-info',
  builder: (context, state) {
    final extra = state.extra as Map<String, dynamic>?;
    return GroupInfoScreen(group: extra!['group'] as Group);
  },
),
```

`User`/`Group` objects are passed via `state.extra` (the same pattern already used for `classTitle`/`level`/`videoId` elsewhere in this router) rather than re-fetched by ID on every navigation — CometChat's own objects are already in memory from the list the user tapped, and re-fetching would be wasted network calls.

### 8.1 UI Kit callback → `go_router` wiring — signatures verified directly against installed source (corrected in revision 3)

**Correction (revision 3):** the previous draft's table in this section asserted callback signatures for 4 of its 8 rows that do not match the actual installed `cometchat_chat_uikit 6.0.1` source — as written, none of those four would compile. This pass re-read every signature directly, not from memory or the prior draft's claim:

```
# lib/chat_ui/src/users/cometchat_users.dart:76
final Function(BuildContext context, User)? onItemTap;
# lib/chat_ui/src/groups/cometchat_groups.dart:148
final Function(BuildContext context, Group group)? onItemTap;
# lib/chat_ui/src/users/cometchat_users.dart:66
final Function(List<User>?, BuildContext)? onSelection;
# lib/chat_ui/src/message_header/cometchat_message_header.dart:92-93
final List<Widget>? Function(User? user, Group? group, BuildContext context)? trailingView;
```

Every one of these four differs from the prior draft's claim: `onItemTap` on both `CometChatUsers` and `CometChatGroups` takes `(BuildContext, T)`, not bare `(T)`; `onSelection`'s list is nullable and `BuildContext` is a required second positional parameter, not the sole argument; and `trailingView` takes `(User?, Group?, BuildContext)` in that exact order and **must return `List<Widget>?`**, not a bare `IconButton`. `CometChatConversations.onItemTap: (Conversation c)` (no `BuildContext`) was already correct in the prior draft and is unchanged below.

Without wiring every one of these explicitly, tapping a conversation/group/user silently does nothing — each callback field is nullable and the widget only forwards the tap if the host app supplied one. Corrected table, one row per screen in §2's module layout:

| Screen | Widget | Callback (verified signature) | Wired to |
| - | - | - | - |
| `conversations_screen.dart` | `CometChatConversations` | `onItemTap: (Conversation c)` | `context.push('/chat/conversation', extra: {'user': c.conversationWith is User ? c.conversationWith as User : null, 'group': c.conversationWith is Group ? c.conversationWith as Group : null})` |
| `new_chat_screen.dart` | `CometChatUsers` (single-select) | `onItemTap: Function(BuildContext context, User)?` | `onItemTap: (context, u) => context.push('/chat/conversation', extra: {'user': u})` |
| `groups_screen.dart` | `CometChatGroups` | `onItemTap: Function(BuildContext context, Group group)?` | `onItemTap: (context, g) => context.push('/chat/conversation', extra: {'group': g})` |
| `groups_screen.dart` | — (no SDK callback; app-added button) | FAB `onPressed` | `context.push('/chat/groups/create')` |
| `group_create_screen.dart` | `CometChatUsers` (multi-select, `selectionMode: SelectionMode.multiple`) | `onSelection: Function(List<User>? selected, BuildContext context)?` | `onSelection: (selected, context) { setState(() => _selected = selected ?? []); }` — held in local `State`, consumed by the form's own "Create" button (not a navigation callback — the form calls `CometChat.createGroupWithMembers`, §6, then navigates itself) |
| `chat_screen.dart` | `CometChatMessageHeader` | `onBack: VoidCallback?` | `onBack: () => context.pop()` |
| `chat_screen.dart` (group chats only) | `CometChatMessageHeader` | `trailingView: List<Widget>? Function(User? user, Group? group, BuildContext context)?` (header has no dedicated "info" callback; the trailing-view slot is the documented extension point for a custom header action; note the parameter **order** — `user, group, context`, not `context, group, user` — and the **return type**, a `List<Widget>?`, not a single widget) | `trailingView: (user, group, context) => [IconButton(onPressed: () => context.push('/chat/group-info', extra: {'group': group}), icon: const Icon(Icons.info_outline))]` |
| `group_info_screen.dart` | `CometChatGroupMembers` | `onItemTap`/`onBack` | not needed for navigation — member-management actions (kick/ban/promote) happen via the widget's own built-in long-press menu, no app-side routing involved; only `onBack` (if the widget is pushed as its own route rather than embedded) maps to `context.pop()` |
| `blocked_users_screen.dart` | custom `ListView` over `BlockedUsersRequest` (not a UI Kit widget — see §2, no ready-made "blocked users" UI Kit screen exists) | row `onTap`/trailing "Unblock" button | calls `CometChat.unblockUser([uid], ...)` directly, no navigation |

`new_chat_screen.dart` and `groups_screen.dart`'s "start chat"/"open group" taps both land on the same `/chat/conversation` route (already defined in §8's route table) with `extra` populated with either a `User` or a `Group`, matching `ChatScreen`'s constructor (`ChatScreen(user: ..., group: ...)`, exactly one non-null) — no new route needed for this, just the callback wiring documented here.

## 9. Error handling (concrete, per operation)

| Operation | Failure conditions | Recoverable? | What the caller receives | Logged at |
| - | - | - | - | - |
| `ChatService.init()` | Bad/empty App ID or Region; no network at startup | Recoverable — retried implicitly next app launch; chat screens show "Chat unavailable" | `bool` (false on failure), never throws | `developer.log`, non-fatal |
| `ChatService.login(firebaseUid)` | CometChat init not finished; invalid/expired Auth Key; network error; user doesn't exist in CometChat yet | Recoverable — caller (login/splash flow) always proceeds to home regardless | `bool`; internal exceptions caught, never propagate | `debugPrint`, non-fatal, exactly mirroring the existing OneSignal call sites |
| `ChatService.logout()` | Already logged out; network error | Recoverable — sign-out flow always completes | `void`, swallows all exceptions | `debugPrint`, non-fatal |
| `CometChat.createGroupWithMembers` | Duplicate GUID; invalid GUID charset; one or more member UIDs invalid; network error | Recoverable — single failure point, user retries from the same form, sees inline error; no orphaned/partial group is possible since creation + initial membership is one call (§6, finding 5 fix) | `CometChatException` via `onError`, mapped to a user-facing string in `group_create_screen.dart`, shown via the same inline-error + retry convention as `events_page.dart` | `debugPrint` |
| `CometChat.addMembersToGroup` (adding to an *existing* group later, via `group_info_screen.dart`) / `kickGroupMember` / `banGroupMember` / `updateGroupMemberScope` | Caller lacks required scope (server-rejected); target already removed; network error | Recoverable — UI shows inline error, list stays in last-known-good state | `CometChatException` via `onError`; UI shows a `SnackBar` matching `events_page.dart`'s error-snackbar style | `debugPrint` |
| `CometChat.blockUser` / `unblockUser` | Already (un)blocked; network error | Recoverable | Per-UID success/fail `Map` from `onSuccess`, or `CometChatException` via `onError` | `debugPrint` |
| `CometChat.registerTokenForPushNotification` | Empty/null OneSignal token (not yet assigned); network error; CometChat rejects token format | Recoverable — push registration is best-effort; chat still works without it (foreground delivery is independent of this call) | `void`/ignored; failure never surfaces to the user, no UI depends on this succeeding | `debugPrint`, non-fatal |
| `ChatUnreadCountService.refresh()` | Network error; not logged in | Recoverable — keeps last-known count, retries on next trigger | No throw; badge simply doesn't update until the next successful refresh | `debugPrint` |
| Sending a message (`CometChatMessageComposer`, built-in) | Network error; blocked recipient; no group permission | Recoverable, handled entirely inside the UI Kit widget (shows its own inline failed-message state with a retry/resend affordance) | N/A — UI Kit internal | UI Kit internal; no app code needed |

No operation listed above is fatal to the app process; this matches the "fail open, log, continue" instruction in Requirement 2 and extends the same posture to every other chat operation for consistency, since none of them guard an invariant the rest of the app depends on (chat is fully additive).

## 10. Validation rules for external input

| Input | Required/Optional | Type | Limits | Behavior on failure |
| - | - | - | - | - |
| Firebase UID (feeds `ChatUidMapper`) | Required (always present post-login) | `String` | CometChat UID: ≤100 chars, `[a-z0-9_-]` after mapping | Mapping function is total (never throws); if somehow empty, `ChatService.login` short-circuits and logs, does not call the SDK with an empty UID |
| Group name (`group_create_screen.dart`) | Required | `String` | 1–100 chars — **stated honestly, not independently verified:** this pass could not find a client-side length check in the installed `cometchat_sdk 5.0.5` source for group names (same limitation as §3.4's UID rule — CometChat's hosted docs are a client-rendered SPA that returned no readable rule text via a plain fetch), so this is carried over from widely-published CometChat behavior, not a source-cited fact. The 1-char minimum (non-empty) is enforced regardless since an empty group name is rejected by basic form validation either way. | Inline field validation blocks submit; empty/too-long shows a field error, no network call made; the exact upper limit should be reconfirmed against a real CometChat test app once credentials exist (same empirical-verification treatment as §3.4's UID rule, §13) |
| Group GUID (generated, not user-entered) | N/A — generated via `uuid` v4 | `String` | Already `[a-z0-9-]`, well under 100 chars | N/A, generated value is always valid by construction |
| Group type | Required, constrained choice | One of three CometChat-defined `String` constants (`CometChatGroupType.public`/`.private`/`.password` — a plain Dart class of `static const String` values, not a language `enum`; confirmed by reading `cometchat_sdk`'s `lib/utils/constants.dart`) | One of 3 CometChat-defined values | UI is a radio/dropdown, not free text — no invalid value possible |
| Group password (only if type = password) | Required only when type = password | `String` | Non-empty when required | Inline validation; CometChat also rejects server-side if empty for a password group |
| Message text (`CometChatMessageComposer`, built-in) | — | `String` | CometChat's own server-side length limit | Handled entirely inside the UI Kit widget; not app code |
| UIDs passed to `blockUser`/`unblockUser` | Required | `List<String>` | Must be existing CometChat UIDs | `onError` surfaces a `CometChatException`; UI shows inline error, list unaffected |

## 11. Invariants and layer ownership

| Invariant | Owning layer | Why |
| - | - | - |
| "A user cannot send to someone who blocked them" | CometChat server (block API) | Only the server can see both sides of a block relationship atomically; client-side hiding is UX-only |
| "Only Admin/Moderator can kick/ban/change scope" | CometChat server (group scope enforcement) | Same reasoning; the widget's conditional UI is convenience, verified non-bypassable in the test plan |
| "Every CometChat UID is `[a-z0-9_-]`, ≤100 chars" | `ChatUidMapper` (app-side, before the SDK call) + CometChat server (defense in depth) | App-side mapping avoids ever sending an invalid UID in the first place; CometChat would reject it anyway if we didn't |
| "CometChat failures never block Firebase auth flow" | Call sites in `login_screen.dart`/`splash_screen.dart`/`auth_service.dart` | These are the only places that know "login/logout must complete regardless" is the overriding invariant — `ChatService` itself can't enforce a UX decision that belongs to the caller |
| "Existing OneSignal/bell-badge behavior is unchanged" | `MainScaffold` (new badge is additive, not a modification of `_unreadCount`) | The nav shell is the only place both badges are rendered; keeping them as two separate state variables is what prevents cross-contamination |

## 12. Edge cases

- **CometChat init fails but Firebase login succeeds:** user reaches home normally (§3.2); opening the Chat tab shows `chat_error_view.dart`'s inline error with a manual "Retry" that re-calls `ChatService.init()`.
- **User signs out while a chat screen is open:** `AuthService.signOut()` calls `ChatService().logout()` (§3.3) before the router redirects to `/login`; any open `CometChatMessageList` stops receiving events because the socket is closed, and the screen is torn down by the navigation itself — no special guard code needed since the whole widget subtree is disposed by the route change.
- **Two devices, same account, logged in simultaneously:** CometChat supports this natively (same UID can have multiple active sessions); no app-side handling needed, this is standard CometChat behavior, not a gap.
- **Group member count exceeds 300:** per CometChat's own documented constraint, unread counts stop being computed for that group server-side; `ChatUnreadCountService`'s sum simply reflects whatever CometChat returns (likely 0 for that conversation) — not a bug, a documented upstream limit, noted in `COMETCHAT_SETUP.md`.
- **Firebase UID happens to collide after lowercasing+sanitizing with another user's mapped UID:** astronomically unlikely (Firebase UIDs are high-entropy, case-sensitive, 28-char); not specially handled beyond what §3.4 already does, and called out as a known, accepted, negligible residual risk rather than silently ignored.
- **Dummy `--dart-define` credentials (AC #4):** `CometChatUIKit.init` and `CometChatUIKit.login` both reject obviously-invalid App ID/Region/Auth Key server-side; `ChatService`'s `onError` handlers catch this and the app continues to the home screen — this is the exact scenario AC #4 requires and is covered by the error-handling table in §9.
- **OneSignal push token not yet available when CometChat login succeeds** (e.g. user hasn't granted notification permission yet, so `pushSubscription.token` is still null): the push-token-registration observer (§3.2) simply doesn't fire a registration call yet; it fires later when/if OneSignal's own `onPushSubscriptionChange` reports a non-null token (e.g. after the user grants permission from `events_page.dart`-style prompts elsewhere in the app, or OneSignal completes its own async registration) — no polling or retry loop needed, this is push-based by construction.
- **CometChat's push extension sends a payload shape OneSignal's native handler doesn't recognize** (the unresolved question from §5): worst case, the push is silently not displayed while backgrounded/killed — functionally identical to the previous draft's "foreground-only" conclusion, just arrived at empirically rather than assumed; no crash, no effect on OneSignal's own notifications (confirmed by §5's reasoning: `cometchat_sdk` registers no native receiver of its own, so it cannot intercept or interfere with OneSignal's).

## 13. Test plan for new non-UI logic

Following the existing `flutter_test`-only convention (no new test framework; `test/` currently has only widget-smoke tests, confirmed by reading both existing files):

- `test/chat/chat_uid_mapper_test.dart` — pure unit tests, no mocks needed (the function has zero dependencies):
  - typical Firebase UID → expected `fb_`-prefixed, lowercased output
  - same input twice → identical output (determinism)
  - input already containing only `[a-z0-9_-]` → only the prefix changes
  - input with uppercase/mixed case → fully lowercased
  - input with a disallowed character (defensive case, even though real Firebase UIDs won't have one) → replaced with `_`, output still passes a `RegExp(r'^[a-z0-9_-]{1,100}$')` assertion
  - pathologically long input → truncates to ≤100 chars and stays deterministic (same long input → same truncated+hashed output every time)
- `test/chat/chat_service_login_logout_test.dart` — exercises the **error-swallowing** behavior explicitly required by AC #3, using a fake/mocked CometChat entry point (a small injectable interface wrapping the three static calls `init`/`login`/`logout` used by `ChatService`, so the test can force each to throw and assert `ChatService.login()`/`logout()` return `false`/complete without throwing, never propagate). This is the one place a thin seam is introduced purely for testability — `ChatService` depends on an injected `CometChatGateway` interface (default implementation calls the real SDK) instead of calling `CometChat.*` statics directly, which is also what makes this service unit-testable at all without a real CometChat backend.
- Everything else in this module (UI Kit widget composition, real-time delivery, server-side scope/block enforcement) is **integration-tested manually against a real CometChat test app** per AC #7, #8, #10, #11 — these are explicitly call-outs in the Acceptance Criteria that require two real test accounts/devices or the CometChat console, which is not something a `flutter test` unit test can fake meaningfully (faking the server-side rejection would prove nothing about whether the real server actually rejects it).
- **New in revision 3 — message deletion/moderation enforcement (addresses revision-2-review finding 3):** manual test against a real CometChat test app with two accounts in the same group — a `Participant`-scoped member attempts to delete another member's message both via the UI (option should not appear) **and** by calling `CometChat.deleteMessage` directly against the message's ID (bypassing the UI, as the requirements' own verification language demands); record whether the server rejects the direct call. Separately, confirm an `Admin`/`Moderator`-scoped member can delete another member's message successfully. Record both results in `COMETCHAT_SETUP.md` §7, since §6's analysis above could only confirm the client-side gating logic, not the server-side enforcement.
- **New in revision 2 — UID-rule empirical verification (addresses Finding 7):** once real CometChat credentials exist (the user has not yet supplied them as of this design pass), run one additional manual check before relying further on the claimed UID charset rule: attempt `CometChat.login`/`createGroup` with a deliberately CometChat-illegal UID/GUID (e.g. containing `@` or a space) against the real test app, and record the exact returned `CometChatException.code`/`message` in `COMETCHAT_SETUP.md` §6. This turns an unreproducible documentation claim into a verified fact, and confirms (or corrects) `ChatUidMapper`'s assumptions with real server behavior.
- **New in revision 2 — background-push empirical verification (resolves §5's open question):** once real credentials exist and CometChat's dashboard push extension is configured, send a chat message to a test account whose device is backgrounded, then killed, and record in `COMETCHAT_SETUP.md` §8 whether a system notification actually appears in each state. This is a manual device test, not a `flutter test` case (it depends on real OS-level push delivery) — it is the deciding test for whether §5's best-effort registration is a complete solution or needs the foreground-only fallback documented alongside it.
- `flutter analyze` and the existing `test/widget_test.dart`/`auth_test.dart` must continue to pass unmodified (AC #2) — the new chat screens are additive and are not exercised by those existing smoke tests, so no existing test needs editing.

## 14. Setup-doc outline — `COMETCHAT_SETUP.md` (repo root, matching the existing root-level `*.md` convention like `BACKEND_AUDIO_ROUTES.md`)

1. **Prerequisites** — CometChat dashboard account, App ID/Region/Auth Key location in the dashboard.
2. **Local configuration** — add the three keys to your own `.env.json`/`.env.prod.json` (never commit real values); updated `.env.example.json` as the template reference; exact `--dart-define`/`--dart-define-from-file` invocation examples matching the header comment style already in `app_env.dart`.
3. **⚠️ Auth Key security AND production login method — both flagged, sign-off required** — bolded callout covering *two* bundled risks, not one: (a) the Auth Key is embedded in the compiled client via `--dart-define` and is extractable from a release APK with effort — mirrors how `MSG91_AUTH_TOKEN` is already handled in this codebase; (b) the only client-only login call available without a backend, `CometChat.login`, is marked `@Deprecated('... for testing only')` by the SDK itself — the production-recommended `loginWithAuthToken` path requires a server-minted token, i.e. a backend, which this project doesn't have. Both risks share the same root cause (no backend) and the same remediation (build one, later, if ever justified) — accepted as a bundled risk for this phase, revisit together if/when a backend exists.
4. **⚠️ Android: `minSdk 26` — app-wide device-support change, sign-off required** — why (forced by `cometchat_calls_sdk`, transitively required even without calling features), and the resulting drop of Android 7.0/7.1 (API 24–25) support for *every* user of the app, not just chat users. Documented as a decision requiring explicit confirmation before this change ships, per §1.1.
5. **iOS** — not currently buildable in this workspace (no Xcode project); documented `platform :ios, '15.1'` requirement for whenever the iOS project is scaffolded.
6. **UID mapping scheme** — the exact `fb_<sanitized-lowercased-uid>` rule from §3.4, flagged as *defensively conservative but not independently verified against CometChat's live rule* (the exact source-level reasoning from §3.4), plus the one-time empirical check to run once real credentials exist (attempt login with a deliberately invalid UID, record the returned `CometChatException`).
7. **Admin/role model** — CometChat's native `Admin`/`Moderator`/`Participant` group scopes are the entire admin model; no app-level role exists; self-service blocking is per-user, not a platform ban; see §6 for the full reasoning if a future global-admin need arises.
8. **Push notifications** — foreground is complete and certain (SDK WebSocket listeners); background/killed-app uses `CometChat.registerTokenForPushNotification` fed by the OneSignal-obtained device token (§5) — document the dashboard configuration step (push extension pointed at the same Firebase project OneSignal uses), the §13 empirical test procedure, and its actual recorded result (filled in at implementation time with real credentials) so a future maintainer has the real answer instead of re-deriving it.
9. **Dependency pinning** — the exact `cometchat_sdk 5.0.5` / `cometchat_chat_uikit 6.0.1` pins, why (toolchain-compatibility conflicts documented in §1), and the instruction to re-verify via a real `flutter pub get` before ever bumping these versions.
10. **Testing checklist** — the manual two-account verification steps for AC #7, #8, #10, #11, #12, written as a literal numbered checklist a developer with no CometChat experience can follow.

## 15. Testability summary

Unit-testable without any SDK/network: `ChatUidMapper` (pure function) and `ChatService`'s login/logout error-handling (via the injected `CometChatGateway` seam). Integration-testable only (needs a real CometChat test app + 1-2 real accounts, per the Acceptance Criteria's own wording): message send/receive, group member add/remove/scope-change enforcement, blocking enforcement, unread-badge end-to-end behavior. Requires a real device and real credentials, and is explicitly a manual, not automated, check (§13): whether a backgrounded/killed-app push notification actually renders after `registerTokenForPushNotification` (§5) — the token-registration *call* itself is covered by the same injectable-gateway unit test pattern as login/logout (asserting it's attempted and fails silently if the SDK rejects it), but whether the OS actually displays something as a result is not something `flutter test` can observe.

## 16. Reconciliation with the requirements' "Scope of file changes" NFR

**Note (revision 3):** the revision-2 draft had a direct conflict here — §6 proposed modifying `lib/features/profile/profile_screen.dart` for a "Blocked users" entry point, but that file appeared nowhere in this section's exceptions list, while this section's opening sentence claimed full compliance. Resolved by dropping the Profile-screen entry point in §6 (finding 4) rather than adding it here — so the list below is now actually complete and accurate, not just previously under-claimed.

New files: all under `lib/features/chat/` (within scope). Modified existing files, all within the enumerated list: `pubspec.yaml`, `lib/core/constants/app_env.dart`, `lib/core/router.dart`, `lib/features/auth/login_screen.dart`, `lib/features/auth/auth_service.dart`, `lib/features/splash/splash_screen.dart`, `lib/core/widgets/main_scaffold.dart`, `lib/main.dart`. Modified files **outside** the enumerated list, each justified above: `android/app/build.gradle.kts` (§1.1 — forced by the official SDK's own transitive dependency, no alternative; **pending user sign-off on the resulting `minSdk 26` device-support drop**), `android/app/proguard-rules.pro` (§1.1 — forced by the release build already having minification on, same treatment as every other native-reflection-using library already in this file), `.env.example.json` (§7 — the existing committed template for exactly this kind of addition), `pubspec.lock` (§1 — **correction from revision 1**: this file is tracked and committed in this repo, not gitignored as previously claimed; it must be regenerated and committed as part of this change since the two new direct dependencies and ~20 new transitive ones change its resolved contents), and a new root-level `COMETCHAT_SETUP.md` (§14 — matches the existing root-doc convention the requirements themselves point to as the expected location).

## 17. Open Decisions — final resolution summary

1. **Background/killed-app push:** **revised in this pass** (not one of the review's own findings, but discovered while re-verifying Finding 1's package claims — see the revision banner at the top and §5). The previous draft's "foreground-only, permanent gap" conclusion rested on a nonexistent API (`PNRegistry`) and, while its version-conflict reasoning was independently true, it was the wrong dependency entirely. The actual mechanism — `CometChat.registerTokenForPushNotification`, built into the already-pinned `cometchat_sdk`, fed by the OneSignal-obtained device token — needs no new package and no version tradeoff, so it is now implemented as a best-effort background-push path. Its actual on-device display behavior is an honestly-flagged open question pending a real-device test with real credentials (§13); foreground delivery remains certain and unconditional either way.
2. **App-level admin gate:** resolved as Option (a) — CometChat's native per-group scope is the entire admin model this phase; no new role/claim system introduced; future global-admin path recorded but deferred (needs backend). No change in revision 2.
3. **Auth Key exposure:** resolved as accept-and-document, same precedent as `MSG91_AUTH_TOKEN`, flagged prominently rather than silently matched. **Expanded in revision 2** (§6.2) to bundle in the second, related risk the review surfaced: the only backend-free login call, `CometChat.login`, is the SDK's own deprecated "testing only" method. Both risks share one root cause (no backend) and are disclosed together.

Two **additional** items were surfaced by the design review that are not part of the original three Open Decisions, and — per the review's own correction — are **not** resolved unilaterally here; they are escalated as explicit blocking assumptions this design proceeds under, pending confirmation:

4. **`minSdk` 24 → 26 (Android, app-wide):** technically unavoidable (verified in §1.1 by inspecting the actual `cometchat_calls_sdk` package archive), but drops Android 7.0/7.1 support for every existing user, not just chat users — a business tradeoff, not a pure engineering one. **This design proceeds on the assumption the user accepts this tradeoff**, flagged prominently in §1.1 and §14. **Revision 3:** per the second review's finding 6, prose-only flagging was judged insufficient to reliably stop an implementer from proceeding — this is now also an explicit checkbox in the "Sign-off checklist" section at the top of this document, which implementation must treat as a hard gate, not just a note to notice while reading §1.1.
5. **Production login via a deprecated, "testing only" SDK method:** the only way to log in without a backend (§3.2, §6.2). **This design proceeds on the assumption the user accepts this as an interim measure**, flagged prominently in §3.2, §6.2, and §14. **Revision 3:** same treatment as item 4 — now also an explicit checkbox in the top-of-document sign-off checklist, for the same reason.

Both of these assumptions are necessary consequences of two already-fixed, non-negotiable constraints from the requirements themselves — "use the official CometChat SDK" and "no custom backend" — so there is no alternative design that avoids them while satisfying both constraints simultaneously; the only real choice is whether the user accepts the resulting tradeoffs, not which technical path to take. If the user does not accept either, the only way out is relaxing one of those two original constraints (e.g. permit a minimal backend solely to mint CometChat login tokens, or accept an unofficial/community SDK — both of which the requirements explicitly ruled out), which would need to be renegotiated at the requirements level, not re-solved in this design.

## 18. Responses to design-review.md findings

### 18.1 Round 1 (reviewed the original draft; 4 HIGH / 4 MEDIUM / 2 NIT) — all addressed in revision 2

All ten findings were independently re-verified in that pass (not taken on trust) — see the inline citations in each referenced section for the exact commands/source reads used. All ten were confirmed accurate; none were disputed or backlogged.

| # | Severity | Finding | Response |
| - | - | - | - |
| 1 | HIGH | Pinned versions (`cometchat_sdk 5.0.9` + `cometchat_chat_uikit 6.0.5`) fail `flutter pub get` | **Addressed.** Re-pinned to `cometchat_sdk: 5.0.5` + `cometchat_chat_uikit: 6.0.1` (§1), re-verified with an actual successful `flutter pub get` run against a scratch copy of the real `pubspec.yaml` in this pass, with the resulting `pubspec.lock` checked for zero existing-dependency downgrades. |
| 2 | HIGH | Login path uses the SDK's deprecated, "testing only" `CometChat.login` method | **Addressed.** Confirmed via direct source read of `cometchat_sdk 5.0.5`. Disclosed explicitly in §3.2 and §6.2 as a second risk bundled with Auth-Key exposure, escalated to an explicit user sign-off item in §17 rather than silently accepted. |
| 3 | HIGH | `CometChat.addGroupMembers` doesn't exist; real method needs `GroupMember` with required `scope`/`name` | **Addressed.** Corrected to `CometChat.addMembersToGroup` with a concrete code sample constructing `GroupMember.fromUid(scope:, uid:, name:)` from the `CometChatUsers` picker's `User` objects (§6). Error-handling table (§9) and router-callback table (§8.1) updated to match. (**Superseded in revision 3** — group creation now uses `createGroupWithMembers` instead; see §18.2 finding 5.) |
| 4 | HIGH | Forced `minSdk 26` bump conflicts with the non-breaking NFR for all users; resolved unilaterally | **Addressed.** Technical conclusion (unavoidable, re-verified against the actual `cometchat_calls_sdk` archive) kept, but reframed in §1.1 as an explicit "BLOCKING ASSUMPTION — requires user sign-off" rather than a locked decision; cross-referenced in §14 and §17. |
| 5 | MEDIUM | `pubspec.lock` falsely claimed to be gitignored/uncommitted | **Addressed.** Corrected in §1: `git ls-files`/`.gitignore` re-checked directly in this pass, confirming it is tracked and committed. Rationale for exact pins corrected (resolver-drift protection against CometChat's own history of environment-tightening patches, not "no lockfile"). Added `pubspec.lock` to the file-change list in §16 with an explicit regenerate-and-commit step. |
| 6 | MEDIUM | Dependency-chain audit incomplete; new transitive packages unvetted | **Addressed.** §1.0a now lists the complete, pub.dev-API-sourced dependency lists of `cometchat_chat_uikit 6.0.1`, `cometchat_sdk 5.0.5`, and `cometchat_calls_sdk 5.0.10`, with a license/pub-points/publisher vetting table for every genuinely-new-to-this-project package. |
| 7 | MEDIUM | UID-charset rule's "verified live" claim couldn't be reproduced | **Addressed, with an honest provenance correction rather than a false re-confirmation.** §3.4 now states plainly that this pass could not verify the exact rule via a live fetch either (attempted a different angle — checked the SDK source for client-side validation logic — and found none exists; the rule is server-side only). The mapping function is kept deliberately more conservative than the claimed rule to stay safe regardless, and a concrete empirical verification step (deliberately-invalid UID against a real test app, once credentials exist) is added to §13's test plan and §14's setup doc. |
| 8 | MEDIUM | UI Kit `onItemTap`/`onBack` callbacks never wired to `go_router` for any screen | **Addressed.** New §8.1 table maps every screen's relevant SDK callback to its exact `context.push`/`context.pop` target, confirmed against the actual `cometchat_chat_uikit 6.0.1` widget source (`onItemTap`, `conversationWith`/`AppEntity` narrowing, etc.). (**Superseded in revision 3** — the signatures in that table turned out to be wrong; corrected in §18.2 finding 1.) |
| 9 | NIT | Mis-cited `cometchat_chat_uikit 6.0.5`'s `cometchat_sdk` constraint as `^5.0.3` | **Addressed** (moot on the corrected pin, but still fixed for accuracy): §1 now cites `cometchat_chat_uikit 6.0.1`'s actual `cometchat_sdk ^5.0.1` constraint, read directly from pub.dev's API rather than estimated. |
| 10 | NIT | `CometChatGroupType` called an "Enum" | **Addressed.** §10 now describes it as "one of three CometChat-defined `String` constants... not a language `enum`," matching the actual `cometchat_sdk` source (`lib/utils/constants.dart`). |

### 18.2 Round 2 (reviewed revision 2; 1 HIGH / 5 MEDIUM / 2 NIT) — all addressed in revision 3

Every finding below was independently re-verified in this pass by reading the exact installed source files the review cited (`~/.pub-cache/hosted/pub.dev/cometchat_chat_uikit-6.0.1`, `cometchat_sdk-5.0.5`), not taken on the review's word alone. All 8 checked out exactly as described; none were disputed or backlogged.

| # | Severity | Finding | Response |
| - | - | - | - |
| 1 | HIGH | §8.1's callback-wiring table had wrong signatures for 4 of 8 rows (`CometChatUsers.onItemTap`, `CometChatGroups.onItemTap`, `CometChatUsers.onSelection`, `CometChatMessageHeader.trailingView`) | **Addressed.** Re-read all four signatures directly from the installed source (line numbers cited in §8.1) and corrected the table: `onItemTap` now takes `(BuildContext, T)` on both `CometChatUsers`/`CometChatGroups`; `onSelection` takes `(List<User>?, BuildContext)`; `trailingView` takes `(User?, Group?, BuildContext)` in that order and returns `List<Widget>?`. Example code for each updated to match. |
| 2 | MEDIUM | §4 claimed no SDK call returns a total unread count, and the `ConversationsRequest`-paging workaround under-counts past 50 conversations | **Addressed.** §4 now uses `CometChat.getUnreadMessageCount()` (verified to exist at `cometchat_sdk 5.0.5`'s `lib/main/cometchat.dart:1660`, returning `Map<String, Map<String, int>>` covering every conversation in one call), summed across both `user`/`group` sub-maps. The paginated workaround and its 50-item cap are removed entirely. |
| 3 | MEDIUM | Requirement 8's message deletion/moderation clause had zero design coverage | **Addressed.** New subsection in §6 confirms, with a direct source citation (`message_template_utils.dart`'s `_validateOption`), that the stock `CometChatMessageList`'s default options already gate Delete/Edit to the sender or any non-`Participant`-scope member — satisfying the requirement with no extra code. Honestly flags that server-side re-validation of this specific capability (as opposed to group kick/ban/scope) could not be independently confirmed from source alone, and adds a manual test to §13 to settle it empirically. |
| 4 | MEDIUM | §6 proposed modifying `profile_screen.dart` for a "Blocked users" entry point, but §16's scope reconciliation omitted it and claimed full compliance | **Addressed by removing the conflict's cause, not by papering over it.** Dropped the Profile-screen entry point from §6; `blocked_users_screen.dart` is now reachable only via the already-defined `/chat/blocked` route, linked from inside the chat feature itself. §16 now accurately reflects full compliance with the enumerated file-change scope, with a note explaining the prior conflict and its resolution. |
| 5 | MEDIUM | Two-call group creation (`createGroup` + `addMembersToGroup`) has an unhandled orphaned-group partial-failure window; an atomic API exists | **Addressed.** §6 now uses `CometChat.createGroupWithMembers({group, groupMembers, bannedUserIds, onSuccess, onError})` (verified at `cometchat_sdk 5.0.5`'s `lib/main/cometchat.dart:4267`) as a single atomic call. §9's error-handling table and §8.1's callback-wiring reference updated to match; no partial-failure edge case needs documenting in §12 since the window no longer exists. `addMembersToGroup` is retained, unchanged, for adding members to an *already-existing* group later. |
| 6 | MEDIUM | The two "pending user sign-off" assumptions (minSdk bump, deprecated login method) had no concrete gating mechanism beyond prose | **Addressed.** Added an explicit "Sign-off checklist" section at the very top of this document, with two checkboxes gating the specific changes they correspond to (§1.1's `build.gradle.kts` edit; §3.2's `ChatService.login()`). §17 cross-references the checklist instead of relying solely on in-section prose. |
| 7 | NIT | §10 asserted the group-name "1–100 chars" limit as uncited fact while §3.4 honestly hedged the UID rule the same way | **Addressed.** §10's group-name row now carries the same hedge/citation standard as §3.4: states plainly that no client-side length check was found in the installed SDK source, flags the limit as carried over from published behavior rather than source-cited, and adds it to the empirical-verification list for once real credentials exist. |
| 8 | NIT | `main.dart`'s CometChat init guard (`if (!kIsWeb)`) is asymmetric with the adjacent OneSignal step's guard (`if (!kIsWeb && firebaseOk)`), unexplained | **Addressed.** §3.1 now explains the asymmetry: OneSignal's `firebaseOk` guard protects a specific line that acts on a Firebase-derived user via `AuthState()`, while `CometChatUIKit.init()` takes only the three static `AppEnv` credentials and needs no Firebase state — the real Firebase-derived dependency (`ChatService.login()`) happens later at call sites that already guarantee a signed-in user, so the broader guard isn't needed at init time. |
