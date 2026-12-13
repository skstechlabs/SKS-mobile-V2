# Requirements Document

## Introduction

The App ("spiritual_app") is a nearly-complete Flutter application targeting release on the Apple App Store and Google Play Store. This feature covers a non-destructive modernization initiative: auditing the existing codebase, replacing raster icon assets with a consistent vector icon system, introducing a lightweight design system, improving loading/error/empty states, animations, accessibility, responsiveness, and theming, and validating Android/iOS production readiness and store compliance — all without rewriting architecture, business logic, API contracts, database integrations, authentication flows, or payment operations.

Work proceeds in seven phases (Audit → Icon Replacement → Package Selection → Design System → UI Modernization → Production Validation → Final Report). Each phase produces a reviewable artifact before the next phase begins, and no destructive change (file deletion, credential modification, architectural rewrite) occurs without explicit Approver sign-off.

## Glossary

- **App**: The existing Flutter application, package name `spiritual_app`, covering all code under `lib/`, `android/`, and `ios/`.
- **Modernization_Initiative**: The complete body of work defined by this specification (Phases 1–7).
- **Approver**: The stakeholder (the user) who must explicitly authorize destructive changes, credential changes, or architecture/business-logic changes.
- **Audit_Report**: The Phase 1 document inventorying the App's architecture, dependencies, assets, icons, navigation, state management, API/auth/payment integrations, reusable widgets, and Android/iOS configuration.
- **Icon_Inventory**: The catalog, produced during the audit, of every PNG/JPEG-based icon usage found across the App's screens and components, including its represented meaning and source file.
- **Protected_Asset**: Any image asset excluded from icon replacement: app logos, brand identity images, Guruji/original photographs, profile photos, product images, illustrations, decorative backgrounds, and custom brand icons without a standard vector equivalent.
- **Icon_Mapping_Report**: The document pairing each Icon_Inventory entry with its resolution: a replacement vector icon (library + icon name), a Protected_Asset exemption, or a "no equivalent found" flag requiring manual review.
- **Icon_System**: A single centralized Dart module (icon wrapper/registry) through which all vector icons are referenced and rendered in the App.
- **Vector_Icon_Library**: An icon package evaluated for use (`lucide_icons_flutter` primary, `phosphor_flutter`, `font_awesome_flutter`, or Material Symbols as fallbacks).
- **Dependency_Report**: The document listing current `pubspec.yaml` dependencies, their maintenance status, compatibility with the App's Flutter SDK constraint, and recommendations (keep, add, remove) for the candidate libraries named in this specification.
- **Design_Tokens**: The centralized set of values for color (primary/secondary/background/surface), typography scale, spacing, border radius, elevation/shadow, and icon sizing used across the App.
- **Theme_Manager**: The module (`lib/core/theme/app_theme.dart` or its successor) that supplies light and dark `ThemeData` to the App.
- **State_Widget**: A reusable widget representing one of: loading, skeleton-loading, empty, no-results, error, or success feedback.
- **Navigation_System**: The App's `go_router`-based routing configuration.
- **Form_Component**: A reusable input, validation, or selection widget used within the App's forms (text field, dropdown, OTP input, submit button).
- **Image_Component**: The wrapper used for remote/local photographic and SVG assets (`cached_network_image`, `flutter_svg`).
- **Accessibility_Report**: The Phase 1 document listing missing semantic labels, contrast violations, text-scaling issues, and focus-order defects.
- **Performance_Report**: The Phase 1 document listing unnecessary rebuilds, memory leaks, unmanaged controllers, inefficient list rendering, oversized assets, unused dependencies, excessive network calls, debug logging in release builds, and deprecated API usage.
- **Readiness_Report**: The combined Android and iOS production-readiness findings document (app identifiers, icons, splash screens, versioning, permissions, signing, entitlements).
- **Release_Build**: A compiled, installable artifact produced for validation — an Android App Bundle (AAB) or an iOS archive.
- **Compliance_Report**: The document listing Apple App Review Guideline and Google Play Developer Policy gaps relevant to the App (privacy policy, data-collection declarations, permissions, payment policy, metadata, age rating).
- **Final_Report**: The Phase 7 document summarizing all packages installed/retained/removed, icons replaced/retained, unused assets identified, screens and widgets modernized, accessibility/performance improvements, Android/iOS readiness status, tests/builds completed, and outstanding manual steps.
- **Regression**: Any observable change to existing functionality, API contract, database integration, authentication flow, or payment operation that was not present before a Modernization_Initiative change.

## Requirements

### Requirement 1: Baseline Project Audit

**User Story:** As the Approver, I want a complete audit of the App's current architecture, dependencies, assets, and integrations before any modification is made, so that I can approve changes with full knowledge of what exists today.

#### Acceptance Criteria

