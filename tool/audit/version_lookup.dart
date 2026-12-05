/// Best-effort pub.dev lookup for a package's latest-compatible version.
///
/// Per Requirement 1.3, an unreachable registry must never remove a
/// dependency from the report — every failure mode here (no network, DNS
/// failure, timeout, non-200 response, unexpected payload shape) falls back
/// to [VersionLookupResult.undetermined] instead of throwing. Callers
/// should never need a try/catch around [lookupLatestVersion].
library;

import 'dart:convert';
import 'dart:io';

/// The result of a (possibly failed) pub.dev version lookup.
class VersionLookupResult {
  /// Last-published version, or `"undetermined"` when it could not be
  /// determined.
  final String latestVersion;

  /// Minimum Flutter/Dart SDK requirement for [latestVersion], or
  /// `"undetermined"` when it could not be determined.
  final String minSdkRequirement;

  const VersionLookupResult({
    required this.latestVersion,
    required this.minSdkRequirement,
  });

  static const undetermined = VersionLookupResult(
    latestVersion: 'undetermined',
    minSdkRequirement: 'undetermined',
  );

  @override
  String toString() =>
      'VersionLookupResult(latest: $latestVersion, minSdk: $minSdkRequirement)';
}

/// Queries `https://pub.dev/api/packages/<packageName>` for the package's
/// latest version and its declared SDK environment constraint.
///
/// [client] may be supplied by tests to avoid a real network call; when
/// omitted, a fresh [HttpClient] is created and closed internally.
Future<VersionLookupResult> lookupLatestVersion(
  String packageName, {
  HttpClient? client,
  Duration timeout = const Duration(seconds: 5),
}) async {
  final httpClient = client ?? HttpClient();
  final ownsClient = client == null;
  try {
    final uri = Uri.https('pub.dev', '/api/packages/$packageName');
    final request = await httpClient.getUrl(uri).timeout(timeout);
    final response = await request.close().timeout(timeout);
    if (response.statusCode != 200) {
      // Drain the response so the connection can be cleaned up.
      await response.drain<void>().catchError((_) {});
      return VersionLookupResult.undetermined;
    }

    final body = await response.transform(utf8.decoder).join().timeout(timeout);
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) {
      return VersionLookupResult.undetermined;
    }

    final latest = decoded['latest'];
    if (latest is! Map<String, dynamic>) {
      return VersionLookupResult.undetermined;
    }

    final version = latest['version'];
    if (version is! String) {
      return VersionLookupResult.undetermined;
    }

    final pubspec = latest['pubspec'];
    String minSdk = 'undetermined';
    if (pubspec is Map<String, dynamic>) {
      final environment = pubspec['environment'];
      if (environment is Map<String, dynamic>) {
        final sdk = environment['sdk'];
        if (sdk is String && sdk.isNotEmpty) minSdk = sdk;
      }
    }

    return VersionLookupResult(latestVersion: version, minSdkRequirement: minSdk);
  } catch (_) {
    // Network failure, timeout, malformed JSON, etc. — fail soft.
    return VersionLookupResult.undetermined;
  } finally {
    if (ownsClient) {
      httpClient.close(force: true);
    }
  }
}
