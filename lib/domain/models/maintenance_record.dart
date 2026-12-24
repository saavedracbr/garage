import 'package:garage/domain/models/attachment_ref.dart';
import 'package:garage/domain/models/enums.dart';
import 'package:garage/domain/models/maintenance_part.dart';

/// Logged maintenance service persisted at
/// `users/{uid}/vehicles/{vehicleId}/maintenanceRecords/{recordId}`.
class MaintenanceRecord {
  /// Required Phase 1 keys stored in every `maintenanceRecords/{recordId}` document.
  static const Set<String> requiredFirestoreFields = <String>{
    'date',
    'odometerKm',
    'type',
    'category',
    'title',
    'workshop',
    'laborCost',
    'partsCost',
    'totalCost',
    'parts',
    'linkedPlanItemIds',
    'notes',
    'createdAt',
    'updatedAt',
  };

  /// All allowed keys stored inside a Firestore `maintenanceRecords/{recordId}` document.
  static const Set<String> firestoreFields = <String>{
    ...requiredFirestoreFields,
    'attachments',
  };

  /// Firestore document ID.
  final String id;

  /// Calendar date the service was performed.
  final DateTime date;

  /// Vehicle odometer reading in km at the time of service.
  final int odometerKm;

  /// Record classification (`preventive`, `corrective`, `inspection`, `legal`).
  final MaintenanceRecordType type;

  /// Primary vehicle system category.
  final MaintenanceCategory category;

  /// Short summary title in Spanish.
  final String title;

  /// Optional workshop, service center, or provider name.
  final String workshop;

  /// Labor or service fee in the user's currency (`PEN`).
  final double laborCost;

  /// Sum of itemized [parts] subtotals in `PEN`.
  final double partsCost;

  /// Total cost (`round2(laborCost + partsCost)`).
  final double totalCost;

  /// Unmodifiable list of itemized parts/fluids used (max 50).
  final List<MaintenancePart> parts;

  /// Unmodifiable list of linked `MaintenancePlanItem.id`s (max 30 unique).
  final List<String> linkedPlanItemIds;

  /// Optional mechanic or ownership notes (max 2000 chars).
  final String notes;

  /// Optional receipt photos or PDF attachments stored in Cloud Storage (max 5).
  final List<AttachmentRef> attachments;

  /// Creation timestamp (immutable once created).
  final DateTime createdAt;

  /// Last update timestamp.
  final DateTime updatedAt;

  /// Creates an immutable [MaintenanceRecord] storing exact passed fields.
  const MaintenanceRecord({
    required this.id,
    required this.date,
    required this.odometerKm,
    required this.type,
    required this.category,
    required this.title,
    this.workshop = '',
    this.laborCost = 0.0,
    this.partsCost = 0.0,
    this.totalCost = 0.0,
    this.parts = const <MaintenancePart>[],
    this.linkedPlanItemIds = const <String>[],
    this.notes = '',
    this.attachments = const <AttachmentRef>[],
    required this.createdAt,
    required this.updatedAt,
  });

  /// Creates a [MaintenanceRecord] auto-computing [partsCost] and [totalCost]
  /// and wrapping list fields in unmodifiable lists.
  factory MaintenanceRecord.create({
    required String id,
    required DateTime date,
    required int odometerKm,
    MaintenanceRecordType type = MaintenanceRecordType.preventive,
    MaintenanceCategory category = MaintenanceCategory.engine,
    required String title,
    String workshop = '',
    double laborCost = 0.0,
    List<MaintenancePart> parts = const <MaintenancePart>[],
    List<String> linkedPlanItemIds = const <String>[],
    String notes = '',
    List<AttachmentRef> attachments = const <AttachmentRef>[],
    required DateTime createdAt,
    DateTime? updatedAt,
  }) {
    final List<MaintenancePart> immutableParts =
        List<MaintenancePart>.unmodifiable(parts);
    final List<String> immutableLinked = List<String>.unmodifiable(
      linkedPlanItemIds,
    );
    final List<AttachmentRef> immutableAttachments =
        List<AttachmentRef>.unmodifiable(attachments);
    final double normalizedLabor = round2(laborCost);
    final double computedParts = computePartsCost(immutableParts);
    final double computedTotal = computeTotalCost(
      laborCost: normalizedLabor,
      partsCost: computedParts,
    );
    return MaintenanceRecord(
      id: id,
      date: date,
      odometerKm: odometerKm,
      type: type,
      category: category,
      title: title,
      workshop: workshop,
      laborCost: normalizedLabor,
      partsCost: computedParts,
      totalCost: computedTotal,
      parts: immutableParts,
      linkedPlanItemIds: immutableLinked,
      notes: notes,
      attachments: immutableAttachments,
      createdAt: createdAt,
      updatedAt: updatedAt ?? createdAt,
    );
  }