1. WHEN the Modernization_Initiative begins, THE Audit_Report SHALL document the App's current architecture — including its directory/module structure, architectural pattern, and major application layers — together with its state-management approach, navigation approach, reusable widget inventory, and Android/iOS configuration, before any source file is modified.
2. THE Audit_Report SHALL list every dependency declared in `pubspec.yaml` together with its current version and its latest-compatible version for the App's declared Flutter SDK constraint.
3. IF the latest-compatible version of a dependency cannot be determined (for example, due to unavailable package-registry access), THEN THE Audit_Report SHALL record that dependency's latest-compatible version as undetermined rather than omitting the dependency from the list.
4. THE Audit_Report SHALL identify every API integration, authentication flow, and payment operation present in the App, recording for each one its name or provider, its source file or module location, and a description of its purpose, without altering their implementation.
5. IF the Audit_Report identifies a discrepancy between documented and actual App behavior, THEN THE Audit_Report SHALL record the discrepancy as a finding rather than resolving it.
6. THE Modernization_Initiative SHALL require a documented Approver sign-off on the Audit_Report, and SHALL NOT begin any Phase 2 (Icon Replacement) activity until that sign-off is recorded.
7. WHILE the audit is in progress — defined as the period from the Modernization_Initiative's start until Approver sign-off on the Audit_Report is recorded — THE Modernization_Initiative SHALL NOT modify, delete, or rename any source file, asset, or configuration file.

### Requirement 2: Icon Inventory and Classification

**User Story:** As the Approver, I want every raster icon used throughout the App identified and classified, so that I know exactly what will be replaced and what will be preserved.

#### Acceptance Criteria

1. THE Icon_Inventory SHALL list every PNG and JPEG file referenced as an icon across bottom navigation, app bars, buttons, cards, menus, dropdowns, settings, profile, forms, dialogs, notifications, empty states, and floating action buttons.
2. THE Icon_Inventory SHALL record, for each entry, the file path, every screen or widget referencing it, and the concept it represents (for example, "home", "settings", "notification-bell").
3. IF an image asset is a logo, brand identity image, original photograph, profile photo, product image, illustration, or decorative background, THEN THE Icon_Inventory SHALL classify the asset as a Protected_Asset and exclude it from replacement.
4. IF a raster icon has no equivalent in any Vector_Icon_Library evaluated under Requirement 3, THEN THE Icon_Mapping_Report SHALL flag the icon for manual review instead of assigning a replacement.
5. THE Icon_Mapping_Report SHALL, for every non-Protected_Asset Icon_Inventory entry that is not flagged under Criterion 4, pair the entry with exactly one proposed vector replacement, including the Vector_Icon_Library name and icon identifier.
6. THE Modernization_Initiative SHALL require the Approver to record an explicit approval or rejection decision on the Icon_Mapping_Report before any icon file covered by that report is replaced or deleted.
7. IF an image asset's category cannot be determined as one of the Protected_Asset categories listed in Criterion 3 or as a functional UI icon, THEN THE Icon_Inventory SHALL flag the asset for Approver classification before it is assigned a disposition.
8. IF a file path recorded in the Icon_Inventory does not resolve to an existing asset in the codebase, THEN THE Icon_Inventory SHALL flag the entry as unresolved and THE Icon_Mapping_Report SHALL exclude the entry from replacement pairing until the path is corrected.
9. IF the Approver rejects the Icon_Mapping_Report, THEN THE Modernization_Initiative SHALL NOT replace or delete any icon file covered by that report until a revised Icon_Mapping_Report is resubmitted and approved.

### Requirement 3: Centralized Icon System

**User Story:** As a developer maintaining the App, I want a single, central icon module that governs how every vector icon is rendered, so that future icon changes require editing one place instead of every screen.

#### Acceptance Criteria

1. THE Icon_System SHALL expose one centralized Dart module through which every replaced icon is referenced by name.
2. WHEN a screen or widget requests an icon identifier covered by the Icon_Mapping_Report, IF a `lucide_icons_flutter` equivalent exists for that icon, THEN THE Icon_System SHALL render the mapped vector icon from `lucide_icons_flutter`.
3. IF no `lucide_icons_flutter` equivalent exists for a mapped icon, THEN THE Icon_System SHALL render the equivalent from `phosphor_flutter`, `font_awesome_flutter`, or Material Symbols, in that fallback order.
4. IF a screen or widget requests an icon identifier that is not present in the Icon_System's registry, THEN THE Icon_System SHALL render a defined fallback icon and record the unmatched identifier for manual review, without causing the requesting screen to crash or fail to render.
5. THE Icon_System SHALL render every replaced icon at a size between 20 and 24 logical pixels, unless the Icon_Mapping_Report documents a size exception for that icon based on the surrounding component's existing icon size.
6. WHERE an icon is rendered in its selected state, THE Icon_System SHALL render the icon using the color and stroke weight defined by the active Design_Tokens for the selected state.
7. WHERE an icon is rendered in its unselected state, THE Icon_System SHALL render the icon using the color and stroke weight defined by the active Design_Tokens for the unselected state.
8. WHEN an icon-only interactive control (button, FAB, or navigation item) is rendered through the Icon_System, THE Icon_System SHALL attach a semantic label describing the control's action.
9. WHILE the App is running in dark mode, THE Icon_System SHALL render icon colors from the dark-theme Design_Tokens such that each icon maintains a contrast ratio of at least 3:1 against its background, consistent with the contrast requirements in Requirement 13.

### Requirement 4: Icon Replacement Execution

**User Story:** As the Approver, I want raster icons replaced with vector icons without changing any screen's behavior, so that the App looks modern while continuing to work exactly as before.

#### Acceptance Criteria

