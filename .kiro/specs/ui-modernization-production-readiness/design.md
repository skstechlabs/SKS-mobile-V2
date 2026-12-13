# Design Document

## Overview

This design covers a seven-phase, non-destructive modernization of the `spiritual_app` Flutter codebase (Dart/Flutter, Material 3, `go_router`, `flutter_bloc`, Firebase, CometChat, OneSignal — see `pubspec.yaml`). The initiative produces a sequence of reviewable **report artifacts** (Phase 1), replaces raster icons with a **centralized Icon_System** (Phase 2), finalizes third-party **dependencies** (Phase 3), introduces a **Design_Tokens / Theme_Manager** layer (Phase 4), applies **reusable UI primitives** (State_Widget, Image_Component, Form_Component) across existing screens (Phase 5), runs **Android/iOS production validation** (Phase 6), and closes with a **Final_Report** (Phase 7).

The guiding constraint (Requirement 19) is that none of this work touches business logic, API contracts, database integration, authentication, payment logic, or signing credentials — it only inserts a styling/structural layer *underneath* the existing widget tree and *around* existing raster assets and ad-hoc state handling. Every phase ends at an **approval gate**; the design therefore treats "phase progression" as a first-class, testable state machine (see Property 32), not just a checklist.

Current baseline observed in the repository that this design builds on:
- Single light theme today: `lib/core/theme/app_theme.dart` exposes `AppTheme.lightTheme` as a set of static `Color` constants and one `ThemeData`; `lib/main.dart` wires only `theme: AppTheme.lightTheme` into `MaterialApp.router` — there is no dark `ThemeData` yet, and `main.dart`'s `builder` clamps `textScaler` to **0.8x–1.3x**, which is narrower than Requirement 7.3/13.4's required 0.85x–2.0x range. Both are recorded as Audit_Report findings and corrected in Phase 4/5, not silently changed up front.
- Raster icons live under `assets/images/icons/*.png` and are referenced with `Image.asset('assets/images/icons/....png', ...)` directly in `lib/core/widgets/main_scaffold.dart` (bottom nav, app-bar bell/profile), `lib/features/home/home_page.dart`, `lib/features/settings/ringtone_settings_page.dart`, and others. Alongside these, many screens already use Material `Icon(Icons.…)` widgets (back arrows, play/pause, etc.) — those are **out of scope for replacement** (Requirement 2.1 scopes the inventory to PNG/JPEG files only) but remain addressable through the same Icon_System registry going forward so new/updated icon usage doesn't regress to raw `Icon(Icons.…)` calls.
- Image handling already has two partial, overlapping wrappers: `lib/core/widgets/cached_image.dart` (`CachedImage`, built on `cached_network_image` + `SksCacheManager` + `shimmer`) and `lib/core/widgets/optimized_image.dart` (`OptimizedImage`/`OptimizedNetworkImage`, built on raw `Image.asset`/`Image.network`). The Image_Component design consolidates these into one component rather than adding a third.
- Navigation is a single `GoRouter` instance in `lib/core/router.dart` with one `ShellRoute` for the bottom-tab screens; this stays untouched structurally (Requirement 11.1).
- Android config: `android/app/build.gradle.kts` (`applicationId = "com.spiritual.app"`, `minSdk = 26`, `targetSdk = flutter.targetSdkVersion`). iOS config: `ios/Runner/Info.plist` (bundle id via `$(PRODUCT_BUNDLE_IDENTIFIER)`, four `NS*UsageDescription` keys already present for camera/microphone/photo-library/location).

## Architecture

### Phase flow and approval gates

```mermaid
stateDiagram-v2
    [*] --> Phase1_Audit
    Phase1_Audit --> Gate1: artifacts complete
    Gate1 --> Phase2_IconReplacement: Approver approves
    Gate1 --> Phase1_Audit: changes requested / rejected

    Phase2_IconReplacement --> Gate2: artifacts complete
    Gate2 --> Phase3_PackageSelection: Approver approves
    Gate2 --> Phase2_IconReplacement: changes requested / rejected

    Phase3_PackageSelection --> Gate3: artifacts complete
    Gate3 --> Phase4_DesignSystem: Approver approves
    Gate3 --> Phase3_PackageSelection: changes requested / rejected

    Phase4_DesignSystem --> Gate4: artifacts complete
    Gate4 --> Phase5_UIModernization: Approver approves
    Gate4 --> Phase4_DesignSystem: changes requested / rejected

    Phase5_UIModernization --> Gate5: artifacts complete
    Gate5 --> Phase6_ProductionValidation: Approver approves
    Gate5 --> Phase5_UIModernization: changes requested / rejected

    Phase6_ProductionValidation --> Gate6: all commands/builds run
    Gate6 --> Phase7_FinalReport: Approver approves
    Gate6 --> Phase6_ProductionValidation: changes requested / rejected

    Phase7_FinalReport --> [*]
```

Each gate is backed by one pure function, `PhaseGate.canAdvance(phaseState)`, so "may we start Phase N+1" is never a judgment call at runtime — it's a deterministic check over (a) whether every required artifact for the current phase exists and (b) whether the Approver's decision on that phase is `approved`. This is the mechanism validated by Property 32.

### High-level component map

