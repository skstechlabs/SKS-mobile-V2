/// `tool/audit/a11y_scan.dart`
///
/// Heuristic static scan backing the Phase 1 Accessibility_Report
/// (Requirement 13.1): finds `IconButton`/`GestureDetector` usages under
/// `lib/**/*.dart` that have no `semanticLabel` (or, for `IconButton`, no
/// `tooltip` either — see the note on `scanAccessibility` below) and are not
/// wrapped in a `Semantics(...)` widget, and writes one row per finding —
/// with a `file:line` location — to
/// `docs/modernization/phase-1-audit/accessibility-report.md`.
///
/// See design.md > "Audit tooling (Phase 1)": this script only *surfaces
/// candidates* for manual Approver review (applied later, in Phase 5 task
/// 31.1) — it does not modify, auto-fix, or otherwise touch any file under
/// `lib/`.
///
/// Run via: `dart run tool/audit/a11y_scan.dart`
library;

import 'dart:io';

// Imported directly (rather than via models/models.dart) because the
// barrel currently re-exports a `DependencyOutcome` enum from both
// dependency_decision.dart and enums.dart, which fails to compile — a
// pre-existing issue in that shared barrel, unrelated to this scan and left
// for the task that owns it.
import 'models/audit_finding.dart';
import 'models/enums.dart' show FindingCategory;

/// One heuristic accessibility hit found within a single file's source text.
///
/// [line] is 1-indexed, matching the line numbers editors/`flutter analyze`
/// report, so a finding's `location` reads naturally as `path/to/file.dart:42`.
class AccessibilityHit {
  final int line;
  final String widgetType; // 'IconButton' | 'GestureDetector'
  final String description;

  const AccessibilityHit({
    required this.line,
    required this.widgetType,
    required this.description,
  });
}

final RegExp _iconButtonPattern = RegExp(r'\bIconButton(?:\.\w+)?\s*\(');
final RegExp _gestureDetectorPattern = RegExp(r'\bGestureDetector\s*\(');
final RegExp _semanticsPattern = RegExp(r'\bSemantics\s*\(');
final RegExp _semanticLabelPattern = RegExp(r'\bsemanticLabel\s*:');
final RegExp _tooltipPattern = RegExp(r'\btooltip\s*:');