1. WHEN an Icon_Mapping_Report entry is approved, THE Modernization_Initiative SHALL replace the corresponding raster icon reference with a call into the Icon_System.
2. IF an approved Icon_Mapping_Report entry has no corresponding icon available in the Icon_System, THEN THE Modernization_Initiative SHALL leave the original raster icon reference unchanged and record that entry for Approver review.
3. WHEN an icon is replaced, THE Modernization_Initiative SHALL verify that the screen containing it renders with layout dimensions, tap target dimensions, and navigation behavior identical to the screen's pre-replacement state.
4. IF the verification in Criterion 3 detects any difference in layout dimensions, tap target dimensions, or navigation behavior from the pre-replacement state, THEN THE Modernization_Initiative SHALL revert the icon replacement on that screen and record the screen for Approver review.
5. THE Modernization_Initiative SHALL preserve every Protected_Asset reference unmodified during icon replacement.
6. WHEN bottom navigation icons are replaced, THE Icon_System SHALL render the selected state and the unselected state of each navigation item using two distinct icon variants, such that the selected and unselected states never use the same icon variant for a given navigation item.
7. WHEN all approved icon replacements are complete, THE Modernization_Initiative SHALL produce a report identifying every PNG/JPEG icon file no longer referenced by any Dart source file.
8. IF an unused icon file identified after replacement is still referenced by a test, build script, or platform-specific configuration, THEN THE Modernization_Initiative SHALL exclude that file from removal and record the reason.
9. THE Modernization_Initiative SHALL NOT delete an unused icon file without explicit Approver confirmation that no other reference exists.

### Requirement 5: Dependency and Library Evaluation

**User Story:** As the Approver, I want candidate production libraries evaluated for necessity, maintenance status, and compatibility before adoption, so that the App does not accumulate redundant or unmaintained dependencies.

#### Acceptance Criteria

1. THE Dependency_Report SHALL evaluate each of the following candidate libraries against the App's current dependency set and SHALL assign each one exactly one recommendation outcome of "retain existing", "reject as duplicate", or "recommend new addition": `lucide_icons_flutter`, `phosphor_flutter`, `font_awesome_flutter`, `flutter_svg`, `flex_color_scheme`, `shadcn_flutter`, `google_fonts`, `gap`, `flutter_animate`, `shimmer`, `lottie`, `rive`, `cached_network_image`, `go_router`, `flutter_form_builder`, `formz`, `dropdown_button2`, `pinput`, `easy_debounce`, and `flutter_lints`.
2. THE Dependency_Report SHALL recommend retention, rather than reinstallation, for each candidate library already present in `pubspec.yaml` (for example `flutter_svg`, `google_fonts`, `shimmer`, `cached_network_image`, `go_router`, `flutter_lints`).
3. IF a candidate library's documented purpose overlaps with the documented purpose of an installed dependency (for example, both provide icon sets, both provide HTTP image caching, or both provide client-side routing), THEN THE Dependency_Report SHALL recommend against adding the duplicate and SHALL name the existing dependency it overlaps with.
4. THE Dependency_Report SHALL record, for each newly recommended library, its last-published version, its minimum Flutter/Dart SDK requirement, and whether that requirement is compatible with the App's declared SDK constraint.
5. THE Modernization_Initiative SHALL add to `pubspec.yaml` only the libraries that the Dependency_Report recommends for new addition and that the Approver has explicitly accepted, and SHALL NOT add any library the Approver has not explicitly accepted.
6. WHEN a library is added to `pubspec.yaml`, THE Modernization_Initiative SHALL run dependency resolution and SHALL record that resolution completed without version conflicts.
7. IF dependency resolution reports a version conflict after a library is added to `pubspec.yaml`, THEN THE Modernization_Initiative SHALL revert the `pubspec.yaml` change that introduced the conflict and SHALL record the conflicting libraries and the reason resolution failed.

### Requirement 6: Design Tokens and Reusable Styling

**User Story:** As a developer, I want a standardized set of design tokens for color, spacing, radius, and elevation, so that buttons, cards, inputs, dialogs, and bottom sheets look consistent across the App without a full UI framework rewrite.

#### Acceptance Criteria

1. THE Design_Tokens SHALL define primary, secondary, background, and surface colors referenced by the Theme_Manager.
2. THE Design_Tokens SHALL define a spacing scale of at least 4 distinct values, a border-radius scale of at least 3 distinct values, and a shadow/elevation scale of at least 3 distinct levels, each expressed in logical pixels, for use by buttons, cards, inputs, dialogs, and bottom sheets.
3. WHEN a button, card, input field, dialog, or bottom sheet is restyled under this initiative, THE Modernization_Initiative SHALL source its color, radius, spacing, and elevation values from the Design_Tokens rather than from a literal value in the widget.
4. THE Modernization_Initiative SHALL NOT introduce a full third-party UI component framework (for example `shadcn_flutter`) as a mandatory replacement for existing Flutter/Material widgets.
5. WHERE `flex_color_scheme` is adopted, THE Theme_Manager SHALL use it only to generate the Design_Tokens' color schemes, leaving the existing widget types and layout hierarchy of each screen unchanged. <!-- Superseded by `.agents/tasks/dark-theme-overhaul`: `flex_color_scheme` is no longer adopted — the `ColorScheme` is written out field by field from the tokens — so this conditional criterion no longer applies. -->
6. WHEN a divider or navigation component is restyled under this initiative, THE Modernization_Initiative SHALL source its color and spacing values from the same Design_Tokens values applied to buttons, cards, and inputs under Criterion 3, rather than from a literal value in the widget.
7. IF a component being restyled under this initiative requires a color, spacing, radius, or elevation value not already defined in the Design_Tokens, THEN THE Modernization_Initiative SHALL add the missing value to the Design_Tokens before applying it to the component, rather than hardcoding a literal value in the widget.