```mermaid
graph TD
    subgraph "Phase 1 — Audit tooling (scripts, not shipped in the app)"
        AuditScripts["tool/audit/*.dart<br/>(dependency scan, icon scan,<br/>a11y scan, perf scan)"]
        Reports["docs/modernization/phase-1-audit/*.md, *.json"]
        AuditScripts --> Reports
    end

    subgraph "Phase 2–4 — New lib/core modules"
        IconSystem["lib/core/icons/<br/>icon_system.dart, icon_registry.dart"]
        Tokens["lib/core/theme/design_tokens.dart"]
        ThemeMgr["lib/core/theme/app_theme.dart (extended)<br/>theme_manager.dart"]
    end

    subgraph "Phase 5 — Reusable widgets consumed by lib/features/**"
        StateWidget["lib/core/widgets/state/<br/>loading/skeleton/empty/error/success"]
        ImageComponent["lib/core/widgets/image_component.dart<br/>(supersedes CachedImage/OptimizedImage)"]
        FormComponents["lib/core/widgets/form/<br/>form_field, dropdown, otp_field, submit_button"]
    end

    Features["lib/features/** screens<br/>(home, learnings, meditation, chat, ...)"]

    Reports -. informs .-> IconSystem
    Reports -. informs .-> Tokens
    IconSystem --> Features
    Tokens --> ThemeMgr --> Features
    StateWidget --> Features
    ImageComponent --> Features
    FormComponents --> Features
    IconSystem --> StateWidget
    Tokens --> IconSystem
    Tokens --> StateWidget
    Tokens --> ImageComponent
    Tokens --> FormComponents
```

Nothing in `lib/features/**` business logic (BLoC/Cubit state, repositories, services under `lib/core/services/`) is restructured. Screens only change at the presentation edge: an `Image.asset('assets/images/icons/...')` call becomes an `AppIcon(...)` call; a raw `CircularProgressIndicator()` becomes a `LoadingStateWidget(...)`; a raw `TextFormField` becomes a `FormBuilderTextField` wrapped by the shared `Form_Component`.

### Where artifacts live

All Phase 1–7 report artifacts are plain Markdown + structured JSON (so both the Approver and later phases/tools can read them), checked into the repo under a new top-level directory so they survive independent of the `.kiro` spec tooling:

```
docs/modernization/
  phase-1-audit/
    audit-report.md              # Requirement 1 — architecture, deps table, integrations
    dependency-report.md         # Requirement 5 — candidate library evaluation (also updated in Phase 3)
    icon-inventory.json          # Requirement 2 — one row per PNG/JPEG icon usage
    icon-inventory.md            # human-readable summary of the above
    accessibility-report.md      # Requirement 13 audit findings
    performance-report.md        # Requirement 15 audit findings
    readiness-report.md          # Requirement 16/17 baseline (re-run in Phase 6)
  phase-2-icons/
    icon-mapping-report.md       # Requirement 2/3 — proposed + approved replacements
    unused-icons-report.md       # Requirement 4.7–4.9
  phase-3-packages/
    dependency-report.md         # finalized decisions (retain/reject/add) + sign-off record
  phase-4-design-system/
    design-tokens-summary.md     # token values + contrast-check results
  phase-6-validation/
    validation-log.md            # every command/build run + pass/fail + triage decision
  phase-7-final-report/
    final-report.md              # Requirement 21
    compliance-report.md         # Requirement 18
  approvals.json                 # append-only log of every Approver decision per phase/report
```

`approvals.json` is the backing store for the `PhaseGate` state machine: each entry is `{phase, artifact, decision: "approved"|"changes_requested"|"rejected", approver, timestamp}`. `PhaseGate.canAdvance` reads this file plus the on-disk artifact list — it never infers approval from anything else (e.g., it does not treat "the user kept talking" as approval).

## Components and Interfaces

### 1. Audit tooling (Phase 1)

Implemented as standalone Dart scripts under `tool/audit/` (run via `dart run tool/audit/<script>.dart`), not shipped in the app bundle:

- `dependency_scan.dart` — parses `pubspec.yaml` and `pubspec.lock`, queries pub.dev for latest-compatible versions (falls back to `"undetermined"` per Requirement 1.3 when the registry is unreachable), and classifies the 20 candidate libraries from Requirement 5.1 against the installed set. Emits `dependency-report.md`.
- `icon_scan.dart` — walks `lib/**/*.dart` with a regex/AST scan for `Image.asset('assets/images/icons/...')` and `'assets/images/...png'`/`.jpg` literals, cross-references `assets/images/**`, and classifies each hit via the `AssetClassifier` (see below). Emits `icon-inventory.json` + `.md`.
- `a11y_scan.dart` / `perf_scan.dart` — heuristic static scans (missing `semanticLabel`/`Semantics` on `IconButton`/`GestureDetector`, undisposed `AnimationController`/`StreamSubscription`/`Timer` fields without a matching `.dispose()`/`.cancel()` call in `dispose()`, `ListView(children: [...])` with >20 static children, `print(` calls outside `if (kDebugMode)`), each producing one row per finding with file:line, for manual Approver review — these scans surface candidates, they do not auto-fix.
- `readiness_scan.dart` — reads `android/app/build.gradle.kts` and `ios/Runner/Info.plist` for the factual fields in Requirements 16.1–16.3 and 17.1–17.2.

`AssetClassifier` (pure, unit-testable, shared by `icon_scan.dart` and Phase 2 tooling):

```dart
enum AssetDisposition { protected, mappable, flagNoEquivalent, flagUnknownCategory, flagUnresolvedPath }

class AssetClassifier {
  /// category is derived from filename/usage heuristics then confirmed by the
  /// Approver; "unknown" is a legitimate input, not an error.
  AssetDisposition classify({
    required bool pathExists,
    required AssetCategory category, // logo|photo|illustration|decorative|ui_icon|unknown
    required bool hasVectorEquivalent,
  });
}
```

