import 'package:garage/domain/models/enums.dart';

/// Pending symptom, noise, or inspection note ("Por revisar") persisted at
/// `users/{uid}/vehicles/{vehicleId}/checkItems/{checkId}`.
class CheckItem {
  /// Exact keys stored inside a Firestore `checkItems/{checkId}` document.
  static const Set<String> firestoreFields = <String>{
    'title',
    'category',
    'priority',
    'status',
    'reportedDate',
    'reportedOdometerKm',
    'notes',
    'resolvedRecordId',
    'resolvedAt',
    'createdAt',
    'updatedAt',
  };

  /// Firestore document ID.
  final String id;

  /// Short description of the symptom or observation.
  final String title;

  /// Affected vehicle system.
  final MaintenanceCategory category;

  /// Inspection urgency priority.
  final Criticality priority;

  /// Workflow status (`open` or `resolved`).
  final CheckItemStatus status;

  /// Date the issue was first noticed.
  final DateTime reportedDate;

  /// Vehicle odometer reading when noticed.
  final int reportedOdometerKm;

  /// Optional extra details or reproduction steps.
  final String notes;

  /// Optional linked `MaintenanceRecord.id` that resolved this check item.
  final String? resolvedRecordId;

  /// Optional UTC timestamp when resolved.
  final DateTime? resolvedAt;

  /// Creation timestamp (immutable).
  final DateTime createdAt;

  /// Last update timestamp.
  final DateTime updatedAt;

  /// Creates an immutable [CheckItem].
  const CheckItem({
    required this.id,
    required this.title,
    this.category = MaintenanceCategory.other,
    this.priority = Criticality.medium,
    this.status = CheckItemStatus.open,
    required this.reportedDate,
    required this.reportedOdometerKm,
    this.notes = '',
    this.resolvedRecordId,
    this.resolvedAt,
    required this.createdAt,
    required this.updatedAt,
  });

  /// Whether this item is still open/pending.
  bool get isOpen => status == CheckItemStatus.open;

  /// Whether this item has been resolved.
  bool get isResolved => status == CheckItemStatus.resolved;

  /// Returns a copy with selectively updated fields.
  CheckItem copyWith({
    String? id,
    String? title,
    MaintenanceCategory? category,
    Criticality? priority,
    CheckItemStatus? status,
    DateTime? reportedDate,
    int? reportedOdometerKm,
    String? notes,
    String? resolvedRecordId,
    bool clearResolvedRecordId = false,
    DateTime? resolvedAt,
    bool clearResolvedAt = false,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return CheckItem(
      id: id ?? this.id,
      title: title ?? this.title,
      category: category ?? this.category,
      priority: priority ?? this.priority,
      status: status ?? this.status,
      reportedDate: reportedDate ?? this.reportedDate,
      reportedOdometerKm: reportedOdometerKm ?? this.reportedOdometerKm,
      notes: notes ?? this.notes,
      resolvedRecordId: clearResolvedRecordId
          ? null
          : (resolvedRecordId ?? this.resolvedRecordId),
      resolvedAt: clearResolvedAt ? null : (resolvedAt ?? this.resolvedAt),
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  /// Serializes to JSON including `'id'` and all 11 Firestore fields.
  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'title': title,
      'category': category.toWire(),
      'priority': priority.toWire(),
      'status': status.toWire(),
      'reportedDate': reportedDate.toUtc().toIso8601String(),
      'reportedOdometerKm': reportedOdometerKm,
      'notes': notes,
      'resolvedRecordId': resolvedRecordId,
      'resolvedAt': resolvedAt?.toUtc().toIso8601String(),
      'createdAt': createdAt.toUtc().toIso8601String(),
      'updatedAt': updatedAt.toUtc().toIso8601String(),
    };
  }

  /// Deserializes from JSON.
  factory CheckItem.fromJson(
    Map<String, dynamic> json, {
    String? idOverride,
  }) {
    return CheckItem(
      id: idOverride ?? _requireString(json, 'id'),
      title: _requireString(json, 'title'),
      category: MaintenanceCategory.fromWire(_requireString(json, 'category')),
      priority: Criticality.fromWire(_requireString(json, 'priority')),
      status: CheckItemStatus.fromWire(_requireString(json, 'status')),
      reportedDate: _requireUtcDateTime(json, 'reportedDate'),
      reportedOdometerKm: _requireInt(json, 'reportedOdometerKm'),
      notes: _optionalString(json, 'notes'),
      resolvedRecordId: _nullableString(json, 'resolvedRecordId'),
      resolvedAt: _nullableUtcDateTime(json, 'resolvedAt'),
      createdAt: _requireUtcDateTime(json, 'createdAt'),
      updatedAt: _requireUtcDateTime(json, 'updatedAt'),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is CheckItem &&
        other.id == id &&
        other.title == title &&
        other.category == category &&
        other.priority == priority &&
        other.status == status &&
        other.reportedDate.toUtc() == reportedDate.toUtc() &&
        other.reportedOdometerKm == reportedOdometerKm &&
        other.notes == notes &&
        other.resolvedRecordId == resolvedRecordId &&
        other.resolvedAt?.toUtc() == resolvedAt?.toUtc() &&
        other.createdAt.toUtc() == createdAt.toUtc() &&
        other.updatedAt.toUtc() == updatedAt.toUtc();
  }

  @override
  int get hashCode => Object.hash(
    id,
    title,
    category,
    priority,
    status,
    reportedDate.toUtc(),
    reportedOdometerKm,
    notes,
    resolvedRecordId,
    resolvedAt?.toUtc(),
    createdAt.toUtc(),
    updatedAt.toUtc(),
  );

  @override
  String toString() =>
      'CheckItem(id: $id, title: $title, status: ${status.wireValue}, priority: ${priority.wireValue})';
}

String _requireString(Map<String, dynamic> json, String key) {
  final Object? value = json[key];
  if (value is String) return value;
  throw FormatException('Campo "$key" inválido o faltante (se esperaba texto).');
}

String _optionalString(Map<String, dynamic> json, String key) {
  final Object? value = json[key];
  if (value == null) return '';
  if (value is String) return value;
  throw FormatException('Campo "$key" inválido (se esperaba texto).');
}

String? _nullableString(Map<String, dynamic> json, String key) {
  final Object? value = json[key];
  if (value == null) return null;
  if (value is String) return value;
  throw FormatException('Campo "$key" inválido (se esperaba texto o null).');
}

int _requireInt(Map<String, dynamic> json, String key) {
  final Object? value = json[key];
  if (value is int) return value;
  throw FormatException('Campo "$key" inválido o faltante (se esperaba entero).');
}

DateTime _requireUtcDateTime(Map<String, dynamic> json, String key) {
  final Object? value = json[key];
  if (value is String) {
    return parseStrictIso8601Utc(value, fieldName: key);
  }
  throw FormatException(
    'Campo "$key" inválido o faltante (se esperaba fecha ISO-8601).',
  );
}

DateTime? _nullableUtcDateTime(Map<String, dynamic> json, String key) {
  final Object? value = json[key];
  if (value == null) return null;
  if (value is String) {
    return parseStrictIso8601Utc(value, fieldName: key);
  }
  throw FormatException(
    'Campo "$key" inválido (se esperaba fecha ISO-8601 o null).',
  );
}