### Requirement 7: Typography

**User Story:** As a user, I want text across the App to be legible, hierarchically consistent, and readable at my preferred text size, so that I can comfortably use the App regardless of device settings.

#### Acceptance Criteria

1. THE Design_Tokens SHALL define a typography scale consisting of exactly 4 heading levels (H1 through H4), 1 body text style, and 1 caption text style, each specifying a font size in logical pixels, a font weight, and a line height.
2. THE App SHALL load its typeface through locally bundled fonts configured via `google_fonts`'s offline asset mechanism rather than through a runtime network fetch.
3. WHEN the device text-scale factor changes to any value within the supported range of 0.85x to 2.0x of the default, THE App SHALL re-layout affected text without clipping text or overlapping adjacent elements.
4. THE Modernization_Initiative SHALL apply the typography scale from the Design_Tokens to every heading, body, and caption text style replaced during UI modernization.
5. IF a screen's text overflows its container when the device text-scale factor is at its default value of 1.0x (100%), THEN THE Modernization_Initiative SHALL record the overflow as a defect and correct the layout so that the text displays without clipping or overlap across the entire supported text-scale range of 0.85x to 2.0x.
6. IF the bundled typeface fails to load, THEN THE App SHALL render text using the platform's default system font while preserving the font size, weight, and line height defined in the typography scale.

### Requirement 8: Animations and Micro-interactions

**User Story:** As a user, I want subtle, purposeful animations on transitions, buttons, and state changes, so that the App feels polished without feeling slow or distracting.

#### Acceptance Criteria

1. WHERE a screen transition, button press, card appearance, loading state, success/failure state, empty state, or onboarding step is modernized, THE Modernization_Initiative SHALL apply one of the following: `flutter_animate` for screen transitions, button presses, and card appearances; `shimmer` for loading states; `lottie` or `rive` for success/failure states, empty states, and onboarding steps.
2. THE Modernization_Initiative SHALL limit any single introduced animation to a duration of 600 milliseconds or less, except an onboarding sequence animation, which SHALL NOT exceed 3000 milliseconds in total duration.
3. WHEN an animation is added to a list or scrolling view, THE Modernization_Initiative SHALL maintain a sustained frame rate of 60 frames per second, with no individual frame build time exceeding 16 milliseconds, as measured by the Flutter DevTools performance overlay in profile mode.
4. IF an animation is added to a control on the App's critical authentication or payment path (including login, signup, password reset, checkout, and payment confirmation controls), THEN THE Modernization_Initiative SHALL ensure the control's underlying action (e.g., form submission, navigation, API call) is triggered within the same response time as before the animation was added, with the animation playing concurrently rather than delaying or blocking that action.
5. WHERE a Lottie or Rive animation asset is added, THE Modernization_Initiative SHALL keep the asset file under 500 KB.
6. IF a Lottie or Rive animation asset fails to load, THEN THE Modernization_Initiative SHALL display the underlying screen or component in its static, non-animated final state without blocking user interaction.
7. WHILE the device's OS-level reduce-motion accessibility setting is enabled, THE Modernization_Initiative SHALL disable or replace non-essential transition and micro-interaction animations with an instant state change, while preserving functional loading indicators.

### Requirement 9: Loading, Error, and Empty States

**User Story:** As a user, I want clear feedback whenever data is loading, missing, or fails to load, so that I never stare at a blank screen or an indefinite spinner.

#### Acceptance Criteria

1. WHEN a screen requests remote or local data, THE App SHALL render a State_Widget representing the loading state until the request resolves to a success, empty, or error outcome.
2. WHEN a screen enters the loading state described in Criterion 1, THE App SHALL render the loading State_Widget as a skeleton-loading placeholder built with `shimmer` that approximates the layout of the content it will display, instead of a blank or empty view.
3. IF a data request returns zero results, THEN THE App SHALL render an empty-state State_Widget describing the absence of results instead of an empty container.
4. IF a data request fails due to a network or server error, THEN THE App SHALL render an error-state State_Widget describing the failure and SHALL offer a retry action.
5. WHEN the user activates a retry action on an error-state State_Widget, THE App SHALL re-issue the original request without requiring navigation away from the current screen.
6. WHEN an operation (for example, saving a form or completing a payment step) succeeds, THE App SHALL render a success-feedback State_Widget confirming the outcome for a fixed duration of 3 seconds, after which THE App SHALL automatically dismiss it unless the user dismisses it or navigates away sooner.
7. THE App SHALL NOT render an indefinite loading indicator; every loading State_Widget SHALL resolve to a success, empty, or error state within the request's existing timeout configuration.
8. IF a data request does not resolve within its configured timeout duration, THEN THE App SHALL render the error-state State_Widget described in Criterion 4, including the retry action.

### Requirement 10: Image Handling

