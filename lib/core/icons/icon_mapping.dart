/// Stable string identifier for an icon, assigned by the Icon_Mapping_Report
/// (e.g. `"nav.home"`, `"nav.home.selected"`, `"action.notification-bell"`).
///
/// See `design.md`'s "Icon_System" section (ui-modernization-production-readiness).
typedef AppIconId = String;

/// Vector icon libraries considered during [IconMapping.resolve], in the
/// fixed fallback order used throughout the Icon_System
/// (Requirements 3.2, 3.3): lucide -> phosphor -> fontAwesome -> material.
enum IconLibrary { lucide, phosphor, fontAwesome, material }

/// The outcome of resolving an [IconMapping]: which library was selected and
/// the icon's name within that library.
///
/// This is an intermediate, library-agnostic representation rather than a
/// Flutter `IconData` — this file only decides *which* library and name a
/// given [AppIconId] resolves to (Requirements 3.2, 3.3), not how to render
/// it. [IconRegistry] (see `icon_registry.dart`) is responsible for turning
/// a [ResolvedIconSelection] into an actual rendered icon, via
/// `lucideIconByName`/`phosphorIconByName`'s real per-library `IconData`
/// lookups.
class ResolvedIconSelection {
  const ResolvedIconSelection(this.library, this.name);

  final IconLibrary library;
  final String name;

  @override
  String toString() => '${library.name}:$name';

  @override
  bool operator ==(Object other) =>
      other is ResolvedIconSelection && other.library == library && other.name == name;

  @override
  int get hashCode => Object.hash(library, name);
}

/// Documented exception to the Icon_System's default 20-24lp icon size clamp
/// (Requirement 3.5).
///
/// This type lets [IconMapping] carry a documented exception value
/// end-to-end; `resolveIconSize` in `icon_registry.dart` consults it when
/// resolving the rendered size, always preferring it over the default clamp
/// range and over any explicitly requested size.
class IconSizeException {
  const IconSizeException(this.size, {this.reason});

  /// The documented size, in logical pixels, to use instead of the default
  /// 20-24lp clamp.
  final double size;

  /// Why this icon needs a non-default size (e.g. "matches the existing
  /// 32lp app bar icon it replaces").
  final String? reason;
}

/// Maps a single [AppIconId] to its representation across every supported
/// icon library, plus presentation metadata.
///
/// [resolve] returns the first non-null entry in the fixed library order
/// (Requirements 3.2, 3.3): lucide -> phosphor -> fontAwesome -> material.
/// At least one library name must be supplied so resolution always
/// terminates in a defined icon rather than throwing.
class IconMapping {
  const IconMapping({
    required this.id,
    required this.defaultSemanticLabel,
    this.lucideName,
    this.phosphorName,
    this.fontAwesomeName,
    this.materialSymbolName,
    this.sizeException,
  }) : assert(
          lucideName != null ||
              phosphorName != null ||
              fontAwesomeName != null ||
              materialSymbolName != null,
          'IconMapping "$id" must define at least one icon name in some '
          'library so resolve() can terminate (Requirements 3.2, 3.3).',
        );

  /// The [AppIconId] this mapping describes. Informational — callers look
  /// mappings up by id in [IconRegistry]; this field lets a resolved mapping
  /// still identify itself (e.g. in logging or manual-review records).
  final AppIconId id;

  final String? lucideName;
  final String? phosphorName;
  final String? fontAwesomeName;
  final String? materialSymbolName;

  /// Documented size exception for this icon, if any (Requirement 3.5).
  final IconSizeException? sizeException;

  /// Default semantic label used when a call site does not supply its own
  /// `semanticLabel` (Requirement 3.8).
  final String defaultSemanticLabel;

  /// Returns the first non-null entry in fixed library order: lucide ->
  /// phosphor -> fontAwesome -> material (Requirements 3.2, 3.3).
  ///
  /// Always terminates: the constructor asserts at least one library name is
  /// present, so by the time all four checks below have run, one must have
  /// matched.
  ResolvedIconSelection resolve() {
    if (lucideName != null) {
      return ResolvedIconSelection(IconLibrary.lucide, lucideName!);
    }
    if (phosphorName != null) {
      return ResolvedIconSelection(IconLibrary.phosphor, phosphorName!);
    }
    if (fontAwesomeName != null) {
      return ResolvedIconSelection(IconLibrary.fontAwesome, fontAwesomeName!);
    }
    if (materialSymbolName != null) {
      return ResolvedIconSelection(IconLibrary.material, materialSymbolName!);
    }
    // Unreachable given the constructor's assertion.
    throw StateError(
      'IconMapping "$id" has no entry in any library; this should be '
      'unreachable given the constructor assertion.',
    );
  }
}
