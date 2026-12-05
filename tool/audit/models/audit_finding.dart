import 'enums.dart';

/// One row of the Phase 1 Accessibility_Report or Performance_Report.
///
/// [status] is mutable — a finding starts `outstanding` and is flipped to
/// `resolved` once the corresponding Phase 5 fix lands, per design.md.
///
/// See design.md > Data Models, and Requirements 13/15.
class AuditFinding {
  final String id;
  final FindingCategory category;
  final String description;

  /// `file:line` location of the finding.
  final String location;

  FindingStatus status;

  AuditFinding({
    required this.id,
    required this.category,
    required this.description,
    required this.location,
    this.status = FindingStatus.outstanding,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'category': category.name,
        'description': description,
        'location': location,
        'status': status.name,
      };

  factory AuditFinding.fromJson(Map<String, dynamic> json) {
    return AuditFinding(
      id: json['id'] as String,
      category: FindingCategory.values.byName(json['category'] as String),
      description: json['description'] as String,
      location: json['location'] as String,
      status: FindingStatus.values.byName(json['status'] as String),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AuditFinding &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          category == other.category &&
          description == other.description &&
          location == other.location &&
          status == other.status;

  @override
  int get hashCode =>
      Object.hash(id, category, description, location, status);

  @override
  String toString() =>
      'AuditFinding(id: $id, category: $category, status: $status, '
      'location: $location, description: $description)';
}