**User Story:** As a user, I want photographs, logos, and illustrations to load smoothly with sensible placeholders and no layout jumps, so that browsing the App feels stable.

#### Acceptance Criteria

1. THE Image_Component SHALL load every remote raster image through `cached_network_image`, displaying a configured placeholder graphic while the image is loading, and SHALL resolve to either the loaded image or the error-fallback graphic specified in Criterion 4 within the App's existing network-request timeout configuration.
2. THE Image_Component SHALL load every vector illustration asset through `flutter_svg`.
3. WHILE an image or vector illustration asset is loading, THE Image_Component SHALL reserve layout space matching the asset's configured width, height, or aspect ratio so that surrounding content does not shift once the asset resolves to a loaded or fallback state.
4. IF a remote raster image fails to load, or a vector illustration asset fails to load due to a missing or invalid asset, THEN THE Image_Component SHALL display a defined fallback graphic appropriate to the asset type instead of leaving an empty or broken-image area.
5. WHEN an existing photograph, logo, or illustration is migrated to the Image_Component, THE Modernization_Initiative SHALL preserve its previously configured aspect ratio.
6. THE Modernization_Initiative SHALL NOT apply icon-replacement rules to any Protected_Asset handled by the Image_Component.

### Requirement 11: Navigation and Forms

**User Story:** As a user, I want navigation to behave predictably and forms to validate my input clearly, so that I can complete tasks like sign-in and profile updates without confusion or duplicate submissions.

#### Acceptance Criteria

1. THE Navigation_System SHALL continue to use `go_router` for all existing routes without replacing the routing mechanism.
2. WHEN the user presses the device or in-app back control, THE Navigation_System SHALL return to the screen that was displayed immediately prior to the current screen according to the App's existing route history.
3. IF the user presses the device or in-app back control while no previous screen exists in the route history, THEN THE Navigation_System SHALL follow the platform's default behavior for exiting or minimizing the App.
4. WHERE a form currently lacks structured validation, THE Modernization_Initiative SHALL introduce validation using `flutter_form_builder` and `formz` without changing the form's submission endpoint or payload.
5. IF a form's input fails validation upon submission attempt, THEN THE Form_Component SHALL display a field-level error indicating which field failed and why, SHALL NOT submit the form, and SHALL preserve the user's previously entered data in all fields.
6. WHERE a form requires a selectable list of options, THE Modernization_Initiative SHALL render it using `dropdown_button2`.
7. WHERE the App collects a one-time-passcode during authentication, THE Modernization_Initiative SHALL render the input using `pinput`.
8. WHEN a form submission control is activated, THE Form_Component SHALL disable further activation using `easy_debounce` until the current submission request completes, preventing duplicate submissions.
9. WHEN a form submission request completes, whether it succeeds or fails, THE Form_Component SHALL re-enable the submission control.
10. WHEN the on-screen keyboard appears while a form is focused, THE App SHALL scroll the focused Form_Component into view above the keyboard.
11. THE Modernization_Initiative SHALL NOT alter the API contract, request payload, or validation rules enforced server-side for any existing form.

### Requirement 12: Responsive Design

**User Story:** As a user on any supported device size, I want every screen to display correctly without clipped text or overlapping elements, so that the App looks correct whether I use a small Android phone or a large iPhone.

#### Acceptance Criteria

1. THE App SHALL render every screen without clipped text or overlapping visible elements on device widths from 360 to 480 logical pixels and on tablet-class device widths from 600 to 1280 logical pixels, where "overlap" means the bounding boxes of two or more visible interactive or text elements intersect, and "clipped" means text is cut off without a visible truncation indicator (e.g. an ellipsis).
2. THE App SHALL render every screen such that no interactive control's touch area is covered by a system UI element (e.g. notch, Dynamic Island, status bar, or home indicator) on devices that have such a feature.
3. THE App SHALL maintain a minimum touch target size of 48 by 48 logical pixels for every interactive icon, button, and navigation item.
4. WHEN the on-screen keyboard is visible, THE App SHALL keep the actively focused field, and its associated primary action control if one is present on the same screen, visible within the viewport.
5. IF a screen's content height exceeds the viewport height, THEN THE App SHALL make that content vertically scrollable rather than clipping it.
6. WHERE a screen supports landscape orientation, WHEN the device completes rotation to landscape, THE App SHALL re-layout that screen's content without overlapping or clipping elements within 300 milliseconds of the rotation completing.
7. IF text content exceeds the available width or height of its container, THEN THE App SHALL wrap the text onto additional lines or truncate it with a visible ellipsis indicator, and SHALL NOT display text that is cut off without such an indicator.

### Requirement 13: Accessibility

**User Story:** As a user relying on assistive technology or larger text, I want the App to be fully usable with a screen reader and at increased text sizes, so that I am not excluded from using it.

#### Acceptance Criteria

