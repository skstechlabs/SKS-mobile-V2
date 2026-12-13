# Implementation Plan: UI Modernization & Production Readiness

## Overview

This plan implements the seven-phase, non-destructive modernization defined in `requirements.md` and `design.md`: audit tooling and report generation (Phase 1), the centralized `Icon_System` and icon replacement (Phase 2), finalized third-party dependencies (Phase 3), `Design_Tokens`/`Theme_Manager` (Phase 4), the `State_Widget`/`Image_Component`/`Form_Component` families plus responsive, animation, accessibility, and performance fixes applied across `lib/features/**` (Phase 5), Android/iOS production validation (Phase 6), and the `Final_Report`/`Compliance_Report` (Phase 7). Implementation language is Dart/Flutter, matching the existing `spiritual_app` codebase and the design document's concrete Dart interfaces (no pseudocode-to-language decision is required).

Each phase ends with an explicit checkpoint task representing the Approver sign-off gate from Requirement 19.5/20.1–20.6; later-phase tasks assume that gate has been passed, consistent with the design's `PhaseGate` state machine. Property-based test sub-tasks (marked `*`) cite the correctness property number they implement from `design.md`.

## Tasks

### Phase 1 — Audit (Requirement 1, 2, 5, 13, 15, 16, 17, 20.1)

- [x] 1. Set up audit tooling foundation
  - [x] 1.1 Define shared report data models and directory layout
    - Create `IconInventoryEntry`, `DependencyDecision`, `AuditFinding`, `ReadinessStatus`, `ApprovalRecord`, `PhaseGateState` (with hand-written `toJson`/`fromJson`) and the `docs/modernization/` directory structure
    - _Requirements: 1.1_
  - [x] 1.2 Implement the approval-gate state machine
    - Implement `approvals.json` read/write utility and `PhaseGateState.canAdvance()` per the design's `PhaseGate` mechanism
    - _Requirements: 19.5, 19.7, 20.1, 20.2, 20.3, 20.4, 20.5, 20.6_
  - [x]* 1.3 Write property test for the phase gate
    - **Property 32: The phase gate never advances without complete artifacts and a recorded approval, and a rejection always blocks advancement**
    - **Validates: Requirements 19.5, 19.7, 20.1, 20.2, 20.3, 20.4, 20.5, 20.6**

- [x] 2. Implement `AssetClassifier`
  - [x] 2.1 Implement `classify()` disposition logic
    - Implement the pure classification function returning exactly one of `protected`, `mappable`, `flagNoEquivalent`, `flagUnknownCategory`, `flagUnresolvedPath`
    - _Requirements: 2.3, 2.4, 2.7, 2.8_
  - [x]* 2.2 Write property test for `AssetClassifier`
    - **Property 6: Every icon inventory entry resolves to exactly one disposition**
    - **Validates: Requirements 2.3, 2.4, 2.5, 2.7, 2.8**

- [x] 3. Implement `icon_scan.dart`
  - [x] 3.1 Scan and classify raster icon usages
    - Walk `lib/**/*.dart` for `Image.asset`/`.png`/`.jpg` icon literals, cross-reference `assets/images/**`, classify each hit via `AssetClassifier`, and emit `icon-inventory.json`/`.md`
    - _Requirements: 1.1, 2.1, 2.2_
  - [x]* 3.2 Write unit tests for `icon_scan.dart` edge cases
    - Cover unresolved file paths, unknown asset categories, and no-vector-equivalent flags
    - _Requirements: 2.4, 2.7, 2.8_

- [x] 4. Implement `dependency_scan.dart`
  - [x] 4.1 Parse dependencies and classify candidate libraries
    - Parse `pubspec.yaml`/`pubspec.lock`, resolve latest-compatible versions with an `"undetermined"` fallback, and classify the 20 Requirement-5 candidate libraries against the installed set
    - _Requirements: 1.2, 1.3, 5.1, 5.2, 5.3, 5.4_
  - [x]* 4.2 Write property test for dependency classification
    - **Property 11: Dependency classification is exhaustive and consistent with the installed set**
    - **Validates: Requirements 5.1, 5.2, 5.3**
  - [x] 4.3 Emit `dependency-report.md`
    - _Requirements: 5.1, 5.4_

- [x] 5. Implement `a11y_scan.dart` and `perf_scan.dart`
  - [x] 5.1 Implement `a11y_scan.dart`
    - Detect missing `semanticLabel`/`Semantics` on `IconButton`/`GestureDetector`; emit `accessibility-report.md` rows (file:line)
    - _Requirements: 13.1_
  - [x] 5.2 Implement `perf_scan.dart` core heuristics
    - Detect undisposed controllers/`StreamSubscription`/`Timer`, eagerly-built lists of more than 20 items, and ungated `print(` calls; emit `performance-report.md` rows
    - _Requirements: 15.1, 15.4, 15.5_
  - [x] 5.3 Implement the oversized-asset detector
    - Flag assets exceeding 1 MB file size or pixel dimensions more than twice the maximum logical display size
    - _Requirements: 15.9_
  - [x]* 5.4 Write property test for the oversized-asset detector
    - **Property 30: The oversized-asset detector flags exactly the assets that violate the size/dimension rule**
    - **Validates: Requirements 15.9**
  - [x] 5.5 Implement the duplicate-same-data-request detector
    - Flag screens issuing more than one request for the same data within a single lifecycle, excluding explicit user-initiated refreshes
    - _Requirements: 15.10_

