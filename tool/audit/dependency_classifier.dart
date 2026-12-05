/// Pure classification logic for Requirement 5 / Property 11.
///
/// Nothing in this file touches the filesystem or the network — it only
/// operates on plain Dart values, so it can be exercised directly by unit
/// tests and (separately, task 4.2) property-based tests without any I/O
/// stubbing.
library;

import 'models/dependency_decision.dart';
import 'models/enums.dart' show DependencyOutcome;

/// A minimal fact about an installed dependency needed for classification:
/// its package name and its documented purpose/category (e.g.
/// `"httpImageCaching"`, `"clientSideRouting"`).
///
/// `purpose` is a plain string rather than a closed enum because the real
/// dependency set (see `dependency_catalog.dart`) is open-ended — most
/// installed packages have no purpose that could plausibly overlap one of
/// the 20 Requirement 5 candidates.
class InstalledDependency {
  final String packageName;
  final String purpose;

  const InstalledDependency({
    required this.packageName,
    required this.purpose,
  });
}

/// Returns the installed dependency (other than one literally named
/// [candidateName]) whose [InstalledDependency.purpose] equals
/// [candidatePurpose], or `null` when none does.
InstalledDependency? findOverlap({
  required String candidateName,
  required String candidatePurpose,
  required List<InstalledDependency> installed,
}) {
  for (final dep in installed) {
    if (dep.packageName == candidateName) continue;
    if (dep.purpose == candidatePurpose) return dep;
  }
  return null;
}

/// Classifies one candidate library against the installed dependency set.
///
/// Per Requirement 5.1–5.3 / Property 11, exactly one outcome is returned:
///  - [DependencyOutcome.retainExisting] when a dependency named
///    [candidateName] is already installed;
///  - otherwise [DependencyOutcome.rejectDuplicate] (naming the overlapping
///    dependency) when an installed dependency shares [candidatePurpose];
///  - otherwise [DependencyOutcome.recommendNewAddition].
///
/// This function never throws and never returns more than one outcome —
/// the `if`/`else if`/`else` chain below is intentionally exhaustive and
/// mutually exclusive.
DependencyDecision classify({
  required String candidateName,
  required String candidatePurpose,
  required List<InstalledDependency> installed,
}) {
  final alreadyInstalled = installed.any((d) => d.packageName == candidateName);
  if (alreadyInstalled) {
    return DependencyDecision(
      packageName: candidateName,
      outcome: DependencyOutcome.retainExisting,
    );
  }

  final overlap = findOverlap(
    candidateName: candidateName,
    candidatePurpose: candidatePurpose,
    installed: installed,
  );
  if (overlap != null) {
    return DependencyDecision(
      packageName: candidateName,
      outcome: DependencyOutcome.rejectDuplicate,
      overlapsWith: overlap.packageName,
    );
  }

  return DependencyDecision(
    packageName: candidateName,
    outcome: DependencyOutcome.recommendNewAddition,
  );
}
