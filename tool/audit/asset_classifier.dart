/// Shared, pure classification logic for the Phase 1 audit tooling
/// (`icon_scan.dart`) and Phase 2 icon-mapping tooling.
///
/// `AssetClassifier.classify()` performs no I/O — it only inspects the three
/// facts callers have already gathered about an asset (whether its recorded
/// path resolves on disk, its category, and whether a vector equivalent
/// exists) and returns exactly one [AssetDisposition]. Keeping it pure keeps
/// it unit/property testable without touching the filesystem.
///
/// See design.md > "Audit tooling (Phase 1)" and
/// Property 6: "Every icon inventory entry resolves to exactly one
/// disposition".
library;

/// The category of an image asset, derived from filename/usage heuristics
/// and confirmed by the Approver. `unknown` is a legitimate input — it means
/// the category could not yet be determined, not that an error occurred.
enum AssetCategory {
  logo,
  photo,
  illustration,
  decorative,
  uiIcon,
  unknown,
}

/// The outcome of classifying a single icon inventory entry. Exactly one of
/// these is ever produced for a given (pathExists, category,
/// hasVectorEquivalent) combination.
enum AssetDisposition {
  /// A Protected_Asset (Requirement 2.3): logo, photo, illustration, or
  /// decorative background. Excluded from icon replacement.
  protected,

  /// A functional UI icon with a vector equivalent available — eligible for
  /// replacement (Requirement 2.5).
  mappable,

  /// A functional UI icon with no vector equivalent in any evaluated
  /// library — flagged for manual review (Requirement 2.4).
  flagNoEquivalent,

  /// The asset's category could not be determined as a Protected_Asset
  /// category or as a functional UI icon — flagged for Approver
  /// classification before any disposition is assigned (Requirement 2.7).
  flagUnknownCategory,

  /// The recorded file path does not resolve to an existing asset —
  /// flagged as unresolved and excluded from replacement pairing until the
  /// path is corrected (Requirement 2.8).
  flagUnresolvedPath,
}

/// Pure classifier used by `icon_scan.dart` and Phase 2 tooling to assign a
/// disposition to each icon inventory entry.
class AssetClassifier {
  /// Returns exactly one [AssetDisposition] for the given inputs.
  ///
  /// Evaluation order (checked in this order so that every combination of
  /// inputs maps to exactly one outcome):
  /// 1. An unresolved path always flags as [AssetDisposition.flagUnresolvedPath],
  ///    regardless of category or vector-equivalent facts (Requirement 2.8).
  /// 2. An unknown category always flags as [AssetDisposition.flagUnknownCategory]
  ///    (Requirement 2.7).
  /// 3. A Protected_Asset category (logo, photo, illustration, decorative)
  ///    always resolves to [AssetDisposition.protected] (Requirement 2.3).
  /// 4. A functional UI icon (`uiIcon`) resolves to [AssetDisposition.mappable]
  ///    when a vector equivalent exists, or [AssetDisposition.flagNoEquivalent]
  ///    otherwise (Requirements 2.4, 2.5).
  AssetDisposition classify({
    required bool pathExists,
    required AssetCategory category,
    required bool hasVectorEquivalent,
  }) {
    if (!pathExists) {
      return AssetDisposition.flagUnresolvedPath;
    }

    switch (category) {
      case AssetCategory.unknown:
        return AssetDisposition.flagUnknownCategory;
      case AssetCategory.logo:
      case AssetCategory.photo:
      case AssetCategory.illustration:
      case AssetCategory.decorative:
        return AssetDisposition.protected;
      case AssetCategory.uiIcon:
        return hasVectorEquivalent
            ? AssetDisposition.mappable
            : AssetDisposition.flagNoEquivalent;
    }
  }
}