- [x] 6. Implement `readiness_scan.dart`
  - [x] 6.1 Read Android/iOS configuration for baseline readiness facts
    - Read `android/app/build.gradle.kts` and `ios/Runner/Info.plist` for the factual fields in Requirements 16.1–16.3 and 17.1–17.2; emit `readiness-report.md` baseline
    - _Requirements: 16.1, 16.2, 16.3, 17.1, 17.2_

- [x] 7. Generate the Audit_Report
  - [x] 7.1 Aggregate findings into `audit-report.md`
    - Document architecture, state-management, navigation, reusable-widget inventory, Android/iOS config, the dependency table, and every API/auth/payment integration; record any documented-vs-actual discrepancy as a finding rather than resolving it
    - _Requirements: 1.1, 1.4, 1.5_

- [x] 8. Checkpoint - Phase 1 Approver sign-off
  - Present the Audit_Report, Dependency_Report, Icon_Inventory, Accessibility_Report, Performance_Report, and Readiness_Report to the Approver. Do not modify, delete, or rename any source file, asset, or configuration file, and do not begin any Phase 2 task until sign-off is recorded in `approvals.json`.
  - Ensure all tests pass, ask the user if questions arise.
  - _Requirements: 1.6, 1.7, 20.1_

### Phase 2 — Icon_System and Icon Replacement (Requirement 2, 3, 4)

- [x] 9. Implement Icon_System core resolution
  - [x] 9.1 Implement `AppIcon`, `AppIconId`, and `IconMapping`
    - Implement the `AppIcon` widget, the `AppIconId` typedef, and `IconMapping.resolve()` with fixed fallback order (lucide → phosphor → font_awesome → material)
    - _Requirements: 3.1, 3.2, 3.3_
  - [x]* 9.2 Write property test for icon resolution order
    - **Property 1: Icon resolution always terminates in a defined icon, in fixed fallback order**
    - **Validates: Requirements 3.2, 3.3, 3.4**
  - [x] 9.3 Implement `IconRegistry.resolve()` fallback and logging
    - Ensure an unmatched `AppIconId` renders a defined fallback icon and records the identifier for manual review, without throwing
    - _Requirements: 3.4_
  - [x] 9.4 Implement icon size clamping
    - Clamp resolved size to 20–24 logical pixels by default, honoring documented `IconSizeException` values
    - _Requirements: 3.5_
  - [x]* 9.5 Write property test for icon size clamping
    - **Property 2: Icon size is always within the configured bound**
    - **Validates: Requirements 3.5**

- [x] 10. Implement icon state styling and semantics (minimal token stub)
  - [x] 10.1 Implement a minimal icon color token stub
    - Implement a minimal `AppColorTokens` stub (selected/unselected icon colors, light + dark) to unblock Icon_System color resolution ahead of the full Phase 4 Design_Tokens buildout
    - _Requirements: 3.6, 3.7_
  - [x]* 10.2 Write property test for icon color/stroke by selection state
    - **Property 3: Icon color/stroke always matches the active selection state's tokens**
    - **Validates: Requirements 3.6, 3.7**
  - [x] 10.3 Attach semantic labels to icon-only controls
    - Attach a descriptive semantic label to every icon-only button, FAB, or navigation item rendered through the Icon_System
    - _Requirements: 3.8, 13.2_
  - [ ]* 10.4 Write property test for icon semantic labels
    - **Property 4: Icon-only interactive controls always expose a valid semantic label**
    - **Validates: Requirements 3.8, 13.2**
  - [x] 10.5 Verify dark-mode icon contrast
    - Verify icon colors from the stub dark tokens maintain a contrast ratio of at least 3:1 against their background
    - _Requirements: 3.9_

- [x] 11. Generate the Icon_Mapping_Report
  - [x] 11.1 Build `icon-mapping-report.json`/`.md`
    - Pair every non-`Protected_Asset` inventory entry with a proposed vector replacement (library + icon name) or a manual-review flag
    - _Requirements: 2.4, 2.5_

- [x] 12. Checkpoint - Icon_Mapping_Report Approver decision
  - Present the Icon_Mapping_Report to the Approver. Do not replace or delete any icon file covered by the report until an explicit approval or rejection decision is recorded; if rejected, revise and re-present before any replacement proceeds.
  - _Requirements: 2.6, 2.9_

