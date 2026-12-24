import 'package:garage/config/app_constants.dart';
import 'package:garage/domain/models/enums.dart';
import 'package:garage/domain/models/maintenance_part.dart';

/// Bi-combustible GLP / Gasoline fill-up record persisted at
/// `users/{uid}/vehicles/{vehicleId}/fuelLogs/{fuelLogId}`.
class FuelLog {
  /// Exact keys stored inside a Firestore `fuelLogs/{fuelLogId}` document.
  static const Set<String> firestoreFields = <String>{
    'date',
    'odometerKm',
    'fuelKind',
    'octane',
    'volumeGallons',
    'inputUnit',
    'totalCost',
    'pricePerGallon',
    'fullTank',
    'station',
    'notes',
    'createdAt',
    'updatedAt',
  };

  /// Firestore document ID.
  final String id;

  /// Fill-up calendar date.
  final DateTime date;

  /// Vehicle odometer reading at the station in kilometers.
  final int odometerKm;

  /// Fuel type (`glp` or `gasoline`).
  final FuelKind fuelKind;

  /// Optional gasoline octane label (e.g., `'Regular'`, `'Premium'`, `'95'`).
  final String octane;

  /// Fuel volume normalized to US gallons.
  final double volumeGallons;

  /// Original input unit used by the user (`gal` or `l`).
  final FuelVolumeUnit inputUnit;

  /// Total cost paid in the user's currency (`PEN` default).
  final double totalCost;

  /// Derived unit price per US gallon.
  final double pricePerGallon;

  /// Whether the tank was filled to automatic pump shutoff.
  final bool fullTank;

  /// Optional service station (grifo) name.
  final String station;

  /// Optional fill-up notes.
  final String notes;

  /// Creation timestamp (immutable).
  final DateTime createdAt;

  /// Last update timestamp.
  final DateTime updatedAt;

  /// Creates an immutable [FuelLog] preserving exact passed values.
  const FuelLog({
    required this.id,
    required this.date,
    required this.odometerKm,
    required this.fuelKind,
    this.octane = '',
    required this.volumeGallons,
    this.inputUnit = FuelVolumeUnit.gallons,
    required this.totalCost,
    required this.pricePerGallon,
    this.fullTank = true,
    this.station = '',
    this.notes = '',
    required this.createdAt,
    required this.updatedAt,
  });

  /// Creates a [FuelLog] normalizing volume to US gallons and auto-computing
  /// [pricePerGallon] rounded to 2 decimals.
  factory FuelLog.create({
    required String id,
    required DateTime date,
    required int odometerKm,
    required FuelKind fuelKind,
    String octane = '',
    required double volumeGallons,
    FuelVolumeUnit inputUnit = FuelVolumeUnit.gallons,
    required double totalCost,
    bool fullTank = true,
    String station = '',
    String notes = '',
    required DateTime createdAt,
    DateTime? updatedAt,
  }) {
    final double normalizedVol = (volumeGallons * 1000.0).roundToDouble() / 1000.0;
    final double normalizedTotal = round2(totalCost);
    final double computedUnitPrice = normalizedVol > 0
        ? round2(normalizedTotal / normalizedVol)
        : 0.0;
    return FuelLog(
      id: id,
      date: date,
      odometerKm: odometerKm,
      fuelKind: fuelKind,
      octane: fuelKind == FuelKind.glp ? '' : octane,
      volumeGallons: normalizedVol,
      inputUnit: inputUnit,
      totalCost: normalizedTotal,
      pricePerGallon: computedUnitPrice,
      fullTank: fullTank,
      station: station,
      notes: notes,
      createdAt: createdAt,
      updatedAt: updatedAt ?? createdAt,
    );
  }

  /// Fuel volume converted to liters.
  double get volumeLiters => volumeGallons * AppConstants.litersPerUsGallon;

  /// Derived price per liter.
  double get pricePerLiter =>
      volumeLiters > 0 ? totalCost / volumeLiters : 0.0;

