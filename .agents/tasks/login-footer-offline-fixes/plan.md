# Implementation Plan — Login/Session, Footer, Header, iOS Identity, Offline-First Caching

Source of truth: `requirements.md` + the APPROVED `design.md` (verdict in
`design-review.json`) in this same task directory. Every file/line referenced
below was verified directly against the current worktree source during
planning (baseline `main@e9da8be`, worktree `login-footer-offline-fixes`).

**Baseline verification state (recorded before any change, for comparison):**
- `flutter analyze`: 381 issues, exactly **1 error** —
  `undefined_method 'isAudioCached'` in `lib/test_audio_infrastructure.dart:103`
  (pre-existing, unrelated, explicitly called out in requirements.md NFR-5 —
  do not fix).
- `flutter test`: **2 pre-existing failing tests**, both unrelated to this
  task's scope:
  1. `test/audit/protected_asset_preservation_test.dart` — fails to load
     because `docs/modernization/phase-2-icons/icon-mapping-report.json` is
     missing on disk.
  2. `test/widget_test.dart` ("Counter increments smoke test") — a stale
     default Flutter-template test asserting counter-app behavior this app
     never had.
  "No new failures" for every verification step below means: no failures
  beyond these 2, plus the 1 analyzer error above.

The work splits into 5 independently-shippable groups, ordered by dependency
risk (the session bug fix first since it's the highest-severity functional
bug and touches no other group's files; the two same-file UI items grouped
together; iOS identity and offline-caching last since neither is touched by,
or touches, anything else).

---

## Group A — Single persistent session / fix false "please log in" (Items 1 & 2)

- [ ] 1. Remove the hidden session-wipe side effect in `ApiService`'s token
      lookup. In `_getIdToken()`'s "no JWT found" branch, delete the call to
      `_forceLogoutDueToMissingToken();` and delete the
      `_forceLogoutDueToMissingToken()` method definition itself (its only
      call site). Replace the deleted call with a comment + `debugPrint`
      explaining that a missing JWT is expected/valid for a Google session
      with no JWT pair, or any session while offline, and that this method
      must return `null` and let the existing post-catch `return null;` /
      `❌ _getIdToken: no valid token available` path stand — every caller of
      `_getIdToken()` already handles a `null` token by returning
      `{'success': false, 'message': 'Not authenticated'}` for that one call,
      so no caller's return shape changes.
      Files: `lib/core/services/api_service.dart` (the "No JWT found in
      secure storage" branch inside `_getIdToken`, and the
      `_forceLogoutDueToMissingToken` method immediately below it).
      Verify: `flutter analyze` shows no new errors (still exactly the 1
      pre-existing `test_audio_infrastructure.dart` error); grep
      `_forceLogoutDueToMissingToken` in `lib/` returns zero matches (method
      fully removed, no dangling reference).

- [ ] 2. Confirm (read-only, no code change) that the two invariants this fix
      depends on are already correct and untouched: `AuthState.logout()`
      (`lib/features/auth/auth_state.dart`) is the only writer that clears
      `cached_user_data`/`cached_auth_token` together with
      `SecureStorageService().clearAll()`, and `AuthState.initialize()`'s
      startup "JWT sanity check" (discards a *phone* user's stale cache only
      at startup, leaves Google users alone) is unchanged. This step is a
      verification checkpoint, not an edit — if either has drifted from the
      design's description, stop and re-plan before proceeding to Group B.
      Files: `lib/features/auth/auth_state.dart` (read only).
      Verify: `flutter test test/auth_test.dart` passes (exercises
      `SplashScreen`/`AuthState` construction) with no new failures.

- [ ] 3. Run the full regression check for this group.
      Files: none (verification only).
      Verify: `flutter analyze` (no new errors) and `flutter test` (no new
      failures beyond the 2 documented pre-existing ones) from the repo root.

---

## Group B — Login screen redesign: single active auth method (Item 3)

Depends on Group A only in the sense that both touch files under
`lib/features/auth/` — no functional dependency; safe to do after Group A
lands cleanly so a regression is attributable to one group at a time.