1. THE Accessibility_Report SHALL list every interactive control in the App that lacks a non-empty, descriptive semantic label, based on an audit performed before any label corrections are applied.
2. WHEN an icon-only button, FAB, or navigation item is rendered, THE App SHALL expose a non-empty semantic label, between 1 and 100 characters, that describes its action to screen readers.
3. THE App SHALL render text and interactive elements with a contrast ratio meeting WCAG AA (4.5:1 for normal text; 3:1 for large text, defined as text at least 18pt in regular weight or at least 14pt in bold weight) against their background.
4. THE App SHALL support the operating system's text-scaling setting up to 200% without clipping, truncating, or overlapping any affected text or interactive element.
5. THE App SHALL expose a focus order for screen-reader navigation that matches the order in which elements are visually rendered on each screen, from top to bottom and from the leading edge to the trailing edge.
6. THE App SHALL communicate every status conveyed by color (for example, success, warning, error) using an additional text label or icon cue, not color alone.
7. THE App SHALL associate every Form_Component with a label.
8. WHEN a Form_Component receives focus, THE App SHALL announce its associated label, and its current error message if one is present, to screen readers.
9. IF a Form_Component fails validation, THEN THE App SHALL display an error message describing the validation failure, announce that error message to screen readers at the time of the failure, and retain the values the user previously entered in the form.
10. WHEN the App displays a status change conveyed by color, text, or icon (for example, a success, warning, or error state) as a result of a user action, THE App SHALL announce the equivalent status information to screen readers at the time the status is displayed.

### Requirement 14: Light and Dark Theming

**User Story:** As a user, I want the App to look polished and legible whether I use light mode, dark mode, or my device's system theme, so that icons, buttons, cards, and dialogs remain consistent either way.

#### Acceptance Criteria

1. THE Theme_Manager SHALL provide a light Design_Tokens palette and a dark Design_Tokens palette, each meeting the contrast requirements in Requirement 13.
2. WHERE the user selects a light or dark theme preference within the App, THE Theme_Manager SHALL apply the selected Design_Tokens palette regardless of the device's system theme setting.
3. WHERE the user has selected a light or dark theme preference within the App, THE Theme_Manager SHALL retain that preference across App restarts until the user selects a different theme preference or selects "follow system theme".
4. WHERE the user has set the App to follow the system theme, WHEN the device's system theme changes, THE Theme_Manager SHALL switch between the light and dark Design_Tokens palettes within 1 second of the system theme-change notification.
5. WHEN the active theme changes, THE App SHALL update the status bar and navigation bar colors to match the active Design_Tokens within 100 milliseconds of the theme change being applied.
6. WHEN the active theme changes, THE Icon_System, buttons, cards, and dialogs SHALL render using the color values of the new active theme within 100 milliseconds, with no intermediate frame displaying a color value from the previous theme's Design_Tokens.
7. WHEN a screen modernized under this initiative is marked complete, THE Modernization_Initiative SHALL have confirmed that screen renders correctly in both the light and dark Design_Tokens palettes, with no clipped content, no color values outside the active Design_Tokens, and contrast ratios meeting the WCAG AA thresholds defined in Requirement 13.

### Requirement 15: Performance and Code Quality

**User Story:** As a developer, I want the App free of avoidable rebuilds, memory leaks, and deprecated API usage, so that it runs smoothly and passes a clean static analysis before release.

#### Acceptance Criteria

1. THE Performance_Report SHALL list every `StatefulWidget` resource — including animation, scroll, and text-editing controllers, `StreamSubscription`s, and `Timer`s — that is not cancelled or disposed of in its owning widget's `dispose` method.
2. THE Modernization_Initiative SHALL add a cancellation or disposal call for every controller, `StreamSubscription`, or `Timer` identified by the Performance_Report as undisposed.
3. WHERE a widget is rebuilt on every parent rebuild without depending on changed state, THE Modernization_Initiative SHALL apply a `const` constructor or extract the widget to avoid the unnecessary rebuild, such that the widget no longer re-executes its `build` method when an ancestor's state change does not affect this widget's inputs.
4. WHERE a screen would render a list of more than 20 items, THE Modernization_Initiative SHALL render that list using a lazily-built list widget (for example `ListView.builder`) rather than an eagerly-built list.
5. IF a debug-only logging call (for example `print`) exists in a code path reachable in a release build, THEN THE Modernization_Initiative SHALL remove or gate that call behind a debug-only condition, such that no debug-only output is produced when the App runs in release mode.
6. THE Modernization_Initiative SHALL replace each deprecated Flutter API usage identified by `flutter analyze` with its current equivalent.
7. AFTER modernization changes are applied, THE App SHALL produce zero new analyzer errors and zero new analyzer warnings compared to the Audit_Report's baseline analyzer run.
8. THE Performance_Report SHALL list any dependency unused after the audit for removal consideration under Requirement 5.
9. THE Performance_Report SHALL list every static image or icon asset exceeding 1 MB in file size, or exceeding twice the maximum logical pixel dimensions at which it is displayed, for optimization consideration under Requirement 10.
10. THE Performance_Report SHALL list every screen that issues more than one network request for the same data within a single screen lifecycle, excluding requests triggered by an explicit user-initiated refresh action, as an excessive-network-call finding.
11. WHEN a screen is identified by the Performance_Report as issuing more than one network request for the same data within a single screen lifecycle, THE Modernization_Initiative SHALL consolidate those requests to a single request per lifecycle without changing the data returned to the screen.

### Requirement 16: Android Production Readiness

**User Story:** As the Approver, I want the Android build verified for Play Store submission, so that the release build installs correctly and meets current Play requirements.

#### Acceptance Criteria

