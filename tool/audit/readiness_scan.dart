// ignore_for_file: avoid_print
//
// `tool/audit/readiness_scan.dart`
//
// Phase 1 audit tooling backing the Readiness_Report baseline
// (Requirements 16.1-16.3, 17.1-17.2). Standalone, read-only Dart script —
// not shipped in the app bundle. It only *reads* `android/app/build.gradle.kts`,
// `android/app/src/main/AndroidManifest.xml`, `android/local.properties`,
// `pubspec.yaml`, `ios/Runner/Info.plist`, `ios/Flutter/Generated.xcconfig`,
// and (if present) the iOS Xcode project, to record the factual
// configuration fields those requirements ask for. It does NOT produce a
// Release_Build (AAB/archive) — that is Phase 6 (tasks 36/37) — and it does
// NOT modify any Android/iOS project file, signing configuration, or
// credential.
//
// Run via: `dart run tool/audit/readiness_scan.dart`
//
// Output: docs/modernization/phase-1-audit/readiness-report.md
library;

import 'dart:io';

/// A single resolved configuration fact: the literal value, plus how it was
/// obtained (so the report never silently presents a guess as if it were a
/// pinned literal).
class _Fact {
  final String label;
  final String? value;
  final String note;

  const _Fact(this.label, this.value, this.note);

  String get displayValue => value ?? '_undetermined_';
}

Future<void> main(List<String> args) async {
  final repoRoot = _findRepoRoot();

  final androidFacts = _readAndroidFacts(repoRoot);
  final androidPermissions = _readAndroidPermissions(repoRoot);
  final iosFacts = _readIosFacts(repoRoot);
  final iosUsageDescriptions = _readIosUsageDescriptions(repoRoot);

  final report = _renderReport(
    androidFacts: androidFacts,
    androidPermissions: androidPermissions,
    iosFacts: iosFacts,
    iosUsageDescriptions: iosUsageDescriptions,
  );

  final outputDir = Directory('$repoRoot/docs/modernization/phase-1-audit');
  outputDir.createSync(recursive: true);
  final outputFile = File('${outputDir.path}/readiness-report.md');
  outputFile.writeAsStringSync(report);

  stdout.writeln(
      'readiness_scan: recorded ${androidFacts.length} Android fact(s), '
      '${androidPermissions.length} declared permission(s), and '
      '${iosFacts.length} iOS fact(s).');
  stdout.writeln('readiness_scan: report written to ${outputFile.path}');
}

// ---------------------------------------------------------------------------
// Android (Requirement 16.1-16.3)
// ---------------------------------------------------------------------------

List<_Fact> _readAndroidFacts(String repoRoot) {
  final gradleFile = File('$repoRoot/android/app/build.gradle.kts');
  if (!gradleFile.existsSync()) {
    return [
      const _Fact('applicationId', null,
          'android/app/build.gradle.kts not found — cannot read Android config.'),
    ];
  }
  final gradle = gradleFile.readAsStringSync();

  final applicationId =
      RegExp(r'applicationId\s*=\s*"([^"]+)"').firstMatch(gradle)?.group(1);

  final flutterDefaults = _resolveFlutterGradleDefaults(repoRoot);
  final pubspecVersion = _readPubspecVersion(repoRoot);
  final localProps = _readAndroidLocalProperties(repoRoot);

  final versionName = _resolveGradleStringField(
    gradle: gradle,
    literalPattern: RegExp(r'versionName\s*=\s*"([^"]+)"'),
    delegatesPattern: RegExp(r'versionName\s*=\s*flutter\.versionName'),
    delegateValue: localProps['flutter.versionName'] ?? pubspecVersion?.$1,
    delegateSource: localProps.containsKey('flutter.versionName')
        ? 'android/local.properties (flutter.versionName)'
        : 'pubspec.yaml `version:` field',
  );

  final versionCode = _resolveGradleStringField(
    gradle: gradle,
    literalPattern: RegExp(r'versionCode\s*=\s*(\d+)'),
    delegatesPattern: RegExp(r'versionCode\s*=\s*flutter\.versionCode'),
    delegateValue: localProps['flutter.versionCode'] ?? pubspecVersion?.$2,
    delegateSource: localProps.containsKey('flutter.versionCode')
        ? 'android/local.properties (flutter.versionCode)'
        : 'pubspec.yaml `version:` field',
  );

  final targetSdk = _resolveGradleStringField(
    gradle: gradle,
    literalPattern: RegExp(r'targetSdk\s*=\s*(\d+)\b'),
    delegatesPattern: RegExp(r'targetSdk\s*=\s*flutter\.targetSdkVersion'),
    delegateValue: flutterDefaults.targetSdkVersion?.toString(),
    delegateSource:
        'Flutter SDK gradle plugin default (not pinned in build.gradle.kts)',
  );

  final minSdk = _resolveGradleStringField(
    gradle: gradle,
    literalPattern: RegExp(r'minSdk\s*=\s*(\d+)\b'),
    delegatesPattern: RegExp(r'minSdk\s*=\s*flutter\.minSdkVersion'),
    delegateValue: flutterDefaults.minSdkVersion?.toString(),
    delegateSource:
        'Flutter SDK gradle plugin default (not pinned in build.gradle.kts)',
  );

  final targetSdkAssessment = _assessTargetSdk(targetSdk.value);

  return [
    _Fact('Application ID', applicationId,
        applicationId != null
            ? 'Literal `applicationId` in android/app/build.gradle.kts.'
            : 'No literal `applicationId` found in android/app/build.gradle.kts.'),
    _Fact('Version name', versionName.value, versionName.note),
    _Fact('Version code', versionCode.value, versionCode.note),
    _Fact('Target SDK version', targetSdk.value, targetSdk.note),
    _Fact('Target API level vs. Google Play requirement',
        targetSdkAssessment.$1, targetSdkAssessment.$2),
    _Fact('Min SDK version', minSdk.value, minSdk.note),
  ];
}