- [x] 13. Execute icon replacement on approved entries
  - [x] 13.1 Migrate bottom-navigation and app-bar icons
    - Migrate `main_scaffold.dart`'s nav/app-bar `Image.asset` calls to `AppIcon` per the approved mapping, using distinct selected/unselected variants per nav item
    - _Requirements: 4.1, 4.6_
  - [x]* 13.2 Write property test for nav icon variants
    - **Property 8: Bottom-navigation items never share a selected/unselected icon variant**
    - **Validates: Requirements 4.6**
  - [x] 13.3 Migrate remaining approved call sites
    - Migrate `home_page.dart`, `ringtone_settings_page.dart`, and other approved Icon_Inventory locations to `AppIcon`
    - _Requirements: 4.1, 4.5_
  - [x]* 13.4 Write property test for Protected_Asset preservation
    - **Property 7: Protected assets are never altered by migration**
    - **Validates: Requirements 4.5**
  - [x] 13.5 Implement per-screen migration verification and revert
    - Verify layout dimensions, tap-target dimensions, and navigation behavior are identical pre/post replacement; automatically revert and flag the screen for Approver review on any detected difference
    - _Requirements: 4.3, 4.4, 19.6, 19.8_
  - [x] 13.6 Leave unmatched approved entries unchanged
    - For an approved mapping entry with no corresponding Icon_System entry, leave the original raster reference unchanged and record it for Approver review
    - _Requirements: 4.2_
  - [x]* 13.7 Write property test for unmatched approved entries
    - **Property 10: An approved mapping entry with no registry match leaves the raster reference untouched**
    - **Validates: Requirements 4.2**

- [x] 14. Implement unused-icon detection and reporting
  - [x] 14.1 Implement `findUnusedAssets()`
    - _Requirements: 4.7_
  - [x]* 14.2 Write property test for unused-asset detection
    - **Property 9: Unused-icon detection matches the true reference graph**
    - **Validates: Requirements 4.7, 4.8**
  - [x] 14.3 Generate `unused-icons-report.md`
    - Exclude any file still referenced by a test, build script, or platform config, recording the reason
    - _Requirements: 4.7, 4.8_

- [x] 15. Checkpoint - Phase 2 complete
  - Present the Icon_Mapping_Report outcomes and `unused-icons-report.md`. Do not delete any unused icon file without explicit Approver confirmation that no other reference exists. Do not begin any Phase 3 task until the Approver approves.
  - _Requirements: 4.9, 19.1, 20.2_

### Phase 3 — Dependency and Package Finalization (Requirement 5)

- [x] 16. Finalize the Dependency_Report and update `pubspec.yaml`
  - [x] 16.1 Finalize retain/reject/add decisions
    - Finalize `dependency-report.md` under `phase-3-packages/`, recording last-published version and minimum SDK requirement for each newly recommended library (including `glados` as a dev dependency for the property-based tests in this plan)
    - _Requirements: 5.4_
  - [x] 16.2 Add Approver-accepted libraries to `pubspec.yaml`
    - Add only the libraries the Approver has explicitly accepted
    - _Requirements: 5.5_
  - [x] 16.3 Run dependency resolution
    - Run `flutter pub get`; on a version conflict, revert the `pubspec.yaml` change and record the conflicting libraries and reason in `dependency-report.md`
    - _Requirements: 5.6, 5.7_

- [x] 17. Checkpoint - Phase 3 complete
  - Present the finalized Dependency_Report. Do not begin any Phase 4 task until the Approver approves.
  - _Requirements: 20.3_

### Phase 4 — Design System (Requirement 6, 7, 14)

- [x] 18. Implement the Design_Tokens model
  - [x] 18.1 Define token types
    - Define `AppColorTokens` (primary/secondary/background/surface + selected/unselected icon colors), a spacing scale (≥4 values), a radius scale (≥3 values), an elevation scale (≥3 levels), and `AppTypographyTokens` (H1–H4, body, caption, each with size/weight/line-height)
    - _Requirements: 6.1, 6.2, 7.1_
  - [x]* 18.2 Write unit tests for token schema counts
    - Assert spacing ≥4, radius ≥3, elevation ≥3, and exactly 4 heading levels + body + caption
    - _Requirements: 6.2, 7.1_

- [x] 19. Implement Theme_Manager and `flex_color_scheme` integration <!-- Superseded by `.agents/tasks/dark-theme-overhaul`: the `flex_color_scheme` half of this task was reverted; the `ColorScheme` is now written field by field from the tokens. -->
  - [x] 19.1 Implement `ThemeManager` color scheme generation
    - Implement `ThemeManager._buildColorScheme(Brightness)` seeded from Design_Tokens via `flex_color_scheme` and `DesignTokensThemeExtension`; keep existing `cardTheme`/`elevatedButtonTheme`/`inputDecorationTheme` shapes, replacing only their literal values with token references
    - _Requirements: 6.5_
  - [x] 19.2 Implement theme preference persistence and system-brightness listener
    - Persist the user's theme preference via `SecureStorageService`; switch palettes within 1 second of a system theme-change notification when following system theme
    - _Requirements: 14.3, 14.4_
  - [x]* 19.3 Write property test for explicit theme preference
    - **Property 28: An explicit theme preference always overrides the system theme**
    - **Validates: Requirements 14.2**
  - [x]* 19.4 Write property test for theme preference persistence
    - **Property 29: A persisted theme preference always survives a restart**
    - **Validates: Requirements 14.3**
  - [x] 19.5 Wire `ThemeManager` into `main.dart`
    - Wire `theme`/`darkTheme`/`themeMode` into `MaterialApp.router`; update status bar and navigation bar colors within 100ms of a theme change
    - _Requirements: 14.5_
  - [x] 19.6 Verify atomic theme-color application
    - Verify the Icon_System, buttons, cards, and dialogs render the new theme's colors within 100ms of a theme change with no intermediate mixed-theme frame
    - _Requirements: 14.6_

