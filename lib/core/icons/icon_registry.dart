import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../theme/design_tokens.dart';
import 'icon_mapping.dart';

/// Looks up a `lucide_icons_flutter` icon by the same kebab-case name the
/// approved Icon_Mapping_Report records in [IconMapping.lucideName] (e.g.
/// `"graduation-cap"`), returning the real [LucideIcons] constant.
///
/// Hand-written rather than generated: the app only ever references the
/// small, fixed set of names actually present in
/// `app_icon_registry_init.dart`'s [IconMapping] entries (18 today), not
/// the library's full icon set, so a `switch` here is both the simplest
/// implementation and a natural place to notice — at compile time, via a
/// missing `case` — if a future `IconMapping` entry's `lucideName` doesn't
/// have a matching real icon wired up yet.
///
/// Returns `null` for a name with no `case` below; [IconRegistry]'s caller
/// treats that exactly like an unmatched `AppIconId` (falls back to the
/// safe placeholder, Requirement 3.4) rather than throwing, so adding a new
/// [IconMapping] entry whose name isn't covered here yet degrades to a
/// visible, recordable placeholder instead of a crash.
IconData? lucideIconByName(String name) {
  switch (name) {
    case 'house':
      return LucideIcons.house;
    case 'graduation-cap':
      return LucideIcons.graduationCap;
    case 'disc-3':
      return LucideIcons.disc3;
    case 'calendar-days':
      return LucideIcons.calendarDays;
    case 'bell':
      return LucideIcons.bell;
    case 'circle-user':
      return LucideIcons.circleUser;
    case 'flower-2':
      return LucideIcons.flower2;
    case 'user-round':
      return LucideIcons.userRound;
    case 'sparkles':
      return LucideIcons.sparkles;
    case 'tree-deciduous':
      return LucideIcons.treeDeciduous;
    case 'flame':
      return LucideIcons.flame;
    case 'target':
      return LucideIcons.target;
    case 'heart-handshake':
      return LucideIcons.heartHandshake;
    case 'eye':
      return LucideIcons.eye;
    case 'music':
      return LucideIcons.music;
    case 'wallpaper':
      return LucideIcons.wallpaper;
    case 'alarm-clock':
      return LucideIcons.alarmClock;
    case 'phone':
      return LucideIcons.phone;
    default:
      return null;
  }
}

/// Looks up a `phosphor_flutter` icon by the same kebab-case name the
/// approved Icon_Mapping_Report records in [IconMapping.phosphorName] (e.g.
/// `"flower-lotus"`). See [lucideIconByName]'s doc comment for why this is
/// a hand-written `switch` over the library's full icon set, and why a
/// missing name returns `null` rather than throwing.
///
/// Always resolves to the "Regular" weight — matching `lucide_icons_flutter`,
/// which ships a single (non-weighted) style — rather than exposing
/// [PhosphorIconsStyle] through [IconMapping], since the approved report
/// never specifies a weight per entry.
IconData? phosphorIconByName(String name) {
  switch (name) {
    case 'flower-lotus':
      return PhosphorIconsRegular.flowerLotus;
    default:
      return null;
  }
}

/// Default rendered icon size, in logical pixels, used when a call site
/// requests no explicit [IconRegistry.resolve] `size` and the resolved
/// [IconMapping] carries no [IconSizeException]. Chosen as the midpoint of
/// the default 20-24lp clamp range (Requirement 3.5) so the un-sized case
/// and the clamped-size case agree on what "default-sized" means.
const double kDefaultIconSize = 22.0;

/// Lower bound of the default icon size clamp range, in logical pixels
/// (Requirement 3.5).
const double kMinIconSize = 20.0;

/// Upper bound of the default icon size clamp range, in logical pixels
/// (Requirement 3.5).
const double kMaxIconSize = 24.0;