/// Scans one file's Dart source [content] for `IconButton`/`GestureDetector`
/// usages lacking a `semanticLabel` and not wrapped in `Semantics(...)`.
///
/// This is a regex + parenthesis-balance heuristic, not a full AST parse:
/// - A constructor call's extent is found by matching the `(` immediately
///   after the widget name to its balanced closing `)`.
/// - "Wrapped in `Semantics(...)`" means the call's start offset falls
///   strictly inside some `Semantics(...)` call's balanced span elsewhere in
///   the same file (so a `Semantics` ancestor anywhere up the tree counts,
///   not just a direct parent).
/// - For `IconButton`, a `semanticLabel:` argument anywhere inside its own
///   call block (including on a nested `Icon(...)`) counts as satisfying the
///   check, since `IconButton` itself has no `semanticLabel` parameter but
///   commonly delegates it to its `icon:`.
/// - For `IconButton`, a `tooltip:` argument on the button itself also
///   counts as satisfying the check. Flutter's `IconButton` wraps its child
///   in a `Tooltip`, which in turn wraps it in `Semantics(tooltip: ...)`
///   (see `IconButton.build()`/`ButtonStyleButton` and `Tooltip.build()` in
///   the Flutter SDK). That `Semantics.tooltip` value is exposed to
///   assistive technology — Android maps it to
///   `AccessibilityNodeInfo.setTooltipText` (read by TalkBack) and iOS
///   appends it to the element's `accessibilityLabel` (read by VoiceOver) —
///   so a tooltip-only `IconButton` is not a real accessibility defect, even
///   though it has no `semanticLabel`.
///
/// Because this is a heuristic, unusual formatting (e.g. a `Semantics`
/// wrapper built through a helper function rather than a literal
/// `Semantics(` call, or a `(` inside a string/comment) can cause a miss or
/// an over-flag. Findings are candidates for manual review, not a
/// guaranteed-accurate defect list.
List<AccessibilityHit> scanAccessibility(String content) {
  final semanticsSpans = _balancedSpans(content, _semanticsPattern);
  final hits = <AccessibilityHit>[];

  void checkPattern(
    RegExp pattern,
    String widgetType, {
    required bool semanticLabelSatisfies,
    bool tooltipSatisfies = false,
  }) {
    for (final match in pattern.allMatches(content)) {
      final openParen = match.end - 1;
      final closeParen = _matchingParenEnd(content, openParen);
      if (closeParen == -1) {
        // Unbalanced parentheses (most likely inside a string/comment, or a
        // regex-only false match) — skip rather than risk a bogus location.
        continue;
      }

      final block = content.substring(match.start, closeParen + 1);
      final hasSemanticLabel =
          semanticLabelSatisfies && _semanticLabelPattern.hasMatch(block);
      final hasTooltip = tooltipSatisfies && _tooltipPattern.hasMatch(block);
      final wrappedInSemantics =
          semanticsSpans.any((s) => match.start > s.start && match.start < s.end);

      if (!hasSemanticLabel && !hasTooltip && !wrappedInSemantics) {
        hits.add(AccessibilityHit(
          line: _lineNumber(content, match.start),
          widgetType: widgetType,
          description: '$widgetType has no semanticLabel/tooltip and is not '
              'wrapped in Semantics(...) — screen readers cannot describe '
              'its action.',
        ));
      }
    }
  }

  checkPattern(_iconButtonPattern, 'IconButton',
      semanticLabelSatisfies: true, tooltipSatisfies: true);
  checkPattern(_gestureDetectorPattern, 'GestureDetector',
      semanticLabelSatisfies: false);

  hits.sort((a, b) => a.line.compareTo(b.line));
  return hits;
}

class _Span {
  final int start;
  final int end;
  const _Span(this.start, this.end);
}

List<_Span> _balancedSpans(String content, RegExp startPattern) {
  final spans = <_Span>[];
  for (final match in startPattern.allMatches(content)) {
    final openParen = match.end - 1;
    final closeParen = _matchingParenEnd(content, openParen);
    if (closeParen != -1) {
      spans.add(_Span(match.start, closeParen));
    }
  }
  return spans;
}

/// Returns the index of the `)` that matches the `(` at [openParenIndex] by
/// simple depth counting, or -1 if the parentheses never balance out within
/// [content] (treated as "give up on this match" by callers).
int _matchingParenEnd(String content, int openParenIndex) {
  var depth = 0;
  for (var i = openParenIndex; i < content.length; i++) {
    final char = content[i];
    if (char == '(') {
      depth++;
    } else if (char == ')') {
      depth--;
      if (depth == 0) return i;
    }
  }
  return -1;
}

int _lineNumber(String content, int offset) {
  var line = 1;
  for (var i = 0; i < offset && i < content.length; i++) {
    if (content[i] == '\n') line++;
  }
  return line;
}

