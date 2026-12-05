/// `tool/audit/icon_scan.dart`
///
/// Static scan backing the Phase 1 Icon_Inventory (Requirements 1.1, 2.1,
/// 2.2): walks `lib/**/*.dart` for string literals referencing a PNG/JPEG
/// file under `assets/images/**` (covering both direct
/// `Image.asset('assets/images/icons/...')` calls and literals passed
/// through a custom widget parameter, e.g.
/// `_NavImageItem(iconPath: 'assets/images/icons/home-icon.png')` in
/// `main_scaffold.dart`), cross-references each referenced path against the
/// filesystem, classifies every hit via `AssetClassifier`, and emits
/// `icon-inventory.json` + `.md`.
///
/// See design.md > "Audit tooling (Phase 1)": like `a11y_scan.dart` and
/// `perf_scan.dart`, this script only *surfaces* inventory data for manual
/// Approver review (acted on later, in Phase 2) — it does not modify any
/// file under `lib/` or `assets/`.
///
/// Run via: `dart run tool/audit/icon_scan.dart`
library;

import 'dart:convert';
import 'dart:io';

// `asset_classifier.dart` declares its own `AssetCategory`/`AssetDisposition`
// enums (so it has no dependency on the `models/` barrel), while
// `IconInventoryEntry` (models/icon_inventory_entry.dart) is typed against
// the *separately declared, identically-named* enums in `models/enums.dart`.
// These are two distinct Dart types despite sharing names and members — a
// pre-existing split between tasks 1.1 and 2.1, unrelated to this scan and
// left for the task that owns unifying them. `icon_scan.dart` bridges the
// two by converting via `.name`/`.values.byName(...)` wherever a value
// crosses from one side to the other (see `_toClassifierCategory` and
// `_fromClassifierDisposition` below). Unprefixed `AssetCategory`/
// `AssetDisposition` in this file always refer to the `models/enums.dart`
// versions (the ones `IconInventoryEntry` expects); the classifier's
// versions are only ever referenced through the `classifier` prefix.
import 'asset_classifier.dart' as classifier;
import 'models/enums.dart' show AssetCategory, AssetDisposition;
import 'models/icon_inventory_entry.dart';

/// Matches a quoted string literal that looks like a PNG/JPEG asset path
/// under `assets/images/**`, e.g. `'assets/images/icons/home-icon.png'` or
/// `"assets/images/icons/Guruji_Thratakam-icon.PNG"`.
///
/// Deliberately *not* anchored to `Image.asset(...)` — several call sites
/// (e.g. `main_scaffold.dart`'s `_NavImageItem(iconPath: '...')`) pass the
/// literal to a custom widget parameter that calls `Image.asset` elsewhere,
/// so matching the literal itself (regardless of surrounding call) is what
/// design.md's "`Image.asset('assets/images/icons/...')` and
/// `'assets/images/...png'`/`.jpg` literals" wording actually requires.
///
/// The extension match is case-insensitive (some existing assets use
/// `.PNG`/`.JPG`), but the captured group preserves the literal's original
/// case so the recorded `filePath` matches the real on-disk path exactly.
final RegExp _iconAssetLiteralPattern = RegExp(
  r'''['"](assets/images/[^'"]+\.(?:png|jpg|jpeg))['"]''',
  caseSensitive: false,
);

/// Extracts every PNG/JPEG asset-image path literal referenced in a single
/// Dart source file's [content]. May contain duplicates if the same literal
/// appears more than once in one file; callers that build a referencing-file
/// index should dedupe per file.
///
/// **Validates: Requirements 2.1, 2.2**
List<String> extractIconAssetReferences(String content) {
  return _iconAssetLiteralPattern
      .allMatches(content)
      .map((m) => m.group(1)!)
      .toList();
}

