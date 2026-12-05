import 'enums.dart';

/// Production-readiness facts for one platform, feeding the Phase 1/6
/// Readiness_Report.
///
/// See design.md > Data Models, and Requirements 16/17.
class ReadinessStatus {
  final ReadinessPlatform platform;
  final bool releaseBuildSucceeded;
  final bool hasUnresolvedPlatformFailure;

  const ReadinessStatus({
    required this.platform,
    required this.releaseBuildSucceeded,
    required this.hasUnresolvedPlatformFailure,
  });

  /// Derived label:
  /// - `notReady` when the Release_Build did not succeed.
  /// - `readyWithOutstandingManualSteps` when it succeeded but an
  ///   unresolved platform-specific failure/manual step remains.
  /// - `readyForSubmission` otherwise.
  ReadinessLabel get label => !releaseBuildSucceeded
      ? ReadinessLabel.notReady
      : hasUnresolvedPlatformFailure
          ? ReadinessLabel.readyWithOutstandingManualSteps
          : ReadinessLabel.readyForSubmission;

  Map<String, dynamic> toJson() => {
        'platform': platform.name,
        'releaseBuildSucceeded': releaseBuildSucceeded,
        'hasUnresolvedPlatformFailure': hasUnresolvedPlatformFailure,
      };

  factory ReadinessStatus.fromJson(Map<String, dynamic> json) {
    return ReadinessStatus(
      platform: ReadinessPlatform.values.byName(json['platform'] as String),
      releaseBuildSucceeded: json['releaseBuildSucceeded'] as bool,
      hasUnresolvedPlatformFailure:
          json['hasUnresolvedPlatformFailure'] as bool,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ReadinessStatus &&
          runtimeType == other.runtimeType &&
          platform == other.platform &&
          releaseBuildSucceeded == other.releaseBuildSucceeded &&
          hasUnresolvedPlatformFailure == other.hasUnresolvedPlatformFailure;

  @override
  int get hashCode => Object.hash(
        platform,
        releaseBuildSucceeded,
        hasUnresolvedPlatformFailure,
      );

  @override
  String toString() =>
      'ReadinessStatus(platform: $platform, '
      'releaseBuildSucceeded: $releaseBuildSucceeded, '
      'hasUnresolvedPlatformFailure: $hasUnresolvedPlatformFailure, '
      'label: $label)';
}
