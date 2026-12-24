import 'package:garage/domain/models/enums.dart';

/// Lifecycle maintenance rule persisted at
/// `users/{uid}/vehicles/{vehicleId}/maintenancePlan/{itemId}`.
///
/// Invariant enforced by `DomainValidators.validatePlanItem` and Firestore
/// security rules: at least one of [intervalKm] or [intervalMonths] must be set.
class MaintenancePlanItem {
  /// Exact keys stored inside a Firestore `maintenancePlan/{itemId}` document.
  static const Set<String> firestoreFields = <String>{
    'templateKey',
    'name',
    'category',
    'actionType',
    'intervalKm',
    'intervalMonths',
    'specNote',
    'criticality',
    'lastDoneKm',
    'lastDoneDate',
    'active',
    'sortOrder',
    'createdAt',
    'updatedAt',
  };

  /// Firestore document ID.
  final String id;

  /// Optional template identifier (e.g., `'engine_oil'`), `null` for custom items.
  final String? templateKey;

  /// Human-readable item title in Spanish.
  final String name;

  /// Mechanical or legal category.
  final MaintenanceCategory category;

  /// Action classification (`replace`, `inspect`, `service`, `legal`).
  final MaintenanceActionType actionType;

  /// Interval in kilometers (`500..500000`), or `null` for time-only items.
  final int? intervalKm;

  /// Interval in calendar months (`1..240`), or `null` for km-only items.
  final int? intervalMonths;

  /// Technical note (viscosities, capacities, Kia Rio G4FA/GLP guidance).
  final String specNote;

  /// Priority criticality (`high`, `medium`, `low`).
  final Criticality criticality;

  /// Odometer reading when this item was last performed, or `null` if unknown.
  final int? lastDoneKm;

  /// Calendar date when this item was last performed, or `null` if unknown.
  final DateTime? lastDoneDate;

  /// Whether this rule is active in urgency calculations and alerts.
  final bool active;

  /// Display order (`0..1000`).
  final int sortOrder;

  /// Creation timestamp (immutable once created).
  final DateTime createdAt;

  /// Last update timestamp.
  final DateTime updatedAt;

  /// Creates an immutable [MaintenancePlanItem].
  const MaintenancePlanItem({
    required this.id,
    this.templateKey,
    required this.name,
    required this.category,
    required this.actionType,
    this.intervalKm,
    this.intervalMonths,
    this.specNote = '',
    this.criticality = Criticality.medium,
    this.lastDoneKm,
    this.lastDoneDate,
    this.active = true,
    this.sortOrder = 100,
    required this.createdAt,
    required this.updatedAt,
  });

  /// Whether at least one trigger interval (`km` or `months`) is configured.
  bool get hasValidInterval => intervalKm != null || intervalMonths != null;

  /// Whether this item tracks a kilometer interval.
  bool get hasKmTrigger => intervalKm != null;

  /// Whether this item tracks a calendar-month interval.
  bool get hasTimeTrigger => intervalMonths != null;

  /// Whether this item is a legal compliance rule (e.g., SOAT or CITV).
  bool get isLegal =>
      category == MaintenanceCategory.legal ||
      actionType == MaintenanceActionType.legal;