- [x] 20. Replace the Phase 2 icon-token stub with full Design_Tokens wiring
  - [x] 20.1 Wire full icon color tokens
    - Replace the minimal stub from task 10.1 with full Design_Tokens-sourced selected/unselected icon colors for both light and dark palettes
    - _Requirements: 3.6, 3.7, 3.9_
  - [ ]* 20.2 Write property test for full-token contrast
    - **Property 5: Token color pairs always meet their WCAG AA contrast threshold**
    - **Validates: Requirements 3.9, 13.3, 14.1**

- [x] 21. Integrate typography and text-scaling fixes
  - [x] 21.1 Bundle the app typeface via `google_fonts`
    - Configure the locally bundled typeface via `google_fonts`'s offline asset mechanism; implement fallback to the platform default font on load failure, preserving configured size/weight/line-height
    - _Requirements: 7.2, 7.6_
  - [x]* 21.2 Write property test for font-load fallback
    - **Property 13: Fallback system font preserves the typography scale's numeric values**
    - **Validates: Requirements 7.6**
  - [x] 21.3 Widen the supported text-scale range
    - Widen `main.dart`'s `textScaler` clamp from 0.8x–1.3x to the required 0.85x–2.0x range
    - _Requirements: 7.3, 13.4_
  - [x] 21.4 Apply the typography scale and fix overflow
    - Apply the typography scale to every heading/body/caption text style replaced during modernization; correct any text overflow found at 1.0x scale across the full 0.85x–2.0x range
    - _Requirements: 7.4, 7.5_
  - [x]* 21.5 Write property test for clip-free text scaling
    - **Property 12: Text layout stays clip-free across the full supported text-scale range**
    - **Validates: Requirements 7.3, 7.5, 13.4**

- [x] 22. Generate `design-tokens-summary.md`
  - [x] 22.1 Document token values and contrast-check results
    - _Requirements: 6.1, 6.2, 7.1_

- [x] 23. Checkpoint - Phase 4 complete
  - Present the Design_Tokens, Theme_Manager, and `design-tokens-summary.md`. Do not begin any Phase 5 task until the Approver approves.
  - _Requirements: 20.4_

### Phase 5 — UI Modernization (Requirement 6.3–6.7, 8, 9, 10, 11, 12, 13)

- [x] 24. Implement the State_Widget family
  - [x] 24.1 Implement `RequestState<T>` and `DataStateView`
    - Implement the sealed `Loading`/`Success`/`Empty`/`Failure` hierarchy and `DataStateView`'s single-state render switch
    - _Requirements: 9.1, 9.3, 9.4, 9.7_
  - [x] 24.2 Implement the default skeleton builder and timeout mapping
    - Implement the default shimmer skeleton approximating `successBuilder`'s layout; map a request timeout to `Failure`
    - _Requirements: 9.2, 9.8_
  - [x]* 24.3 Write property test for terminal request states
    - **Property 16: A data request always resolves to exactly one terminal state matching its real outcome**
    - **Validates: Requirements 9.1, 9.3, 9.4, 9.7, 9.8**
  - [x] 24.4 Implement retry wiring
    - Re-issue the original request on retry activation without changing the current route
    - _Requirements: 9.5_
  - [x]* 24.5 Write property test for retry behavior
    - **Property 17: Retry re-issues the original request without navigating away**
    - **Validates: Requirements 9.5**
  - [x] 24.6 Implement `SuccessFeedback`
    - Auto-dismiss after 3 seconds unless the user dismisses or navigates first; announce the message via `SemanticsService.announce` at display time
    - _Requirements: 9.6, 13.10_
  - [x]* 24.7 Write property test for status feedback timing/announcement
    - **Property 18: Status feedback is time-bound and always announced to assistive technology**
    - **Validates: Requirements 9.6, 13.10**

- [x] 25. Implement the Image_Component
  - [x] 25.1 Implement `AppImage` (.network/.asset/.svg)
    - Consolidate `CachedImage` and `OptimizedImage`/`OptimizedNetworkImage`; reserve layout space via `SizedBox`/`AspectRatio` before load resolves
    - _Requirements: 10.1, 10.2, 10.3_
  - [x] 25.2 Implement fallback handling
    - Implement `AppImageFallback`, preserving `CachedImage`'s existing retry/fatal-error short-circuit logic inside the consolidated component
    - _Requirements: 10.4_
  - [x]* 25.3 Write property test for Image_Component state/layout stability
    - **Property 19: Image_Component always resolves to a state matching the real outcome, with a layout size held constant throughout**
    - **Validates: Requirements 10.1, 10.3, 10.4**
  - [x] 25.4 Migrate existing call sites to `AppImage`
    - Preserve each site's configured width/height/fit/aspect ratio during migration
    - _Requirements: 10.5, 10.6_
  - [x] 25.5 Remove the superseded image widgets
    - Remove `CachedImage`/`OptimizedImage` only after zero call sites remain and the Approver confirms no other reference exists
    - _Requirements: 19.1_

