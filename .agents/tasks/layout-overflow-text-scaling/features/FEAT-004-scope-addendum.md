# FEAT-004 scope addendum — Defect 1 is NOT confined to the six shell routes

Recorded during FEAT-003 from two orchestrator notifications carrying direct user
feedback. This file exists so the item survives into FEAT-004 and the convergence
loop instead of living only in a session transcript. **FEAT-003 did not act on it
beyond recording it and gathering the route evidence below — the audit and the
fixes are FEAT-004's work.**

## What the user said

1. On seeing progress: *"i have seen this behaviour in almost all the screens"* —
   about Defect 1, content hidden under the footer / last control not clickable.
2. When asked which screens: *"songs screen, classes screen, profile etc... almost
   all screens"*.

The standing rule applies: a user-reported symptom is not closed by a static read.
Two of the three screens they named are outside everything fixed so far.

## Route table (lib/core/router.dart, verified in this worktree)

`ShellRoute` is declared at router.dart:152 and wraps exactly six `GoRoute`s.
Every other route is a sibling of the shell, so it has **no** `MainScaffold` and
therefore no footer, no `MiniAudioPlayer` and no `bottom_chrome.dart` reservation.

### Shell routes — footer present, covered by FEAT-001's `bottomChromeHeight` contract

| path | line | screen |
| --- | --- | --- |
| `/` | 176 | HomePage |
| `/learnings` | 182 | LearningsPage |
| `/meditation/timer` | 188 | MeditationTimerPage |
| `/all-songs` | 194 | AllSongsPage — **user-named**; also carries its own low trailing spacer (bottom 16) |
| `/events` | 200 | EventsPage |
| `/kalpataru` | 206 | KalpataruPage |

### Top-level routes — NO footer, NOT touched by FEAT-001

`/splash` (117), `/language-selection` (121), `/profile-selection` (125),
`/login` (129), `/profile-setup` (133), `/permissions` (137),
`/notification-permission` (141), `/chat` (214) + `new` (218) + `groups` (222) +
`groups/create` (226) + `blocked` (230), `/chat/conversation` (236),
`/chat/group-info` (248), `/onboarding` (255), `/guruji-connect` (263),
`/guru-journey` (267), `/kundalini-science` (271), `/benefits` (275),
`/chakras` (279), `/chakra-detail` (283), `/youtube-player` (291),
`/notifications` (301) + `:notificationId` (305), `/profile` (314) +
`edit` (318) + `list` (322), `/edit-profile` (328), `/reminders` (332) +
`add` (336) + `edit/:reminderId` (340), `/meditation/history` (349),
`/meditation/sessions` (353), `/settings/ringtone` (357),
`/settings/wallpaper` (361), `/settings/language` (365), `/settings/theme` (369),
`/now-playing` (373), `/classes/:classId/days` (378),
`/classes/days/:dayId/video` (391).

No nested shells exist; the chat/profile/notifications/reminders sub-routes are
`routes:` children of a top-level `GoRoute`, which does not add a shell.

### Where the user's three screens land

- **Songs** = `/all-songs` → shell, footer, covered by FEAT-001.
- **Profile** = `/profile` (+ `edit`, `list`) and `/edit-profile` → top-level, NOT covered.
- **Classes** = `/classes/:classId/days` (`lib/features/learnings/class_days_list_screen.dart`)
  and `/classes/days/:dayId/video` → top-level, NOT covered. The plan's inventory
  never named the classes screens; they live under `lib/features/learnings/`,
  which is why a `lib/features/classes/` scan would have found nothing.

So "almost all screens" is accurate from the user's seat: the footer is only one of
the two occluders. On the ~39 top-level routes the same symptom comes from the
device inset instead — the iOS home indicator (34lp) or the Android navigation bar
(24-52lp, worst in 3-button mode) — wherever a screen's bottom content has no
`SafeArea(bottom: true)` or equivalent bottom padding.

Evidence that this is real and not theoretical: `lib/features/profile/profile_screen.dart`
contains no `SafeArea`, no `MediaQuery.paddingOf(context).bottom` and no
`bottomChromeHeight` reference at all.

## What FEAT-004 must do

1. Treat bottom-inset correctness on top-level routes as a first-class deliverable
   of this run, equal in weight to FEAT-001 — not a deferred follow-up.
2. Audit every route above for: scroll views with no bottom safe-area padding,
   `Positioned(bottom: N)` CTAs, `Column`s ending in a button with no inset, and
   bottom sheets/dialogs with edge-adjacent actions.
3. Fix centrally: `BottomChromeInset` / `bottomChromeHeight(context)` where the
   footer exists, `MediaQuery.paddingOf(context).bottom` / `SafeArea(bottom: true)`
   where it does not. If many top-level screens need the same treatment, add a
   shared helper beside `lib/core/widgets/bottom_chrome.dart` rather than editing
   39 files with ad-hoc per-screen constants — repeating the original per-screen
   guessed-constant mistake is explicitly not acceptable.
4. Mandatory named acceptance criteria, with device screenshots proving the last
   interactive control is visible AND actually tapped (same bar as the
   Kalpataru/Chakras/Kundalini quote shots): `/profile`, `/edit-profile`,
   `/classes/:classId/days`, `/classes/days/:dayId/video`, `/all-songs`.
5. Device verification must cover breadth, not just the six shell routes: at
   minimum the auth/login flow, profile, settings, notifications, reminders, chat
   and the immersive content screens. Android must be checked in **both** gesture
   and 3-button navigation modes; 3-button has the largest inset and is the
   likeliest repro of what the user saw.
6. If this materially exceeds FEAT-004's budget, pause with a warning and let the
   orchestrator decide to extend or split — do not silently narrow the route list.
7. If the audit finds the top-level routes clean after all, say so explicitly with
   this table as evidence and ask the user which screens they saw it on. Do not
   silently close the item.