  /// Returns a copy with selectively updated or explicitly cleared nullable fields.
  MaintenancePlanItem copyWith({
    String? id,
    String? templateKey,
    bool clearTemplateKey = false,
    String? name,
    MaintenanceCategory? category,
    MaintenanceActionType? actionType,
    int? intervalKm,
    bool clearIntervalKm = false,
    int? intervalMonths,
    bool clearIntervalMonths = false,
    String? specNote,
    Criticality? criticality,
    int? lastDoneKm,
    bool clearLastDoneKm = false,
    DateTime? lastDoneDate,
    bool clearLastDoneDate = false,
    bool? active,
    int? sortOrder,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return MaintenancePlanItem(
      id: id ?? this.id,
      templateKey: clearTemplateKey ? null : (templateKey ?? this.templateKey),
      name: name ?? this.name,
      category: category ?? this.category,
      actionType: actionType ?? this.actionType,
      intervalKm: clearIntervalKm ? null : (intervalKm ?? this.intervalKm),
      intervalMonths: clearIntervalMonths
          ? null
          : (intervalMonths ?? this.intervalMonths),
      specNote: specNote ?? this.specNote,
      criticality: criticality ?? this.criticality,
      lastDoneKm: clearLastDoneKm ? null : (lastDoneKm ?? this.lastDoneKm),
      lastDoneDate: clearLastDoneDate
          ? null
          : (lastDoneDate ?? this.lastDoneDate),
      active: active ?? this.active,
      sortOrder: sortOrder ?? this.sortOrder,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  /// Serializes to JSON emitting explicit `null` for nullable fields.
  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'templateKey': templateKey,
      'name': name,
      'category': category.toWire(),
      'actionType': actionType.toWire(),
      'intervalKm': intervalKm,
      'intervalMonths': intervalMonths,
      'specNote': specNote,
      'criticality': criticality.toWire(),
      'lastDoneKm': lastDoneKm,
      'lastDoneDate': lastDoneDate?.toUtc().toIso8601String(),
      'active': active,
      'sortOrder': sortOrder,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'updatedAt': updatedAt.toUtc().toIso8601String(),
    };
  }

  /// Deserializes from JSON, using [idOverride] when reading Firestore docs.
  factory MaintenancePlanItem.fromJson(
    Map<String, dynamic> json, {
    String? idOverride,
  }) {
    return MaintenancePlanItem(
      id: idOverride ?? _requireString(json, 'id'),
      templateKey: _nullableString(json, 'templateKey'),
      name: _requireString(json, 'name'),
      category: MaintenanceCategory.fromWire(_requireString(json, 'category')),
      actionType: MaintenanceActionType.fromWire(
        _requireString(json, 'actionType'),
      ),
      intervalKm: _nullableInt(json, 'intervalKm'),
      intervalMonths: _nullableInt(json, 'intervalMonths'),
      specNote: _optionalString(json, 'specNote'),
      criticality: Criticality.fromWire(_requireString(json, 'criticality')),
      lastDoneKm: _nullableInt(json, 'lastDoneKm'),
      lastDoneDate: _nullableUtcDateTime(json, 'lastDoneDate'),
      active: _requireBool(json, 'active'),
      sortOrder: _requireInt(json, 'sortOrder'),
      createdAt: _requireUtcDateTime(json, 'createdAt'),
      updatedAt: _requireUtcDateTime(json, 'updatedAt'),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is MaintenancePlanItem &&
        other.id == id &&
        other.templateKey == templateKey &&
        other.name == name &&
        other.category == category &&
        other.actionType == actionType &&
        other.intervalKm == intervalKm &&
        other.intervalMonths == intervalMonths &&
        other.specNote == specNote &&
        other.criticality == criticality &&
        other.lastDoneKm == lastDoneKm &&
        other.lastDoneDate?.toUtc() == lastDoneDate?.toUtc() &&
        other.active == active &&
        other.sortOrder == sortOrder &&
        other.createdAt.toUtc() == createdAt.toUtc() &&
        other.updatedAt.toUtc() == updatedAt.toUtc();
  }

  @override
  int get hashCode => Object.hash(
    id,
    templateKey,
    name,
    category,
    actionType,
    intervalKm,
    intervalMonths,
    specNote,
    criticality,
    lastDoneKm,
    lastDoneDate?.toUtc(),
    active,
    sortOrder,
    createdAt.toUtc(),
    updatedAt.toUtc(),
  );

  @override
  String toString() =>
      'MaintenancePlanItem(id: $id, templateKey: $templateKey, name: $name, '
      'intervalKm: $intervalKm, intervalMonths: $intervalMonths, '
      'lastDoneKm: $lastDoneKm, lastDoneDate: $lastDoneDate, active: $active)';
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

int? _nullableInt(Map<String, dynamic> json, String key) {
  final Object? value = json[key];
  if (value == null) return null;
  if (value is int) return value;
  throw FormatException('Campo "$key" inválido (se esperaba entero o null).');
}

bool _requireBool(Map<String, dynamic> json, String key) {
  final Object? value = json[key];
  if (value is bool) return value;
  throw FormatException('Campo "$key" inválido o faltante (se esperaba booleano).');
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
