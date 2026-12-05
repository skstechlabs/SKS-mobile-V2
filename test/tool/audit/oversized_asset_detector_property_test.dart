// Property-based test for Property 30 (task 5.4):
//
//   "The oversized-asset detector flags exactly the assets that violate the
//   size/dimension rule"
//
// **Validates: Requirements 15.9**
//
// NOTE ON PBT LIBRARY: the project's chosen property-based testing library
// is `glados` (see design.md and tasks.md task 16.1), but it is not yet a
// dependency — it is added in Phase 3 / task 16.1 together with the rest of
// the finalized dependencies. Until that lands, this test substitutes a
// seeded, repeatable random-iteration loop (`dart:math`'s `Random` with a
// fixed seed) built on plain `package:flutter_test` for the same universal
// property, following the same convention as
// `test/audit/asset_classifier_property_test.dart` (task 2.2) and
// `test/tool/audit/dependency_classifier_property_test.dart` (task 4.2).
// The input space here — real-valued/nullable dimensions crossed with a
// file-size threshold — is not small enough to enumerate exhaustively, so a
// 100+ iteration random loop is used instead. Once task 16 adds `glados`,
// this file can be rewritten to use its generators/`Glados` runner instead
// of the manual loop below.
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import '../../../tool/audit/oversized_asset_detector.dart';

/// Independent re-statement of the Requirement 15.9 rule, written
/// separately from `detectOversizedAsset()` in the production code so this
/// test checks the rule itself rather than just echoing the implementation
/// back at itself.
class _ExpectedResult {
  final bool exceedsFileSize;
  final bool exceedsDimensions;
  final bool dimensionRuleApplicable;

  const _ExpectedResult({
    required this.exceedsFileSize,
    required this.exceedsDimensions,
    required this.dimensionRuleApplicable,
  });

  bool get isOversized => exceedsFileSize || exceedsDimensions;
}

_ExpectedResult _expectedOversizedAssetResult({
  required int fileSizeBytes,
  int? actualWidthPx,
  int? actualHeightPx,
  num? maxLogicalDisplayWidth,
  num? maxLogicalDisplayHeight,
}) {
  // Requirement 15.9, file-size half: flagged iff strictly over 1 MB
  // (1024 * 1024 bytes).
  final exceedsFileSize = fileSizeBytes > 1024 * 1024;

  // Requirement 15.9, dimension half: an axis is checkable only when both
  // its actual pixel value and its maximum logical display value are
  // known; the rule is applicable to the asset as a whole iff at least one
  // axis is checkable.
  final widthCheckable = actualWidthPx != null && maxLogicalDisplayWidth != null;
  final heightCheckable = actualHeightPx != null && maxLogicalDisplayHeight != null;
  final dimensionRuleApplicable = widthCheckable || heightCheckable;

  // A checkable axis exceeds the rule iff its actual value is strictly
  // greater than twice its maximum logical display value.
  final widthExceeds = widthCheckable && actualWidthPx > maxLogicalDisplayWidth * 2;
  final heightExceeds = heightCheckable && actualHeightPx > maxLogicalDisplayHeight * 2;
  final exceedsDimensions = widthExceeds || heightExceeds;

  return _ExpectedResult(
    exceedsFileSize: exceedsFileSize,
    exceedsDimensions: exceedsDimensions,
    dimensionRuleApplicable: dimensionRuleApplicable,
  );
}

void main() {
  group(
      'Property 30: detectOversizedAsset() flags exactly the assets that '
      'violate the size/dimension rule', () {
    test(
        'over 100+ randomly generated fileSizeBytes/dimension combinations, '
        'detectOversizedAsset() always matches the Requirement 15.9 rule '
        'oracle', () {
      // Fixed seed keeps the generated cases reproducible across runs.
      final random = Random(20240915);

      const thresholdBytes = oversizedAssetFileSizeThresholdBytes; // 1 MB

      // Generates a fileSizeBytes value that varies both around and across
      // the 1 MB threshold: near-threshold values (to exercise the boundary
      // precisely), plus small and large magnitudes.
      int nextFileSizeBytes() {
        switch (random.nextInt(4)) {
          case 0:
            // Exactly at the threshold.
            return thresholdBytes;
          case 1:
            // Near the threshold, on either side (+/- up to 2048 bytes).
            return thresholdBytes + (random.nextInt(4097) - 2048);
          case 2:
            // Small, well under the threshold.
            return random.nextInt(thresholdBytes);
          default:
            // Large, well over the threshold.
            return thresholdBytes + random.nextInt(50 * 1024 * 1024);
        }
      }

      // Generates a nullable actual pixel dimension of varying magnitude.
      int? nextActualPx() {
        if (random.nextInt(5) == 0) return null; // ~20% unknown
        switch (random.nextInt(3)) {
          case 0:
            return random.nextInt(50); // tiny
          case 1:
            return random.nextInt(500); // typical
          default:
            return random.nextInt(8000); // large
        }
      }

      // Generates a nullable maximum logical display dimension of varying
      // magnitude, sometimes as a double to exercise `num`.
      num? nextMaxLogicalDisplay() {
        if (random.nextInt(5) == 0) return null; // ~20% unknown
        final magnitude = switch (random.nextInt(3)) {
          0 => random.nextInt(20) + 1, // tiny
          1 => random.nextInt(300) + 1, // typical
          _ => random.nextInt(4000) + 1, // large
        };
        return random.nextBool() ? magnitude.toDouble() : magnitude;
      }

      const iterations = 200;
      for (var i = 0; i < iterations; i++) {
        final fileSizeBytes = nextFileSizeBytes();
        final actualWidthPx = nextActualPx();
        final actualHeightPx = nextActualPx();
        final maxLogicalDisplayWidth = nextMaxLogicalDisplay();
        final maxLogicalDisplayHeight = nextMaxLogicalDisplay();

        final actual = detectOversizedAsset(
          fileSizeBytes: fileSizeBytes,
          actualWidthPx: actualWidthPx,
          actualHeightPx: actualHeightPx,
          maxLogicalDisplayWidth: maxLogicalDisplayWidth,
          maxLogicalDisplayHeight: maxLogicalDisplayHeight,
        );
        final expected = _expectedOversizedAssetResult(
          fileSizeBytes: fileSizeBytes,
          actualWidthPx: actualWidthPx,
          actualHeightPx: actualHeightPx,
          maxLogicalDisplayWidth: maxLogicalDisplayWidth,
          maxLogicalDisplayHeight: maxLogicalDisplayHeight,
        );

        final failureContext = 'iteration=$i fileSizeBytes=$fileSizeBytes '
            'actualWidthPx=$actualWidthPx actualHeightPx=$actualHeightPx '
            'maxLogicalDisplayWidth=$maxLogicalDisplayWidth '
            'maxLogicalDisplayHeight=$maxLogicalDisplayHeight actual=$actual';

        expect(actual.exceedsFileSize, expected.exceedsFileSize,
            reason: failureContext);
        expect(actual.dimensionRuleApplicable, expected.dimensionRuleApplicable,
            reason: failureContext);
        expect(actual.exceedsDimensions, expected.exceedsDimensions,
            reason: failureContext);
        expect(actual.isOversized, expected.isOversized, reason: failureContext);

        // "Flags exactly the assets that violate the rule" — isOversized is
        // always the OR of the two halves, never fabricated independently.
        expect(
          actual.isOversized,
          actual.exceedsFileSize || actual.exceedsDimensions,
          reason: failureContext,
        );
      }
    });
  });
}