### 2. Icon_System (Phase 2+, `lib/core/icons/`)

```dart
/// One centralized entry point — every migrated call site imports only this.
class AppIcon extends StatelessWidget {
  const AppIcon(
    this.id, {
    super.key,
    this.selected,          // null = state-independent icon
    this.size,              // defaults to tokens.iconSize.medium (20–24lp)
    this.semanticLabel,     // required by lint rule when used inside an icon-only control
  });

  final AppIconId id;
  final bool? selected;
  final double? size;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) => IconRegistry.instance.resolve(
        id,
        context: context,
        selected: selected,
        size: size,
        semanticLabel: semanticLabel,
      );
}

/// id is a stable string key from the Icon_Mapping_Report, e.g. "nav.home",
/// "nav.home.selected", "action.notification-bell".
typedef AppIconId = String;
```

`IconRegistry` holds the mapping data produced by the Icon_Mapping_Report and performs fallback resolution:

```dart
class IconRegistry {
  // One entry per AppIconId, populated from icon-mapping-report.json at build time
  // (generated from the approved Phase 2 report; not hand-edited).
  final Map<AppIconId, IconMapping> _entries;

  Widget resolve(AppIconId id, {required BuildContext context, bool? selected, double? size, String? semanticLabel}) {
    final mapping = _entries[id];
    final resolvedSize = _clampSize(size, mapping?.sizeException);
    final tokens = DesignTokens.of(context);
    final color = _colorFor(selected, tokens);
    final iconData = mapping == null
        ? _unmatchedFallback(id)                 // Requirement 3.4 — never throws
        : mapping.resolve();                      // lucide → phosphor → font_awesome → material, in order
    return Semantics(
      label: semanticLabel ?? mapping?.defaultSemanticLabel,
      child: Icon(iconData, size: resolvedSize, color: color),
    );
  }
}

class IconMapping {
  final AppIconId id;
  final String? lucideName;
  final String? phosphorName;
  final String? fontAwesomeName;
  final String? materialSymbolName;
  final IconSizeException? sizeException;
  final String defaultSemanticLabel;

  /// Returns the first non-null entry in fixed library order.
  IconData resolve() =>
      _lucide(lucideName) ?? _phosphor(phosphorName) ?? _fontAwesome(fontAwesomeName) ?? _material(materialSymbolName)!;
}
```