/// Resolves the logical-pixel size an icon should render at, applying the
/// Icon_System's default 20-24lp clamp (Requirement 3.5) while honoring a
/// documented [IconSizeException].
///
/// Extracted as a pure, free function (rather than inlined in
/// [IconRegistry.resolve]) so the clamping rule can be unit-tested directly
/// without a `BuildContext` or a registry instance:
/// - If [sizeException] is non-null, its size is used as-is, ignoring
///   [requestedSize] and the default clamp range entirely — this is the
///   documented-exception carve-out from Requirement 3.5.
/// - Otherwise, if [requestedSize] is null, [kDefaultIconSize] is used.
/// - Otherwise, [requestedSize] is clamped into `[kMinIconSize,
///   kMaxIconSize]`.
double resolveIconSize(double? requestedSize, IconSizeException? sizeException) {
  if (sizeException != null) {
    return sizeException.size;
  }
  if (requestedSize == null) {
    return kDefaultIconSize;
  }
  return requestedSize.clamp(kMinIconSize, kMaxIconSize);
}

/// Resolves the color an icon should render with from the ACTIVE palette's
/// selected/unselected icon tokens (Requirements 3.6, 3.7, 3.9), as a
/// pure, free function (mirroring [resolveIconSize]) so the selection can
/// be unit-tested directly without a `BuildContext` or a registry
/// instance.
///
/// Keyed on [colors] rather than on a `Brightness`, because a subtree can
/// carry a palette its ambient brightness does not describe — reading the
/// tokens off the context is the only resolution that honors an in-app
/// theme preference and a `Theme` override alike.
///
/// Returns `null` when [selected] is `null` — a state-independent icon
/// (e.g. an app-bar action with no selection state) intentionally renders
/// with no explicit color, falling through to the ambient `IconThemeData`
/// instead of a Design_Tokens value. That fall-through is load-bearing for
/// every such icon, which is why the call site delegates here instead of
/// inlining the ternary.
Color? resolveIconColorFrom(AppColorTokens colors, bool? selected) {
  if (selected == null) {
    return null;
  }
  return selected ? colors.selectedIconColor : colors.unselectedIconColor;
}

/// The brightness-keyed adapter, kept for the existing unit tests and for
/// callers with no `BuildContext`. Delegates to [resolveIconColorFrom] so
/// there is exactly one implementation of the `selected == null`
/// fall-through.
Color? resolveIconColor(Brightness brightness, bool? selected) =>
    resolveIconColorFrom(
      brightness == Brightness.dark
          ? DesignTokens.dark.colors
          : DesignTokens.light.colors,
      selected,
    );

/// TEMPORARY (task 13.1, Requirement 4.6): a Material Icons filled/outlined
/// pair used as the Icon_System's stand-in for a navigation item's distinct
/// selected vs. unselected icon variant, until the real
/// `lucide_icons_flutter`/`phosphor_flutter` glyphs named in the approved
/// Icon_Mapping_Report (`docs/modernization/phase-2-icons/
/// icon-mapping-report.json`) can be rendered. Those libraries are not yet
/// dependencies of this app (Phase 3 / task 16), and full per-library
/// `IconData` resolution remains [IconRegistry.resolve]'s longer-term job
/// (task 9.3), not this one's.
///
/// Only [selected] and [unselected] are exposed here — not full per-library
/// metadata — because today's single concern is Requirement 4.6 (a
/// navigation item's selected and unselected icon must never be the same
/// resolved icon). Selection-state color (Requirements 3.6, 3.7) is wired
/// separately in [IconRegistry.resolve] via [resolveIconColor].
class _TemporaryNavPlaceholderVariant {
  const _TemporaryNavPlaceholderVariant(this.selected, this.unselected);

  final IconData selected;
  final IconData unselected;
}