- [x] 26. Implement the Form_Component family
  - [x] 26.1 Implement `AppFormField`
    - Wrap `FormBuilderTextField` with a visible label and a visible + screen-reader-announced validation error
    - _Requirements: 11.5, 13.7, 13.8, 13.9_
  - [x] 26.2 Implement `AppDropdownField` and `AppOtpField`
    - Wrap `dropdown_button2` and `pinput` respectively
    - _Requirements: 11.6, 11.7_
  - [x] 26.3 Implement `AppSubmitButton`
    - Disable on activation and re-enable in a `finally` block regardless of outcome, using `easy_debounce`
    - _Requirements: 11.8, 11.9_
  - [x]* 26.4 Write property test for submit-control disable window
    - **Property 22: The submit control is disabled exactly while a submission is in flight**
    - **Validates: Requirements 11.8, 11.9**
  - [x]* 26.5 Write property test for invalid-input blocking
    - **Property 20: Invalid form input always blocks submission, preserves entered values, and surfaces an announced error**
    - **Validates: Requirements 11.5, 13.8, 13.9**
  - [x]* 26.6 Write property test for payload shape preservation
    - **Property 21: The validation layer never changes the payload shape for valid input**
    - **Validates: Requirements 11.4**
  - [x] 26.7 Implement keyboard-aware scroll-into-view
    - Scroll the focused `Form_Component` into view above the on-screen keyboard
    - _Requirements: 11.10_
  - [x] 26.8 Migrate existing forms to the Form_Component family
    - Migrate `reminder_form_screen.dart`, `enhanced_profile_setup_screen.dart`, and the auth OTP step without changing the submission endpoint, payload, or server-side validation rules
    - _Requirements: 11.4, 11.11_

- [x] 27. Checkpoint - core reusable components complete
  - Ensure all tests pass, ask the user if questions arise.

- [x] 28. Apply Design_Tokens to remaining restyled components
  - [x] 28.1 Restyle dividers and navigation components
    - Source color/spacing from the same Design_Tokens used by buttons/cards/inputs
    - _Requirements: 6.6_
  - [x] 28.2 Add missing token values before use
    - Add any missing color/spacing/radius/elevation value to Design_Tokens before applying it to a newly restyled component, rather than hardcoding a literal
    - _Requirements: 6.7_
  - [x] 28.3 Confirm no mandatory UI framework was introduced
    - Confirm no full third-party UI component framework (e.g. `shadcn_flutter`) replaced existing Flutter/Material widgets
    - _Requirements: 6.4_

- [x] 29. Implement animations and micro-interactions
  - [x] 29.1 Apply `flutter_animate` to transitions, presses, and card appearances
    - Keep each introduced animation at 600ms or less
    - _Requirements: 8.1, 8.2_
  - [x] 29.2 Apply `shimmer`/`lottie`/`rive` to loading, success/failure, empty, and onboarding states
    - Keep animation assets under 500 KB; keep onboarding sequences at 3000ms or less total
    - _Requirements: 8.1, 8.2, 8.5_
  - [x] 29.3 Implement fail-soft animation-asset fallback
    - Display the static final-frame state, without blocking interaction, when a Lottie/Rive asset fails to load
    - _Requirements: 8.6_
  - [x]* 29.4 Write property test for animation-load failure fallback
    - **Property 14: A failing animation asset always falls back to its static final state without blocking input**
    - **Validates: Requirements 8.6**
  - [x] 29.5 Protect critical-path response time
    - Ensure animations added to auth/payment critical-path controls play concurrently without delaying the underlying action's response time
    - _Requirements: 8.4_
  - [x] 29.6 Implement reduce-motion handling
    - Replace non-essential transition/micro-interaction animations with an instant state change while reduce-motion is enabled; keep functional loading indicators playing
    - _Requirements: 8.7_
  - [x]* 29.7 Write property test for reduce-motion behavior
    - **Property 15: Reduce-motion suppresses only non-essential animation**
    - **Validates: Requirements 8.7**