/// Default `compileSdkVersion`/`targetSdkVersion`/`minSdkVersion` declared by
/// the Flutter Gradle plugin shipped with the Flutter SDK this project is
/// configured against (per `android/local.properties`'s `flutter.sdk`).
///
/// `android/app/build.gradle.kts` delegates `targetSdk`/`minSdk` to
/// `flutter.targetSdkVersion`/`flutter.minSdkVersion` unless it overrides
/// them with a literal integer (as it currently does for `minSdk`), so these
/// defaults are read directly from the referenced Flutter SDK rather than
/// guessed, keeping this script's output a fact rather than an assumption.
class _FlutterGradleDefaults {
  final int? compileSdkVersion;
  final int? targetSdkVersion;
  final int? minSdkVersion;
  final String? flutterSdkPath;

  const _FlutterGradleDefaults({
    this.compileSdkVersion,
    this.targetSdkVersion,
    this.minSdkVersion,
    this.flutterSdkPath,
  });
}

_FlutterGradleDefaults _resolveFlutterGradleDefaults(String repoRoot) {
  final localProps = _readAndroidLocalProperties(repoRoot);
  final flutterSdkPath = localProps['flutter.sdk'];
  if (flutterSdkPath == null) {
    return const _FlutterGradleDefaults();
  }

  // Current (Kotlin-based) Flutter Gradle plugin location.
  final kotlinExtensionFile = File(
      '$flutterSdkPath/packages/flutter_tools/gradle/src/main/kotlin/FlutterExtension.kt');
  if (kotlinExtensionFile.existsSync()) {
    final content = kotlinExtensionFile.readAsStringSync();
    return _FlutterGradleDefaults(
      compileSdkVersion: int.tryParse(
          RegExp(r'compileSdkVersion\s*:\s*Int\s*=\s*(\d+)')
                  .firstMatch(content)
                  ?.group(1) ??
              ''),
      targetSdkVersion: int.tryParse(
          RegExp(r'targetSdkVersion\s*:\s*Int\s*=\s*(\d+)')
                  .firstMatch(content)
                  ?.group(1) ??
              ''),
      minSdkVersion: int.tryParse(
          RegExp(r'minSdkVersion\s*:\s*Int\s*=\s*(\d+)')
                  .firstMatch(content)
                  ?.group(1) ??
              ''),
      flutterSdkPath: flutterSdkPath,
    );
  }

  // Older (Groovy-based) Flutter Gradle plugin location, kept as a fallback
  // for Flutter SDK versions that predate the Kotlin rewrite.
  final groovyFlutterGradle =
      File('$flutterSdkPath/packages/flutter_tools/gradle/flutter.gradle');
  if (groovyFlutterGradle.existsSync()) {
    final content = groovyFlutterGradle.readAsStringSync();
    return _FlutterGradleDefaults(
      compileSdkVersion: int.tryParse(
          RegExp(r'compileSdkVersion\s+(\d+)').firstMatch(content)?.group(1) ??
              ''),
      targetSdkVersion: int.tryParse(
          RegExp(r'targetSdkVersion\s+(\d+)').firstMatch(content)?.group(1) ??
              ''),
      minSdkVersion: int.tryParse(
          RegExp(r'minSdkVersion\s+(\d+)').firstMatch(content)?.group(1) ?? ''),
      flutterSdkPath: flutterSdkPath,
    );
  }

  return _FlutterGradleDefaults(flutterSdkPath: flutterSdkPath);
}

