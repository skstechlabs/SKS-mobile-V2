/// Shared enums used by the Phase 1-7 audit/report models under
/// `tool/audit/models/`. Kept separate from the model classes so each model
/// file only needs to import the small set of enums it actually uses.
///
/// These are plain Dart enums (no external package) — serialization uses the
/// built-in `.name` getter and `.values.byName(...)`, consistent with the
/// "no code-gen dependency added" constraint from the design document's
/// Data Models section.
library;

/// Category of an asset discovered by the icon/audit scan.
///
/// `unknown` is a legitimate, expected value (Requirement 2.7) — it is not
/// an error state, it just means the category still needs Approver input.
enum AssetCategory { logo, photo, illustration, decorative, uiIcon, unknown }

/// The single disposition every `IconInventoryEntry` resolves to.
///
/// Exactly one of these always applies (Property 6) — never zero, never more
/// than one.
enum AssetDisposition {
  protected,
  mappable,
  flagNoEquivalent,
  flagUnknownCategory,
  flagUnresolvedPath,
}

/// Outcome of evaluating a Requirement 5 candidate library against the
/// installed dependency set.
enum DependencyOutcome { retainExisting, rejectDuplicate, recommendNewAddition }

/// Which report an `AuditFinding` belongs to: the Phase 1 Accessibility/
/// Performance reports, or the Phase 2 Compliance_Report (Requirement 18).
enum FindingCategory { accessibility, performance, compliance }

/// Lifecycle status of an `AuditFinding`.
enum FindingStatus { outstanding, resolved }

/// Target platform for a `ReadinessStatus` entry.
///
/// Named `ReadinessPlatform` (rather than `Platform`) to avoid colliding
/// with `dart:io`'s `Platform` class, which the audit scripts under
/// `tool/audit/` may need to import directly.
enum ReadinessPlatform { android, ios }

/// Derived production-readiness label for a platform (see
/// `ReadinessStatus.label`).
enum ReadinessLabel {
  notReady,
  readyWithOutstandingManualSteps,
  readyForSubmission,
}

/// An Approver's decision on a given phase/artifact.
enum ApprovalDecision { approved, changesRequested, rejected }

/// The remediation path chosen for one Phase 6 command/build failure.
///
/// Exactly one of these always applies (Property 33) — never neither.
enum TriageOutcome { fixAndRerun, recordAsKnownIssue }
