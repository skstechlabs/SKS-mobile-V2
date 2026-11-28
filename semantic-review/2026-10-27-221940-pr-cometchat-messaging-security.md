# CometChat messaging — security review (credentials, admin enforcement, endpoints)

This is a targeted security pass over the CometChat 1:1/group messaging feature (`feature/cometchat-messaging`, diffed against `main`), scoped to three questions: are any CometChat/OneSignal secrets hardcoded or committed, are admin actions (kick/ban/scope-change/block/message-delete) actually enforced by CometChat's backend rather than client-only checks, and does the change introduce any new unauthenticated endpoint. The feature is a pure Flutter-client integration against CometChat's hosted SDK/UI Kit — no new server code exists in this repo, so "endpoints" here means routes/screens, not a backend surface. Credentials are injected via `String.fromEnvironment` matching the existing `MSG91_AUTH_TOKEN`/`ONESIGNAL_APP_ID` convention, and admin controls are delegated entirely to CometChat's stock UI Kit widgets and static SDK calls, with no custom permission layer added on top. Watch for: the CometChat Auth Key is shipped in the client and used with a SDK method CometChat itself marks testing-only (**confirmed**, disclosed by the author in `COMETCHAT_SETUP.md` §3a as an accepted tradeoff tied to the user's explicit no-custom-backend constraint); server-side rejection of privileged actions was verified by reading SDK source, not against a live CometChat backend (**confirmed gap, already disclosed** in `verification.md` §5).

**Verdict**: APPROVED

## High-level view

No CometChat or OneSignal secret appears anywhere in the diff outside the `String.fromEnvironment` pattern in `app_env.dart`. The only env-related file change is `.env.example.json`, and its three new `COMETCHAT_*` entries are placeholder strings (`your_cometchat_app_id_here`, etc.), not real values. `.env.json`/`.env.prod.json` (where real values would live) are gitignored and were never touched by this commit.

Admin and moderation actions — group member kick/ban/promote, 1:1 user block/unblock — are not reimplemented by this feature at all. They're delegated to CometChat's own `CometChatGroupMembers` widget and to the static `CometChat.blockUser`/`CometChat.unblockUser` SDK calls, which talk directly to CometChat's backend. There is no app-local permission table, role check, or gating conditional anywhere in the new code that could be bypassed to fake an admin action; the only way to perform one is to call CometChat's own API, which CometChat's servers authorize or reject based on the actor's actual group scope. The flip side, honestly disclosed in the task's own `verification.md`, is that this was confirmed by reading SDK source and widget wiring, not by observing a live rejection against a real CometChat backend — no CometChat credentials were available during implementation.

The feature introduces no new backend endpoint of any kind — there's no server code in this repository to add one to. The only new "surface" is a set of `go_router` routes (`/chat`, `/chat/conversation`, `/chat/group-info`, etc.) pointing at Flutter screens, consistent with how every other screen in this app is wired (no route in this router carries an explicit auth guard; that's a pre-existing, app-wide pattern, not something this feature changed).

