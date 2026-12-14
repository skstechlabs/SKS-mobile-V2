# Fix notes

Appended per iteration. Each entry names what was changed, what was run, and what the
result was, so the reviewer can check the claim rather than take it.

## Iteration 1 — no `review.json` yet

`.agents/tasks/dark-theme-overhaul/review.json` did not exist, so this pass took its scope
from `runtime-verification.md` alone: fix anything that file records as a **defect** or as
**NOT VERIFIED** *and* that is actually fixable here.

### What was in scope, and what was not

`runtime-verification.md` records exactly one defect. Everything else it leaves open is a
gap in the evidence, not a fault in the build:

| Open item | Fixable in this pass? |
|---|---|
| Release-only startup crash, `flutter_local_notifications` boot receiver under R8 | **yes — fixed below** |
| Appearance screen, in-app toggle as a user action, signed-in Profile, Onboarding slides (Android) | no. All sit behind a sign-in that needs an SMS OTP this environment cannot receive. iOS verified the toggle as a real user action (`ios-combo-1-appearance.png` -> `ios-toggle-dark-applied.png`), which is the same code path |
| Scroll smoothness, both platforms | no. Needs frame timings from a profile build; the VM Service never answered on either platform. Not a code change |
| Reminders / video / sealed screens on Android, `main` baseline captures | no. Capture gaps, not defects. iOS captured Reminders (5.73:1) and the video player |
| Physical hardware, iOS release build | no. Not available here |
| Live OS flip under in-app Light/Dark on Android | no. Verified on iOS (`ios-prefdark-*.png`: 58.49 -> 58.36 -> 58.36 across light -> dark -> light) |
| Combination 5 light native splash (OS light + pref Dark) | **not attempted.** Recorded in that file as a known limitation, not a regression. The native splash window's background is resolved from the launch theme before `MainActivity.onCreate` runs, so the in-app preference cannot reach it; forcing it would change what every user sees at launch. Left for a product decision |

### The change

`android/app/proguard-rules.pro` — one new section, the Gson keep rules the
`flutter_local_notifications` README asks for (it defers to the Gson project's own ProGuard
example). Nothing else in the repository was touched.

The crash, from `release-coldstart-crash.txt`:

```
java.lang.RuntimeException: Unable to start receiver
    com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver
Caused by: java.lang.IllegalStateException: TypeToken must be created with a type argument
```

Confirmed against the plugin source in `~/.pub-cache`: `FlutterLocalNotificationsPlugin.java:508`
reads the persisted schedule back with an anonymous
`new TypeToken<ArrayList<NotificationDetails>>() {}`. R8 3.0+ needs the TypeToken subclass's
generic signature kept explicitly; `-keepattributes Signature` on its own is not enough, which is
why line 109 did not prevent this. The rules added:

- `-keep,allowobfuscation,allowshrinking class com.google.gson.reflect.TypeToken` and the same for
  `* extends …TypeToken` — the rule that fixes the crash;
- the `TypeAdapter` / `TypeAdapterFactory` / `JsonSerializer` / `JsonDeserializer` keeps, so the
  plugin's own `RuntimeTypeAdapterFactory` still resolves;
- `@SerializedName` field keep, and `-keep class com.dexterous.flutterlocalnotifications.models.** { *; }`
  — those field names are the on-disk JSON keys for notifications persisted by an earlier build,
  so obfuscating them would break reminders across an app update.

### What was run

