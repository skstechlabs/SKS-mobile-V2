# Review — CometChat Messaging Feature (aggregated)

**Verdict: CHANGES_REQUESTED**

Sources: logic-review (`2026-10-27-221851-review.md`, verdict NEEDS_CHANGES), security-review (`semantic-review/2026-10-27-221940-pr-cometchat-messaging-security.md`, verdict APPROVED), and `verification.md`.

## Verification evidence

- `flutter pub get`: **PASS**
- `flutter analyze`: **PASS** — zero new issues from `lib/features/chat/`; the 518 pre-existing project-wide issues are unchanged.
- `flutter test`: **PASS** — 17/19 passing. The 2 failures (`widget_test.dart`, one case in `auth_test.dart`) are pre-existing and independently reproduced as failing on `main` with no chat changes at all — unrelated to this feature.
- `flutter build apk --debug` (dummy `--dart-define` credentials): **PASS**
- No non-Flutter/Dart technology was introduced. Native-side changes are limited to standard plugin configuration (`build.gradle.kts` `minSdk`, `proguard-rules.pro` keep rules) — no custom Kotlin/Java/Swift source, no new server/backend code anywhere in the diff.

## Blocking findings (required for next iteration)

1. **HIGH — Groups default to open-join (`CometChatGroupType.public`)** (`group_create_screen.dart`, `chat_service.dart`)
   Any authenticated user can self-join a group's GUID without being added, and a kicked (not banned) member can simply rejoin. This directly undermines the admin-controlled membership requirement. Fix: create new groups as `CometChatGroupType.private` (or password-protected, per `design.md`'s intent).

2. **HIGH — `CometChatGroups()` has no `joinedOnly` scoping** (`groups_screen.dart`)
   The screen's own doc comment calls it the "your groups" list, but the widget has no request-builder restriction, so it plausibly lists every public group in the app rather than just the viewer's own. Fix: set `joinedOnly: true` on the `GroupsRequestBuilder`. Directly related to finding 1 — both need fixing together to close the gap.

3. **MEDIUM — Requirement 9 (AppTheme reuse for CometChat UIKit screens) not implemented** (`lib/features/chat/`)
   No use of `CometChatTheme`/`CometChatThemeHelper` anywhere in the chat module; stock UI Kit widgets render with CometChat's default palette instead of the app's theme. Fix: map `AppTheme` onto `CometChatTheme` via `CometChatThemeHelper`, applied for the chat route subtree or globally after `CometChatUIKit.init`.

## Non-blocking (resolved / accepted / informational)

- **Sign-off checklist (minSdk 24→26, deprecated `CometChat.login`) — resolved.** The user has explicitly pre-approved both as defaults for this implementation, and both are already documented as accepted tradeoffs in `COMETCHAT_SETUP.md`. No code change needed.
- **`design.md` text is stale vs. the actual implementation.** The doc still describes the atomic `createGroupWithMembers` call and a widget-scoped unread mechanism that the code correctly avoids in favor of better fixes. Doc drift in an internal planning artifact, not a code defect — optional cleanup, does not block.
- **CometChat Auth Key embedded in client via testing-only login method — accepted tradeoff.** Direct, disclosed consequence of the user's no-custom-backend constraint; documented in `COMETCHAT_SETUP.md` §3a. No action needed unless that constraint changes.
- **Server-side enforcement of privileged actions not empirically verified against a live backend.** Architecturally sound (no app-level permission layer to bypass; all gating is CometChat's own), but unverified live due to lack of real credentials. Already disclosed in `verification.md` §5 and `COMETCHAT_SETUP.md`'s manual test checklist.

## Why CHANGES_REQUESTED

Two HIGH findings (public, self-joinable groups + an unscoped groups list) materially undermine the explicitly required admin-controlled, kick/ban-based group membership model — this is a real functional defect, not a nitpick, and both have concrete, small fixes (two call sites) rather than requiring a return to design. The security review is a clean APPROVED, and all build/test/analyze verification evidence holds up. Once findings 1–3 are addressed, this should clear on the next pass.