Map<String, String> _readAndroidLocalProperties(String repoRoot) {
  final file = File('$repoRoot/android/local.properties');
  if (!file.existsSync()) return {};
  final result = <String, String>{};
  for (final line in file.readAsLinesSync()) {
    final trimmed = line.trim();
    if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
    final idx = trimmed.indexOf('=');
    if (idx == -1) continue;
    result[trimmed.substring(0, idx).trim()] =
        trimmed.substring(idx + 1).trim();
  }
  return result;
}

/// Parses the `version: X.Y.Z+B` line from `pubspec.yaml` into
/// `(versionName, versionCode)`, e.g. `1.0.0+1` -> `('1.0.0', '1')`.
(String, String)? _readPubspecVersion(String repoRoot) {
  final file = File('$repoRoot/pubspec.yaml');
  if (!file.existsSync()) return null;
  final match = RegExp(r'^version:\s*([0-9A-Za-z.\-]+)\+(\d+)\s*$', multiLine: true)
      .firstMatch(file.readAsStringSync());
  if (match == null) return null;
  return (match.group(1)!, match.group(2)!);
}

class _ResolvedField {
  final String? value;
  final String note;
  const _ResolvedField(this.value, this.note);
}

/// Resolves one `build.gradle.kts` field that is either a literal
/// (`literalPattern`) or delegates to a Flutter-tool-computed property
/// (`delegatesPattern`), recording which case applied and where the
/// delegated value came from.
_ResolvedField _resolveGradleStringField({
  required String gradle,
  required RegExp literalPattern,
  required RegExp delegatesPattern,
  required String? delegateValue,
  required String delegateSource,
}) {
  final literalMatch = literalPattern.firstMatch(gradle);
  if (literalMatch != null) {
    return _ResolvedField(literalMatch.group(1),
        'Literal override in android/app/build.gradle.kts.');
  }
  if (delegatesPattern.hasMatch(gradle)) {
    if (delegateValue != null) {
      return _ResolvedField(delegateValue,
          'Not pinned in android/app/build.gradle.kts; resolved from $delegateSource.');
    }
    return _ResolvedField(null,
        'Not pinned in android/app/build.gradle.kts; delegate source ($delegateSource) could not be read — undetermined.');
  }
  return const _ResolvedField(
      null, 'Field not found in android/app/build.gradle.kts.');
}

/// Returns `(shortVerdict, detailedExplanation)` comparing the resolved
/// target SDK against the Google Play target API level requirement in
/// effect at the time of this audit (Requirement 16.2).
(String, String) _assessTargetSdk(String? targetSdk) {
  final resolved = int.tryParse(targetSdk ?? '');
  if (resolved == null) {
    return (
      '_undetermined_',
      'Target SDK version could not be determined, so it cannot be '
          'compared against the Google Play target API level requirement.'
    );
  }
  // Per Android developer documentation on Google Play's target API level
  // policy (checked at the time of this audit): existing submissions must
  // currently target at least API 35 (Android 15), rising to at least API 36
  // (Android 16) for any submission from 31 August 2026 onward.
  // Source: https://developer.android.com/google/play/requirements/target-sdk
  const currentRequirement = 35;
  const upcomingRequirement = 36;
  const upcomingDeadline = '31 August 2026';

  String verdict;
  if (resolved >= upcomingRequirement) {
    verdict = resolved > upcomingRequirement ? 'Exceeds' : 'Meets';
  } else if (resolved >= currentRequirement) {
    verdict = 'Meets current, below upcoming';
  } else {
    verdict = 'Falls below';
  }

  final detail =
      'Configured target SDK $resolved vs. the Google Play target API level '
      'requirement in effect at the time of this audit: API $currentRequirement '
      '(Android 15) now, rising to API $upcomingRequirement (Android 16) for '
      'submissions from $upcomingDeadline onward. '
      '([source](https://developer.android.com/google/play/requirements/target-sdk))';
  return (verdict, detail);
}