**Migration mechanics**: for each approved `icon-mapping-report.json` row, the call site (e.g. `main_scaffold.dart`'s `_NavImageItem(iconPath: 'assets/images/icons/home-icon.png', ...)`) is changed to pass an `AppIconId` (`'nav.home'`) instead of a file path, and `_NavImageItem` renders `AppIcon('nav.home', selected: isActive)` instead of `Image.asset(iconPath)`. The existing `_NavIconItem` (Material `IconData`-based nav item, currently unused dead code in `main_scaffold.dart`) is removed once `AppIcon` covers that path — removal follows the same unused-code confirmation gate as icon assets (Requirement 19.1).

**Unused-icon detection** (Requirement 4.7–4.9) is a second pure function, reused by `tool/audit/unused_assets_scan.dart`:

```dart
Set<String> findUnusedAssets({
  required Set<String> assetFiles,
  required Set<String> dartSourceReferences,
  required Set<String> testReferences,
  required Set<String> buildConfigReferences,
  required Set<String> platformConfigReferences,
}) =>
    assetFiles.difference({
      ...dartSourceReferences, ...testReferences, ...buildConfigReferences, ...platformConfigReferences,
    });
```

### 3. Design_Tokens and Theme_Manager (Phase 4, `lib/core/theme/`)

```dart
@immutable
class DesignTokens {
  final AppColorTokens colors;        // primary, secondary, background, surface, +selected/unselected icon colors
  final List<double> spacing;         // >=4 values, e.g. [4, 8, 16, 24, 32]
  final List<double> radius;          // >=3 values, e.g. [8, 12, 16]
  final List<BoxShadow> elevation;    // >=3 levels
  final AppTypographyTokens typography; // h1..h4, body, caption — size/weight/lineHeight each

  static DesignTokens of(BuildContext context) =>
      Theme.of(context).extension<DesignTokensThemeExtension>()!.tokens;
}
```

`DesignTokens` is exposed through a `ThemeExtension` (`DesignTokensThemeExtension`) so it rides along with `ThemeData` and switches atomically with `Theme.of(context)` — there is no separate `InheritedWidget`/provider to keep in sync, which is what guarantees Property 5/28's "no intermediate frame with mixed-theme colors."

`flex_color_scheme` integration is deliberately narrow (Requirement 6.5): it is used only inside `ThemeManager._buildColorScheme(Brightness)` to generate a `ColorScheme` from the token seed colors; every existing `cardTheme`, `elevatedButtonTheme`, `inputDecorationTheme`, etc. already defined in `AppTheme.lightTheme` keeps its current shape and widget usage — only the literal color/radius/spacing values inside those theme definitions are replaced with references into `DesignTokens`.

> Superseded by `.agents/tasks/dark-theme-overhaul`: `flex_color_scheme` and `AppTheme.lightTheme` are both removed — `_buildColorScheme` now writes every `ColorScheme` field explicitly from `AppColorTokens`, because an algorithmically-derived field cannot be asserted against a contrast table.

```dart
class ThemeManager extends ChangeNotifier {
  ThemePreference _preference = ThemePreference.system; // light | dark | system
  Brightness _systemBrightness;

  ThemeData get light => _buildThemeData(Brightness.light);
  ThemeData get dark  => _buildThemeData(Brightness.dark);

  Brightness get resolvedBrightness =>
      _preference == ThemePreference.system ? _systemBrightness : _preference.brightness;

  Future<void> setPreference(ThemePreference pref) async {
    _preference = pref;
    await SecureStorageService().write('theme_preference', pref.name); // persists across restart — Property 29
    notifyListeners();
  }

  void onSystemBrightnessChanged(Brightness b) { // from WidgetsBindingObserver.didChangePlatformBrightness
    _systemBrightness = b;
    if (_preference == ThemePreference.system) notifyListeners();
  }
}
```

`main.dart`'s `MaterialApp.router` wires `theme: themeManager.light`, `darkTheme: themeManager.dark`, `themeMode: _toThemeMode(preference)` — `ThemeMode.system`/`light`/`dark` already gives Flutter the "apply system theme's light/dark Design_Tokens palette" behavior from Requirement 14.4 for free; `ThemeManager` exists mainly to own the persisted preference and expose tokens.

### 4. State_Widget family (Phase 5, `lib/core/widgets/state/`)

A single state machine type shared by every screen that fetches data, instead of each screen hand-rolling `isLoading`/`error` booleans:

```dart
sealed class RequestState<T> {
  const RequestState();
}
class Loading<T> extends RequestState<T> { const Loading(); }
class Success<T> extends RequestState<T> { final T data; const Success(this.data); }
class Empty<T> extends RequestState<T> { const Empty(); }
class Failure<T> extends RequestState<T> { final Object error; final VoidCallback retry; const Failure(this.error, this.retry); }

class DataStateView<T> extends StatelessWidget {
  const DataStateView({
    required this.state,
    required this.successBuilder,
    this.skeletonBuilder,   // defaults to a shimmer skeleton shaped like successBuilder's layout
    this.emptyBuilder,
    this.errorBuilder,      // defaults to error State_Widget with retry wired to state.retry
  });
  // build() switches on `state` and renders exactly one of:
  // Loading -> skeleton (shimmer), Success -> successBuilder(data),
  // Empty -> emptyBuilder, Failure -> errorBuilder(error, retry)
}
```

Any repository/service call that currently resolves with a try/catch into local widget state (e.g. patterns already used in `home_page.dart`, `all_songs_page.dart`) is wrapped so its result is mapped into a `RequestState<T>` before reaching the widget: a timeout (Requirement 9.8) maps to `Failure` the same as a network error. `SuccessFeedback` (used for save/payment-confirmation flows) is a separate, small timer-driven widget:

```dart
class SuccessFeedback extends StatelessWidget {
  const SuccessFeedback({required this.message, this.duration = const Duration(seconds: 3), this.onDismiss});
  // Shows `message`, calls onDismiss after `duration` unless the user dismisses
  // or navigates first; always wraps the message in a SemanticsService.announce
  // call at display time (Requirement 9.6, 13.10).
}
```

### 5. Image_Component (Phase 5, `lib/core/widgets/image_component.dart`)

Consolidates `CachedImage` + `OptimizedImage`/`OptimizedNetworkImage` into one widget so there is a single code path for Requirement 10's placeholder/fallback/layout-stability rules; `flutter_svg`'s `SvgPicture` is handled by the same wrapper for vector illustration assets:

```dart
class AppImage extends StatelessWidget {
  const AppImage.network(this.source, {this.width, this.height, this.aspectRatio, this.fit = BoxFit.cover, ...});
  const AppImage.asset(this.source, {...});
  const AppImage.svg(this.source, {...});

  // Internally: SizedBox/AspectRatio reserves (width,height,aspectRatio) up front
  // (Requirement 10.3) so the box is identical across loading/loaded/fallback;
  // network path delegates to CachedNetworkImage with SksCacheManager (kept —
  // Requirement 5.2 retains cached_network_image); svg path delegates to
  // SvgPicture.network/asset; both route failures to one AppImageFallback widget.
}
```

`CachedImage`/`OptimizedImage` call sites are migrated incrementally per screen during Phase 5 (Requirement 10.5 — preserving each site's existing `width`/`height`/`fit`); the old widgets are only deleted once zero call sites remain and the Approver confirms (Requirement 19.1).

### 6. Form_Component family (Phase 5, `lib/core/widgets/form/`)

Built on `flutter_form_builder` + `formz`, wrapping fields already present in screens like `reminder_form_screen.dart`, `enhanced_profile_setup_screen.dart`, and the OTP step in auth:

```dart
class AppFormField extends StatelessWidget {
  // Wraps FormBuilderTextField; always renders a Text label, routes
  // FormBuilderValidators results into a visible error + a
  // SemanticsService.announce call (Requirement 11.5, 13.8, 13.9).
}

class AppDropdownField<T> extends StatelessWidget { /* wraps DropdownButton2 */ }
class AppOtpField extends StatelessWidget { /* wraps Pinput */ }

class AppSubmitButton extends StatelessWidget {
  const AppSubmitButton({required this.onSubmit, required this.label});
  // Internally uses EasyDebounce.debounce(id, Duration.zero-guard, ...) /
  // a simple in-flight boolean to disable itself for the duration of
  // onSubmit's Future and re-enable in a `finally` block regardless of
  // success/failure (Requirement 11.8, 11.9).
}
```

Validation rules are additive wrappers around the *existing* submit callback — `AppFormField`/`AppSubmitButton` never change what gets sent to `ApiService`/repositories; they only gate *whether* the existing submit callback is invoked (Requirement 11.4, 11.11).

## Data Models

```dart
// Shared by Phase 1–7 report generation and the approval-gate state machine.

class IconInventoryEntry {
  final String filePath;               // e.g. assets/images/icons/home-icon.png
  final List<String> referencingFiles; // e.g. [lib/core/widgets/main_scaffold.dart]
  final String concept;                // e.g. "home"
  final AssetCategory category;
  final AssetDisposition disposition;
  final bool pathResolves;
}

class IconMappingEntry {
  final String iconInventoryFilePath;
  final AppIconId? assignedId;         // null if flagged
  final String? library;               // lucide_icons_flutter | phosphor_flutter | font_awesome_flutter | material_symbols
  final String? iconName;
  final bool flaggedForManualReview;
  final ApprovalDecision? approval;
}

class DependencyDecision {
  final String packageName;
  final DependencyOutcome outcome;     // retainExisting | rejectDuplicate | recommendNewAddition
  final String? overlapsWith;          // set when outcome == rejectDuplicate
  final String? latestVersion;         // "undetermined" when lookup fails
  final String? minSdkRequirement;
}

class AuditFinding {
  final String id;
  final FindingCategory category;      // accessibility | performance
  final String description;
  final String location;               // file:line
  FindingStatus status;                // outstanding | resolved
}

class ReadinessStatus {
  final Platform platform;             // android | ios
  final bool releaseBuildSucceeded;
  final bool hasUnresolvedPlatformFailure;
  ReadinessLabel get label => !releaseBuildSucceeded
      ? ReadinessLabel.notReady
      : hasUnresolvedPlatformFailure
          ? ReadinessLabel.readyWithOutstandingManualSteps
          : ReadinessLabel.readyForSubmission;
}

class ApprovalRecord {
  final String phase;
  final String artifact;
  final ApprovalDecision decision;     // approved | changesRequested | rejected
  final String approver;
  final DateTime timestamp;
}

class PhaseGateState {
  final String currentPhase;
  final Set<String> requiredArtifacts;
  final Set<String> producedArtifacts;
  final List<ApprovalRecord> approvals;

  bool canAdvance() =>
      requiredArtifacts.difference(producedArtifacts).isEmpty &&
      approvals.any((a) => a.phase == currentPhase && a.decision == ApprovalDecision.approved);
}
```

Report files (`*.json` under `docs/modernization/`) are plain serializations of these models — there is no database or backend involvement; `IconInventoryEntry`/`IconMappingEntry`/`DependencyDecision`/`AuditFinding` round-trip through `jsonEncode`/`jsonDecode` with hand-written `toJson`/`fromJson` (no code-gen dependency added, consistent with Requirement 5's "don't add libraries the Approver hasn't accepted").

## Correctness Properties

*A property is a characteristic or behavior that should hold true across all valid executions of a system — essentially, a formal statement about what the system should do. Properties serve as the bridge between human-readable specifications and machine-verifiable correctness guarantees.*

This feature is a mix of (a) pure, generative logic (icon resolution, token-driven styling, state machines, report aggregation) that property-based testing fits well, and (b) one-time audits, manual device/simulator checks, and real build invocations that it does not fit (see the prework analysis and the "non-PBT surfaces" note at the end of this section). The properties below cover (a) only.

### Property 1: Icon resolution always terminates in a defined icon, in fixed fallback order

For any `AppIconId` and any combination of which libraries (`lucide_icons_flutter`, `phosphor_flutter`, `font_awesome_flutter`, Material Symbols) define an entry for it, `IconRegistry.resolve` returns the entry from the first library (in that fixed order) that defines one, or a defined fallback icon if none do — and never throws.

**Validates: Requirements 3.2, 3.3, 3.4**

### Property 2: Icon size is always within the configured bound

For any icon render request without a documented `IconSizeException`, the resolved render size is clamped to the 20–24 logical-pixel range; for any request with a documented exception, the resolved size equals the exception's documented value.

**Validates: Requirements 3.5**

### Property 3: Icon color/stroke always matches the active selection state's tokens

For any icon rendered with `selected: true` or `selected: false`, its color and stroke weight equal the Design_Tokens' selected-state or unselected-state values respectively, for the currently active theme.

**Validates: Requirements 3.6, 3.7**

### Property 4: Icon-only interactive controls always expose a valid semantic label

For any icon-only button, FAB, or navigation item rendered through the Icon_System, the resulting widget's semantics label is non-empty and between 1 and 100 characters.

**Validates: Requirements 3.8, 13.2**

### Property 5: Token color pairs always meet their WCAG AA contrast threshold

For any foreground/background color pair drawn from the light or dark Design_Tokens palette and any text-size category (normal or large), the computed contrast ratio is at least 4.5:1 for normal text or 3:1 for large text/icons.

**Validates: Requirements 3.9, 13.3, 14.1**

### Property 6: Every icon inventory entry resolves to exactly one disposition

For any icon inventory entry and any combination of (path-resolves, category, vector-equivalent-exists) inputs, the classifier assigns exactly one of: Protected_Asset, mapped-to-exactly-one-replacement, flagged-no-equivalent, flagged-unknown-category, or flagged-unresolved-path — never zero and never more than one.

**Validates: Requirements 2.3, 2.4, 2.5, 2.7, 2.8**

### Property 7: Protected assets are never altered by migration

For any set of icon inventory entries containing at least one entry classified `Protected_Asset`, running the icon-migration step leaves every `Protected_Asset` entry's file reference byte-for-byte unchanged.

**Validates: Requirements 4.5**

### Property 8: Bottom-navigation items never share a selected/unselected icon variant

For any navigation item migrated to the Icon_System, its selected-state icon and unselected-state icon are never the same resolved icon.

**Validates: Requirements 4.6**

### Property 9: Unused-icon detection matches the true reference graph

For any set of asset files and any combination of Dart-source, test, build-config, and platform-config reference sets, `findUnusedAssets` returns exactly the files absent from the union of all four reference sets — no false positives, no false negatives.

**Validates: Requirements 4.7, 4.8**

### Property 10: An approved mapping entry with no registry match leaves the raster reference untouched

For any approved `IconMappingEntry` whose `assignedId` has no corresponding `IconRegistry` entry, the migration step makes no change to that call site's original raster asset reference.

**Validates: Requirements 4.2**

### Property 11: Dependency classification is exhaustive and consistent with the installed set

For any candidate library name and any installed-dependency set, the classifier assigns exactly one outcome of `retainExisting`, `rejectDuplicate`, or `recommendNewAddition`; it assigns `retainExisting` whenever the candidate is already installed, and assigns `rejectDuplicate` (naming the overlapping dependency) whenever the candidate's declared purpose overlaps an installed dependency's declared purpose.

**Validates: Requirements 5.1, 5.2, 5.3**

### Property 12: Text layout stays clip-free across the full supported text-scale range

For any modernized screen's text content and any device text-scale factor between 0.85x and 2.0x (inclusive), rendering that screen produces no clipped text and no overlapping visible elements.

**Validates: Requirements 7.3, 7.5, 13.4**

### Property 13: Fallback system font preserves the typography scale's numeric values

For any typography-scale entry (H1–H4, body, caption) and a simulated bundled-font load failure, the rendered `TextStyle`'s `fontSize`, `fontWeight`, and line height are unchanged from the token-defined values; only `fontFamily` changes to the platform default.

**Validates: Requirements 7.6**

### Property 14: A failing animation asset always falls back to its static final state without blocking input

For any Lottie/Rive animation widget and a simulated asset load failure, the widget renders the underlying screen/component in its static final-frame state and user interaction on that screen remains enabled.

**Validates: Requirements 8.6**

### Property 15: Reduce-motion suppresses only non-essential animation

For any combination of (reduce-motion: on/off) and (animation kind: non-essential transition/micro-interaction vs. functional loading indicator), the rendered behavior is: reduce-motion on + non-essential → instant state change; reduce-motion on + functional loading → indicator still plays; reduce-motion off → animation plays in both cases.

**Validates: Requirements 8.7**

### Property 16: A data request always resolves to exactly one terminal state matching its real outcome

For any request outcome (success-with-data, success-with-zero-results, network/server error, or unresolved-within-timeout), `DataStateView` renders `Loading` while pending and then exactly one of `Success`, `Empty`, or `Failure` matching that outcome — never more than one, and never an indefinite `Loading`.

**Validates: Requirements 9.1, 9.3, 9.4, 9.7, 9.8**

### Property 17: Retry re-issues the original request without navigating away

For any `Failure` state's retry action, activating it re-invokes the same underlying request function and does not change the current route.

**Validates: Requirements 9.5**

### Property 18: Status feedback is time-bound and always announced to assistive technology

For any status-feedback event (success confirmation, or any color-conveyed status change) with no earlier user dismissal or navigation, the feedback is visible for exactly its configured duration before auto-dismissing, and a screen-reader announcement equivalent to the visible message is emitted at the moment the status is first displayed.

**Validates: Requirements 9.6, 13.10**

### Property 19: Image_Component always resolves to a state matching the real outcome, with a layout size held constant throughout

For any configured width/height/aspect-ratio and any simulated outcome (success, failure, or still-loading), the rendered bounding box size is identical across the loading, loaded, and fallback states, and the final visual state (image vs. fallback graphic) matches the simulated outcome.

**Validates: Requirements 10.1, 10.3, 10.4**

### Property 20: Invalid form input always blocks submission, preserves entered values, and surfaces an announced error

For any combination of field values where at least one fails its validator, submitting the form does not invoke the underlying submit callback, every field retains its previously entered value, and a visible + screen-reader-announced error identifies the failing field(s) and reason.

**Validates: Requirements 11.5, 13.8, 13.9**

### Property 21: The validation layer never changes the payload shape for valid input

For any combination of field values that all pass their validators, the payload passed to the existing submit callback is identical (same keys and values) to what would have been sent before the validation layer was introduced.

**Validates: Requirements 11.4**

### Property 22: The submit control is disabled exactly while a submission is in flight

For any submission attempt, the control is disabled from the moment it's activated until the underlying request's future completes, and is re-enabled immediately after, regardless of whether that future resolves successfully or with an error.

**Validates: Requirements 11.8, 11.9**

### Property 23: No clipped or overlapping elements across the supported width ranges

For any modernized screen and any device width sampled from 360–480 logical pixels or 600–1280 logical pixels, rendering that screen produces no two interactive/text elements with intersecting bounding boxes and no text cut off without a visible truncation indicator.

**Validates: Requirements 12.1**

### Property 24: Interactive controls always meet the minimum touch-target size

For any interactive icon, button, or navigation item rendered through the shared components, its hit-test area is at least 48 by 48 logical pixels.

**Validates: Requirements 12.3**

### Property 25: Content taller than the viewport always becomes scrollable

For any screen whose content height exceeds the viewport height by any positive amount, the content is wrapped in a scrollable container rather than being clipped.

**Validates: Requirements 12.5**

### Property 26: Overflowing text always wraps or truncates visibly, never silently

For any text string and container width/height combination where the text would otherwise overflow, the rendered result either wraps onto additional lines or truncates with a visible ellipsis — it is never cut off without one of those two outcomes.

**Validates: Requirements 12.7**

### Property 27: Screen-reader focus order always matches visual order

For any screen's set of (visual position, semantics node) pairs, sorting those nodes by screen-reader focus order yields the same sequence as sorting them by visual top-to-bottom, leading-to-trailing position.

**Validates: Requirements 13.5**

### Property 28: An explicit theme preference always overrides the system theme

For any explicit user preference (`light` or `dark`) and any system theme setting, the resolved active theme equals the user's explicit preference, regardless of what the system setting is.

**Validates: Requirements 14.2**

### Property 29: A persisted theme preference always survives a restart

For any theme preference value, persisting it and then simulating an app restart (fresh `ThemeManager` reading from storage) yields the same preference value that was persisted.

**Validates: Requirements 14.3**

### Property 30: The oversized-asset detector flags exactly the assets that violate the size/dimension rule

For any combination of (file size, maximum logical display dimension) inputs, the detector flags the asset if and only if the file size exceeds 1MB or the asset's pixel dimensions exceed twice its maximum logical display dimensions.

**Validates: Requirements 15.9**

### Property 31: Duplicate same-data requests within one screen lifecycle always consolidate to exactly one, returning unchanged data

For any screen that would otherwise issue N > 1 requests for the same data within a single lifecycle (excluding explicit user-initiated refreshes), the consolidated implementation issues exactly 1 request and the data made available to the screen is identical to what the N separate requests would have produced.

**Validates: Requirements 15.10, 15.11**

### Property 32: The phase gate never advances without complete artifacts and a recorded approval, and a rejection always blocks advancement

For any `PhaseGateState`, `canAdvance()` returns `true` if and only if every required artifact for the current phase has been produced and at least one approval record for that phase/artifact set has `decision == approved`; any `changesRequested` or `rejected` decision — with no later `approved` decision — always yields `canAdvance() == false`.

**Validates: Requirements 19.5, 19.7, 20.1, 20.2, 20.3, 20.4, 20.5, 20.6**

### Property 33: Phase 6 failure triage always selects the correct remediation path

For any Phase 6 command/build failure and a boolean indicating whether the failure was caused by a change made under this initiative, the triage function selects "fix the cause and re-run" when `true`, and "record as a known outstanding issue naming the command and reason" when `false` — and produces one of those two outcomes for every failure, never neither.

**Validates: Requirements 20.7**

### Property 34: Report aggregation is complete and internally consistent

For any list of Accessibility_Report/Performance_Report/Compliance_Report findings each marked resolved or outstanding, the Final_Report's resolved-count plus outstanding-count equals the total finding count, every finding appears in the Final_Report's listing exactly once, and the Phase 6 outstanding-issues list in the Final_Report contains every failure recorded by Property 33's "record as known issue" path.

**Validates: Requirements 20.8, 21.4, 21.7, 21.8**

### Property 35: Platform readiness status is a deterministic function of build outcome and unresolved failures

For any combination of (release build succeeded: true/false) and (platform has an unresolved Phase 6 failure: true/false), the computed `ReadinessLabel` is `notReady` when the build did not succeed, `readyWithOutstandingManualSteps` when it succeeded but an unresolved failure remains for that platform, and `readyForSubmission` otherwise.

**Validates: Requirements 21.5**

### Non-PBT surfaces (explicitly out of scope for property-based testing)

The remaining acceptance criteria are audits of the *actual, current* codebase/config (Requirements 1, most of 2, 13.1, 15.1/15.5–15.8, 16.1–16.3, 17.1–17.2/17.3, 18, most of 19), real tool/build invocations with a fixed, non-generative input space (Requirement 5.6/5.7's `flutter pub get`, Requirement 16.5/16.6/16.8's AAB build and minified-build walk, Requirement 17.5's iOS archive), or device/simulator-specific visual checks against a small fixed matrix (Requirement 12.2/12.6, 16.4's two icon masks, 17.4's two named simulators, 14.4–14.6's timing assertions). These are covered by the example-based unit tests, integration tests, and manual/device-matrix checklists enumerated in the Testing Strategy below, not by property-based tests.

## Error Handling

- **Icon resolution failures never propagate to the UI.** `IconRegistry.resolve` is total: an unmapped `AppIconId` or a library lookup miss always yields the defined fallback icon plus a recorded entry in an in-memory "unmatched icon" log (surfaced in the Phase 2/5 reports), per Property 1. No `AppIcon` usage can throw.
- **Image/network failures degrade to a fallback graphic, never a blank or exception.** `AppImage` catches `CachedNetworkImageProvider`/`SvgPicture` load errors and renders `AppImageFallback`; the existing `CachedImage` retry-then-fallback logic (`_maxRetries = 3`, fatal-error short-circuiting on 404/`SocketException`/decode errors) is preserved inside the consolidated component rather than rewritten, since Requirement 19.2/19.6 forbids changing observed screen behavior.
- **Form submission failures re-enable the submit control and preserve input.** `AppSubmitButton` always re-enables in a `finally` block; `AppFormField` state (via `formz`) is never cleared on a failed or successful-but-erroring submit — only a confirmed, successful navigation-away clears it, matching current screen behavior.
- **Animation asset failures degrade to the static final frame**, never a crash or a frozen spinner (Property 14); this reuses the same "fail soft" posture as `CachedImage`.
- **Dependency-resolution conflicts during Phase 3 are reverted, not patched forward.** If `flutter pub get` reports a conflict after a `pubspec.yaml` addition, the change to `pubspec.yaml` is reverted via git and the conflicting libraries + reason are recorded in `dependency-report.md` (Requirement 5.7) — the initiative does not attempt automatic version-constraint solving.
- **Phase 6 command/build failures are triaged, not ignored.** Every failure is classified as "caused by this initiative" (fixed and re-run until green) or "pre-existing" (recorded as a known outstanding issue with the failing command and reason) per Property 33; Phase 7 never silently drops a failure.
- **Any detected post-change behavior difference (Requirement 19.6/19.8) triggers an immediate revert of that specific change** (via git, scoped to the file/screen) and a recorded note for the Approver — it does not block unrelated in-flight work on other screens.
- **Signing/credential/entitlement changes are never attempted by automation.** Any code path that would otherwise need to touch `android/key.properties`, Android signing config, or iOS provisioning/entitlements stops and surfaces a direct question to the Approver instead of proceeding (Requirement 16.7, 17.6, 19.3).

## Testing Strategy

**Dual approach:** property-based tests validate the 35 universal properties above against the pure logic that varies meaningfully with input (icon/registry resolution, token/contrast math, state machines, report aggregation, phase-gate decisions); unit and integration tests validate concrete examples, UI structure, and the device/build-specific checks identified as non-PBT surfaces.

### Property-based tests

- **Library:** [`package:glados`](https://pub.dev/packages/glados) (actively maintained Dart/Flutter property-based testing library with shrinking support) is added as a `dev_dependency` pending Approver acceptance in Phase 3's Dependency_Report, following the same addition process as every other new dependency in this initiative (Requirement 5.5). `glados` is chosen over hand-rolled randomized loops because it provides generators, shrinking, and a `Glados`/`it(...)` test API idiomatic to `flutter_test`.
- **Configuration:** every property test runs a minimum of 100 iterations (`Glados(..., ExploreConfig(numRuns: 100))` or equivalent); tests live under `test/properties/` mirroring the `lib/core/...` module they exercise (e.g. `test/properties/icon_registry_property_test.dart`).
- **Tagging:** each test carries a comment immediately above it in the required format, e.g.:
  ```dart
  // Feature: ui-modernization-production-readiness, Property 1: For any AppIconId ... never throws.
  Glados<AppIconId>(any.appIconId).test('resolves in fixed fallback order', (id) { ... });
  ```
- **Implementation notes:**
  - Properties 1–11 and 30 operate on plain Dart data models (`IconMapping`, `IconInventoryEntry`, `DependencyDecision`, file/reference sets) — pure unit-level property tests, no widget pump required.
  - Properties 12, 23, 24, 26, 27 use `flutter_test`'s `WidgetTester` with randomized `tester.binding.window.physicalSize`/`textScaleFactor` inputs within the generator's bounds, asserting no `FlutterError` overflow exception and (for 24/27) inspecting the resulting `RenderBox`/`SemanticsNode` tree.
  - Properties 16, 17, 19, 20, 21, 22 mock the relevant repository/image-provider/submit-callback future and assert on the resulting widget state/invocation count — no real network or AWS-style calls, keeping iteration cost low per the PBT cost guidance.
  - Properties 32–35 operate on the `PhaseGateState`/`ReadinessStatus`/report-aggregation data models directly — pure, cheap, no I/O.

### Unit and integration tests

- **Icon_System:** example tests confirming each of the 20 Requirement-5 candidate libraries' classification, and a snapshot test of the generated `icon-mapping-report.json` schema.
- **Per-screen migration regression tests** (Requirement 4.3/4.4, 19.6/19.8): for each screen touched in Phase 5, a widget test capturing tap-target geometry and navigation outcome before and after migration (golden-file or explicit assertion comparison).
- **Design tokens / typography schema tests:** assert the token object exposes the required counts (≥4 spacing, ≥3 radius, ≥3 elevation, exactly 4 headings + body + caption).
- **Static/lint checks:** a `tool/audit/lint_token_usage.dart` script (or a custom lint rule) flagging literal `Color(0x...)`/numeric spacing values inside restyled widgets instead of `DesignTokens` references (Requirement 6.3/6.6).
- **Timing/device-matrix checks (Requirements 8.3, 12.2, 12.6, 14.4–14.6, 16.4, 17.4):** manual or scripted checks against the fixed device/simulator matrix (iPhone 11 for notch, iPhone 14 Pro for Dynamic Island; one round + one square Android launcher mask; Flutter DevTools profile-mode overlay for the 60fps/16ms budget) — run once per affected screen, recorded in the relevant Phase report, not property-tested.
- **Build/validation commands (Phase 6, Requirement 20.6):** `flutter pub get`, `flutter analyze`, `flutter test`, every existing `integration_test/*.dart` file, `flutter build appbundle` (Android), and `flutter build ipa`/Xcode archive (iOS) — each run to completion with pass/fail recorded in `validation-log.md`; failures triaged per Property 33 and re-run until green or recorded as pre-existing.
- **Compliance/report content (Requirement 18, 21):** example-based checks that the generated Markdown reports contain the required sections/fields (e.g., `final-report.md` has a "Packages" section listing every Phase 3 decision) — schema/presence assertions, not generative tests.

All new tests are additive; no existing test under `test/` is modified to make this initiative's changes pass, consistent with Requirement 19.2/19.6's behavior-preservation constraint.
