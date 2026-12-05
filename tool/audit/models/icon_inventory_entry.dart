import 'enums.dart';

/// One row of the Phase 1 Icon_Inventory — one PNG/JPEG icon usage found by
/// `icon_scan.dart`, classified by `AssetClassifier`.
///
/// See design.md > Data Models, and Requirement 2.
class IconInventoryEntry {
  /// Asset path as referenced in source, e.g.
  /// `assets/images/icons/home-icon.png`.
  final String filePath;

  /// Every Dart source file (relative path) that references [filePath].
  final List<String> referencingFiles;

  /// The concept the icon represents, e.g. "home", "settings".
  final String concept;

  final AssetCategory category;
  final AssetDisposition disposition;

  /// Whether [filePath] resolves to an existing asset on disk.
  final bool pathResolves;

  const IconInventoryEntry({
    required this.filePath,
    required this.referencingFiles,
    required this.concept,
    required this.category,
    required this.disposition,
    required this.pathResolves,
  });

  Map<String, dynamic> toJson() => {
        'filePath': filePath,
        'referencingFiles': referencingFiles,
        'concept': concept,
        'category': category.name,
        'disposition': disposition.name,
        'pathResolves': pathResolves,
      };

  factory IconInventoryEntry.fromJson(Map<String, dynamic> json) {
    return IconInventoryEntry(
      filePath: json['filePath'] as String,
      referencingFiles: (json['referencingFiles'] as List<dynamic>)
          .map((e) => e as String)
          .toList(),
      concept: json['concept'] as String,
      category: AssetCategory.values.byName(json['category'] as String),
      disposition:
          AssetDisposition.values.byName(json['disposition'] as String),
      pathResolves: json['pathResolves'] as bool,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is IconInventoryEntry &&
          runtimeType == other.runtimeType &&
          filePath == other.filePath &&
          concept == other.concept &&
          category == other.category &&
          disposition == other.disposition &&
          pathResolves == other.pathResolves &&
          _listEquals(referencingFiles, other.referencingFiles);

  @override
  int get hashCode => Object.hash(
        filePath,
        concept,
        category,
        disposition,
        pathResolves,
        Object.hashAll(referencingFiles),
      );

  @override
  String toString() =>
      'IconInventoryEntry(filePath: $filePath, concept: $concept, '
      'category: $category, disposition: $disposition, '
      'pathResolves: $pathResolves, referencingFiles: $referencingFiles)';
}

bool _listEquals(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
