// Unit tests for `tool/audit/version_lookup.dart`'s graceful-fallback
// behavior (Requirement 1.3): a registry lookup that fails for any reason
// must resolve to "undetermined" rather than throwing.
import 'package:flutter_test/flutter_test.dart';

import '../../../tool/audit/version_lookup.dart';

void main() {
  group('lookupLatestVersion', () {
    test('falls back to undetermined for a package that does not exist '
        '(non-200 response)', () async {
      final result = await lookupLatestVersion(
        'this-package-definitely-does-not-exist-xyz-123',
      );

      expect(result.latestVersion, 'undetermined');
      expect(result.minSdkRequirement, 'undetermined');
    });

    test('falls back to undetermined without throwing when the lookup '
        'cannot complete within the timeout', () async {
      // A zero-duration timeout forces the request to time out even when
      // the registry is reachable, simulating "unavailable package-registry
      // access" per Requirement 1.3.
      final result = await lookupLatestVersion(
        'google_fonts',
        timeout: Duration.zero,
      );

      expect(result.latestVersion, 'undetermined');
      expect(result.minSdkRequirement, 'undetermined');
    });
  });
}