- [x] 30. Fix responsive layout issues
  - [x] 30.1 Audit and fix clipped/overlapping elements
    - Fix across 360–480lp phone widths and 600–1280lp tablet widths
    - _Requirements: 12.1_
  - [x]* 30.2 Write property test for clip/overlap-free rendering
    - **Property 23: No clipped or overlapping elements across the supported width ranges**
    - **Validates: Requirements 12.1**
  - [x] 30.3 Keep touch areas clear of system UI elements
    - Ensure no interactive control's touch area is covered by a notch, Dynamic Island, status bar, or home indicator
    - _Requirements: 12.2_
  - [x] 30.4 Enforce minimum touch target size
    - Enforce 48×48lp minimum touch targets across shared interactive components
    - _Requirements: 12.3_
  - [x]* 30.5 Write property test for touch-target size
    - **Property 24: Interactive controls always meet the minimum touch-target size**
    - **Validates: Requirements 12.3**
  - [x] 30.6 Keep focused field and primary action visible above the keyboard
    - _Requirements: 12.4_
  - [x]* 30.7 Write property test for scrollable overflow content
    - **Property 25: Content taller than the viewport always becomes scrollable**
    - **Validates: Requirements 12.5**
  - [x] 30.8 Re-layout on landscape rotation
    - Re-layout within 300ms of rotation completing, without overlap or clipping, on screens that support landscape
    - _Requirements: 12.6_
  - [x] 30.9 Wrap or truncate overflowing text visibly
    - Wrap onto additional lines or truncate with a visible ellipsis instead of silent clipping
    - _Requirements: 12.7_
  - [x]* 30.10 Write property test for visible text truncation
    - **Property 26: Overflowing text always wraps or truncates visibly, never silently**
    - **Validates: Requirements 12.7**

- [x] 31. Fix accessibility issues
  - [x] 31.1 Correct semantic labels flagged by the Accessibility_Report
    - _Requirements: 13.1, 13.2_
  - [x] 31.2 Fix contrast violations
    - Meet WCAG AA (4.5:1 normal text, 3:1 large text)
    - _Requirements: 13.3_
  - [x] 31.3 Correct screen-reader focus order
    - Match visual top-to-bottom, leading-to-trailing order
    - _Requirements: 13.5_
  - [x]* 31.4 Write property test for focus order
    - **Property 27: Screen-reader focus order always matches visual order**
    - **Validates: Requirements 13.5**
  - [x] 31.5 Add non-color status cues and announcements
    - Add a text or icon cue alongside every color-conveyed status; announce status changes to screen readers at display time
    - _Requirements: 13.6, 13.10_

- [x] 32. Checkpoint - UI modernization screens complete
  - Confirm each modernized screen renders correctly in both light and dark Design_Tokens palettes, with no clipped content, no out-of-token color values, and WCAG AA contrast.
  - _Requirements: 14.7_

- [x] 33. Fix performance and code-quality findings
  - [x] 33.1 Dispose/cancel undisposed resources
    - Add a cancellation or disposal call for every controller/`StreamSubscription`/`Timer` identified by the Performance_Report
    - _Requirements: 15.1, 15.2_
  - [x] 33.2 Eliminate unnecessary rebuilds
    - Apply `const` constructors or widget extraction where identified by the Performance_Report
    - _Requirements: 15.3_
  - [x] 33.3 Convert large lists to lazy builders
    - Convert lists of more than 20 items to `ListView.builder`
    - _Requirements: 15.4_
  - [x] 33.4 Gate or remove debug-only logging
    - _Requirements: 15.5_
  - [x] 33.5 Replace deprecated Flutter API usage
    - Replace every deprecation identified by `flutter analyze` with its current equivalent
    - _Requirements: 15.6_
  - [x] 33.6 Consolidate duplicate same-data requests
    - Consolidate to exactly one request per screen lifecycle without changing the data returned
    - _Requirements: 15.10, 15.11_
  - [x]* 33.7 Write property test for request consolidation
    - **Property 31: Duplicate same-data requests within one screen lifecycle always consolidate to exactly one, returning unchanged data**
    - **Validates: Requirements 15.10, 15.11**

- [x] 34. Checkpoint - Phase 5 complete
  - Present modernized screens and updated Accessibility/Performance findings. Do not begin any Phase 6 task until the Approver approves.
  - _Requirements: 20.5_

### Phase 6 — Production Validation (Requirement 16, 17, 18, 20.6, 20.7)

- [x] 35. Run core validation commands
  - [x] 35.1 Run `flutter pub get`, `flutter analyze`, `flutter test`
    - Confirm zero new analyzer errors/warnings compared to the Audit_Report baseline
    - _Requirements: 15.7, 20.6_
  - [x] 35.2 Run every automated integration test present at the start of Phase 6
    - _Requirements: 20.6_
  - [x] 35.3 Implement the Phase 6 failure-triage function
    - Select "fix the cause and re-run" when the failure was caused by this initiative, or "record as a known outstanding issue naming the command and reason" when pre-existing
    - _Requirements: 20.7_
  - [x]* 35.4 Write property test for failure triage
    - **Property 33: Phase 6 failure triage always selects the correct remediation path**
    - **Validates: Requirements 20.7**
  - [x] 35.5 Apply triage to any command failures
    - Fix and re-run until green, or record the failing command and reason as a known outstanding issue, for any failure from 35.1/35.2
    - _Requirements: 20.7_