1. THE Readiness_Report SHALL record the Android application ID, display name, version name, and version code currently configured in the App.
2. THE Readiness_Report SHALL record the App's configured `targetSdkVersion` and `minSdkVersion`, and SHALL explicitly state whether the configured `targetSdkVersion` meets, exceeds, or falls below the Google Play target API level requirement in effect at the time of the audit.
3. THE Readiness_Report SHALL list every Android permission declared in the App's manifest together with the feature requiring it.
4. THE Modernization_Initiative SHALL verify the Android adaptive launcher icon displays on at least one round and one square launcher icon mask with no part of the icon's foreground image clipped by the mask and no visible stretching, rotation, or distortion of the icon's design, and SHALL record the outcome in the Readiness_Report.
5. THE Modernization_Initiative SHALL produce a Release_Build in Android App Bundle (AAB) format and record in the Readiness_Report that the build completed without error.
6. IF the Release_Build process fails, THEN THE Modernization_Initiative SHALL record the failure in the Readiness_Report, including the build step at which the failure occurred, and SHALL NOT mark the Release_Build as ready for Play Store submission.
7. IF a change to the App's release signing configuration or signing credentials is required, THEN THE Modernization_Initiative SHALL obtain the Approver's approval before making the change.
8. IF ProGuard/R8 minification is enabled, THEN THE Modernization_Initiative SHALL verify that the Release_Build launches to the App's home screen and that navigating through each of the App's top-level screens completes without a crash, a missing-class error, or an unresponsive screen attributable to minification.

### Requirement 17: iOS Production Readiness

**User Story:** As the Approver, I want the iOS build verified for App Store submission, so that the archive is accepted for TestFlight and review without configuration errors.

#### Acceptance Criteria

1. THE Readiness_Report SHALL record the iOS bundle identifier, display name, version, and build number currently configured in the App.
2. THE Readiness_Report SHALL record the App's configured iOS deployment target and list every privacy-usage description declared in `Info.plist`.
3. THE Modernization_Initiative SHALL verify the iOS app icon asset catalog contains an icon image for every required icon-size slot applicable to the device families declared in the App's iOS project configuration, and SHALL record any slot missing an icon image as a finding.
4. THE Modernization_Initiative SHALL verify, on an iPhone simulator with a display notch (for example iPhone 11) and an iPhone simulator with Dynamic Island (for example iPhone 14 Pro), that the launch screen displays with no UI element clipped, overlapped, or obscured by the device's notch, Dynamic Island cutout, or rounded corners, and SHALL record any such occurrence as a defect.
5. THE Modernization_Initiative SHALL produce an iOS Release_Build archive and record that the archive completes without error.
6. THE Modernization_Initiative SHALL NOT modify the App's iOS signing identity, provisioning profile, or entitlements without Approver approval.
7. WHERE the App sends push notifications, THE Readiness_Report SHALL confirm the push notification entitlement and background push capability present in the App before modernization changes are still present and unaltered in the App after modernization changes.

### Requirement 18: App Store and Play Store Compliance

**User Story:** As the Approver, I want known App Store and Play Store policy gaps identified before submission, so that the App is not rejected or delayed during review.

#### Acceptance Criteria

1. THE Compliance_Report SHALL identify whether the App declares a privacy policy URL, and SHALL flag as inconsistent any data type the App collects that is not disclosed in the privacy policy text, and any data type disclosed in the privacy policy that the App does not actually collect.
2. THE Compliance_Report SHALL list every data type the App collects and whether a corresponding Play Data Safety and App Store privacy "nutrition label" declaration exists for that data type.
3. IF the App offers account creation, THEN THE Compliance_Report SHALL record whether the App provides a path, in-app or via a documented alternative, for users to request deletion of their account and associated data as required by the Apple App Store Review Guidelines and Google Play Developer Policy in effect at the time of the audit, and SHALL flag the absence of such a path as a compliance gap.
4. WHERE the App processes payments, THE Compliance_Report SHALL record whether the payment flow complies with the applicable store's payment policy in effect at the time of the audit, without altering the payment implementation.
5. THE Compliance_Report SHALL record the App's declared age rating and SHALL flag, by content category (e.g., violence, sexual content, profanity, gambling, substance use, user-generated content), any App content that falls under a category not covered by that declared age rating per the applicable store's rating guidelines.
6. THE Compliance_Report SHALL list, for each of screenshots, description text, and age rating, whether that store listing item is missing or whether it depicts or describes UI elements, features, or screens that differ from the App's current modernized implementation.
7. THE Modernization_Initiative SHALL deliver the Compliance_Report to the Approver, and SHALL NOT submit the App for TestFlight or Play internal-testing until the Approver has acknowledged receipt of the Compliance_Report.

### Requirement 19: Change Safety and Approval Gates

**User Story:** As the Approver, I want every potentially destructive or high-risk change gated behind my explicit approval, so that the modernization cannot break existing functionality or release credentials without my consent.

#### Acceptance Criteria