/// Renders the accumulated [findings] as the Phase 1 Accessibility_Report.
String renderAccessibilityReport(List<AuditFinding> findings) {
  final buffer = StringBuffer()
    ..writeln('# Accessibility Report')
    ..writeln()
    ..writeln(
        'Heuristic static-scan output for Requirement 13.1. Every row below '
        'is a *candidate* for manual Approver review (applied later in '
        'Phase 5, task 31.1) — not an automatically-verified defect. The '
        'scan looks for `IconButton`/`GestureDetector` usages under '
        '`lib/**/*.dart` that have no `semanticLabel` and are not wrapped in '
        'a `Semantics(...)` widget.')
    ..writeln()
    ..writeln(
        '**Note on `IconButton.tooltip`:** an `IconButton` with a '
        '`tooltip:` argument is treated as satisfying this check and is '
        '*not* flagged below. Flutter wraps `IconButton`\'s child in a '
        '`Tooltip`, which exposes the tooltip text to assistive technology '
        'via `Semantics(tooltip: ...)` — Android maps this to '
        '`AccessibilityNodeInfo.setTooltipText` (read by TalkBack) and iOS '
        'appends it to the element\'s `accessibilityLabel` (read by '
        'VoiceOver), per the Flutter SDK\'s own '
        '`IconButton`/`Tooltip`/`SemanticsProperties.tooltip` source. This '
        'was confirmed by reading the Flutter SDK during this checkpoint\'s '
        'review (Phase 5, task 34) and resolves an ambiguity raised during '
        'that review: the scanner used to flag `tooltip`-only icon buttons '
        'as missing a semantic label, which overstated the real '
        'outstanding-defect count. A `GestureDetector` has no equivalent '
        '`tooltip` property, so this exception does not apply to it.')
    ..writeln()
    ..writeln('Generated by `dart run tool/audit/a11y_scan.dart`. This '
        'script does not modify any source file.')
    ..writeln();

  if (findings.isEmpty) {
    buffer.writeln('No findings.');
    return buffer.toString();
  }

  buffer
    ..writeln('| ID | Location | Description | Status |')
    ..writeln('|----|----------|-------------|--------|');
  for (final finding in findings) {
    buffer.writeln('| ${finding.id} | `${finding.location}` | '
        '${finding.description} | ${finding.status.name} |');
  }
  buffer
    ..writeln()
    ..writeln('${findings.length} finding(s) total.');
  return buffer.toString();
}

Future<void> main(List<String> args) async {
  final repoRoot = _findRepoRoot();
  final libDir = Directory('$repoRoot/lib');
  if (!libDir.existsSync()) {
    stderr.writeln(
        'a11y_scan: no lib/ directory found at $repoRoot — nothing to scan.');
    exitCode = 1;
    return;
  }

  final dartFiles = libDir
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));

  final findings = <AuditFinding>[];
  var counter = 1;
  for (final file in dartFiles) {
    final content = await file.readAsString();
    final relativePath = _relativeToRepoRoot(file.path, repoRoot);
    for (final hit in scanAccessibility(content)) {
      findings.add(AuditFinding(
        id: 'A11Y-${counter.toString().padLeft(3, '0')}',
        category: FindingCategory.accessibility,
        description: hit.description,
        location: '$relativePath:${hit.line}',
      ));
      counter++;
    }
  }

  final reportDir = Directory('$repoRoot/docs/modernization/phase-1-audit');
  reportDir.createSync(recursive: true);
  final reportFile = File('${reportDir.path}/accessibility-report.md');
  reportFile.writeAsStringSync(renderAccessibilityReport(findings));

  stdout.writeln('a11y_scan: scanned ${dartFiles.length} file(s) under '
      'lib/, found ${findings.length} finding(s).');
  stdout.writeln('Report written to ${reportFile.path}');
}

/// Walks upward from this script's own location to find the repo root
/// (identified by the presence of `pubspec.yaml`), so the scan behaves the
/// same regardless of the working directory `dart run` is invoked from.
String _findRepoRoot() {
  var dir = File(Platform.script.toFilePath()).parent;
  while (true) {
    if (File('${dir.path}/pubspec.yaml').existsSync()) {
      return dir.path;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError(
          'a11y_scan: could not locate pubspec.yaml above ${Platform.script}');
    }
    dir = parent;
  }
}

String _relativeToRepoRoot(String filePath, String repoRoot) {
  final normalizedRoot = repoRoot.endsWith(Platform.pathSeparator)
      ? repoRoot
      : '$repoRoot${Platform.pathSeparator}';
  final relative = filePath.startsWith(normalizedRoot)
      ? filePath.substring(normalizedRoot.length)
      : filePath;
  return relative.replaceAll(r'\', '/');
}