/// TEMPORARY (task 13.1, Requirement 4.6): per-nav-item Material Icons
/// filled/outlined pairs, keyed by [AppIconId]. Populated only for the 5
/// bottom-navigation items migrated by task 13.1 (`nav.home`, `nav.classes`,
/// `nav.songs`, `nav.events`, `nav.meditation`); every other [AppIconId] —
/// including the two app-bar actions migrated in the same task, neither of
/// which has a selection state — falls through to
/// [IconRegistry._placeholderIcon]'s single-icon behavior, unchanged from
/// task 9.3.
///
/// This lives as a standalone map, not a new field on [IconMapping]: it is
/// pure rendering-placeholder scaffolding specific to today's interim
/// state, not part of the Icon_Mapping_Report-derived data [IconMapping]
/// carries, so [IconMapping]'s public shape from tasks 9.1/9.4/9.5 stays
/// untouched.
const Map<AppIconId, _TemporaryNavPlaceholderVariant> _temporaryNavPlaceholders =
    <AppIconId, _TemporaryNavPlaceholderVariant>{
  'nav.home': _TemporaryNavPlaceholderVariant(Icons.home, Icons.home_outlined),
  'nav.classes':
      _TemporaryNavPlaceholderVariant(Icons.school, Icons.school_outlined),
  // Swapped from the album-disc glyph to Material's music-note icon — a
  // clearer, more literal "music" glyph for this nav item — per direct
  // feature request. Both filled and outlined variants ship in Material
  // Icons.
  'nav.songs': _TemporaryNavPlaceholderVariant(
      Icons.music_note, Icons.music_note_outlined),
  'nav.events': _TemporaryNavPlaceholderVariant(
      Icons.calendar_month, Icons.calendar_month_outlined),
  // Swapped from the flower/spa glyph to Material's seated-figure
  // "self_improvement" icon — a clearer, more literal meditation glyph for
  // this nav item — per direct feature request. Both filled and outlined
  // variants ship in Material Icons.
  'nav.meditation': _TemporaryNavPlaceholderVariant(
      Icons.self_improvement, Icons.self_improvement_outlined),
};

/// Holds the `AppIconId` -> [IconMapping] registry and turns a resolved
/// [IconMapping] into a rendered widget.
///
/// Scope note (task 9.1, later completed by [lucideIconByName]/
/// [phosphorIconByName] above — a direct feature-request fix, not part of
/// the original Phase 2/3 task numbering):
/// - The unmatched-identifier fallback here always renders cleanly (never
///   throws) and records the unmatched id for manual review via
///   [unmatchedIds] (Requirement 3.4).
/// - Rendered size is clamped to 20-24lp by default via [resolveIconSize],
///   honoring a documented [IconSizeException] when present
///   (Requirement 3.5).
/// - Selection-state color is resolved from the full Design_Tokens model via
///   [resolveIconColor] (Requirements 3.6, 3.7, 3.9, task 20.1). A `null`
///   [selected] (state-independent icon) renders with no explicit color,
///   falling through to the ambient `IconThemeData`.
/// - Every resolution renders the real icon from whichever library
///   [IconMapping.resolve] selected, via [lucideIconByName]/
///   [phosphorIconByName] (see [_placeholderIcon]) — `font_awesome_flutter`
///   and Material Symbols have no [IconMapping] entries using them yet, so
///   there is nothing to look up for those two libraries today; an id whose
///   name isn't wired up in either lookup function falls back to the same
///   safe, recordable placeholder as a genuinely unmatched id, never a
///   crash.
///
/// None of the above requires [AppIcon]'s public API to change later:
/// swapping in a `fontAwesomeName`/`materialSymbolName` lookup only touches
/// [_placeholderIcon] and the body of [resolve].
class IconRegistry {
  IconRegistry._({Map<AppIconId, IconMapping>? entries})
      : _entries = entries ?? const <AppIconId, IconMapping>{};

  /// The app-wide registry used by [AppIcon]. Empty until
  /// icon-mapping-report.json-derived entries are wired in by a later Phase 2
  /// task; an empty registry is a valid, safe state — every lookup simply
  /// falls through to [_placeholderIcon].
  static IconRegistry instance = IconRegistry._();

  /// Test/tooling seam: build a registry with explicit entries instead of
  /// relying on [instance]'s (currently empty) map.
  factory IconRegistry.withEntries(Map<AppIconId, IconMapping> entries) =>
      IconRegistry._(entries: entries);

  final Map<AppIconId, IconMapping> _entries;

  /// One entry per `AppIconId`, populated from icon-mapping-report.json.
  Map<AppIconId, IconMapping> get entries => _entries;

  /// Every distinct `AppIconId` that has been requested via [resolve] but
  /// had no entry in [_entries], recorded for manual review
  /// (Requirement 3.4). A `Set` is used deliberately: repeat requests for
  /// the same unmatched id (e.g. a widget rebuilding) are only meaningful
  /// once for review purposes, so an id is recorded at most once regardless
  /// of how many times it is requested.
  final Set<AppIconId> _unmatchedIds = <AppIconId>{};

  /// Read-only view of [_unmatchedIds]. Test/tooling seam for asserting
  /// which identifiers were flagged for manual review.
  Set<AppIconId> get unmatchedIds => Set.unmodifiable(_unmatchedIds);