/// Derives the concept an icon represents from its file name, e.g.
/// `home-icon.png` -> `home`, `Guruji_Thratakam-icon.PNG` ->
/// `guruji thratakam`, `our-values.png` -> `our values`.
///
/// This is a filename heuristic only (Requirement 2.2's "concept it
/// represents"); it does not inspect the icon's rendered pixels.
String deriveConcept(String filePath) {
  final fileName = filePath.split('/').last;
  final dotIndex = fileName.lastIndexOf('.');
  final baseName = dotIndex > 0 ? fileName.substring(0, dotIndex) : fileName;
  final withoutIconSuffix =
      baseName.replaceFirst(RegExp(r'[-_]icon$', caseSensitive: false), '');
  final spaced = withoutIconSuffix.replaceAll(RegExp(r'[-_]+'), ' ').trim();
  return spaced.toLowerCase();
}

/// Derives a conservative [AssetCategory] guess from an icon's path/file
/// name: a file under an `icons/` directory is treated as a functional UI
/// icon; every other asset is left as [AssetCategory.unknown] so it is
/// routed to Approver classification (Requirement 2.7) rather than guessed
/// as `logo`/`photo`/`illustration`/`decorative` without a reliable signal
/// (there is no dependable filename heuristic for those categories).
AssetCategory deriveCategory(String filePath) {
  final normalized = filePath.replaceAll('\\', '/').toLowerCase();
  final isUnderIconsDir =
      normalized.contains('/icons/') || normalized.startsWith('icons/');
  return isUnderIconsDir ? AssetCategory.uiIcon : AssetCategory.unknown;
}

/// Phase 1's inventory stage has no data yet on whether a vector equivalent
/// exists for a given icon in any `Vector_Icon_Library` — that determination
/// is Requirement 2.4/2.5's job, performed in Phase 2 when building the
/// Icon_Mapping_Report (task 11), which evaluates each candidate icon
/// against `lucide_icons_flutter`/`phosphor_flutter`/`font_awesome_flutter`/
/// Material Symbols. `AssetClassifier.classify()` requires this fact as an
/// input, so the Phase 1 scan passes a conservative placeholder of `false`
/// ("not yet known to have an equivalent") for every entry rather than
/// guessing. Concretely, this means every `uiIcon`-category entry in
/// `icon-inventory.json`/`.md` is classified `flagNoEquivalent` at this
/// stage; Phase 2 re-evaluates each one with the real fact once the vector
/// libraries have actually been checked, and may reclassify it `mappable`.
const bool _hasVectorEquivalentPlaceholder = false;

/// Builds one [IconInventoryEntry] per unique referenced asset path.
///
/// [referencesByPath] maps each referenced asset path to the set of
/// (relative) Dart source files that reference it — the cross-referencing
/// step of Requirement 2.2 ("every screen or widget referencing it").
/// [pathExists] resolves Requirement 2.2/2.8's on-disk check (cross-
/// referencing the path against `assets/images/**`); it is injected so this
/// function stays pure/unit-testable without touching the filesystem.
///
/// **Validates: Requirements 1.1, 2.1, 2.2**
List<IconInventoryEntry> buildIconInventory({
  required Map<String, Set<String>> referencesByPath,
  required bool Function(String filePath) pathExists,
}) {
  final assetClassifier = classifier.AssetClassifier();
  final entries = <IconInventoryEntry>[];

  final paths = referencesByPath.keys.toList()..sort();
  for (final path in paths) {
    final referencingFiles = referencesByPath[path]!.toList()..sort();
    final concept = deriveConcept(path);
    final category = deriveCategory(path);
    final pathResolves = pathExists(path);

    final disposition = _fromClassifierDisposition(
      assetClassifier.classify(
        pathExists: pathResolves,
        category: _toClassifierCategory(category),
        hasVectorEquivalent: _hasVectorEquivalentPlaceholder,
      ),
    );

    entries.add(IconInventoryEntry(
      filePath: path,
      referencingFiles: referencingFiles,
      concept: concept,
      category: category,
      disposition: disposition,
      pathResolves: pathResolves,
    ));
  }

  return entries;
}