/// One declared `<uses-permission>` entry, paired with the nearest preceding
/// XML comment in `AndroidManifest.xml` (used to group permissions under the
/// feature they were added for, per Requirement 16.3) when one is present.
class _AndroidPermission {
  final String name;
  final String? featureContext;
  const _AndroidPermission(this.name, this.featureContext);
}

List<_AndroidPermission> _readAndroidPermissions(String repoRoot) {
  final file =
      File('$repoRoot/android/app/src/main/AndroidManifest.xml');
  if (!file.existsSync()) return [];
  final content = file.readAsStringSync();

  // Walk the file once, tracking the most recent comment seen so each
  // <uses-permission> can be paired with the feature grouping it sits under
  // (the manifest uses banner comments like `<!-- ── Camera / Mic / Storage ── -->`
  // to group related permissions).
  final tagPattern = RegExp(
      r'<!--\s*(.*?)\s*-->|<uses-permission\s+android:name="([^"]+)"',
      dotAll: true);

  String? lastComment;
  final permissions = <_AndroidPermission>[];
  for (final match in tagPattern.allMatches(content)) {
    final comment = match.group(1);
    final permissionName = match.group(2);
    if (comment != null) {
      final cleaned = comment.replaceAll(RegExp(r'[─-]+'), '').trim();
      if (cleaned.isNotEmpty) lastComment = cleaned;
      continue;
    }
    if (permissionName != null) {
      permissions.add(_AndroidPermission(permissionName, lastComment));
    }
  }
  return permissions;
}

// ---------------------------------------------------------------------------
// iOS (Requirement 17.1-17.2)
// ---------------------------------------------------------------------------

List<_Fact> _readIosFacts(String repoRoot) {
  final plistFile = File('$repoRoot/ios/Runner/Info.plist');
  if (!plistFile.existsSync()) {
    return [
      const _Fact('Bundle identifier', null,
          'ios/Runner/Info.plist not found — cannot read iOS config.'),
    ];
  }
  final plist = plistFile.readAsStringSync();
  final plistValues = _readPlistStringValues(plist);

  final xcconfigValues =
      _readXcconfigValues('$repoRoot/ios/Flutter/Generated.xcconfig');
  final pbxproj = _findIosPbxproj(repoRoot);

  final bundleIdentifier = _resolvePlistField(
    rawValue: plistValues['CFBundleIdentifier'],
    buildVarResolver: (varName) => varName == 'PRODUCT_BUNDLE_IDENTIFIER'
        ? pbxproj?.values['PRODUCT_BUNDLE_IDENTIFIER']
        : null,
    unresolvedReason: pbxproj == null
        ? 'no Xcode project (ios/Runner.xcodeproj) was found in this checkout '
            'to resolve PRODUCT_BUNDLE_IDENTIFIER'
        : 'PRODUCT_BUNDLE_IDENTIFIER not found in ios/Runner.xcodeproj/project.pbxproj',
  );

  final displayName = plistValues['CFBundleDisplayName'];

  final version = _resolvePlistField(
    rawValue: plistValues['CFBundleShortVersionString'],
    buildVarResolver: (varName) =>
        varName == 'FLUTTER_BUILD_NAME' ? xcconfigValues['FLUTTER_BUILD_NAME'] : null,
    unresolvedReason:
        'FLUTTER_BUILD_NAME not found in ios/Flutter/Generated.xcconfig',
  );

  final buildNumber = _resolvePlistField(
    rawValue: plistValues['CFBundleVersion'],
    buildVarResolver: (varName) => varName == 'FLUTTER_BUILD_NUMBER'
        ? xcconfigValues['FLUTTER_BUILD_NUMBER']
        : null,
    unresolvedReason:
        'FLUTTER_BUILD_NUMBER not found in ios/Flutter/Generated.xcconfig',
  );

  final deploymentTarget = pbxproj?.values['IPHONEOS_DEPLOYMENT_TARGET'];

  return [
    _Fact('Bundle identifier', bundleIdentifier.value, bundleIdentifier.note),
    _Fact('Display name', displayName,
        displayName != null
            ? 'Literal `CFBundleDisplayName` in ios/Runner/Info.plist.'
            : 'CFBundleDisplayName not found in ios/Runner/Info.plist.'),
    _Fact('Version', version.value, version.note),
    _Fact('Build number', buildNumber.value, buildNumber.note),
    _Fact(
      'iOS deployment target',
      deploymentTarget,
      pbxproj != null
          ? (deploymentTarget != null
              ? 'IPHONEOS_DEPLOYMENT_TARGET from ios/Runner.xcodeproj/project.pbxproj.'
              : 'IPHONEOS_DEPLOYMENT_TARGET not found in ios/Runner.xcodeproj/project.pbxproj.')
          : 'Undetermined — no Xcode project (ios/Runner.xcodeproj) was found in this '
              'checkout; the iOS deployment target is normally declared there.',
    ),
  ];
}

