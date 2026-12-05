// Unit tests for the pure Requirement 4.7/4.8 rule logic in
// `tool/audit/unused_assets_scan.dart`.
//
// The property-based test for Property 9 ("Unused-icon detection matches
// the true reference graph") is implemented separately under task 14.2;
// these cover concrete examples and edge cases.
import 'package:flutter_test/flutter_test.dart';

import '../../../tool/audit/unused_assets_scan.dart';

void main() {
  group('findUnusedAssets', () {
    // Validates: Requirements 4.7
    test('an asset referenced only in Dart source is not unused', () {
      final result = findUnusedAssets(
        assetFiles: {'assets/images/icons/home-icon.png'},
        dartSourceReferences: {'assets/images/icons/home-icon.png'},
        testReferences: {},
        buildConfigReferences: {},
        platformConfigReferences: {},
      );

      expect(result, isEmpty);
    });

    // Validates: Requirements 4.8
    test('an asset referenced only in a test file is not unused', () {
      final result = findUnusedAssets(
        assetFiles: {'assets/images/icons/home-icon.png'},
        dartSourceReferences: {},
        testReferences: {'assets/images/icons/home-icon.png'},
        buildConfigReferences: {},
        platformConfigReferences: {},
      );

      expect(result, isEmpty);
    });

    // Validates: Requirements 4.8
    test('an asset referenced only in a build/platform config is not unused', () {
      final resultViaBuildConfig = findUnusedAssets(
        assetFiles: {'assets/images/icons/home-icon.png'},
        dartSourceReferences: {},
        testReferences: {},
        buildConfigReferences: {'assets/images/icons/home-icon.png'},
        platformConfigReferences: {},
      );
      final resultViaPlatformConfig = findUnusedAssets(
        assetFiles: {'assets/images/icons/home-icon.png'},
        dartSourceReferences: {},
        testReferences: {},
        buildConfigReferences: {},
        platformConfigReferences: {'assets/images/icons/home-icon.png'},
      );

      expect(resultViaBuildConfig, isEmpty);
      expect(resultViaPlatformConfig, isEmpty);
    });

    // Validates: Requirements 4.7
    test('an asset in none of the four reference sets is unused', () {
      final result = findUnusedAssets(
        assetFiles: {'assets/images/icons/home-icon.png'},
        dartSourceReferences: {},
        testReferences: {},
        buildConfigReferences: {},
        platformConfigReferences: {},
      );

      expect(result, {'assets/images/icons/home-icon.png'});
    });

    // Validates: Requirements 4.7, 4.8
    test('only returns assets absent from the union of all four sets', () {
      final result = findUnusedAssets(
        assetFiles: {
          'assets/images/icons/home-icon.png',
          'assets/images/icons/our-values.png',
          'assets/images/icons/our-vision.png',
        },
        dartSourceReferences: {'assets/images/icons/home-icon.png'},
        testReferences: {'assets/images/icons/our-values.png'},
        buildConfigReferences: {},
        platformConfigReferences: {},
      );

      expect(result, {'assets/images/icons/our-vision.png'});
    });
  });
}
