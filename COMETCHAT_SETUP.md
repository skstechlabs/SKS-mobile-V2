# CometChat Messaging — Setup Guide

This app has an additive `lib/features/chat/` module built on the official
**CometChat Flutter Chat SDK** (`cometchat_sdk`) and **CometChat Flutter UI
Kit** (`cometchat_chat_uikit`). It is wired into the app's existing Firebase
Auth login/logout flow, `go_router` navigation, `AppTheme`, and OneSignal
push setup. This document covers everything a developer with no prior
CometChat exposure needs to configure and understand it.

## 1. Prerequisites

1. A CometChat account at [cometchat.com](https://www.cometchat.com) with an
   app created in the CometChat dashboard.
2. From **Dashboard → your app → API Keys / Credentials**, note down:
   - **App ID**
   - **Region** (e.g. `us`, `eu`, `in`)
   - **Auth Key** (the "full access" auth key — see the security warning in
     §3 before using it)

None of these are hardcoded anywhere in this repo. They are injected at
build time via `--dart-define`, exactly like `MSG91_AUTH_TOKEN` and
`ONESIGNAL_APP_ID` already are.

## 2. Local configuration — passing the three values

This repo's existing convention (see `README.md` and
`lib/core/constants/app_env.dart`) is `String.fromEnvironment('X')` fed by
`--dart-define` / `--dart-define-from-file`. The three new keys follow it
exactly:

```dart
// lib/core/constants/app_env.dart
static const String cometChatAppId   = String.fromEnvironment('COMETCHAT_APP_ID');
static const String cometChatRegion  = String.fromEnvironment('COMETCHAT_REGION');
static const String cometChatAuthKey = String.fromEnvironment('COMETCHAT_AUTH_KEY');
```

Add them to your own untracked `.env.json` / `.env.prod.json` (both already
`.gitignore`d — never commit real values), following the existing file's
shape. `.env.example.json` at the repo root has been updated with
placeholder entries as the template:

```json
{
  "MSG91_WIDGET_ID": "your_msg91_widget_id_here",
  "MSG91_AUTH_TOKEN": "your_msg91_auth_token_here",
  "API_BASE_URL": "http://localhost:3012",
  "ONESIGNAL_APP_ID": "your-onesignal-app-id",
  "GOOGLE_CLIENT_ID": "your_web_oauth_client_id.apps.googleusercontent.com",
  "COMETCHAT_APP_ID": "your_cometchat_app_id_here",
  "COMETCHAT_REGION": "your_cometchat_region_here",
  "COMETCHAT_AUTH_KEY": "your_cometchat_auth_key_here"
}
```

Run / build exactly the way this project already does for `ONESIGNAL_APP_ID`
today (`README.md`'s documented release flow):

```bash
# Debug run, flags from a file:
flutter run --dart-define-from-file=.env.json

# Release build, flags from a file (existing project convention):
flutter build apk --release --dart-define-from-file=.env.prod.json

# Or individually, same pattern as MSG91_AUTH_TOKEN/ONESIGNAL_APP_ID today:
flutter run \
  --dart-define=COMETCHAT_APP_ID=xxx \
  --dart-define=COMETCHAT_REGION=xxx \
  --dart-define=COMETCHAT_AUTH_KEY=xxx \
  --dart-define=ONESIGNAL_APP_ID=xxx \
  ...
```

If these three `--dart-define` values are omitted or wrong (e.g. the dummy
`test-app-id`/`test-region`/`test-auth-key` used for CI/verification
builds), the app still launches normally — `ChatService.init()`/`login()`
catch the SDK's rejection, log it, and the rest of the app (including
Firebase login) is completely unaffected. The Chat tab itself shows an
inline "Chat is unavailable right now" message with a Retry button instead
of crashing.

## 3. ⚠️ Two accepted tradeoffs — read before shipping

Both of the items below were explicitly surfaced during design review and
are **accepted, documented tradeoffs**, not oversights. Both share the same
root cause: this project has no custom backend, and the user has explicitly
ruled one out for this feature.

### 3a. Auth Key is shipped in the client, and login uses a method CometChat's own SDK marks "testing only"

- `ChatService.login()` calls `CometChatUIKit.login(uid)`, which internally
  calls `CometChat.login(uid, authKey, ...)`. Reading the installed SDK
  source (`cometchat_sdk-5.0.1/lib/main/cometchat.dart`) directly, this
  method is annotated:
  `@Deprecated('Use loginWithAuthToken for production. This method is for testing only.')`
- The production-recommended alternative, `loginWithAuthToken`, requires an
  auth token minted **server-side** via CometChat's REST "Create Auth
  Token" API — i.e. a backend. This project has none, and building one
  solely to protect this key was explicitly ruled out of scope.
