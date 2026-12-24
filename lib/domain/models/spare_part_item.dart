import 'package:garage/domain/models/enums.dart';
import 'package:garage/domain/models/maintenance_part.dart';

/// Curated or custom spare part / consumable entry persisted at
/// `users/{uid}/vehicles/{vehicleId}/partCatalog/{partId}`.
class SparePartItem {
  /// Exact keys stored inside a Firestore `partCatalog/{partId}` document.
  static const Set<String> firestoreFields = <String>{
    'catalogKey',
    'name',
    'category',
    'oemCode',
    'aftermarketEquivalents',
    'specDetail',
    'defaultQuantity',
    'unitLabel',
    'referencePricePen',
    'lastPaidPricePen',
    'preferredBrand',
    'buyingTip',
    'linkedPlanTemplateKey',
    'includeIn120kList',
    'isCustom',
    'createdAt',
    'updatedAt',
  };

  /// Firestore document ID (for defaults, matches [catalogKey]).
  final String id;

  /// Stable built-in catalog identifier (`null` for user-created custom items).
  final String? catalogKey;

  /// Human-readable part or fluid name in Spanish.
  final String name;

  /// Vehicle system category.
  final MaintenanceCategory category;

  /// OEM Hyundai/Kia Mobis or primary reference code.
  final String oemCode;

  /// Reliable aftermarket equivalents available in Lima, Peru.
  final String aftermarketEquivalents;

  /// Technical dimensions, standards, or capacity specifications.
  final String specDetail;

  /// Default quantity consumed per service (e.g., `3.6` L, `4` bujías).
  final double defaultQuantity;

  /// Short unit label (`L`, `ud`, `juego`, `par`).
  final String unitLabel;

  /// Editable Lima reference unit price in `PEN` (`S/`).
  final double referencePricePen;

  /// Last actual unit price paid by the user in `PEN` (`S/`), if any.
  final double? lastPaidPricePen;

  /// User's preferred brand.
  final String preferredBrand;

  /// Practical buying guidance / "what to avoid".
  final String buyingTip;

  /// Optional linked `MaintenancePlanItem.templateKey`.
  final String? linkedPlanTemplateKey;

  /// Whether this item appears in the 120,000 km service shopping list.
  final bool includeIn120kList;

  /// Whether created from scratch by the user.
  final bool isCustom;

  /// Creation timestamp (immutable).
  final DateTime createdAt;

  /// Last update timestamp.
  final DateTime updatedAt;

  /// Creates an immutable [SparePartItem].
  const SparePartItem({
    required this.id,
    this.catalogKey,
    required this.name,
    required this.category,
    this.oemCode = '',
    this.aftermarketEquivalents = '',
    this.specDetail = '',
    this.defaultQuantity = 1.0,
    this.unitLabel = 'ud',
    this.referencePricePen = 0.0,
    this.lastPaidPricePen,
    this.preferredBrand = '',
    this.buyingTip = '',
    this.linkedPlanTemplateKey,
    this.includeIn120kList = false,
    this.isCustom = false,
    required this.createdAt,
    required this.updatedAt,
  });

  /// Effective estimated unit price (`lastPaidPricePen` when recorded, else `referencePricePen`).
  double get effectiveUnitPricePen => lastPaidPricePen ?? referencePricePen;

  /// Estimated line subtotal for [defaultQuantity] in `PEN`.
  double get estimatedServiceTotalPen =>
      round2(defaultQuantity * effectiveUnitPricePen);

  /// Converts this catalog item into a ready-to-save [MaintenancePart].
  MaintenancePart toMaintenancePart({double? quantity, double? unitCost}) {
    final String primaryCode = oemCode.trim();
    return MaintenancePart.create(
      name: name,
      brand: preferredBrand.trim(),
      partNumber: primaryCode,
      quantity: quantity ?? defaultQuantity,
      unitCost: unitCost ?? effectiveUnitPricePen,
    );
  }

