// ignore_for_file: avoid_print
/// `tool/audit/unused_assets_scan.dart`
///
/// Phase 2 unused-icon detection (Requirements 4.7, 4.8) and Property 9:
/// "Unused-icon detection matches the true reference graph".
///
/// [findUnusedAssets] is pure — it performs no I/O. It only compares five
/// sets of plain facts a caller has already gathered (the on-disk asset
/// files, and four independent reference sets) and returns exactly the
/// asset files absent from the union of all four reference sets. Keeping it
/// pure keeps it unit/property testable without touching the filesystem,
/// following the same pure-logic/thin-I/O split as `asset_classifier.dart`,
/// `dependency_classifier.dart`, and `oversized_asset_detector.dart`.
///
/// The thin I/O layer below gathers the five sets this script's `main()`
/// needs:
///   - `assetFiles`: every PNG/JPEG file found by walking
///     `assets/images/**` (matches the scope of the Phase 1 Icon_Inventory —
///     see design.md's note that the inventory is scoped to PNG/JPEG files).
///   - `dartSourceReferences`: every PNG/JPEG asset-image path literal found
///     by walking `lib/**/*.dart`, reusing `icon_scan.dart`'s
///     `extractIconAssetReferences` (Requirements 2.1, 2.2) so both scripts
///     agree on what counts as a "reference".
///   - `testReferences`: the same literal-matching approach, scoped to
///     `test/**/*.dart` instead of `lib/`.
///   - `buildConfigReferences`: a literal filename match for each asset's
///     basename across every text file under `android/**` (Requirement
///     4.8's "build script").
///   - `platformConfigReferences`: the same literal filename match across
///     every text file under `ios/**` and `pubspec.yaml` (Requirement
///     4.8's "platform-specific configuration").
///
/// This script only *reads* files — it does not delete, move, or modify any
/// asset or source file. Deletion is a later, Approver-gated step
/// (Requirement 4.9 / task 15), not performed here or by `main()` below.
///
/// Run via: `dart run tool/audit/unused_assets_scan.dart`
library;

import 'dart:io';

import 'icon_scan.dart' show extractIconAssetReferences;

/// Returns exactly the entries of [assetFiles] that are absent from the
/// union of [dartSourceReferences], [testReferences],
/// [buildConfigReferences], and [platformConfigReferences].
///
/// A file referenced by *any* of the four reference sets is never returned
/// — this is what lets Requirement 4.8 exclude a file still referenced by a
/// test, build script, or platform configuration from the unused-asset
/// finding, even though it is no longer referenced by Dart source.
///
/// **Validates: Requirements 4.7, 4.8**
Set<String> findUnusedAssets({
  required Set<String> assetFiles,
  required Set<String> dartSourceReferences,
  required Set<String> testReferences,
  required Set<String> buildConfigReferences,
  required Set<String> platformConfigReferences,
}) =>
    assetFiles.difference({
      ...dartSourceReferences,
      ...testReferences,
      ...buildConfigReferences,
      ...platformConfigReferences,
    });

/// Walks [assetsImagesDir] (expected to be `<repoRoot>/assets/images`) for
/// every PNG/JPEG file, returning each one as a path relative to
/// [repoRoot] (forward-slash separated, matching the format
/// `extractIconAssetReferences` produces from source literals, e.g.
/// `assets/images/icons/home-icon.png`).
Set<String> scanAssetFiles(Directory assetsImagesDir, String repoRoot) {
  if (!assetsImagesDir.existsSync()) {
    return <String>{};
  }
  final imageExtensionPattern = RegExp(r'\.(png|jpg|jpeg)$', caseSensitive: false);
  return assetsImagesDir
      .listSync(recursive: true, followLinks: false)
      .whereType<File>()
      .where((f) => imageExtensionPattern.hasMatch(f.path))
      .map((f) => _relativeToRepoRoot(f.path, repoRoot))
      .toSet();
}

/// Walks [dir] for `*.dart` files and extracts every PNG/JPEG asset-image
/// path literal referenced in them, using the same literal-matching
/// approach as `icon_scan.dart`'s Phase 1 inventory scan.
Set<String> scanDartLiteralAssetReferences(Directory dir) {
  if (!dir.existsSync()) {
    return <String>{};
  }
  final references = <String>{};
  for (final file in dir
      .listSync(recursive: true, followLinks: false)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))) {
    final content = file.readAsStringSync();
    references.addAll(extractIconAssetReferences(content));
  }
  return references;
}