classifier.AssetCategory _toClassifierCategory(AssetCategory category) =>
    classifier.AssetCategory.values.byName(category.name);

AssetDisposition _fromClassifierDisposition(
        classifier.AssetDisposition disposition) =>
    AssetDisposition.values.byName(disposition.name);

/// Renders the accumulated [entries] as the Phase 1 Icon_Inventory markdown
/// summary, following the same table-rendering convention as
/// `a11y_scan.dart`/`perf_scan.dart`.
String renderIconInventoryReport(List<IconInventoryEntry> entries) {
  final buffer = StringBuffer()
    ..writeln('# Icon Inventory')
    ..writeln()
    ..writeln(
        'Static-scan output for Requirements 1.1, 2.1, 2.2. Every row below '
        'is one PNG/JPEG asset-image path literal found under '
        '`lib/**/*.dart`, cross-referenced against `assets/images/**`. The '
        '`disposition` column reflects `AssetClassifier.classify()` with a '
        'placeholder "no vector equivalent known yet" fact for every entry '
        '(Phase 2\'s Icon_Mapping_Report determines the real fact and may '
        'reclassify a `flagNoEquivalent` row as `mappable`); it is a '
        '*candidate* classification for manual Approver review, not a '
        'final decision.')
    ..writeln()
    ..writeln('Generated by `dart run tool/audit/icon_scan.dart`. This '
        'script does not modify any source file or asset.')
    ..writeln();

  if (entries.isEmpty) {
    buffer.writeln('No findings.');
    return buffer.toString();
  }

  buffer
    ..writeln(
        '| File Path | Concept | Category | Disposition | Path Resolves | Referencing Files |')
    ..writeln(
        '|-----------|---------|----------|-------------|---------------|--------------------|');
  for (final entry in entries) {
    buffer.writeln('| `${entry.filePath}` | ${entry.concept} | '
        '${entry.category.name} | ${entry.disposition.name} | '
        '${entry.pathResolves} | ${entry.referencingFiles.map((f) => '`$f`').join('<br>')} |');
  }
  buffer
    ..writeln()
    ..writeln('${entries.length} icon asset(s) found.');
  return buffer.toString();
}

Future<void> main(List<String> args) async {
  final repoRoot = _findRepoRoot();
  final libDir = Directory('$repoRoot/lib');
  if (!libDir.existsSync()) {
    stderr.writeln(
        'icon_scan: no lib/ directory found at $repoRoot — nothing to scan.');
    exitCode = 1;
    return;
  }

  final dartFiles = libDir
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));

  final referencesByPath = <String, Set<String>>{};
  for (final file in dartFiles) {
    final content = await file.readAsString();
    final relativePath = _relativeToRepoRoot(file.path, repoRoot);
    for (final assetPath in extractIconAssetReferences(content).toSet()) {
      referencesByPath.putIfAbsent(assetPath, () => <String>{}).add(relativePath);
    }
  }

  final entries = buildIconInventory(
    referencesByPath: referencesByPath,
    pathExists: (path) => File('$repoRoot/$path').existsSync(),
  );

  final reportDir = Directory('$repoRoot/docs/modernization/phase-1-audit');
  reportDir.createSync(recursive: true);

  final jsonFile = File('${reportDir.path}/icon-inventory.json');
  jsonFile.writeAsStringSync(
    const JsonEncoder.withIndent('  ')
        .convert(entries.map((e) => e.toJson()).toList()),
  );

  final mdFile = File('${reportDir.path}/icon-inventory.md');
  mdFile.writeAsStringSync(renderIconInventoryReport(entries));

  stdout.writeln('icon_scan: scanned ${dartFiles.length} file(s) under '
      'lib/, found ${entries.length} unique icon asset reference(s).');
  stdout.writeln('Reports written to ${jsonFile.path} and ${mdFile.path}');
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
          'icon_scan: could not locate pubspec.yaml above ${Platform.script}');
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