- Practical consequence: the CometChat Auth Key is embedded in the compiled
  client via `--dart-define` and is extractable from a release APK with
  effort, by anyone who decompiles it. It can authenticate as **any**
  CometChat user in this app.
- This repo already ships `MSG91_AUTH_TOKEN` under the identical risk model
  (same `String.fromEnvironment` pattern, same "embedded in the release
  binary" exposure) — this is not a new class of risk for this codebase,
  but it is a real one and is called out explicitly here rather than
  silently matched to that precedent.
- **If this is ever unacceptable:** the fix requires introducing a minimal
  backend whose only job is to call CometChat's "Create Auth Token" REST
  endpoint with the Auth Key and hand the resulting token to the client,
  which then calls `CometChat.loginWithAuthToken(token)` instead. That is a
  backend-introduction decision, not something this feature can resolve on
  its own.

### 3b. Android `minSdk` raised from 24 to 26 — app-wide, not just for chat users

- `cometchat_chat_uikit` unconditionally depends on `cometchat_calls_sdk`
  (confirmed transitively in `pubspec.lock`, even though this feature never
  renders any calling UI). Every published `cometchat_calls_sdk` version in
  the v5 line hardcodes `minSdkVersion 26` in its own `android/build.gradle`.
- `android/app/build.gradle.kts`'s `defaultConfig.minSdk` was changed from
  `flutter.minSdkVersion` (Flutter 3.38.5's default: 24) to the literal
  `26`. This is a **process-wide** setting — there is no way to keep
  `minSdk 24` for the rest of the app while only requiring 26 for the chat
  feature; a single APK/AAB has exactly one `minSdk`.
- Practical consequence: this app **can no longer be installed or updated
  on Android 7.0/7.1 (API 24–25) devices**, for every existing user, not
  just users who open the Chat tab.
- This was verified empirically: `flutter build apk --debug` (with dummy
  CometChat credentials) succeeds with `minSdk = 26`; the official package
  gives no way around this short of not using it at all (which would
  violate the "use the official CometChat SDK" requirement).

## 4. Dependency pinning — and a real compile-time incompatibility found during implementation

```yaml
cometchat_sdk: 5.0.1
cometchat_chat_uikit: 6.0.1
```

Both are **exact** pins (no caret), added as **direct** dependencies (not
just pulled in transitively by the UI Kit), because `ChatService` calls raw
`cometchat_sdk` APIs (`CometChat.createGroup`, `CometChat.addMembersToGroup`,
`CometChat.blockUser`/`unblockUser`, `CometChat.getUnreadMessageCount`,
`CometChat.registerTokenForPushNotification`, `CometChat.addMessageListener`)
that the UI Kit widgets don't expose directly.

**Why `cometchat_sdk` is pinned at exactly `5.0.1`, not a later `5.0.x`
patch:** this needed a real, empirical correction during implementation,
not just a `flutter pub get` check:

- `flutter pub get` and `flutter analyze` both pass cleanly with
  `cometchat_sdk` anywhere in `5.0.1`–`5.0.5` paired with
  `cometchat_chat_uikit 6.0.1` (satisfies `cometchat_chat_uikit`'s declared
  `cometchat_sdk: ^5.0.1` constraint, and `5.0.5` is the highest `5.0.x`
  still compatible with this project's `flutter_secure_storage: ^9.0.0`).
- However, **`flutter test` and `flutter build apk` both fail to compile**
  with `cometchat_sdk: 5.0.5` paired with `cometchat_chat_uikit: 6.0.1`,
  with a real, reproducible error:
  ```
  Error: 'CardMessage' is exported from both
  'package:cometchat_chat_uikit/shared_ui/src/clean_architecture/data/models/interactive_message/card_message.dart'
  and 'package:cometchat_sdk/src/domain/models/messages/card_message.dart'.
  ```
  This is a genuine incompatibility between these two specific package
  versions (`cometchat_sdk` 5.0.2+ introduces its own `CardMessage` class
  that collides with `cometchat_chat_uikit 6.0.1`'s own internal
  `CardMessage`), and it is **not caught by `flutter pub get` or `flutter
  analyze`** — only by the kernel compiler used by `flutter test` and
  `flutter build`. This is exactly the kind of failure the task's own
  instruction anticipated ("adjust only if they genuinely fail").
- Downgrading `cometchat_sdk` to exactly `5.0.1` — `cometchat_chat_uikit
  6.0.1`'s own declared minimum, and the version it was actually tested
  against — removes the ambiguous `CardMessage` export entirely. `5.0.1`
  still satisfies this project's `flutter_secure_storage: ^9.0.0`
  constraint, so no other dependency is affected.

**Whoever revisits these versions later:** re-run `flutter pub get` *and*
`flutter build apk --debug` (not just `pub get`/`analyze`) before bumping
either package — CometChat ships frequent patch releases, and this project
already hit one real cross-package incompatibility that only a full build
surfaces.

## 5. UID mapping scheme

Firebase UIDs are mapped to CometChat UIDs deterministically by
`ChatUidMapper.mapFirebaseUidToCometChatUid` (`lib/features/chat/services/chat_uid_mapper.dart`):

- lowercase the Firebase UID
- replace every character outside `[a-z0-9_-]` with `_`
- prefix with `fb_`
- if the result would exceed CometChat's 100-character UID limit, truncate
  and append an 8-character SHA-256-derived suffix so two different long
  inputs never collide after truncation

This is deliberately **more conservative** than CometChat's publicly
documented UID charset rule — this pass could not independently verify that
exact rule from CometChat's own SDK source (no client-side UID validation
exists in the installed `cometchat_sdk` — the charset is enforced
server-side only) or from CometChat's docs site (a client-rendered SPA that
returns no readable rule text via a plain HTTP fetch). The mapping is safe
regardless of the exact limit because it only ever emits a strict subset of
any charset CometChat is known to publish.

**Recommended follow-up once real credentials exist:** attempt
`CometChatUIKit.login` with a deliberately illegal UID (e.g. containing `@`
or a space) against a real CometChat test app and record the exact
`CometChatException.code`/`message` here, to turn this from a conservative
assumption into a verified fact. Not done in this pass — no real
credentials were available.

## 6. Admin / role model

CometChat's native group scopes are the **entire** admin model for this
feature — no new app-level role/claim system was introduced (there was none
to begin with; `UserModel` has no `role`/`isAdmin`/`staff` field anywhere in
this codebase).

- Every group member has one of three CometChat-defined scopes:
  `CometChatMemberScope.admin`, `.moderator`, `.participant` (the group
  creator defaults to `admin`; new members added via
  `GroupCreateScreen`/`GroupInfoScreen` default to `participant`).
- New groups are created as `CometChatGroupType.private` (not `.public`).
  CometChat treats public groups as open-join — any authenticated user can
  call `joinGroup` on a known GUID without being added, and a kicked (not
  banned) member can simply rejoin — which would undermine this admin-
  controlled membership model. `private` requires an admin/moderator to add
  a member via `addMembersToGroup`; there is no self-join path. `groups_screen.dart`
  also sets `joinedOnly: true` on its `GroupsRequestBuilder` so the "your
  groups" list only ever shows groups the viewer has actually joined.
- Promoting/demoting a member's scope, kicking, and banning are all done
  through the stock `CometChatGroupMembers` widget
  (`lib/features/chat/screens/group_info_screen.dart`) — its built-in
  long-press menu already gates these actions by the *viewing* member's own
  scope, and the action itself is rejected **server-side** by CometChat if
  attempted without sufficient scope (not merely hidden client-side).
- Message deletion in a group is gated the same way by the stock
  `CometChatMessageList` widget: a message's sender, or any member whose
  group scope is not `participant`, sees the delete option. This is
  client-side gating backed by `CometChatMessageList`'s own logic; whether
  CometChat's `deleteMessage` REST call itself re-validates the caller's
  scope server-side was not independently confirmed from the SDK source in
  this pass — treat this as the one admin-control capability that still
  needs a manual two-account verification pass (see §8).
- Blocking (`lib/features/chat/screens/blocked_users_screen.dart`,
  `CometChat.blockUser`/`unblockUser`) is **self-scoped**: any signed-in
  user can block another user on their own behalf, stopping mutual 1:1
  messaging between just those two accounts. It is not a platform-wide ban,
  and that matches the literal requirement text ("a blocked user cannot
  send a 1-to-1 message to the user who blocked them").
- There is no cross-group, platform-wide "super-admin" concept. If one is
  needed later, it requires new infrastructure (a Firebase custom claim set
  by a Cloud Function, or a Firestore/remote flag) — deferred, since it
  needs backend work that is out of scope for this feature.

## 7. Push notifications

- **Foreground (certain, zero gap):** `UIKitSettings.autoEstablishSocketConnection
  = true` (set in `ChatService.init()`) keeps CometChat's own WebSocket
  connection alive while the app is foregrounded; `CometChatMessageList` /
  `CometChatConversations` already subscribe to it internally. A message
  appears live with no extra code.
- **Background/killed app (best-effort, implemented, not independently
  verified on a real device):** `ChatService.registerForPushNotifications()`
  calls `CometChat.registerTokenForPushNotification(token, ...)` using
  whatever device push token OneSignal already holds
  (`OneSignal.User.pushSubscription.token`), both immediately after a
  successful CometChat login and again whenever OneSignal reports the token
  changed (`addObserver`). This reuses the *existing* OneSignal
  integration directly — no new push package, no new native code.
- **Dashboard step required:** in the CometChat dashboard, enable the Push
  Notifications extension and point it at the **same Firebase project**
  this app's `google-services.json`/OneSignal setup already uses, so the
  token CometChat receives is valid for the sender it pushes through.
- **Known, honestly-stated limitation:** registering the token only
  guarantees CometChat's server *attempts* delivery via FCM/APNS. Whether
  the resulting push actually displays while the app is backgrounded or
  killed depends on whether CometChat sends an FCM *notification*-type
  payload (displays automatically, no further code needed) or a *data*-type
  payload (routing then depends on which `FirebaseMessagingService`
  receives it — `cometchat_sdk` registers none of its own, so OneSignal's
  existing native handler would receive it, and whether that handler passes
  through a payload shape it doesn't recognize as its own was not verified
  in this pass). **This was not empirically tested** — no real CometChat
  credentials or a second physical test device were available during this
  implementation pass. Recommended next step: send a message to a
  backgrounded/killed test device once real credentials are configured, and
  record the actual result here.
- This does not touch or modify any existing OneSignal call site, listener,
  or registration — `ChatService` only *reads* the already-public
  `pushSubscription.token`/`addObserver` API.

## 8. UI theming — reusing `AppTheme` in the CometChat UI Kit

Requirement 9 requires CometChat screens to reuse `AppTheme` colors
wherever the UI Kit's theming hooks allow it. Every stock CometChat UI Kit
widget (`CometChatConversations`, `CometChatMessageList`,
`CometChatMessageHeader`, `CometChatMessageComposer`, `CometChatUsers`,
`CometChatGroups`, `CometChatGroupMembers`) reads its colors via
`CometChatThemeHelper.getColorPalette(context)`, which resolves
`Theme.of(context).extension<CometChatColorPalette>()` — a standard Flutter
`ThemeExtension`.

`lib/features/chat/theme/chat_theme.dart` maps `AppTheme`'s palette
(primary/background/text/border/icon/button colors) onto a
`CometChatColorPalette` instance, and `ChatThemeScope` is a small wrapper
widget that merges it into the ambient `Theme`'s extensions. `router.dart`
wraps every `/chat/*` route's screen with `ChatThemeScope`, so the mapping
is applied once per route rather than per widget, and only for the chat
subtree — it never modifies the app's global `MaterialApp.theme`, so no
existing screen's `Theme.of(context)` output changes.

## 9. Testing checklist (manual, two accounts)

The automated test suite (`test/chat/`) covers the UID mapper and the
login/logout error-swallowing behavior only — see `verification.md` for
what ran. Everything below requires two real CometChat test accounts (or
devices) and real dashboard credentials; it was **not** executed in this
pass (no real credentials were supplied):

1. Open a 1:1 conversation between two test accounts, send a message from
   each side, confirm real-time delivery and full history.
2. Create a group from account A with account B as an initial member,
   confirm B can see/send in the group immediately.
3. Remove B from the group as A; confirm B can no longer send/view new
   messages in that group.
4. Promote B to `moderator` from A's `group_info_screen.dart`; confirm the
   change is reflected when B queries their own scope fresh (not just
   cached).
5. As a `participant`-scoped B, attempt to kick/ban another member or
   delete another member's message, both via the UI (option should be
   hidden) and by calling the underlying SDK method directly if possible —
   confirm CometChat's server rejects the direct call, not just the UI.
6. Block B from A (`chat_screen.dart`'s overflow menu or
   `blocked_users_screen.dart`); confirm B's subsequent send attempt is
   rejected server-side (inspect the SDK's returned
   `CometChatException`, not just a disabled button).
7. Unblock B; confirm messaging resumes.
8. Open a conversation with unread messages, confirm the Chat nav badge
   (and the conversation row's own badge) clears after opening it.
9. Run the existing `build-and-test-onesignal.bat` flow (or an equivalent
   manual check) and confirm OneSignal login/tag-setting/foreground
   notification display for existing (non-chat) features is unaffected.
10. Attempt login/group-creation with a deliberately CometChat-illegal UID
    (see §5) and record the actual server response.
11. Send a message to a backgrounded/killed test device (see §7) and
    record whether a system notification actually appears.
12. As a user who is not a member of a given group, attempt to call
    `CometChat.joinGroup`/open that group's GUID directly; confirm
    CometChat rejects it server-side (the group is `private`, see §6) and
    that `groups_screen.dart` never lists it in the first place
    (`joinedOnly: true`).