/// Walks [dir] for text files and, for each asset in [basenameToAssetPath]
/// (a map of file basename, e.g. `home-icon.png`, to its full
/// repo-root-relative asset path), records the asset's path if its
/// basename appears anywhere in that file's contents.
///
/// Non-text (binary) files are skipped: a read failure is treated as "not a
/// text config file" rather than an error, since `android/**` and `ios/**`
/// also contain binary resources (keystores, compiled assets, etc.) that
/// are never a valid reference target for this scan.
Set<String> scanLiteralFilenameReferences({
  required Directory dir,
  required Map<String, String> basenameToAssetPath,
}) {
  final found = <String>{};
  if (!dir.existsSync() || basenameToAssetPath.isEmpty) {
    return found;
  }
  for (final entity in dir.listSync(recursive: true, followLinks: false)) {
    if (entity is! File) {
      continue;
    }
    final normalizedPath = entity.path.replaceAll('\\', '/');
    if (normalizedPath.contains('/build/') || normalizedPath.contains('/.git/')) {
      // Build output / VCS internals are never a source-of-truth config
      // reference — skip to keep this scan limited to authored config.
      continue;
    }
    String content;
    try {
      content = entity.readAsStringSync();
    } catch (_) {
      continue;
    }
    for (final entry in basenameToAssetPath.entries) {
      if (content.contains(entry.key)) {
        found.add(entry.value);
      }
    }
  }
  return found;
}

/// Same matching rule as [scanLiteralFilenameReferences], applied to a
/// single file (used for `pubspec.yaml`) instead of walking a directory.
Set<String> scanFileForLiteralFilenameReferences({
  required File file,
  required Map<String, String> basenameToAssetPath,
}) {
  if (!file.existsSync() || basenameToAssetPath.isEmpty) {
    return <String>{};
  }
  final content = file.readAsStringSync();
  return {
    for (final entry in basenameToAssetPath.entries)
      if (content.contains(entry.key)) entry.value,
  };
}

/// Renders the Phase 2 unused-icons report (Requirements 4.7, 4.8): a
/// markdown table listing every asset [findUnusedAssets] returned, using
/// the same table-rendering convention as `a11y_scan.dart`/
/// `perf_scan.dart`/`icon_scan.dart`'s `renderIconInventoryReport`.
///
/// Every row is, by construction, absent from all four reference sets
/// (`findUnusedAssets`'s set-difference logic never returns an asset found
/// in any of them) — that is Requirement 4.8's exclusion rule already
/// applied *before* this renderer runs, not something the renderer decides
/// per row. The header documents that rule explicitly so the reasoning
/// stays traceable even though no individual row is itself excluded here.
///
/// This function performs no I/O and does not delete, move, or modify any
/// file; deletion requires explicit Approver confirmation per Requirement
/// 4.9 / 19.1 and is performed in a later, separate step (task 15), never
/// by this script.
String renderUnusedIconsReport(Set<String> unusedAssets) {
  final sortedUnused = unusedAssets.toList()..sort();
  final buffer = StringBuffer()
    ..writeln('# Unused Icons Report')
    ..writeln()
    ..writeln(
        'Static-scan output for Requirements 4.7, 4.8 (Property 9: '
        '"Unused-icon detection matches the true reference graph"). Every '
        'row below is a PNG/JPEG file under `assets/images/**` that '
        '`findUnusedAssets()` found absent from the union of all four '
        'reference sets: Dart source (`lib/**/*.dart`), test files '
        '(`test/**/*.dart`), the Android build configuration '
        '(`android/**`), and the iOS/pubspec platform configuration '
        '(`ios/**` and `pubspec.yaml`).')
    ..writeln()
    ..writeln(
        '**Exclusion rule (Requirement 4.8):** a file still referenced by '
        'a test, build script, or platform-specific configuration is '
        'excluded from this report and recorded as still-referenced, '
        'rather than listed as unused — this exclusion happens inside '
        '`findUnusedAssets()`\'s set-difference logic itself (an asset '
        'found in *any* of the four reference sets is never returned), so '
        'every row below is, by definition, a file for which that '
        'exclusion did **not** apply: it was checked against, and found '
        'absent from, all four reference sets.')
    ..writeln()
    ..writeln(
        '**Known limitation:** the build/platform config reference sets '
        'are computed via a literal basename match against file contents '
        '(see `scanLiteralFilenameReferences`/'
        '`scanFileForLiteralFilenameReferences`), not a semantic reference '
        'check. If an asset\'s basename happens to appear in an '
        'Android/iOS config file or `pubspec.yaml` by coincidence (for '
        'example, matching an unrelated identifier or comment) rather than '
        'as a genuine reference, that asset would be *excluded* from this '
        'report even though it is not truly referenced there. Conversely, '
        'this heuristic cannot produce a false *inclusion* in this report '
        '(it only ever removes candidates from the unused set, never adds '
        'one), so every row below remains a safe candidate for Approver '
        'review.')
    ..writeln()
    ..writeln('Generated by `dart run tool/audit/unused_assets_scan.dart`. '
        'This script does not modify, move, or delete any source file or '
        'asset. Per Requirements 4.9 and 19.1, no file listed below may be '
        'deleted without explicit Approver confirmation that no other '
        'reference exists; deletion is performed separately, in a later '
        'Approver-gated step (task 15), never by this script.')
    ..writeln();

  if (sortedUnused.isEmpty) {
    buffer.writeln('No unused icon files found.');
    return buffer.toString();
  }

  buffer
    ..writeln('| File Path | Verification |')
    ..writeln('|-----------|--------------|');
  for (final path in sortedUnused) {
    buffer.writeln('| `$path` | Absent from Dart source, test files, '
        'Android build config, and iOS/pubspec platform config. |');
  }
  buffer
    ..writeln()
    ..writeln('${sortedUnused.length} unused icon file(s) found.');
  return buffer.toString();
}