_ResolvedField _resolvePlistField({
  required String? rawValue,
  required String? Function(String varName) buildVarResolver,
  required String unresolvedReason,
}) {
  if (rawValue == null) {
    return const _ResolvedField(null, 'Key not found in ios/Runner/Info.plist.');
  }
  final varMatch = RegExp(r'^\$\(([A-Za-z0-9_]+)\)$').firstMatch(rawValue);
  if (varMatch == null) {
    return _ResolvedField(rawValue, 'Literal value in ios/Runner/Info.plist.');
  }
  final varName = varMatch.group(1)!;
  final resolved = buildVarResolver(varName);
  if (resolved != null) {
    return _ResolvedField(resolved,
        'ios/Runner/Info.plist references build variable `\$($varName)`; resolved value shown.');
  }
  return _ResolvedField(null,
      'ios/Runner/Info.plist references build variable `\$($varName)`, which could '
      'not be resolved: $unresolvedReason.');
}

/// Minimal `<key>…</key><string>…</string>` pair extraction — a regex
/// heuristic (not a full plist parser), consistent in spirit with this
/// repo's other audit scripts. Sufficient for the flat string-valued keys
/// `Info.plist` uses here.
Map<String, String> _readPlistStringValues(String plist) {
  final result = <String, String>{};
  final pattern =
      RegExp(r'<key>([^<]+)</key>\s*<string>([^<]*)</string>', dotAll: true);
  for (final match in pattern.allMatches(plist)) {
    result[match.group(1)!.trim()] = match.group(2)!.trim();
  }
  return result;
}

/// Every `NS*UsageDescription` privacy key declared in `Info.plist`, in file
/// order, paired with its description string (Requirement 17.2).
List<MapEntry<String, String>> _readIosUsageDescriptions(String repoRoot) {
  final file = File('$repoRoot/ios/Runner/Info.plist');
  if (!file.existsSync()) return [];
  final plist = file.readAsStringSync();
  final pattern = RegExp(
      r'<key>(NS\w*UsageDescription)</key>\s*<string>([^<]*)</string>',
      dotAll: true);
  return pattern
      .allMatches(plist)
      .map((m) => MapEntry(m.group(1)!.trim(), m.group(2)!.trim()))
      .toList();
}

Map<String, String> _readXcconfigValues(String path) {
  final file = File(path);
  if (!file.existsSync()) return {};
  final result = <String, String>{};
  for (final line in file.readAsLinesSync()) {
    final trimmed = line.trim();
    if (trimmed.isEmpty || trimmed.startsWith('//')) continue;
    final idx = trimmed.indexOf('=');
    if (idx == -1) continue;
    result[trimmed.substring(0, idx).trim()] =
        trimmed.substring(idx + 1).trim();
  }
  return result;
}

class _PbxprojValues {
  final String path;
  final Map<String, String> values;
  const _PbxprojValues(this.path, this.values);
}