The one real credential-handling gap is structural rather than a coding mistake: `ChatService.login()` authenticates with CometChat using the raw Auth Key embedded in the compiled client, via a method CometChat's own SDK annotates `@Deprecated('... for testing only')`. This means the Auth Key — a credential that can authenticate as any user in the CometChat app — is extractable from a release APK by anyone willing to decompile it. This isn't a defect introduced carelessly: it's documented explicitly in `COMETCHAT_SETUP.md` §3a as an accepted tradeoff, tied directly to the user's own constraint ruling out a custom backend (which is what CometChat's safer `loginWithAuthToken` flow would require), and the same risk model already exists for `MSG91_AUTH_TOKEN` in this codebase.

<details>
<summary>Issues (2)</summary>

1. **CometChat Auth Key embedded in client, login via testing-only SDK method** — `ChatService.init()`/`login()` use the full-access Auth Key directly (`comet_chat_gateway.dart` → `CometChatUIKit.init`/`login`, which internally call `CometChat.login(uid, authKey, ...)`, a method the installed SDK marks `@Deprecated('Use loginWithAuthToken for production. This method is for testing only.')`). Anyone who decompiles a release build can extract the key and authenticate as any user. Already disclosed as an accepted tradeoff in `COMETCHAT_SETUP.md` §3a given the user's explicit no-backend constraint; no action needed unless that constraint changes, at which point the fix is a minimal backend that mints per-user auth tokens via CometChat's "Create Auth Token" REST API.
2. **Server-side enforcement of privileged actions not empirically verified** — kick/ban/scope-change/block/message-delete all route through CometChat's own APIs (`CometChatGroupMembers` widget, `CometChat.blockUser`/`unblockUser`), which is architecturally sound, but no live CometChat backend was available to confirm a non-privileged client call is actually rejected server-side rather than merely hidden in the UI. This is explicitly called out as untested in `verification.md` §5. Action: run the manual test already listed in `COMETCHAT_SETUP.md`'s checklist (attempt a privileged action from a non-privileged account against a real CometChat app) once real dashboard credentials are available.

</details>

<details><summary>Details</summary>

### Credential verification methodology

Grepping the full diff and the single commit on this branch (`c327535`) for literal App ID/Region/Auth Key-shaped strings outside the `String.fromEnvironment` pattern in `app_env.dart` turns up nothing. `.env.json`/`.env.prod.json` — where real credentials would live per this project's convention — are `.gitignore`d and untouched by this commit; the only env-like file touched is `.env.example.json`, whose three new lines are template placeholders.

### Auth Key client-side exposure

`ChatService.init()` (`chat_service.dart`) builds `UIKitSettings` directly from `AppEnv.cometChatAuthKey` and passes it to `CometChatUIKit.init`; `ChatService.login()` flows into `CometChatUIKit.login(uid, ...)`, which resolves to `CometChat.login(uid, authKey, ...)` — a method the installed SDK annotates `@Deprecated('Use loginWithAuthToken for production. This method is for testing only.')`. CometChat's recommended alternative requires a server to mint a per-user token from the Auth Key so the key itself never reaches the client; this project has none, and the user explicitly ruled one out (`requirements.md` line 5). The Auth Key is a materially higher-privilege credential than a typical API key — it can authenticate as any CometChat user — so its presence in every release build is worth flagging on its own merits even though it's already disclosed and tied to an explicit, user-approved constraint.

### Admin action enforcement — group scope and blocking

`group_info_screen.dart` wraps `CometChatGroupMembers` directly, with the kick/ban/promote menu being the widget's own built-in long-press menu, gated internally by the viewing member's CometChat group scope. `chat_screen.dart`'s block action and `blocked_users_screen.dart`'s unblock action call `CometChat.blockUser`/`CometChat.unblockUser` directly. There is no code path in this diff where an app-level boolean gates a privileged action instead of CometChat's own scope system — the gating is entirely CometChat's, which means this feature's security posture for admin actions is exactly as strong as CometChat's own server-side scope enforcement, and no stronger. Whether a non-privileged client's direct API call to a privileged action (e.g. calling `kickGroupMember` with a `participant`-scope session) is actually rejected server-side, versus merely hidden in the UI, is flagged as unverified in `verification.md` §5, pending a live CometChat app.

</details>

<details>
<summary>File map</summary>

- `lib/core/constants/app_env.dart` — three new `String.fromEnvironment` CometChat credential fields, matching existing convention.
- `.env.example.json` — three new placeholder entries documenting the required env vars.
- `lib/features/chat/services/chat_service.dart` — singleton facade: SDK init/login/logout, push-token registration, group creation with retry.
- `lib/features/chat/services/comet_chat_gateway.dart` — thin interface over three static SDK calls, swappable only in tests.
- `lib/features/chat/services/chat_uid_mapper.dart` — deterministic Firebase UID → CometChat UID mapping.
- `lib/features/chat/services/chat_unread_count_service.dart` — global unread-count listener/counter for the nav badge.
- `lib/features/chat/screens/conversations_screen.dart`, `chat_screen.dart`, `new_chat_screen.dart`, `groups_screen.dart`, `group_create_screen.dart`, `group_info_screen.dart`, `blocked_users_screen.dart` — chat UI built on CometChat UI Kit widgets.
- `lib/features/chat/widgets/chat_error_view.dart` — shared "chat unavailable" error UI.
- `lib/core/router.dart` — new `/chat*` routes.
- `lib/core/widgets/main_scaffold.dart` — new chat nav icon with unread badge.
- `lib/features/auth/auth_service.dart`, `login_screen.dart`, `lib/features/splash/splash_screen.dart`, `lib/main.dart` — CometChat login/logout/init wired at existing Firebase auth lifecycle points.
- `android/app/build.gradle.kts` — `minSdk` raised from `flutter.minSdkVersion` (24) to 26, forced by a transitive CometChat dependency.
- `android/app/proguard-rules.pro` — keep rules for CometChat/EventBus classes.
- `pubspec.yaml`/`pubspec.lock` — exact pins for `cometchat_sdk 5.0.1` / `cometchat_chat_uikit 6.0.1`.
- `test/chat/chat_uid_mapper_test.dart`, `chat_service_login_logout_test.dart` — unit tests for UID mapping and login/logout error-swallowing.
- `COMETCHAT_SETUP.md` — setup/config docs, including the Auth Key and `minSdk` tradeoff disclosures.
- `.agents/tasks/cometchat-messaging/*` — requirements, design, design-review, verification docs for this task.

Full diff: `git diff main` in `.worktrees/cometchat-messaging` (branch `feature/cometchat-messaging`).

</details>