- [x] 36. Android production validation
  - [x] 36.1 Verify the adaptive launcher icon
    - Verify on one round and one square launcher mask with no clipping, stretching, rotation, or distortion; record the outcome
    - _Requirements: 16.4_
  - [x] 36.2 Produce the Android AAB Release_Build
    - Record completion, or the failing build step, in `readiness-report.md`
    - _Requirements: 16.5, 16.6_
  - [x] 36.3 Verify behavior under minification
    - If ProGuard/R8 minification is enabled, verify the build launches to the home screen and every top-level screen navigates without a crash, missing-class error, or unresponsive screen
    - _Requirements: 16.8_
  - [x] 36.4 Gate signing/credential changes on Approver approval
    - Stop and obtain explicit Approver approval before any signing configuration or credential change
    - _Requirements: 16.7, 19.3_

- [x] 37. iOS production validation
  - [x] 37.1 Verify the app icon asset catalog
    - Verify an icon image exists for every required size slot for the declared device families; record any missing slot
    - _Requirements: 17.3_
  - [x] 37.2 Verify the launch screen on notch/Dynamic Island simulators
    - Verify on an iPhone 11 (notch) simulator and an iPhone 14 Pro (Dynamic Island) simulator with no UI element clipped, overlapped, or obscured
    - _Requirements: 17.4_
  - [x] 37.3 Produce the iOS Release_Build archive
    - Record completion or failure
    - _Requirements: 17.5_
  - [x] 37.4 Confirm push notification capability is unaltered
    - Confirm the push notification entitlement and background push capability remain present and unaltered after modernization, where applicable
    - _Requirements: 17.7_
  - [x] 37.5 Gate signing/provisioning/entitlement changes on Approver approval
    - Stop and obtain explicit Approver approval before any signing identity, provisioning profile, or entitlement change
    - _Requirements: 17.6, 19.3_

- [x] 38. Generate the Compliance_Report
  - [x] 38.1 Check privacy policy declaration consistency
    - Record whether a privacy policy URL is declared; flag any collected-but-undisclosed or disclosed-but-not-collected data type
    - _Requirements: 18.1_
  - [x] 38.2 List data types and nutrition-label declarations
    - _Requirements: 18.2_
  - [x] 38.3 Check account/data deletion path
    - If account creation is offered, record whether a deletion path exists; flag its absence
    - _Requirements: 18.3_
  - [x] 38.4 Record payment-flow policy compliance
    - Record compliance status without altering the payment implementation
    - _Requirements: 18.4_
  - [x] 38.5 Check age rating against content categories
    - _Requirements: 18.5_
  - [x] 38.6 Check store listing staleness
    - List, for screenshots/description text/age rating, whether each is missing or stale relative to the current modernized implementation
    - _Requirements: 18.6_

- [x] 39. Checkpoint - Phase 6 complete
  - Deliver the Compliance_Report to the Approver. Do not submit to TestFlight or Play internal testing until the Approver acknowledges receipt. Do not begin any Phase 7 task until the Approver approves the Phase 6 output.
  - _Requirements: 18.7, 20.6_

### Phase 7 — Final Report (Requirement 20.8, 21)

- [x] 40. Implement Final_Report aggregation logic
  - [x] 40.1 Implement finding aggregation
    - Aggregate resolved/outstanding counts across the Accessibility_Report, Performance_Report, and Compliance_Report
    - _Requirements: 21.4, 21.8_
  - [x] 40.2 Write property test for report aggregation
    - **Property 34: Report aggregation is complete and internally consistent**
    - **Validates: Requirements 20.8, 21.4, 21.7, 21.8**
  - [x] 40.3 Implement `ReadinessStatus.label`
    - Implement the deterministic function of release-build success and unresolved-platform-failure flags
    - _Requirements: 21.5_
  - [x]* 40.4 Write property test for readiness status
    - **Property 35: Platform readiness status is a deterministic function of build outcome and unresolved failures**
    - **Validates: Requirements 21.5**

- [x] 41. Generate the Final_Report
  - [x] 41.1 List packages installed, retained, and removed with reasons
    - _Requirements: 21.1_
  - [x] 41.2 List icons replaced, retained as Protected_Asset, and unused assets identified
    - _Requirements: 21.2_
  - [x] 41.3 List every screen and widget modernized
    - _Requirements: 21.3_
  - [x] 41.4 State Android/iOS production-readiness status
    - Using `ReadinessStatus.label`
    - _Requirements: 21.5_
  - [x] 41.5 List every Phase 6 test/build with its pass/fail outcome
    - _Requirements: 21.6_
  - [x] 41.6 List every outstanding issue as of Phase 7
    - Include Phase 6 failures, manual-review-flagged icons, retained unused assets, and outstanding Compliance findings, each with the manual step required to resolve it
    - _Requirements: 20.8, 21.7_
  - [x] 41.7 List every Compliance_Report finding with resolved/outstanding status
    - _Requirements: 21.8_

- [x] 42. Final checkpoint - Phase 7 complete
  - Ensure all tests pass. Present the Final_Report to the Approver, ask the user if questions arise.
  - _Requirements: 20.8, 21.1, 21.2, 21.3, 21.4, 21.5, 21.6, 21.7, 21.8_