  /// Returns a copy with selectively updated fields.
  SparePartItem copyWith({
    String? id,
    String? catalogKey,
    bool clearCatalogKey = false,
    String? name,
    MaintenanceCategory? category,
    String? oemCode,
    String? aftermarketEquivalents,
    String? specDetail,
    double? defaultQuantity,
    String? unitLabel,
    double? referencePricePen,
    double? lastPaidPricePen,
    bool clearLastPaidPricePen = false,
    String? preferredBrand,
    String? buyingTip,
    String? linkedPlanTemplateKey,
    bool clearLinkedPlanTemplateKey = false,
    bool? includeIn120kList,
    bool? isCustom,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return SparePartItem(
      id: id ?? this.id,
      catalogKey: clearCatalogKey ? null : (catalogKey ?? this.catalogKey),
      name: name ?? this.name,
      category: category ?? this.category,
      oemCode: oemCode ?? this.oemCode,
      aftermarketEquivalents:
          aftermarketEquivalents ?? this.aftermarketEquivalents,
      specDetail: specDetail ?? this.specDetail,
      defaultQuantity: defaultQuantity ?? this.defaultQuantity,
      unitLabel: unitLabel ?? this.unitLabel,
      referencePricePen: referencePricePen ?? this.referencePricePen,
      lastPaidPricePen: clearLastPaidPricePen
          ? null
          : (lastPaidPricePen ?? this.lastPaidPricePen),
      preferredBrand: preferredBrand ?? this.preferredBrand,
      buyingTip: buyingTip ?? this.buyingTip,
      linkedPlanTemplateKey: clearLinkedPlanTemplateKey
          ? null
          : (linkedPlanTemplateKey ?? this.linkedPlanTemplateKey),
      includeIn120kList: includeIn120kList ?? this.includeIn120kList,
      isCustom: isCustom ?? this.isCustom,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  /// Serializes to JSON including `'id'` and all 17 Firestore fields.
  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'catalogKey': catalogKey,
      'name': name,
      'category': category.toWire(),
      'oemCode': oemCode,
      'aftermarketEquivalents': aftermarketEquivalents,
      'specDetail': specDetail,
      'defaultQuantity': defaultQuantity,
      'unitLabel': unitLabel,
      'referencePricePen': referencePricePen,
      'lastPaidPricePen': lastPaidPricePen,
      'preferredBrand': preferredBrand,
      'buyingTip': buyingTip,
      'linkedPlanTemplateKey': linkedPlanTemplateKey,
      'includeIn120kList': includeIn120kList,
      'isCustom': isCustom,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'updatedAt': updatedAt.toUtc().toIso8601String(),
    };
  }

  /// Deserializes from JSON.
  factory SparePartItem.fromJson(
    Map<String, dynamic> json, {
    String? idOverride,
  }) {
    return SparePartItem(
      id: idOverride ?? _requireString(json, 'id'),
      catalogKey: _nullableString(json, 'catalogKey'),
      name: _requireString(json, 'name'),
      category: MaintenanceCategory.fromWire(_requireString(json, 'category')),
      oemCode: _optionalString(json, 'oemCode'),
      aftermarketEquivalents: _optionalString(json, 'aftermarketEquivalents'),
      specDetail: _optionalString(json, 'specDetail'),
      defaultQuantity: _requireDouble(json, 'defaultQuantity'),
      unitLabel: _requireString(json, 'unitLabel'),
      referencePricePen: _requireDouble(json, 'referencePricePen'),
      lastPaidPricePen: _nullableDouble(json, 'lastPaidPricePen'),
      preferredBrand: _optionalString(json, 'preferredBrand'),
      buyingTip: _optionalString(json, 'buyingTip'),
      linkedPlanTemplateKey: _nullableString(json, 'linkedPlanTemplateKey'),
      includeIn120kList: _requireBool(json, 'includeIn120kList'),
      isCustom: _requireBool(json, 'isCustom'),
      createdAt: _requireUtcDateTime(json, 'createdAt'),
      updatedAt: _requireUtcDateTime(json, 'updatedAt'),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is SparePartItem &&
        other.id == id &&
        other.catalogKey == catalogKey &&
        other.name == name &&
        other.category == category &&
        other.oemCode == oemCode &&
        other.aftermarketEquivalents == aftermarketEquivalents &&
        other.specDetail == specDetail &&
        other.defaultQuantity == defaultQuantity &&
        other.unitLabel == unitLabel &&
        other.referencePricePen == referencePricePen &&
        other.lastPaidPricePen == lastPaidPricePen &&
        other.preferredBrand == preferredBrand &&
        other.buyingTip == buyingTip &&
        other.linkedPlanTemplateKey == linkedPlanTemplateKey &&
        other.includeIn120kList == includeIn120kList &&
        other.isCustom == isCustom &&
        other.createdAt.toUtc() == createdAt.toUtc() &&
        other.updatedAt.toUtc() == updatedAt.toUtc();
  }

  @override
  int get hashCode => Object.hash(
    id,
    catalogKey,
    name,
    category,
    oemCode,
    aftermarketEquivalents,
    specDetail,
    defaultQuantity,
    unitLabel,
    referencePricePen,
    lastPaidPricePen,
    preferredBrand,
    buyingTip,
    linkedPlanTemplateKey,
    includeIn120kList,
    isCustom,
    createdAt.toUtc(),
    updatedAt.toUtc(),
  );

  @override
  String toString() =>
      'SparePartItem(id: $id, name: $name, oemCode: $oemCode, refPrice: $referencePricePen)';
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

double _requireDouble(Map<String, dynamic> json, String key) {
  final Object? value = json[key];
  if (value is num) return value.toDouble();
  throw FormatException('Campo "$key" inválido o faltante (se esperaba número).');
}

double? _nullableDouble(Map<String, dynamic> json, String key) {
  final Object? value = json[key];
  if (value == null) return null;
  if (value is num) return value.toDouble();
  throw FormatException('Campo "$key" inválido (se esperaba número o null).');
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
