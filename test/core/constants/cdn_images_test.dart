// Covers FEAT-005 step 6: CdnImages.syncableImageUrls must be non-empty and
// must not contain any of the 5 known-placeholder URL constants.
import 'package:flutter_test/flutter_test.dart';
import 'package:spiritual_app/core/constants/cdn_images.dart';

void main() {
  group('CdnImages.syncableImageUrls', () {
    test('is non-empty', () {
      expect(CdnImages.syncableImageUrls, isNotEmpty);
    });

    test('does not contain any of the 5 placeholder URL constants', () {
      final placeholders = <String>{
        CdnImages.blissCenter,
        CdnImages.guruPoornima2025,
        CdnImages.mahaSivaratri2025,
        CdnImages.sks8thAnniversary,
        CdnImages.vastraDaanam,
      };

      for (final placeholder in placeholders) {
        expect(
          CdnImages.syncableImageUrls.contains(placeholder),
          isFalse,
          reason: 'syncableImageUrls must exclude placeholder $placeholder',
        );
      }
    });

    test('contains no duplicate URLs (aliases are not double-listed)', () {
      expect(
        CdnImages.syncableImageUrls.toSet().length,
        CdnImages.syncableImageUrls.length,
      );
    });
  });
}
