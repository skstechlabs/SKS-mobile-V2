// Unit tests for the pure Requirement 15.9 / Property 30 rule logic in
// `tool/audit/oversized_asset_detector.dart`.
//
// The property-based test for Property 30 ("The oversized-asset detector
// flags exactly the assets that violate the size/dimension rule") is
// implemented separately under task 5.4; these cover concrete examples and
// edge cases.
import 'package:flutter_test/flutter_test.dart';

import '../../../tool/audit/oversized_asset_detector.dart';

void main() {
  group('detectOversizedAsset', () {
    // Validates: Requirements 15.9
    test('does not flag a small asset with no known display size', () {
      final result = detectOversizedAsset(fileSizeBytes: 10 * 1024);

      expect(result.isOversized, isFalse);
      expect(result.exceedsFileSize, isFalse);
      expect(result.exceedsDimensions, isFalse);
      expect(result.dimensionRuleApplicable, isFalse);
    });

    // Validates: Requirements 15.9
    test('flags a file exactly over the 1 MB threshold', () {
      final result = detectOversizedAsset(fileSizeBytes: oversizedAssetFileSizeThresholdBytes + 1);

      expect(result.isOversized, isTrue);
      expect(result.exceedsFileSize, isTrue);
    });

    // Validates: Requirements 15.9
    test('does not flag a file exactly at the 1 MB threshold', () {
      final result = detectOversizedAsset(fileSizeBytes: oversizedAssetFileSizeThresholdBytes);

      expect(result.isOversized, isFalse);
      expect(result.exceedsFileSize, isFalse);
    });

    // Validates: Requirements 15.9
    test('flags pixel dimensions more than 2x the maximum logical display size', () {
      final result = detectOversizedAsset(
        fileSizeBytes: 1024,
        actualWidthPx: 200,
        actualHeightPx: 200,
        maxLogicalDisplayWidth: 64,
        maxLogicalDisplayHeight: 64,
      );

      expect(result.isOversized, isTrue);
      expect(result.exceedsDimensions, isTrue);
      expect(result.exceedsFileSize, isFalse);
      expect(result.dimensionRuleApplicable, isTrue);
    });

    // Validates: Requirements 15.9
    test('does not flag pixel dimensions exactly at 2x the maximum logical display size', () {
      final result = detectOversizedAsset(
        fileSizeBytes: 1024,
        actualWidthPx: 128,
        actualHeightPx: 128,
        maxLogicalDisplayWidth: 64,
        maxLogicalDisplayHeight: 64,
      );

      expect(result.isOversized, isFalse);
      expect(result.exceedsDimensions, isFalse);
    });

    // Validates: Requirements 15.9
    test('flags when only the height axis exceeds 2x, width axis within bounds', () {
      final result = detectOversizedAsset(
        fileSizeBytes: 1024,
        actualWidthPx: 64,
        actualHeightPx: 300,
        maxLogicalDisplayWidth: 64,
        maxLogicalDisplayHeight: 64,
      );

      expect(result.isOversized, isTrue);
      expect(result.exceedsDimensions, isTrue);
    });

    // Validates: Requirements 15.9
    test('never fabricates a display size: unknown display size never trips the dimension rule', () {
      final result = detectOversizedAsset(
        fileSizeBytes: 1024,
        actualWidthPx: 4000,
        actualHeightPx: 4000,
        // maxLogicalDisplayWidth/Height intentionally omitted — unknown.
      );

      expect(result.isOversized, isFalse);
      expect(result.exceedsDimensions, isFalse);
      expect(result.dimensionRuleApplicable, isFalse);
    });

    // Validates: Requirements 15.9
    test('evaluates the width axis alone when only the width display size is known', () {
      final result = detectOversizedAsset(
        fileSizeBytes: 1024,
        actualWidthPx: 500,
        actualHeightPx: 500,
        maxLogicalDisplayWidth: 64,
        // maxLogicalDisplayHeight intentionally omitted — unknown.
      );

      expect(result.dimensionRuleApplicable, isTrue);
      expect(result.exceedsDimensions, isTrue);
    });

    // Validates: Requirements 15.9
    test('flags when both the file size and dimension halves of the rule are violated', () {
      final result = detectOversizedAsset(
        fileSizeBytes: oversizedAssetFileSizeThresholdBytes + 1,
        actualWidthPx: 500,
        actualHeightPx: 500,
        maxLogicalDisplayWidth: 64,
        maxLogicalDisplayHeight: 64,
      );

      expect(result.isOversized, isTrue);
      expect(result.exceedsFileSize, isTrue);
      expect(result.exceedsDimensions, isTrue);
    });
  });
}
