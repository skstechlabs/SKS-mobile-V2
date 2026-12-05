import 'enums.dart';

/// One row of the Phase 1/3 Dependency_Report — the classification outcome
/// for a single Requirement 5 candidate library against the installed
/// dependency set, produced by `dependency_classifier.dart` and populated
/// with version facts by `dependency_scan.dart`.
///
/// See design.md > Data Models, and Requirement 5.
class DependencyDecision {
  final String packageName;
  final DependencyOutcome outcome;

  /// The installed dependency whose documented purpose overlaps this
  /// candidate's. Only set when [outcome] is
  /// [DependencyOutcome.rejectDuplicate] (Requirement 5.3).
  final String? overlapsWith;

  /// Last-published version compatible with the app's declared SDK
  /// constraint, or `"undetermined"` when the registry lookup failed
  /// (Requirement 1.3, 5.4).
  final String? latestVersion;

  /// Minimum Flutter/Dart SDK requirement for [latestVersion], or
  /// `"undetermined"` when it could not be determined (Requirement 5.4).
  final String? minSdkRequirement;

  const DependencyDecision({
    required this.packageName,
    required this.outcome,
    this.overlapsWith,
    this.latestVersion,
    this.minSdkRequirement,
  });

  Map<String, dynamic> toJson() => {
        'packageName': packageName,
        'outcome': outcome.name,
        'overlapsWith': overlapsWith,
        'latestVersion': latestVersion,
        'minSdkRequirement': minSdkRequirement,
      };

  factory DependencyDecision.fromJson(Map<String, dynamic> json) {
    return DependencyDecision(
      packageName: json['packageName'] as String,
      outcome: DependencyOutcome.values.byName(json['outcome'] as String),
      overlapsWith: json['overlapsWith'] as String?,
      latestVersion: json['latestVersion'] as String?,
      minSdkRequirement: json['minSdkRequirement'] as String?,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DependencyDecision &&
          runtimeType == other.runtimeType &&
          packageName == other.packageName &&
          outcome == other.outcome &&
          overlapsWith == other.overlapsWith &&
          latestVersion == other.latestVersion &&
          minSdkRequirement == other.minSdkRequirement;

  @override
  int get hashCode => Object.hash(
        packageName,
        outcome,
        overlapsWith,
        latestVersion,
        minSdkRequirement,
      );

  @override
  String toString() =>
      'DependencyDecision(packageName: $packageName, outcome: $outcome'
      '${overlapsWith != null ? ', overlapsWith: $overlapsWith' : ''}'
      '${latestVersion != null ? ', latestVersion: $latestVersion' : ''}'
      '${minSdkRequirement != null ? ', minSdkRequirement: $minSdkRequirement' : ''})';
}
