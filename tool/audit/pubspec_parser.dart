/// Parsing for `pubspec.yaml` and `pubspec.lock`.
///
/// These functions take file *contents* (strings) rather than paths, so the
/// filesystem I/O lives only in `dependency_scan.dart`'s `main()` and the
/// parsing logic here stays unit-testable with inline YAML fixtures.
library;

import 'package:yaml/yaml.dart';

/// One dependency declared under `pubspec.yaml`'s `dependencies:` or
/// `dev_dependencies:` section.
class DeclaredDependency {
  final String packageName;

  /// Human-readable version constraint, e.g. `"^3.4.1"`, `"5.0.1"`, or
  /// `"sdk: flutter"` for SDK-sourced dependencies.
  final String versionConstraint;
  final bool isDev;

  const DeclaredDependency({
    required this.packageName,
    required this.versionConstraint,
    required this.isDev,
  });
}

/// Parses the `dependencies:` and `dev_dependencies:` sections of a
/// `pubspec.yaml` file's contents.
List<DeclaredDependency> parsePubspecYaml(String contents) {
  final doc = loadYaml(contents);
  if (doc is! YamlMap) return const [];

  final result = <DeclaredDependency>[];
  for (final section in const ['dependencies', 'dev_dependencies']) {
    final node = doc[section];
    if (node is! YamlMap) continue;
    for (final entry in node.entries) {
      result.add(DeclaredDependency(
        packageName: entry.key.toString(),
        versionConstraint: _describeConstraint(entry.value),
        isDev: section == 'dev_dependencies',
      ));
    }
  }
  return result;
}

String _describeConstraint(dynamic value) {
  if (value == null) return 'any';
  if (value is YamlMap) {
    // e.g. `flutter: {sdk: flutter}`, or a git/path dependency map.
    return value.entries.map((e) => '${e.key}: ${e.value}').join(', ');
  }
  return value.toString();
}

/// Parses `pubspec.lock`'s `packages:` section into a map of package name
/// to resolved version.
Map<String, String> parsePubspecLockVersions(String contents) {
  final doc = loadYaml(contents);
  if (doc is! YamlMap) return const {};

  final packages = doc['packages'];
  if (packages is! YamlMap) return const {};

  final result = <String, String>{};
  for (final entry in packages.entries) {
    final pkg = entry.value;
    if (pkg is YamlMap && pkg['version'] != null) {
      result[entry.key.toString()] = pkg['version'].toString();
    }
  }
  return result;
}