## Notes

- Tasks marked with `*` are optional (test-related) and can be skipped for a faster pass through a phase; core implementation tasks are never marked optional.
- Checkpoint tasks are hard gates per Requirement 19.5/20.1–20.6: no task in the next phase begins until the Approver has recorded an `approved` decision in `approvals.json` for the current phase's artifacts.
- Property-based tests use `glados` (added as a dev dependency in Phase 3, task 16.1–16.2) with a minimum of 100 iterations per test, and live under `test/properties/` mirroring the `lib/core/...` module under test, per the design's Testing Strategy.
- Task 10.1/10.2's icon-color stub is intentionally temporary: task 20.1/20.2 replaces it with the full Design_Tokens-sourced implementation once Phase 4 completes, since the design's component map makes `Icon_System` depend on `Design_Tokens` even though icon work is scheduled in Phase 2 and tokens in Phase 4.
- No existing test is modified to make this initiative's changes pass; all new tests are additive, consistent with Requirement 19.2/19.6.

## Task Dependency Graph

```json
{
  "waves": [
    { "id": 0, "tasks": ["1.1", "2.1", "4.1", "5.1", "5.2", "6.1"] },
    { "id": 1, "tasks": ["1.2", "2.2", "3.1", "4.2", "4.3", "5.3", "5.5"] },
    { "id": 2, "tasks": ["1.3", "3.2", "5.4", "7.1"] },
    { "id": 3, "tasks": ["9.1", "10.1", "11.1"] },
    { "id": 4, "tasks": ["9.2", "9.3", "10.2", "10.3"] },
    { "id": 5, "tasks": ["9.4", "10.4", "10.5"] },
    { "id": 6, "tasks": ["9.5"] },
    { "id": 7, "tasks": ["13.1"] },
    { "id": 8, "tasks": ["13.2", "13.3"] },
    { "id": 9, "tasks": ["13.4", "13.5", "13.6"] },
    { "id": 10, "tasks": ["13.7"] },
    { "id": 11, "tasks": ["14.1"] },
    { "id": 12, "tasks": ["14.2", "14.3"] },
    { "id": 13, "tasks": ["16.1"] },
    { "id": 14, "tasks": ["16.2"] },
    { "id": 15, "tasks": ["16.3"] },
    { "id": 16, "tasks": ["18.1"] },
    { "id": 17, "tasks": ["18.2", "19.1"] },
    { "id": 18, "tasks": ["19.2", "20.1"] },
    { "id": 19, "tasks": ["19.3", "19.4", "20.2", "21.1"] },
    { "id": 20, "tasks": ["19.5"] },
    { "id": 21, "tasks": ["19.6", "21.2", "21.3"] },
    { "id": 22, "tasks": ["21.4"] },
    { "id": 23, "tasks": ["21.5"] },
    { "id": 24, "tasks": ["22.1"] },
    { "id": 25, "tasks": ["24.1", "25.1", "26.1"] },
    { "id": 26, "tasks": ["24.2", "25.2", "26.2", "26.3"] },
    { "id": 27, "tasks": ["24.3", "24.4", "25.3", "26.4", "26.5", "26.6"] },
    { "id": 28, "tasks": ["24.5", "24.6", "25.4", "26.7"] },
    { "id": 29, "tasks": ["24.7", "25.5", "26.8"] },
    { "id": 30, "tasks": ["28.1", "29.1", "30.1", "31.1", "33.1"] },
    { "id": 31, "tasks": ["28.2", "28.3", "29.2", "30.2", "31.2", "33.2", "33.3"] },
    { "id": 32, "tasks": ["29.3", "30.3", "30.4", "31.3", "33.4", "33.5", "33.6"] },
    { "id": 33, "tasks": ["29.4", "29.5", "30.5", "31.4", "33.7"] },
    { "id": 34, "tasks": ["29.6", "30.6", "31.5"] },
    { "id": 35, "tasks": ["29.7", "30.7", "30.8"] },
    { "id": 36, "tasks": ["30.9"] },
    { "id": 37, "tasks": ["30.10"] },
    { "id": 38, "tasks": ["35.1", "36.1", "37.1", "38.1"] },
    { "id": 39, "tasks": ["35.2", "36.2", "37.2", "38.2"] },
    { "id": 40, "tasks": ["35.3", "36.3", "37.3", "38.3"] },
    { "id": 41, "tasks": ["35.4", "36.4", "37.4", "37.5", "38.4", "38.5", "38.6"] },
    { "id": 42, "tasks": ["35.5"] },
    { "id": 43, "tasks": ["40.1", "40.3"] },
    { "id": 44, "tasks": ["40.2", "40.4"] },
    { "id": 45, "tasks": ["41.1"] },
    { "id": 46, "tasks": ["41.2"] },
    { "id": 47, "tasks": ["41.3"] },
    { "id": 48, "tasks": ["41.4"] },
    { "id": 49, "tasks": ["41.5"] },
    { "id": 50, "tasks": ["41.6"] },
    { "id": 51, "tasks": ["41.7"] }
  ]
}
```
