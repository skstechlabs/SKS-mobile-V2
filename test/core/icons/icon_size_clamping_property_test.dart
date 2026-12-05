// Property-based test for `resolveIconSize()`.
//
// Property 2: Icon size is always within the configured bound.
// **Validates: Requirements 3.5**
//
// NOTE ON PBT LIBRARY: the project's chosen property-based testing library
// is `glados` (see design.md and tasks.md task 16.1), but it is not yet a
// declared dependency — adding it to `pubspec.yaml` is gated on
// Approver/Dependency_Report approval in Phase 3 (task 16). Until that
// approval lands, this test follows the same convention as
// `test/audit/asset_classifier_property_test.dart` (task 2.2),
// `test/tool/audit/dependency_classifier_property_test.dart` (task 4.2),
// and `test/core/icons/icon_resolution_property_test.dart` (task 9.3's
// companion property test): `resolveIconSize()`'s input space — an
// arbitrary nullable `requestedSize` crossed with an arbitrary nullable
// `IconSizeException` (itself carrying an arbitrary size) — is continuous
// and not small enough to enumerate exhaustively, so it is instead checked
// with a seeded, repeatable `dart:math` `Random` loop of 100+ iterations.
//
// Once task 16 adds `glados`, this file can be rewritten to use its
// generators/`Glados` runner instead of the manual loop below.
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:spiritual_app/core/icons/icon_mapping.dart';
import 'package:spiritual_app/core/icons/icon_registry.dart';

/// Independent re-statement of Requirement 3.5's sizing rule, used as the
/// property's oracle. Kept intentionally separate from
/// `resolveIconSize()`'s implementation so the test checks the rule itself
/// rather than just echoing the code under test:
/// - A documented [sizeException], if present, always wins — its size is
///   used exactly as given, ignoring [requestedSize] and the default clamp
///   range entirely.
/// - Otherwise, a null [requestedSize] resolves to [kDefaultIconSize].
/// - Otherwise, [requestedSize] is clamped into `[kMinIconSize,
///   kMaxIconSize]`.
double expectedIconSize(double? requestedSize, IconSizeException? sizeException) {
  if (sizeException != null) {
    return sizeException.size;
  }
  if (requestedSize == null) {
    return kDefaultIconSize;
  }
  return requestedSize.clamp(kMinIconSize, kMaxIconSize);
}

void main() {
  group(
      'Property 2: resolveIconSize() always returns a size within the '
      'configured 20-24lp bound, except for a documented size exception '
      '(Requirement 3.5)', () {
    test(
        'over 200 randomly generated (requestedSize, sizeException) pairs '
        '— covering null, negative, zero, in-range, and far-out-of-range '
        'requested sizes, crossed with no exception / an in-range exception '
        '/ an out-of-range exception — resolveIconSize() always matches the '
        'independent oracle, and is always within [kMinIconSize, '
        'kMaxIconSize] whenever no size exception applies', () {
      // Fixed seed keeps the generated cases reproducible across runs.
      final random = Random(20241107);

      const iterations = 200;

      double? randomRequestedSize() {
        // Roughly a fifth of the time, no size is requested at all.
        if (random.nextInt(5) == 0) {
          return null;
        }
        // Otherwise draw from a range wide enough to comfortably straddle
        // the [kMinIconSize, kMaxIconSize] bound on both sides, including
        // negative and zero values.
        return -50.0 + random.nextDouble() * 150.0;
      }

      IconSizeException? randomSizeException() {
        // Roughly half the time, no exception is documented.
        if (random.nextInt(2) == 0) {
          return null;
        }
        // Otherwise draw an exception size from a range that includes
        // values inside and outside [kMinIconSize, kMaxIconSize].
        final size = -20.0 + random.nextDouble() * 80.0;
        return IconSizeException(size, reason: 'property test');
      }

      for (var i = 0; i < iterations; i++) {
        final requestedSize = randomRequestedSize();
        final sizeException = randomSizeException();

        final failureContext =
            'iter=$i requestedSize=$requestedSize sizeException='
            '${sizeException?.size}';

        final actual = resolveIconSize(requestedSize, sizeException);
        final expected = expectedIconSize(requestedSize, sizeException);

        expect(actual, expected, reason: failureContext);

        // The "configured bound" from the property name: whenever no size
        // exception applies, the resolved size always stays within
        // [kMinIconSize, kMaxIconSize], regardless of how far out of range
        // requestedSize was.
        if (sizeException == null) {
          expect(
            actual,
            inInclusiveRange(kMinIconSize, kMaxIconSize),
            reason: failureContext,
          );
        }
      }
    });
  });
}