  /// Clears [unmatchedIds]. Test-only seam: production call sites have no
  /// reason to forget a recorded unmatched id.
  @visibleForTesting
  void resetUnmatchedIds() => _unmatchedIds.clear();

  /// Resolves [id] to a rendered icon widget. Never throws: an id with no
  /// registry entry falls back to [_placeholderIcon] and is recorded in
  /// [unmatchedIds] for manual review, rather than crashing the requesting
  /// screen (Requirement 3.4). The rendered size is computed by
  /// [resolveIconSize] from [size] and the matched [IconMapping]'s
  /// [IconSizeException], clamping to the default 20-24lp range unless a
  /// documented exception applies (Requirement 3.5).
  Widget resolve(
    AppIconId id, {
    required BuildContext context,
    bool? selected,
    double? size,
    String? semanticLabel,
    Color? color,
  }) {
    final mapping = _entries[id];
    if (mapping == null) {
      _unmatchedIds.add(id);
    }
    final selection = mapping?.resolve();

    // TEMPORARY (pending Phase 3's library additions): see the class doc
    // above. Color resolution, by contrast, is fully wired (task 20.1).
    final iconData = _placeholderIcon(id, selected, selection);
    final resolvedSize = resolveIconSize(size, mapping?.sizeException);
    // An explicit `color` (e.g. AppIcon's badge-override use case) always
    // wins over the normal selected/unselected token resolution, which
    // reads the ACTIVE palette off the context rather than the ambient
    // brightness.
    final resolvedColor = color ??
        resolveIconColorFrom(DesignTokens.of(context).colors, selected);

    return Semantics(
      label: semanticLabel ?? mapping?.defaultSemanticLabel,
      child: Icon(iconData, size: resolvedSize, color: resolvedColor),
    );
  }

  /// Temporary concrete rendering: a single Material Icons placeholder for
  /// most ids, regardless of [selection] — replaced by real per-library/name
  /// `IconData` resolution once the Phase 3 icon libraries are added (task
  /// 16).
  ///
  /// The 5 bottom-navigation ids in [_temporaryNavPlaceholders] are the one
  /// exception, added for task 13.1 (Requirement 4.6): for those, [selected]
  /// picks between a distinct filled/outlined pair so a navigation item's
  /// selected and unselected states never resolve to the same icon, even
  /// before the real per-library icons land.
  IconData _placeholderIcon(
    AppIconId id,
    bool? selected,
    ResolvedIconSelection? selection,
  ) {
    // The 5 bottom-navigation ids keep their distinct Material Icons
    // filled/outlined pair (Requirement 4.6 — a nav item's selected and
    // unselected icon must never be the same resolved icon). Neither
    // `lucide_icons_flutter` nor `phosphor_flutter` ships a second,
    // visually-distinct "selected" variant of the same icon the way
    // Material Icons' filled/outlined pairs do, so this pre-dates and is
    // independent of real per-library resolution below — it is not a
    // placeholder pending Phase 3's libraries, unlike every other id's
    // fallback used to be.
    final navVariant = _temporaryNavPlaceholders[id];
    if (navVariant != null) {
      return selected == true ? navVariant.selected : navVariant.unselected;
    }

    // Every other id: resolve the real icon from whichever library
    // [IconMapping.resolve] selected (Requirements 3.2, 3.3). `selection`
    // is `null` only for an id with no registry entry at all (already
    // recorded in [_unmatchedIds] by [resolve]); a `null` lookup result
    // from [lucideIconByName]/[phosphorIconByName] means the name exists
    // in the registry but isn't wired up in this file's lookup yet — both
    // cases fall back to the same safe, recordable placeholder rather than
    // throwing.
    if (selection != null) {
      final resolved = switch (selection.library) {
        IconLibrary.lucide => lucideIconByName(selection.name),
        IconLibrary.phosphor => phosphorIconByName(selection.name),
        // No `IconMapping` entry uses `fontAwesomeName`/`materialSymbolName`
        // today (see `app_icon_registry_init.dart`), so there is nothing to
        // look up yet for these two libraries — add a lookup function
        // alongside `lucideIconByName`/`phosphorIconByName` above when one
        // does.
        IconLibrary.fontAwesome => null,
        IconLibrary.material => null,
      };
      if (resolved != null) return resolved;
    }
    return Icons.help_outline;
  }
}
