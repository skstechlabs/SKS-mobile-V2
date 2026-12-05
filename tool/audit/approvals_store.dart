// `tool/audit/approvals_store.dart`
//
// Read/write utility for `docs/modernization/approvals.json` — the
// append-only backing store for the `PhaseGate` state machine
// (`PhaseGateState.canAdvance()` in `tool/audit/models/phase_gate_state.dart`).
//
// This file owns the *only* I/O for approvals: `loadApprovals` reads the
// current list of `ApprovalRecord`s and `appendApproval` adds one more,
// rewriting the file. `PhaseGateState.canAdvance()` itself stays pure and
// takes the already-loaded `approvals` list as a constructor argument —
// see design.md > "Where artifacts live" and > Components and Interfaces,
// and Requirements 19.5, 19.7, 20.1-20.6.
library;

import 'dart:convert';
import 'dart:io';

import 'models/models.dart';

/// Path to `docs/modernization/approvals.json`, relative to [repoRoot] (the
/// repository root, defaulting to the result of [findRepoRoot]).
File approvalsFile({String? repoRoot}) {
  final root = repoRoot ?? findRepoRoot();
  return File('$root/docs/modernization/approvals.json');
}

/// Loads every [ApprovalRecord] currently recorded in
/// `docs/modernization/approvals.json`, in file order.
///
/// Returns an empty list if the file does not exist yet (it is initialized
/// as `[]` by task 1.1's directory-layout setup).
List<ApprovalRecord> loadApprovals({String? repoRoot}) {
  final file = approvalsFile(repoRoot: repoRoot);
  if (!file.existsSync()) return [];

  final raw = file.readAsStringSync().trim();
  if (raw.isEmpty) return [];

  final decoded = jsonDecode(raw) as List<dynamic>;
  return decoded
      .map((e) => ApprovalRecord.fromJson(e as Map<String, dynamic>))
      .toList();
}

/// Appends [record] to `docs/modernization/approvals.json`, preserving
/// every previously recorded entry (append-only — no entry is ever edited
/// or removed), and returns the full list after the append.
///
/// Creates `docs/modernization/` and the file itself if either is missing.
List<ApprovalRecord> appendApproval(ApprovalRecord record,
    {String? repoRoot}) {
  final file = approvalsFile(repoRoot: repoRoot);
  final existing = loadApprovals(repoRoot: repoRoot);
  final updated = [...existing, record];

  file.parent.createSync(recursive: true);
  const encoder = JsonEncoder.withIndent('  ');
  file.writeAsStringSync(
      '${encoder.convert(updated.map((a) => a.toJson()).toList())}\n');

  return updated;
}

/// Walks upward from this script's own location to find the repo root
/// (identified by the presence of `pubspec.yaml`), so this utility behaves
/// the same regardless of the working directory `dart run` is invoked
/// from. Mirrors the equivalent private helper duplicated across this
/// package's other standalone `tool/audit/*_scan.dart` entry points.
String findRepoRoot() {
  var dir = File(Platform.script.toFilePath()).parent;
  while (true) {
    if (File('${dir.path}/pubspec.yaml').existsSync()) {
      return dir.path;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError(
          'approvals_store: could not locate pubspec.yaml above ${Platform.script}');
    }
    dir = parent;
  }
}