1. THE Modernization_Initiative SHALL NOT delete any image, icon, or code file unless the Approver has explicitly confirmed, prior to deletion, that the file is unused (i.e., not referenced, imported, or rendered by any other file or asset in the codebase).
2. THE Modernization_Initiative SHALL NOT alter authentication flow logic, payment operation logic, API request/response contracts, or database integration logic.
3. THE Modernization_Initiative SHALL NOT modify production signing credentials or certificates under any circumstance within this initiative.
4. IF a proposed change would require modifying business logic, data models, or database integration logic as defined in Criterion 2, or would require restructuring the application's overall navigation structure, state-management approach, or module organization, THEN THE Modernization_Initiative SHALL stop and request Approver direction before proceeding.
5. WHEN each phase defined in Requirement 20 completes, THE Modernization_Initiative SHALL present its output to the Approver and SHALL NOT begin the next phase until the Approver responds with approval, requested changes, or rejection.
6. WHEN a change is applied to a screen, THE Modernization_Initiative SHALL verify that the screen's pre-existing functional behavior — including navigation transitions, data displayed, and available user actions — produces identical outcomes before and after the change.
7. IF the Approver rejects or requests changes to a phase's presented output, THEN THE Modernization_Initiative SHALL NOT proceed to the next phase, SHALL revise the output to address the Approver's feedback, and SHALL re-present the revised output for Approver approval.
8. IF verification of a screen's post-change behavior reveals a difference in navigation transitions, data displayed, or available user actions compared to its pre-change behavior, THEN THE Modernization_Initiative SHALL revert the change on that screen and SHALL notify the Approver of the detected behavior difference before proceeding.

### Requirement 20: Phased Delivery and Validation Gates

**User Story:** As the Approver, I want the modernization delivered in clearly validated phases, so that I can track progress and catch problems early rather than at the end.

#### Acceptance Criteria

1. THE Modernization_Initiative SHALL execute Phase 1 (Audit) producing the Dependency_Report, Icon_Inventory, UI/UX inconsistency findings, typography findings, reusable-widget findings, Accessibility_Report, Performance_Report, and Readiness_Report before Phase 2 begins.
2. THE Modernization_Initiative SHALL execute Phase 2 (Icon Replacement) producing the Icon_Mapping_Report and the completed icon substitutions described in Requirements 2–4 before Phase 3 begins.
3. THE Modernization_Initiative SHALL execute Phase 3 (Package Selection) producing the finalized Dependency_Report decisions described in Requirement 5 before Phase 4 begins.
4. THE Modernization_Initiative SHALL execute Phase 4 (Design System) producing the Design_Tokens and Theme_Manager updates described in Requirements 6, 7, and 14 before Phase 5 begins.
5. THE Modernization_Initiative SHALL execute Phase 5 (UI Modernization) applying the State_Widget, animation, image, navigation/form, responsive, and accessibility changes described in Requirements 8–13 before Phase 6 begins.
6. THE Modernization_Initiative SHALL execute Phase 6 (Production Validation) running `flutter pub get`, `flutter analyze`, `flutter test`, every automated integration test file present in the App's repository at the start of Phase 6, an Android Release_Build, and an iOS Release_Build before Phase 7 begins.
7. IF any command run during Phase 6 fails, THEN THE Modernization_Initiative SHALL apply the following decision rule: (a) IF the failure is caused by a change made under this initiative, THEN THE Modernization_Initiative SHALL corrective-fix the cause and re-run the failed command, repeating until the command completes without error, before proceeding to Phase 7; (b) IF the failure stems from a pre-existing condition not introduced by this initiative's changes, THEN THE Modernization_Initiative SHALL record the failure as a known outstanding issue, naming the failed command and the reason the failure is pre-existing, before proceeding to Phase 7.
8. WHEN Phase 6 completes, THE Modernization_Initiative SHALL execute Phase 7 (Final Report) producing the Final_Report, and THE Final_Report SHALL list every known outstanding issue recorded under Criterion 7, including for each the failed command and the recorded reason.

### Requirement 21: Final Report and Handoff

**User Story:** As the Approver, I want a single final report summarizing everything changed, validated, and still outstanding, so that I know exactly what remains before submitting to the App Store and Play Store.

#### Acceptance Criteria

1. THE Final_Report SHALL list every package installed, retained, and removed during the Modernization_Initiative with a reason for each.
2. THE Final_Report SHALL list every icon replaced, every icon retained as a Protected_Asset, and every unused asset identified for potential removal.
3. THE Final_Report SHALL list every screen and widget modernized under this initiative.
4. THE Final_Report SHALL list, for every finding recorded in the Accessibility_Report and the Performance_Report, whether that finding was resolved or remains outstanding, together with the total count of resolved findings and the total count of outstanding findings for each report.
5. THE Final_Report SHALL state the Android production-readiness status and the iOS production-readiness status, each expressed as one of "Ready for submission", "Ready with outstanding manual steps", or "Not ready", determined by whether the corresponding Phase 6 Release_Build completed without error and whether any unresolved Phase 6 failure applies to that platform.
6. THE Final_Report SHALL list every test and build executed during Phase 6 together with its pass or fail outcome.
7. THE Final_Report SHALL list every outstanding issue as of Phase 7, including any unresolved Phase 6 test or build failure, any icon flagged for manual review under Requirement 2, any unused asset retained pending further review under Requirement 3, and any outstanding Compliance_Report finding, together with the manual step the Approver must complete to resolve each one before store submission.
8. THE Final_Report SHALL list every Compliance_Report finding produced under Requirement 18 together with its resolution status of resolved or outstanding as of Phase 7.
