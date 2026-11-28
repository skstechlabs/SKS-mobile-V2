# CometChat messaging — security re-check after group-privacy fix (pass 2)

This is a second security pass over `feature/cometchat-messaging` (diffed against `main` in `.worktrees/cometchat-messaging`), re-running the same three checks as the first pass — committed secrets, backend-enforced admin actions, new unauthenticated endpoints — now that commit `559305b` has landed on top of `c327535`. That commit (prompted by the logic review's findings 1–3) switched new groups from `CometChatGroupType.public` to `.private`, added `joinedOnly: true` to the groups list, and introduced `ChatThemeScope` for UI theming. None of those three changes touch credential handling or introduce a backend surface, but the group-privacy switch is directly relevant to this review's admin-enforcement question, since public groups were the mechanism by which a kicked member could bypass removal. Watch for: the CometChat Auth Key is still shipped in the client via the SDK's testing-only login method, an already-disclosed, user-accepted tradeoff carried over unchanged from the first pass (**confirmed**, unchanged since `c327535`); and live server-side rejection of a privileged action from a non-privileged session is still unverified against a real CometChat backend (**confirmed gap, already disclosed**, now with a concrete manual test added to `COMETCHAT_SETUP.md` §9 item 12 but not yet executed).

**Verdict**: APPROVED

## High-level view

No CometChat or OneSignal secret appears anywhere in the diff outside `app_env.dart`'s `String.fromEnvironment` pattern. This is unchanged from the first pass — the fix commit touched `router.dart`, `group_create_screen.dart`, `groups_screen.dart`, and a new `chat_theme.dart`, none of which reference credentials.

Admin enforcement got measurably better, not just unchanged. Kick/ban/promote still route entirely through the stock `CometChatGroupMembers` widget (`group_info_screen.dart`), and block/unblock still call `CometChat.blockUser`/`unblockUser` directly (`chat_screen.dart`, `blocked_users_screen.dart`) — same as the first pass, no app-level permission layer to bypass. What changed is that groups are now created `CometChatGroupType.private` instead of `.public`, which closes the specific gap the first pass's companion logic review flagged: public groups let any authenticated user self-join a known GUID via `joinGroup`, making a plain "kick" reversible by the kicked member simply rejoining. Private groups require an admin/moderator to add a member through `addMembersToGroup`; there's no client-side flag enforcing this, it's CometChat's own group-type semantics on the server.

No new backend endpoint exists in this diff, same as the first pass — there's still no server code in this repository. `router.dart`'s only change in this commit is wrapping each `/chat/*` route's screen in `ChatThemeScope` for theming; no route gained or lost an auth guard, and the app-wide absence of route-level auth guards remains the pre-existing, unmodified pattern it was in the first pass.

<details>
<summary>Issues (1)</summary>

1. **Server-side enforcement of privileged actions still not empirically verified** — kick/ban/block and the new private-group join restriction are architecturally sound (no app-level gate to bypass), but no live CometChat backend has been used to confirm the server actually rejects a non-privileged client's direct API call (e.g. a non-member calling `joinGroup` on a private group's GUID, or a `participant`-scope member calling `kickGroupMember`). `COMETCHAT_SETUP.md` §9 now has a concrete manual test for this (item 12); run it once real CometChat dashboard credentials are available.

</details>

<details>
<summary>Details</summary>

### Credential handling — unchanged, still clean

`git grep` across the branch for `authKey`/`appId`/`region`-shaped literals outside `app_env.dart` turns up nothing beyond the expected `AppEnv.cometChat*` field reads inside `chat_service.dart`. `.env.example.json`'s three new `COMETCHAT_*` entries are still template placeholders (`your_cometchat_app_id_here`, etc.), and `.env.json`/`.env.prod.json` — where real values live per this project's convention — remain `.gitignore`d and untouched across both commits on this branch.

### Group-privacy fix closes a real admin-enforcement gap

`group_create_screen.dart` now constructs `Group(guid: guid, name: name, type: CometChatGroupType.private)`, with an inline comment explaining why `.public` would have undermined admin-controlled membership. `groups_screen.dart` sets `groupsRequestBuilder: GroupsRequestBuilder()..setJoinedOnly(true)`, so the list no longer surfaces groups the viewer hasn't joined. Both changes are scoped exactly to the two call sites the prior logic review flagged, and the enforcement itself is still entirely CometChat's — private-group join requires `addMembersToGroup` by an admin/moderator, with no client-side check that a bypass could skip. `group_info_screen.dart` (kick/ban/promote) and `chat_screen.dart`/`blocked_users_screen.dart` (block/unblock) are untouched by this commit and remain as verified in the first pass.

</details>

<details>
<summary>File map</summary>

- `lib/features/chat/screens/group_create_screen.dart` — new groups created as `CometChatGroupType.private` instead of `.public`.
- `lib/features/chat/screens/groups_screen.dart` — `GroupsRequestBuilder` now sets `joinedOnly: true`.
- `lib/features/chat/theme/chat_theme.dart` — new file mapping `AppTheme` onto `CometChatColorPalette`, no credential or endpoint surface.
- `lib/core/router.dart` — wraps `/chat/*` routes in `ChatThemeScope`; no auth-guard changes.
- `COMETCHAT_SETUP.md` — documents the group-privacy fix and adds a manual live-verification test item (§9 item 12).
- `.agents/tasks/cometchat-messaging/{review.json,review.md,verification.md,2026-10-27-221851-review.md}` — review/verification artifacts from the prior pass, added/updated by this commit.

Unchanged from the first pass: `lib/core/constants/app_env.dart`, `.env.example.json`, `chat_service.dart`, `comet_chat_gateway.dart`, `group_info_screen.dart`, `chat_screen.dart`, `blocked_users_screen.dart`.

Full diff: `git diff main` in `.worktrees/cometchat-messaging` (branch `feature/cometchat-messaging`). Fix commit alone: `git show 559305b`.

</details>