- [ ] 4. Add three additive, optional, backward-compatible parameters to
      `AppFormField`/`_AnnouncingFormField`: `prefixText` (`String?`),
      `inputFormatters` (`List<TextInputFormatter>?`), and `onSubmitted`
      (`ValueChanged<String?>?`). Thread all three into the underlying
      `FormBuilderTextField` call: `prefixText` goes into
      `InputDecoration(hintText: ..., prefixText: widget.prefixText)`;
      `inputFormatters`/`onSubmitted` are passed straight through as
      `FormBuilderTextField(..., inputFormatters: widget.inputFormatters,
      onSubmitted: widget.onSubmitted)`. No existing call site passes any of
      the three, so every current usage is unaffected (all default to
      `null`).
      Files: `lib/core/widgets/form/app_form_field.dart` (both the public
      `AppFormField` class and the private `_AnnouncingFormField`/
      `_AnnouncingFormFieldState` it delegates to).
      Verify: `flutter test test/core/widgets/form/app_form_field_test.dart
      test/core/widgets/form/payload_shape_property_test.dart
      test/core/widgets/form/invalid_input_blocking_property_test.dart
      test/core/widgets/form/app_submit_button_property_test.dart` — all
      pass unchanged (new params are additive and default-null).

- [ ] 5. In `login_screen.dart`'s `build()`, wrap the "or" divider `Row` +
      `_buildGoogleButton()` block in an `AnimatedSize` (duration 220ms,
      `Curves.easeOut`, `alignment: Alignment.topCenter`) that renders the
      divider+Google column when `_otpStep == _OtpStep.idle` and
      `const SizedBox.shrink()` otherwise. Fold the two `SizedBox(height:
      20)` spacers immediately before/after the divider `Row` into the new
      wrapper's child column; leave the pre-existing `AnimatedSwitcher`
      (phone/OTP step) and the trailing `SizedBox(height: 16)` before "Skip
      for now" exactly as they are, outside and unaffected by the new
      wrapper. Do not touch `_sendOtp`, `_verifyOtp`, `_resendOtp`,
      `_signInWithGoogle`, `_handleLoginResult`, the resend-cooldown timer,
      `OtpSmsRetriever`, or the "Skip for now" link.
      Files: `lib/features/auth/login_screen.dart` (`build()`, the region
      immediately after the existing `AnimatedSwitcher` block, roughly
      lines 456–487 as currently laid out).
      Verify: `flutter test test/features/auth/login_screen_test.dart` passes;
      add/confirm a case in that file (or a new test if none exists)
      asserting that after tapping "Send OTP", `find.byType(OutlinedButton)`
      (Google button) and the divider's `Text('or')` are absent from the
      tree, and that tapping the OTP step's back arrow restores them.