/// Locates `ios/Runner.xcodeproj/project.pbxproj` and extracts the first
/// `PRODUCT_BUNDLE_IDENTIFIER` / `IPHONEOS_DEPLOYMENT_TARGET` build-setting
/// values found, or returns `null` if the Xcode project is absent from this
/// checkout (which this script records as an explicit finding rather than
/// fabricating a value).
_PbxprojValues? _findIosPbxproj(String repoRoot) {
  final file = File('$repoRoot/ios/Runner.xcodeproj/project.pbxproj');
  if (!file.existsSync()) return null;
  final content = file.readAsStringSync();
  final values = <String, String>{};
  final bundleId =
      RegExp(r'PRODUCT_BUNDLE_IDENTIFIER\s*=\s*([^;]+);').firstMatch(content);
  final deploymentTarget =
      RegExp(r'IPHONEOS_DEPLOYMENT_TARGET\s*=\s*([^;]+);').firstMatch(content);
  if (bundleId != null) {
    values['PRODUCT_BUNDLE_IDENTIFIER'] =
        bundleId.group(1)!.trim().replaceAll('"', '');
  }
  if (deploymentTarget != null) {
    values['IPHONEOS_DEPLOYMENT_TARGET'] =
        deploymentTarget.group(1)!.trim().replaceAll('"', '');
  }
  return _PbxprojValues(file.path, values);
}

// ---------------------------------------------------------------------------
// Report rendering
// ---------------------------------------------------------------------------

String _renderReport({
  required List<_Fact> androidFacts,
  required List<_AndroidPermission> androidPermissions,
  required List<_Fact> iosFacts,
  required List<MapEntry<String, String>> iosUsageDescriptions,
}) {
  final buffer = StringBuffer()
    ..writeln('# Readiness Report (Phase 1 Baseline)')
    ..writeln()
    ..writeln(
        'Generated by `dart run tool/audit/readiness_scan.dart` on '
        '${DateTime.now().toUtc().toIso8601String()} UTC.')
    ..writeln()
    ..writeln(
        'This is a **read-only baseline**: it records the Android/iOS '
        'configuration facts required by Requirements 16.1-16.3 and '
        '17.1-17.2. It does not build, sign, or modify anything. The '
        'Release_Build verification, adaptive-icon check, and app-icon '
        'asset-catalog check (Requirements 16.4-16.8, 17.3-17.7) are '
        'performed later, in Phase 6 (tasks 36-37), which re-runs this '
        'scan against the then-current configuration.')
    ..writeln();

  buffer
    ..writeln('## Android (Requirement 16.1-16.3)')
    ..writeln()
    ..writeln('| Field | Value | How determined |')
    ..writeln('| --- | --- | --- |');
  for (final fact in androidFacts) {
    buffer.writeln(
        '| ${fact.label} | ${fact.displayValue} | ${fact.note} |');
  }
  buffer.writeln();

  buffer
    ..writeln('### Declared Android permissions (Requirement 16.3)')
    ..writeln()
    ..writeln(
        'Every `<uses-permission>` declared in `android/app/src/main/AndroidManifest.xml`, '
        'paired with the feature grouping the manifest\'s own comments associate it with.')
    ..writeln();
  if (androidPermissions.isEmpty) {
    buffer.writeln('No declared permissions found.');
  } else {
    buffer
      ..writeln('| Permission | Feature (per manifest comment) |')
      ..writeln('| --- | --- |');
    for (final permission in androidPermissions) {
      buffer.writeln(
          '| `${permission.name}` | ${permission.featureContext ?? '_not grouped under a comment_'} |');
    }
  }
  buffer.writeln();

  buffer
    ..writeln('## iOS (Requirement 17.1-17.2)')
    ..writeln()
    ..writeln('| Field | Value | How determined |')
    ..writeln('| --- | --- | --- |');
  for (final fact in iosFacts) {
    buffer.writeln('| ${fact.label} | ${fact.displayValue} | ${fact.note} |');
  }
  buffer.writeln();

  final usageDescriptions = iosUsageDescriptions;
  buffer
    ..writeln('### Declared privacy-usage descriptions (Requirement 17.2)')
    ..writeln()
    ..writeln(
        'Every `NS*UsageDescription` key declared in `ios/Runner/Info.plist`.')
    ..writeln();
  if (usageDescriptions.isEmpty) {
    buffer.writeln('No `NS*UsageDescription` keys found.');
  } else {
    buffer
      ..writeln('| Key | Description |')
      ..writeln('| --- | --- |');
    for (final entry in usageDescriptions) {
      buffer.writeln('| `${entry.key}` | ${entry.value} |');
    }
  }
  buffer.writeln();

  return buffer.toString();
}

// ---------------------------------------------------------------------------
// Shared helpers
// ---------------------------------------------------------------------------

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
          'readiness_scan: could not locate pubspec.yaml above ${Platform.script}');
    }
    dir = parent;
  }
}
