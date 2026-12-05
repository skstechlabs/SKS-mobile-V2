/// Pure, testable rule logic backing the Phase 1 Performance_Report's
/// oversized-asset finding (Requirement 15.9) and Property 30.
///
/// [detectOversizedAsset] performs no I/O — it only compares plain facts a
/// caller has already gathered about one asset (its file size, its actual
/// pixel dimensions, and the maximum logical display size it is ever shown
/// at, found by cross-referencing `lib/**/*.dart`) against the fixed 1 MB /
/// 2x-dimension rule. Keeping it pure keeps it unit/property testable
/// without touching the filesystem — the thin I/O layer that gathers those
/// facts (walking `assets/images/**`, decoding real pixel dimensions, and
/// scanning `lib/**/*.dart` for `Image.asset` usage sizes) lives in
/// `perf_scan.dart`, following the same split used by `asset_classifier.dart`
/// and `dependency_classifier.dart`.
///
/// See design.md > "Audit tooling (Phase 1)" and
/// Property 30: "The oversized-asset detector flags exactly the assets that
/// violate the size/dimension rule".
library;

/// 1 MB, expressed in bytes (1024 * 1024), per Requirement 15.9.
const int oversizedAssetFileSizeThresholdBytes = 1024 * 1024;

/// The outcome of evaluating one asset against the Requirement 15.9 /
/// Property 30 rule.
///
/// [isOversized] is true exactly when [exceedsFileSize] or
/// [exceedsDimensions] is true — the rule's "if and only if".
class OversizedAssetResult {
  /// True when the asset's file size is strictly greater than
  /// [oversizedAssetFileSizeThresholdBytes].
  final bool exceedsFileSize;

  /// True when the asset's actual pixel width, or its actual pixel height,
  /// is strictly greater than twice the corresponding maximum logical
  /// display dimension. Always `false` when [dimensionRuleApplicable] is
  /// `false` — there is nothing to compare against, so no dimension
  /// violation is asserted.
  final bool exceedsDimensions;

  /// Whether at least one axis (width or height) had both its actual pixel
  /// value and its maximum logical display value known, so the dimension
  /// half of the rule could actually be evaluated for that axis. When
  /// `false`, the asset's display size could not be determined at all
  /// ("unknown display size") and only the file-size half of the rule was
  /// checked.
  final bool dimensionRuleApplicable;

  const OversizedAssetResult({
    required this.exceedsFileSize,
    required this.exceedsDimensions,
    required this.dimensionRuleApplicable,
  });

  /// True when the asset violates either half of the Requirement 15.9 rule.
  bool get isOversized => exceedsFileSize || exceedsDimensions;

  @override
  String toString() =>
      'OversizedAssetResult(exceedsFileSize: $exceedsFileSize, '
      'exceedsDimensions: $exceedsDimensions, '
      'dimensionRuleApplicable: $dimensionRuleApplicable)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is OversizedAssetResult &&
          runtimeType == other.runtimeType &&
          exceedsFileSize == other.exceedsFileSize &&
          exceedsDimensions == other.exceedsDimensions &&
          dimensionRuleApplicable == other.dimensionRuleApplicable;

  @override
  int get hashCode =>
      Object.hash(exceedsFileSize, exceedsDimensions, dimensionRuleApplicable);
}

/// Evaluates one asset's facts against the Requirement 15.9 / Property 30
/// rule: an asset is flagged if and only if [fileSizeBytes] exceeds 1 MB, or
/// its actual pixel width/height exceeds twice the maximum logical size it
/// is displayed at.
///
/// [actualWidthPx]/[actualHeightPx] are the asset's real decoded pixel
/// dimensions (pass `null` when the file could not be decoded).
/// [maxLogicalDisplayWidth]/[maxLogicalDisplayHeight] are the largest
/// logical-pixel width/height the asset is ever rendered at, gathered by
/// cross-referencing `lib/**/*.dart` usage sites (pass `null` for either
/// when no `Image.asset` call site fixes that dimension with a literal
/// value).
///
/// Each axis (width, height) is evaluated independently whenever both its
/// actual and maximum-logical values are known — an asset is flagged by the
/// dimension rule if *either* axis exceeds 2x. An axis with a missing value
/// on either side is simply skipped rather than guessed at: this function
/// never fabricates a display size it was not given.
OversizedAssetResult detectOversizedAsset({
  required int fileSizeBytes,
  int? actualWidthPx,
  int? actualHeightPx,
  num? maxLogicalDisplayWidth,
  num? maxLogicalDisplayHeight,
}) {
  final exceedsFileSize = fileSizeBytes > oversizedAssetFileSizeThresholdBytes;

  final widthCheckable = actualWidthPx != null && maxLogicalDisplayWidth != null;
  final heightCheckable = actualHeightPx != null && maxLogicalDisplayHeight != null;
  final dimensionRuleApplicable = widthCheckable || heightCheckable;

  final widthExceeds = widthCheckable && actualWidthPx > maxLogicalDisplayWidth * 2;
  final heightExceeds = heightCheckable && actualHeightPx > maxLogicalDisplayHeight * 2;
  final exceedsDimensions = widthExceeds || heightExceeds;

  return OversizedAssetResult(
    exceedsFileSize: exceedsFileSize,
    exceedsDimensions: exceedsDimensions,
    dimensionRuleApplicable: dimensionRuleApplicable,
  );
}