- [ ] 6. Migrate `_buildPhoneInputStep()`'s hand-built two-`Container`/
      `TextFormField` phone-number field onto the now-extended `AppFormField`:
      `name: 'mobile'`, `label: 'Mobile Number'`, `prefixText: '+91  '`,
      `hintText: '9876543210'`, `initialValue: _phoneController.text` (required
      so the typed number survives a phone→OTP→back-to-phone round trip,
      since `AppFormField` has no `controller` param and only seeds from
      `initialValue` once at `State` creation), `keyboardType:
      TextInputType.phone`, `textInputAction: TextInputAction.done`,
      `focusNode: _phoneFocus`, `inputFormatters: [
      FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(10)]`
      (carried over verbatim from the deleted field — dropping these would
      regress existing behavior), `onChanged: (v) => _phoneController.text = v
      ?? ''`, `onSubmitted: (_) => _isLoading ? null : _sendOtp()` (reproduces
      today's `onFieldSubmitted` Done-key behavior). No `validator` — keep
      `_sendOtp()`'s own existing regex check as-is. Delete the old
      two-`Container`/`TextFormField` block entirely.
      Files: `lib/features/auth/login_screen.dart` (`_buildPhoneInputStep()`).
      Verify: `flutter test test/features/auth/login_screen_test.dart` passes
      — in particular any case covering phone-number entry, OTP send, and
      round-tripping back to the phone step with the number preserved.

- [ ] 7. Run the full regression check for this group.
      Files: none (verification only).
      Verify: `flutter analyze` and `flutter test` — no new errors/failures
      beyond the documented baseline.

---

## Group C — Footer redesign + header title visibility (Items 4 & 6)

Both items edit `lib/core/widgets/main_scaffold.dart`; grouped together so
the file is only touched once per review cycle.

- [ ] 8. Round the bottom-nav bar's top corners without clipping the
      meditation icon's rise. In `_buildBottomNav`'s bar-background
      `Positioned.fill` `Container` (the one with `color: colors.surface`),
      add `borderRadius: BorderRadius.only(topLeft: Radius.circular(r),
      topRight: Radius.circular(r))` to its `BoxDecoration`, where `r =
      DesignTokens.of(context).radius.last + 4` (`16 + 4 = 20`) — computed
      from the existing token scale, not a bare literal. Do not wrap the
      outer `Stack` in `ClipRRect`/`ClipPath` (it would clip the meditation
      icon's `Positioned(top: -riseAbove, ...)` rise, which depends on the
      existing `clipBehavior: Clip.none`).
      Files: `lib/core/widgets/main_scaffold.dart` (`_buildBottomNav`, the
      bar-background `Container`'s `BoxDecoration`).
      Verify: `flutter test test/core/widgets/main_scaffold_test.dart` passes;
      add/confirm a case asserting the bar-background `Container`'s
      `BoxDecoration.borderRadius` has `topLeft`/`topRight` > 0 and
      `bottomLeft`/`bottomRight` == `Radius.zero`.

- [ ] 9. Eliminate the color seam at the bottom safe-area inset. Change the
      outer wrapper `Container`'s `color` from `colors.background` to
      `colors.surface` so the `SafeArea(top: false)` inset strip matches the
      bar above it exactly, reading as one continuous surface flush with the
      screen edge. Do not touch `SafeArea(top: false)` itself.
      Files: `lib/core/widgets/main_scaffold.dart` (`_buildBottomNav`'s outer
      `Container`).
      Verify: `flutter test test/core/widgets/main_scaffold_test.dart` — no
      new failures (visual "no gap" claim is a manual device check per
      Acceptance Criterion 7, not unit-testable).

- [ ] 10. Give the meditation nav icon a documented size exception so its
      glyph isn't silently clamped to 20-24lp inside its new badge. Add
      `sizeException: IconSizeException(48.0, reason: '...')` to the
      `'nav.meditation'` `IconMapping` entry (documenting that the badge is
      sized responsively from `medIconSize` and a fixed 48lp glyph leaves a
      visible margin at every screen width in the 90-120lp `medIconSize`
      range).
      Files: `lib/core/icons/app_icon_registry_init.dart` (`'nav.meditation':
      IconMapping(...)`).
      Verify: `flutter test test/core/icons/icon_size_clamping_property_test.dart
      test/core/icons/icon_registry_test.dart test/core/icons/nav_icon_variant_property_test.dart`
      — passes, and specifically confirms `resolveIconSize` now returns
      `48.0` for `nav.meditation` regardless of requested size.

- [ ] 11. Wrap the meditation nav icon in a circular, darkened-primary badge.
      Inside the existing `SizedBox(width: medIconSize, height: medIconSize)`
      / `Center` (itself inside the unchanged `GestureDetector`/`PressScale`/
      `Semantics` wrapper), add a `Container` of diameter `medIconSize *
      0.78`, `BoxShape.circle`, `color: _darkenForBadge(colors.primary)`, and
      a subtle `BoxShadow` (`AppTheme.textPrimary.withValues(alpha: 0.18)`,
      `blurRadius: 10`, `offset: Offset(0,3)`), with the existing `AppIcon`
      call centered inside it. Remove the now-meaningless `size: medIconSize`
      argument from that `AppIcon` call (the new `IconSizeException` from
      step 10 always overrides any requested size). Add a new private
      top-level helper, `Color _darkenForBadge(Color color, [double amount =
      0.22]) => Color.lerp(color, Colors.black, amount) ?? color;`. Do not
      change the outer `SizedBox`'s size, the `riseAbove` computation, or any
      `Semantics`/`PressScale`/`GestureDetector` wiring.
      Files: `lib/core/widgets/main_scaffold.dart` (`_buildBottomNav`'s
      meditation-icon `Positioned` block, plus one new top-level helper
      function in the same file).
      Verify: `flutter test test/core/widgets/main_scaffold_test.dart` passes;
      add/confirm a case finding the new circular `Container` by
      `BoxShape.circle` and asserting its `color` equals
      `_darkenForBadge(DesignTokens.light.colors.primary)` for a fixed theme.

- [ ] 12. Fix the header title's font size to stay legible at the app's
      existing 2.0× text-scale clamp. In `_buildAppBar`, change
      `titleFontSize` from `(screenWidth / 20).clamp(16.0, 22.0)` to that same
      expression divided by `MediaQuery.textScalerOf(context).scale(1.0)`
      clamped to `[1.0, 2.0]` — i.e.
      `(screenWidth / 20).clamp(16.0, 22.0) /
      MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 2.0)`. Do not
      wrap `title` in `Flexible` (confirmed in design.md to crash — `AppBar`'s
      `title` sits in a `BoxParentData` slot, not a `Flex`); `title` stays the
      same plain `Text(..., maxLines: 1, overflow: TextOverflow.ellipsis)`
      with only its `fontSize` changed. `NavigationToolbar` already bounds
      the title's available width from `leading`/`actions` — no other change
      is needed.
      Files: `lib/core/widgets/main_scaffold.dart` (`_buildAppBar`).
      Verify: add a widget test (new, if `main_scaffold_test.dart` doesn't
      already have one) pumping `MainScaffold` on a non-home, non-slide route
      (so `showBackButton` is true, both action icons present) inside a
      `MediaQuery` with `textScaler: TextScaler.linear(2.0)`, parameterized
      over `Size(320, 640)` and `Size(360, 640)`: assert the title `Text`
      never wraps to 2 lines (`tester.getSize` height matches a single line)
      at either width. This test **must be run and pass**, not just written,
      before this item is considered done — run `flutter test
      test/core/widgets/main_scaffold_test.dart` and confirm no
      `ParentDataWidget`/layout exceptions and no test failures.

- [ ] 13. Run the full regression check for this group.
      Files: none (verification only).
      Verify: `flutter analyze` and `flutter test` — no new errors/failures
      beyond the documented baseline. Manually visually confirm (device/
      simulator, light + dark theme) Acceptance Criterion 7 (rounded top
      corners, flush bottom, darker circular badge) and Acceptance Criterion
      9 (title legible at 2.0× scale on a 360×640 and ideally a 320×640
      viewport).

---

## Group D — iOS identity: app name "SKS" and matching launcher icon (Item 5)

Independent of Groups A-C and E; touches only iOS config/assets, no Dart
source.

- [ ] 14. Change the iOS app's displayed name. Edit
      `CFBundleDisplayName` from `"Divine Path"` to `"SKS"` and
      `CFBundleName` from `"spiritual_app"` to `"SKS"`.
      Files: `ios/Runner/Info.plist`.
      Verify: `grep -A1 "CFBundleDisplayName\|CFBundleName"
      ios/Runner/Info.plist` shows `SKS` for both (Android's
      `android:label="SKS"` in `android/app/src/main/AndroidManifest.xml` is
      already correct and needs no change).

- [ ] 15. Enable and correctly configure iOS launcher-icon generation. In the
      `flutter_launcher_icons:` block, flip `ios: false` to `ios: true`, and
      add `remove_alpha_ios: true` + `background_color_ios: "#FFFBF5"` (same
      hex as the existing `adaptive_icon_background`) — required because
      `assets/images/Guruji_logo.JPG` is actually a 600×600 RGBA PNG despite
      its extension, and an alpha-containing 1024×1024 icon fails App Store
      icon validation. Leave `image_path`/`adaptive_icon_*` keys unchanged.
      Files: `pubspec.yaml` (`flutter_launcher_icons:` block).
      Verify: `cat pubspec.yaml | sed -n '/flutter_launcher_icons:/,/^$/p'`
      shows all 5 keys present.

- [ ] 16. Generate the iOS icon set and verify every slot. Run `dart run
      flutter_launcher_icons` from the repo root. Then verify: (a) exactly 21
      `.png` files exist in
      `ios/Runner/Assets.xcassets/AppIcon.appiconset/`; (b)
      `python3 -c "import json; print(len(json.load(open('ios/Runner/Assets.xcassets/AppIcon.appiconset/Contents.json'))['images']))"`
      prints `25` (not 19, not 21 — `iphone`/`ipad` idioms legitimately share
      filenames at several sizes); (c)
      `python3 -c "import json; d=json.load(open('ios/Runner/Assets.xcassets/AppIcon.appiconset/Contents.json')); print(len({i['filename'] for i in d['images']}))"`
      prints `21`, matching the 21 files on disk (no dangling reference, no
      gap); (d) `file
      ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png`
      reports `1024 x 1024` and `8-bit/color RGB` (no `A` — confirms the
      alpha channel was stripped per step 15).
      Files: `ios/Runner/Assets.xcassets/AppIcon.appiconset/*.png`,
      `ios/Runner/Assets.xcassets/AppIcon.appiconset/Contents.json`
      (generated — do not hand-edit).
      Verify: the four checks above, run in this order, all pass.

- [ ] 17. Run the full regression check for this group.
      Files: none (verification only).
      Verify: `flutter analyze` and `flutter test` — unaffected (no Dart
      source touched in this group), confirming no regression was
      introduced; no new errors/failures beyond the documented baseline.

---

## Group E — Offline-first asset caching (Item 7, largest group)

Independent of Groups A-D. Extends four existing caching layers
(`SksCacheManager`, `ImagePreloaderService`, `AudioCacheService`,
`DataCacheService`/`PersistentCacheService`) rather than replacing any of
them; introduces exactly one new file.

- [ ] 18. Make the audio catalog survive an offline relaunch. In
      `AudioRepository.fetchAllAudios()`, right after the existing
      `DataCacheService().set(CacheKeys.audios, audios, ttl: const
      Duration(minutes: 5))` call (inside the success branch, ~line 103),
      add a second write: `await PersistentCacheService().set(CacheKeys.audios,
      {'items': audios.map((a) => a.toJson()).toList()}, ttl: const
      Duration(days: 365));` — map `audios` (the already-parsed
      `List<AudioModel>`) through its own `toJson()` explicitly; do not pass
      the raw `audioList` or `audios` directly (bare `jsonEncode` cannot
      serialize `AudioModel` and would silently fail inside
      `PersistentCacheService.set`'s own try/catch). In the method's
      existing `catch` block (network failure), before its final `return
      []`, add a disk-fallback read: `final disk = await
      PersistentCacheService().get(CacheKeys.audios); if (disk != null &&
      disk['items'] is List) { return (disk['items'] as List).map((j) =>
      AudioModel.fromJson(j as Map<String, dynamic>)).toList(); }`.
      Files: `lib/core/repositories/audio_repository.dart`
      (`fetchAllAudios()`).
      Verify: `flutter analyze` (confirm `AudioModel.toJson()`/`fromJson()`
      exist and compile against this usage — both already exist per
      `audio_model.dart`); `flutter test` with no new failures; add a focused
      unit test (new file `test/core/repositories/audio_repository_test.dart`
      if none exists, otherwise extend it) that round-trips a fixed
      `AudioModel` list through `PersistentCacheService().set`/`.get` using
      the same `{'items': [...]}` shape and asserts the decoded list equals
      the original (pure JSON round-trip, no network/mocking needed).

- [ ] 19. Add the single source-of-truth list of bulk-syncable CDN image
      URLs, excluding the 5 known-invalid placeholders. Add
      `static const List<String> syncableImageUrls = [...]` to `CdnImages`,
      listing every real image constant currently defined in the file
      (`homeHeroImage`, `guruji`, `gurujiLogo`, ... through the
      `kalpataruSlide*` set) and explicitly excluding `blissCenter`,
      `guruPoornima2025`, `mahaSivaratri2025`, `sks8thAnniversary`,
      `vastraDaanam` (each already commented `// TODO: Add actual ID`) and
      the same-URL aliases (`guruJourneySlide1`/`chakraSlide1`/
      `kalpataruSlide2`, which equal `guruji`/`chakras`/`kalpataruSlide1`
      respectively) — document both exclusions with a comment.
      Files: `lib/core/constants/cdn_images.dart`.
      Verify: add a unit test (new file
      `test/core/constants/cdn_images_test.dart`) asserting
      `CdnImages.syncableImageUrls` does not contain any of the 5 placeholder
      URLs and is non-empty; run `flutter test
      test/core/constants/cdn_images_test.dart`.

- [ ] 20. Create the new `AssetSyncService` orchestration layer. New file
      implementing: a `factory`-singleton class with a `_manifestKey`
      (`'asset_sync_manifest_v1'`) persisted as a JSON string via
      `SharedPreferences` (`{manifestVersion, lastSyncedAt, imageUrlHash,
      syncedImageCount, syncedAudioUrls}`); `Future<void>
      syncInBackground()` that computes `sha256(CdnImages.syncableImageUrls
      .join('|'))` (via the already-present `crypto` package) and calls two
      private sub-passes regardless of whether the hash changed
      (`_syncImages()`/`_syncAudio()`), then rewrites the manifest; `Future<void>
      _syncImages()` iterating `CdnImages.syncableImageUrls` and calling
      `await SksCacheManager().getSingleFile(url)` per URL inside its own
      try/catch (log-and-continue on failure — `getSingleFile` itself already
      no-ops the network call when a valid cached entry exists, so no
      separate pre-check is needed); `Future<void> _syncAudio()` constructing
      a disposable local `AudioProvider()`, calling `.initialize()` if not
      already initialized, then for each `a.audioUrl` in `.allAudios` (deduped,
      non-empty) calling `AudioCacheService().downloadAndCache(url)` only if
      `!await AudioCacheService().isCached(url)`; two
      `@visibleForTesting` counters, `debugSyncRoundsStarted` and
      `debugAssetsSkippedAsCached`, incremented at the obvious points
      (mirrors `ImagePreloaderService`'s existing `debugPreloadRoundsStarted`
      precedent) so a test can assert sync behavior without mocking the
      underlying singletons. This class opens no new HTTP client and no new
      on-disk cache directory — it only calls into `SksCacheManager`/
      `AudioCacheService`'s existing public, context-free download paths.
      Files: `lib/core/services/asset_sync_service.dart` (new).
      Verify: `flutter analyze` (compiles, no unused-import/type errors); add
      a new test file `test/core/services/asset_sync_service_test.dart`
      covering: (a) the manifest hash is a pure function — same URL list
      twice yields the same hash, a different list yields a different hash;
      (b) a fixed manifest JSON round-trips through encode/decode without
      exceptions on a corrupt/missing-key input (falls back to "no manifest"
      rather than throwing). Run `flutter test
      test/core/services/asset_sync_service_test.dart`.

- [ ] 21. Wire the background sync into app startup without blocking
      navigation. In `SplashScreen._preloadImages()`, after the two existing
      calls (`AssetCacheService().warmWithContext(context)` and
      `ImagePreloaderService().preloadCriticalImages(context).timeout(...)`),
      add a third, non-awaited call: `AssetSyncService().syncInBackground();`
      — not inside the 3-second timeout, not on `_performInitialization`'s/
      `_navigate`'s await chain, matching the two existing calls' established
      non-blocking pattern exactly.
      Files: `lib/features/splash/splash_screen.dart` (`_preloadImages()`).
      Verify: `flutter test test/auth_test.dart` (exercises `SplashScreen`
      construction/build) passes with no new failures, confirming the added
      call does not throw synchronously or block the widget tree from
      building.

- [ ] 22. Run the full regression check for this group.
      Files: none (verification only).
      Verify: `flutter analyze` and `flutter test` from the repo root — no
      new errors/failures beyond the documented baseline (1 pre-existing
      analyzer error, 2 pre-existing test failures). Manually confirm (device/
      simulator) Acceptance Criteria 10-12: fresh install downloads critical
      images + at least one audio file with a recorded manifest; airplane-mode
      relaunch plays previously-cached audio and renders a previously-cached
      image while an API-only action shows a clear offline error; a second
      online relaunch with no manifest change triggers no re-download
      (`debugAssetsSkippedAsCached` > 0, `debugSyncRoundsStarted` still
      incrementing by exactly 1 per launch).

---

## Final cross-cutting verification (after all 5 groups land)

- [ ] 23. Full-suite regression and functionality-preservation check. Run
      `flutter analyze` (expect exactly the 1 pre-existing
      `test_audio_infrastructure.dart` error, zero new errors) and `flutter
      test` (expect exactly the 2 pre-existing failures named at the top of
      this plan, zero new failures) from the repo root. Additionally grep-
      confirm (per requirements.md Acceptance Criterion 14 — a sanity check
      only, not a substitute for the test run above) that
      `FirebaseAuth`, `AuthState`, `SecureStorageService`, `AudioCacheService`,
      `ImagePreloaderService`, and `DataCacheService` call sites are all still
      present and still called from the same features as before — net
      additions only around the Group A defect fix and the Group E
      orchestration layer, nothing deleted.
      Files: none (verification only).
      Verify: both commands above, plus the grep check, all pass/match
      expectations.
