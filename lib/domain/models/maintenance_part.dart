/// Rounds a finite monetary or decimal value to 2 decimal places, normalizing
/// `-0.0` to `0.0`.
///
/// Non-finite values (`NaN`, `Infinity`, `-Infinity`) are returned unchanged so
/// domain validators can detect and reject them without throwing.
double round2(double value) {
  if (!value.isFinite) return value;
  final double scaled = value * 100.0;
  if (!scaled.isFinite) return value;
  final double rounded = scaled.roundToDouble() / 100.0;
  return rounded == 0 ? 0.0 : rounded;
}

/// Itemized replacement part or fluid entry nested inside a `MaintenanceRecord`.
///
/// Supports fractional quantities (e.g. `3.6` liters of 5W-30 motor oil).
class MaintenancePart {
  /// Exact keys stored inside each element of `maintenanceRecords.parts`.
  static const Set<String> wireFields = <String>{
    'name',
    'brand',
    'partNumber',
    'quantity',
    'unitCost',
    'subtotal',
  };

  /// Part or consumable name (e.g., `'Aceite sintético 5W-30 API SP'`).
  final String name;

  /// Optional brand (e.g., `'Kia Genuine'`, `'Liqui Moly'`).
  final String brand;

  /// Optional OEM or aftermarket part number.
  final String partNumber;

  /// Quantity consumed (`0.01..1000.0`, fractional allowed).
  final double quantity;

  /// Unit price in the user's currency (`0.0..1000000.0`).
  final double unitCost;

  /// Line subtotal (`round2(quantity * unitCost)`).
  final double subtotal;

  /// Creates an immutable [MaintenancePart] storing exact passed fields.
  const MaintenancePart({
    required this.name,
    this.brand = '',
    this.partNumber = '',
    this.quantity = 1.0,
    this.unitCost = 0.0,
    required this.subtotal,
  });

  /// Creates a [MaintenancePart] auto-computing `subtotal = round2(quantity * unitCost)`.
  factory MaintenancePart.create({
    required String name,
    String brand = '',
    String partNumber = '',
    double quantity = 1.0,
    double unitCost = 0.0,
  }) {
    return MaintenancePart(
      name: name,
      brand: brand,
      partNumber: partNumber,
      quantity: quantity,
      unitCost: unitCost,
      subtotal: computeSubtotal(quantity, unitCost),
    );
  }

  /// Computes `round2(quantity * unitCost)`.
  static double computeSubtotal(double quantity, double unitCost) =>
      round2(quantity * unitCost);

  /// Returns a copy, automatically recomputing [subtotal] when [quantity] or
  /// [unitCost] changes unless [subtotal] is explicitly provided.
  MaintenancePart copyWith({
    String? name,
    String? brand,
    String? partNumber,
    double? quantity,
    double? unitCost,
    double? subtotal,
  }) {
    final double nextQuantity = quantity ?? this.quantity;
    final double nextUnitCost = unitCost ?? this.unitCost;
    final double nextSubtotal =
        subtotal ??
        ((quantity != null || unitCost != null)
            ? computeSubtotal(nextQuantity, nextUnitCost)
            : this.subtotal);
    return MaintenancePart(
      name: name ?? this.name,
      brand: brand ?? this.brand,
      partNumber: partNumber ?? this.partNumber,
      quantity: nextQuantity,
      unitCost: nextUnitCost,
      subtotal: nextSubtotal,
    );
  }

  /// Serializes to JSON map.
  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'name': name,
      'brand': brand,
      'partNumber': partNumber,
      'quantity': quantity,
      'unitCost': unitCost,
      'subtotal': subtotal,
    };
  }

  /// Deserializes from JSON preserving [subtotal] verbatim so validators can
  /// detect tampered backup values.
  factory MaintenancePart.fromJson(Map<String, dynamic> json) {
    return MaintenancePart(
      name: _requireString(json, 'name'),
      brand: _optionalString(json, 'brand'),
      partNumber: _optionalString(json, 'partNumber'),
      quantity: _requireDouble(json, 'quantity'),
      unitCost: _requireDouble(json, 'unitCost'),
      subtotal: _requireDouble(json, 'subtotal'),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is MaintenancePart &&
        other.name == name &&
        other.brand == brand &&
        other.partNumber == partNumber &&
        other.quantity == quantity &&
        other.unitCost == unitCost &&
        other.subtotal == subtotal;
  }

  @override
  int get hashCode =>
      Object.hash(name, brand, partNumber, quantity, unitCost, subtotal);

  @override
  String toString() =>
      'MaintenancePart(name: $name, brand: $brand, partNumber: $partNumber, '
      'quantity: $quantity, unitCost: $unitCost, subtotal: $subtotal)';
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

double _requireDouble(Map<String, dynamic> json, String key) {
  final Object? value = json[key];
  if (value is num) return value.toDouble();
  throw FormatException('Campo "$key" inválido o faltante (se esperaba número).');
}