| Step | Command | Result |
|---|---|---|
| Release build | `flutter build apk --release --dart-define-from-file=.env.classes-service.json` | exit 0, Gradle 183.5 s, `app-release.apk` 281.8 MB (`release-build-keeprules.txt`; `.log` is gitignored, so the log keeps
the `.txt` extension this directory already uses for `ios-flutter-run.txt`). `android/key.properties` and `android/app/sks-release-key.jks` were copied in for the build as before and remain uncommitted — `git status` is clean on both |
| Rules reached R8 | `grep` on `build/app/outputs/mapping/release/configuration.txt` | lines 394-395 and 412 are the new rules. `mapping.txt:472711` shows `com.google.gson.reflect.TypeToken -> u5.a` — shrunk and renamed, as `allowobfuscation,allowshrinking` intends, with its signature kept |
| Install identity | `adb install -r`, then `md5sum` on the installed `base.apk` | `42a42d3dbf8a60972cfa34cb8d968812`, byte-identical to the host APK. `dumpsys package` reports `flags=0x0`; `run-as com.spiritual.app` is refused with `package not debuggable`. Every measurement below is from the real release build |
| **The crash loop** | `release_coldstart_loop.sh 4` — `force-stop` -> `start` -> 12 s -> `topResumedActivity` + logcat grep | **4/4 reached `com.spiritual.app/.MainActivity`, 0 crash lines each** (`release-coldstart-after-keeprules.txt`). Before the fix the same loop was 4/4 *failures*: launcher in front, exactly one crash each |
| The receiver itself | `adb logcat -c` then `adb install -r`, which fires `MY_PACKAGE_REPLACED` — one of the two actions the receiver is registered for (`AndroidManifest.xml:121-130`) | logcat shows `Start proc …:com.spiritual.app for broadcast {com.spiritual.app/com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver}` and **no** `TypeToken` / `Unable to start receiver` / `FATAL EXCEPTION`. This is the exact frame that used to throw. `BOOT_COMPLETED` could not be used directly: `am broadcast` refuses it as a protected broadcast (`SecurityException: Permission Denial … uid=2000`), so the reboot path specifically is still inferred from the shared `onReceive`, not observed |
| Static analysis | `flutter analyze --no-pub` | 298 issues, 1 error — the same pre-existing `lib/test_audio_infrastructure.dart:103` `undefined_method` as `analyze-baseline.txt`, which had 387 issues and the identical single error. No new diagnostic (`analyze-after-keeprules.txt`) |

### Theme re-verification on the rebuilt APK

A ProGuard keep rule cannot change Dart rendering, but the binary is new, so the field
condition was re-walked: OS dark (`cmd uimode night yes`), app data cleared so no stored
preference exists — combination 2, the exact field-report state.

| Capture | Measurement |
|---|---|
| `android-keeprules-recheck-mission-values.png` | **`IDENTICAL (1080x2324, 2509920 px)`** to the committed `android-release-combo-2-mission-values.png` below the status bar. Pixel-for-pixel the frame the previous pass measured |
| `android-keeprules-recheck-vision-block.png` | Our Mission heading 17.28:1, its body `#BFB4A8` on `#2A2521` **7.44:1**, Our Values rows `#E8E3DC` on `#2A2521` **11.88:1**, app title 14.61:1, bottom nav 15.90:1 (`textscan.py`). Same numbers as the recorded pass. OCR reads the full Mission and Values copy, so the text is present and legible, not merely dark-on-dark |
| Light frames | none. Every frame captured across both walks under OS dark measures mean luma 30-55; a light palette sits near 200-240 |

One sub-4.5 band appears at rows 2133-2145: `#A9653E` on `#100D0B`, 4.26:1, centred near x=490.
That is the raised centre meditation button's accent fill at the top edge of the nav bar — the
same graphical element already documented on iOS, above the 3:1 floor for non-text, and OCR finds
no text in those rows.

Two notes on how the walk went, since they affect how the files should be read:

- `release_walk.sh` was first run with the app's existing data and landed on the Create Profile
  gate — the cached-Google-credential trap its own comment warns about. That frame was
  `IDENTICAL` to the committed `android-combo-6-createprofile.png`, which is itself a small piece
  of no-regression evidence, but it is not Home, so the data was cleared and the walk redone.
- After `pm clear` the first-run screens shift the script's tap coordinates, so the walk was
  finished by reading the screen with the `ocr` helper and tapping the notification primer's
  "Maybe later" at its OCR'd centre (537, 2200). `android-keeprules-recheck-vision-block.png` was
  therefore captured with Home already scrolled, which is why it does not match
  `android-release-combo-2-home-top.png`; the 8-swipe parity frame after it does match, exactly.

### Still not verified after this pass

Unchanged from `runtime-verification.md`, plus one narrowing: the startup crash is fixed on the
`force-stop` -> `start` path and on `MY_PACKAGE_REPLACED`, both observed. A real device **boot**
is still not exercised — the emulator refuses a synthetic `BOOT_COMPLETED` — and the fix rests on
both actions entering the same `onReceive`.