  /// Returns a copy with selectively updated fields.
  FuelLog copyWith({
    String? id,
    DateTime? date,
    int? odometerKm,
    FuelKind? fuelKind,
    String? octane,
    double? volumeGallons,
    FuelVolumeUnit? inputUnit,
    double? totalCost,
    double? pricePerGallon,
    bool? fullTank,
    String? station,
    String? notes,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    final double nextVol = volumeGallons ?? this.volumeGallons;
    final double nextTotal = totalCost ?? this.totalCost;
    final double nextPrice = pricePerGallon ??
        ((volumeGallons != null || totalCost != null) && nextVol > 0
            ? round2(nextTotal / nextVol)
            : this.pricePerGallon);
    return FuelLog(
      id: id ?? this.id,
      date: date ?? this.date,
      odometerKm: odometerKm ?? this.odometerKm,
      fuelKind: fuelKind ?? this.fuelKind,
      octane: octane ?? this.octane,
      volumeGallons: nextVol,
      inputUnit: inputUnit ?? this.inputUnit,
      totalCost: nextTotal,
      pricePerGallon: nextPrice,
      fullTank: fullTank ?? this.fullTank,
      station: station ?? this.station,
      notes: notes ?? this.notes,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  /// Serializes to JSON including `'id'` and all 13 Firestore fields.
  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'date': date.toUtc().toIso8601String(),
      'odometerKm': odometerKm,
      'fuelKind': fuelKind.toWire(),
      'octane': octane,
      'volumeGallons': volumeGallons,
      'inputUnit': inputUnit.toWire(),
      'totalCost': totalCost,
      'pricePerGallon': pricePerGallon,
      'fullTank': fullTank,
      'station': station,
      'notes': notes,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'updatedAt': updatedAt.toUtc().toIso8601String(),
    };
  }

  /// Deserializes from JSON, preserving monetary values verbatim.
  factory FuelLog.fromJson(
    Map<String, dynamic> json, {
    String? idOverride,
  }) {
    return FuelLog(
      id: idOverride ?? _requireString(json, 'id'),
      date: _requireUtcDateTime(json, 'date'),
      odometerKm: _requireInt(json, 'odometerKm'),
      fuelKind: FuelKind.fromWire(_requireString(json, 'fuelKind')),
      octane: _optionalString(json, 'octane'),
      volumeGallons: _requireDouble(json, 'volumeGallons'),
      inputUnit: FuelVolumeUnit.fromWire(_requireString(json, 'inputUnit')),
      totalCost: _requireDouble(json, 'totalCost'),
      pricePerGallon: _requireDouble(json, 'pricePerGallon'),
      fullTank: _requireBool(json, 'fullTank'),
      station: _optionalString(json, 'station'),
      notes: _optionalString(json, 'notes'),
      createdAt: _requireUtcDateTime(json, 'createdAt'),
      updatedAt: _requireUtcDateTime(json, 'updatedAt'),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is FuelLog &&
        other.id == id &&
        other.date.toUtc() == date.toUtc() &&
        other.odometerKm == odometerKm &&
        other.fuelKind == fuelKind &&
        other.octane == octane &&
        other.volumeGallons == volumeGallons &&
        other.inputUnit == inputUnit &&
        other.totalCost == totalCost &&
        other.pricePerGallon == pricePerGallon &&
        other.fullTank == fullTank &&
        other.station == station &&
        other.notes == notes &&
        other.createdAt.toUtc() == createdAt.toUtc() &&
        other.updatedAt.toUtc() == updatedAt.toUtc();
  }

  @override
  int get hashCode => Object.hash(
    id,
    date.toUtc(),
    odometerKm,
    fuelKind,
    octane,
    volumeGallons,
    inputUnit,
    totalCost,
    pricePerGallon,
    fullTank,
    station,
    notes,
    createdAt.toUtc(),
    updatedAt.toUtc(),
  );

  @override
  String toString() =>
      'FuelLog(id: $id, fuelKind: ${fuelKind.wireValue}, odometerKm: $odometerKm, '
      'volumeGallons: $volumeGallons, totalCost: $totalCost, fullTank: $fullTank)';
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