  /// Sums all part subtotals rounded to 2 decimal places (`NaN` if any subtotal
  /// is non-finite).
  static double computePartsCost(List<MaintenancePart> parts) {
    double sum = 0.0;
    for (final MaintenancePart part in parts) {
      if (!part.subtotal.isFinite) return double.nan;
      sum += part.subtotal;
    }
    return round2(sum);
  }

  /// Computes `round2(laborCost + partsCost)`.
  static double computeTotalCost({
    required double laborCost,
    required double partsCost,
  }) => round2(laborCost + partsCost);

  /// Returns a copy, automatically recomputing [partsCost] and [totalCost] when
  /// inputs change unless explicitly overridden.
  MaintenanceRecord copyWith({
    String? id,
    DateTime? date,
    int? odometerKm,
    MaintenanceRecordType? type,
    MaintenanceCategory? category,
    String? title,
    String? workshop,
    double? laborCost,
    double? partsCost,
    double? totalCost,
    List<MaintenancePart>? parts,
    List<String>? linkedPlanItemIds,
    String? notes,
    List<AttachmentRef>? attachments,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    final List<MaintenancePart> nextParts = List<MaintenancePart>.unmodifiable(
      parts ?? this.parts,
    );
    final List<String> nextLinked = List<String>.unmodifiable(
      linkedPlanItemIds ?? this.linkedPlanItemIds,
    );
    final List<AttachmentRef> nextAttachments =
        List<AttachmentRef>.unmodifiable(attachments ?? this.attachments);
    final double nextLabor = laborCost ?? this.laborCost;
    final double nextPartsCost =
        partsCost ??
        (parts != null ? computePartsCost(nextParts) : this.partsCost);
    final double nextTotalCost =
        totalCost ??
        ((laborCost != null || parts != null || partsCost != null)
            ? computeTotalCost(laborCost: nextLabor, partsCost: nextPartsCost)
            : this.totalCost);

    return MaintenanceRecord(
      id: id ?? this.id,
      date: date ?? this.date,
      odometerKm: odometerKm ?? this.odometerKm,
      type: type ?? this.type,
      category: category ?? this.category,
      title: title ?? this.title,
      workshop: workshop ?? this.workshop,
      laborCost: nextLabor,
      partsCost: nextPartsCost,
      totalCost: nextTotalCost,
      parts: nextParts,
      linkedPlanItemIds: nextLinked,
      notes: notes ?? this.notes,
      attachments: nextAttachments,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  /// Serializes to JSON including `'id'` and all Firestore fields.
  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'date': date.toUtc().toIso8601String(),
      'odometerKm': odometerKm,
      'type': type.toWire(),
      'category': category.toWire(),
      'title': title,
      'workshop': workshop,
      'laborCost': laborCost,
      'partsCost': partsCost,
      'totalCost': totalCost,
      'parts': parts.map((MaintenancePart p) => p.toJson()).toList(),
      'linkedPlanItemIds': List<String>.from(linkedPlanItemIds),
      'notes': notes,
      'attachments': attachments
          .map((AttachmentRef a) => a.toJson())
          .toList(),
      'createdAt': createdAt.toUtc().toIso8601String(),
      'updatedAt': updatedAt.toUtc().toIso8601String(),
    };
  }

  /// Deserializes from JSON preserving [laborCost], [partsCost], and [totalCost]
  /// verbatim so validators catch tampered backup totals.
  factory MaintenanceRecord.fromJson(
    Map<String, dynamic> json, {
    String? idOverride,
  }) {
    final Object? rawParts = json['parts'];
    if (rawParts is! List) {
      throw const FormatException(
        'Campo "parts" inválido o faltante (se esperaba lista).',
      );
    }
    final List<MaintenancePart> parsedParts = <MaintenancePart>[];
    for (int i = 0; i < rawParts.length; i++) {
      final Object? entry = rawParts[i];
      if (entry is! Map<String, dynamic>) {
        throw FormatException(
          'Elemento parts[$i] inválido (se esperaba objeto JSON).',
        );
      }
      parsedParts.add(MaintenancePart.fromJson(entry));
    }

    final Object? rawLinked = json['linkedPlanItemIds'];
    if (rawLinked is! List) {
      throw const FormatException(
        'Campo "linkedPlanItemIds" inválido o faltante (se esperaba lista).',
      );
    }
    final List<String> parsedLinked = <String>[];
    for (int i = 0; i < rawLinked.length; i++) {
      final Object? entry = rawLinked[i];
      if (entry is! String) {
        throw FormatException(
          'Elemento linkedPlanItemIds[$i] inválido (se esperaba texto).',
        );
      }
      parsedLinked.add(entry);
    }

    final List<AttachmentRef> parsedAttachments = <AttachmentRef>[];
    final Object? rawAttachments = json['attachments'];
    if (rawAttachments != null) {
      if (rawAttachments is! List) {
        throw const FormatException(
          'Campo "attachments" inválido (se esperaba lista).',
        );
      }
      for (int i = 0; i < rawAttachments.length; i++) {
        final Object? entry = rawAttachments[i];
        if (entry is! Map<String, dynamic>) {
          throw FormatException(
            'Elemento attachments[$i] inválido (se esperaba objeto JSON).',
          );
        }
        parsedAttachments.add(AttachmentRef.fromJson(entry));
      }
    }

    return MaintenanceRecord(
      id: idOverride ?? _requireString(json, 'id'),
      date: _requireUtcDateTime(json, 'date'),
      odometerKm: _requireInt(json, 'odometerKm'),
      type: MaintenanceRecordType.fromWire(_requireString(json, 'type')),
      category: MaintenanceCategory.fromWire(_requireString(json, 'category')),
      title: _requireString(json, 'title'),
      workshop: _optionalString(json, 'workshop'),
      laborCost: _requireDouble(json, 'laborCost'),
      partsCost: _requireDouble(json, 'partsCost'),
      totalCost: _requireDouble(json, 'totalCost'),
      parts: List<MaintenancePart>.unmodifiable(parsedParts),
      linkedPlanItemIds: List<String>.unmodifiable(parsedLinked),
      notes: _optionalString(json, 'notes'),
      attachments: List<AttachmentRef>.unmodifiable(parsedAttachments),
      createdAt: _requireUtcDateTime(json, 'createdAt'),
      updatedAt: _requireUtcDateTime(json, 'updatedAt'),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is MaintenanceRecord &&
        other.id == id &&
        other.date.toUtc() == date.toUtc() &&
        other.odometerKm == odometerKm &&
        other.type == type &&
        other.category == category &&
        other.title == title &&
        other.workshop == workshop &&
        other.laborCost == laborCost &&
        other.partsCost == partsCost &&
        other.totalCost == totalCost &&
        _listEquals(other.parts, parts) &&
        _listEquals(other.linkedPlanItemIds, linkedPlanItemIds) &&
        other.notes == notes &&
        _listEquals(other.attachments, attachments) &&
        other.createdAt.toUtc() == createdAt.toUtc() &&
        other.updatedAt.toUtc() == updatedAt.toUtc();
  }

  @override
  int get hashCode => Object.hash(
    id,
    date.toUtc(),
    odometerKm,
    type,
    category,
    title,
    workshop,
    laborCost,
    partsCost,
    totalCost,
    Object.hashAll(parts),
    Object.hashAll(linkedPlanItemIds),
    notes,
    Object.hashAll(attachments),
    createdAt.toUtc(),
    updatedAt.toUtc(),
  );

  @override
  String toString() =>
      'MaintenanceRecord(id: $id, date: $date, odometerKm: $odometerKm, '
      'type: ${type.wireValue}, title: $title, totalCost: $totalCost, '
      'parts: ${parts.length}, linkedPlanItemIds: ${linkedPlanItemIds.length}, '
      'attachments: ${attachments.length})';
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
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

int _requireInt(Map<String, dynamic> json, String key) {
  final Object? value = json[key];
  if (value is int) return value;
  throw FormatException('Campo "$key" inválido o faltante (se esperaba entero).');
}

double _requireDouble(Map<String, dynamic> json, String key) {
  final Object? value = json[key];
  if (value is num) return value.toDouble();
  throw FormatException('Campo "$key" inválido o faltante (se esperaba número).');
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