Future<void> main(List<String> args) async {
  final repoRoot = _findRepoRoot();

  final assetFiles = scanAssetFiles(Directory('$repoRoot/assets/images'), repoRoot);
  final dartSourceReferences = scanDartLiteralAssetReferences(Directory('$repoRoot/lib'));
  final testReferences = scanDartLiteralAssetReferences(Directory('$repoRoot/test'));

  final basenameToAssetPath = <String, String>{
    for (final path in assetFiles) path.split('/').last: path,
  };

  final buildConfigReferences = scanLiteralFilenameReferences(
    dir: Directory('$repoRoot/android'),
    basenameToAssetPath: basenameToAssetPath,
  );

  final platformConfigReferences = {
    ...scanLiteralFilenameReferences(
      dir: Directory('$repoRoot/ios'),
      basenameToAssetPath: basenameToAssetPath,
    ),
    ...scanFileForLiteralFilenameReferences(
      file: File('$repoRoot/pubspec.yaml'),
      basenameToAssetPath: basenameToAssetPath,
    ),
  };

  final unused = findUnusedAssets(
    assetFiles: assetFiles,
    dartSourceReferences: dartSourceReferences,
    testReferences: testReferences,
    buildConfigReferences: buildConfigReferences,
    platformConfigReferences: platformConfigReferences,
  );

  stdout.writeln('unused_assets_scan: ${assetFiles.length} PNG/JPEG asset '
      'file(s) found under assets/images/, ${unused.length} unused.');
  if (unused.isNotEmpty) {
    for (final path in unused.toList()..sort()) {
      stdout.writeln('  $path');
    }
  }

  final reportDir = Directory('$repoRoot/docs/modernization/phase-2-icons');
  reportDir.createSync(recursive: true);

  final mdFile = File('${reportDir.path}/unused-icons-report.md');
  mdFile.writeAsStringSync(renderUnusedIconsReport(unused));

  stdout.writeln('Report written to ${mdFile.path}');
}

/// Walks upward from this script's own location to find the repo root
/// (identified by the presence of `pubspec.yaml`), so the scan behaves the
/// same regardless of the working directory `dart run` is invoked from.
///
/// Duplicated from `icon_scan.dart`'s identical private helper rather than
/// imported, since that helper is not exported.
String _findRepoRoot() {
  var dir = File(Platform.script.toFilePath()).parent;
  while (true) {
    if (File('${dir.path}/pubspec.yaml').existsSync()) {
      return dir.path;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError(
          'unused_assets_scan: could not locate pubspec.yaml above ${Platform.script}');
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
