import 'package:garage/domain/models/enums.dart';

/// Append-only odometer checkpoint persisted at
/// `users/{uid}/vehicles/{vehicleId}/odometerLogs/{logId}`.
class OdometerLog {
  /// Exact keys stored inside a Firestore `odometerLogs/{logId}` document.
  static const Set<String> firestoreFields = <String>{
    'date',
    'odometerKm',
    'source',
    'createdAt',
  };

  /// Firestore document ID.
  final String id;

  /// Calendar date of the reading.
  final DateTime date;

  /// Recorded odometer reading in kilometers (`0..2000000`).
  final int odometerKm;

  /// Origin of this reading (`manual`, `maintenance`, `onboarding`, `import`).
  final OdometerLogSource source;

  /// Creation timestamp (immutable).
  final DateTime createdAt;

  /// Creates an immutable [OdometerLog].
  const OdometerLog({
    required this.id,
    required this.date,
    required this.odometerKm,
    this.source = OdometerLogSource.manual,
    required this.createdAt,
  });

  /// Returns a copy with selectively updated fields.
  OdometerLog copyWith({
    String? id,
    DateTime? date,
    int? odometerKm,
    OdometerLogSource? source,
    DateTime? createdAt,
  }) {
    return OdometerLog(
      id: id ?? this.id,
      date: date ?? this.date,
      odometerKm: odometerKm ?? this.odometerKm,
      source: source ?? this.source,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  /// Serializes to JSON including `'id'` and all 4 Firestore fields.
  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'date': date.toUtc().toIso8601String(),
      'odometerKm': odometerKm,
      'source': source.toWire(),
      'createdAt': createdAt.toUtc().toIso8601String(),
    };
  }

  /// Deserializes from JSON, using [idOverride] when reading Firestore docs.
  factory OdometerLog.fromJson(
    Map<String, dynamic> json, {
    String? idOverride,
  }) {
    return OdometerLog(
      id: idOverride ?? _requireString(json, 'id'),
      date: _requireUtcDateTime(json, 'date'),
      odometerKm: _requireInt(json, 'odometerKm'),
      source: OdometerLogSource.fromWire(_requireString(json, 'source')),
      createdAt: _requireUtcDateTime(json, 'createdAt'),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is OdometerLog &&
        other.id == id &&
        other.date.toUtc() == date.toUtc() &&
        other.odometerKm == odometerKm &&
        other.source == source &&
        other.createdAt.toUtc() == createdAt.toUtc();
  }

  @override
  int get hashCode =>
      Object.hash(id, date.toUtc(), odometerKm, source, createdAt.toUtc());

  @override
  String toString() =>
      'OdometerLog(id: $id, date: $date, odometerKm: $odometerKm, '
      'source: ${source.wireValue})';
}

String _requireString(Map<String, dynamic> json, String key) {
  final Object? value = json[key];
  if (value is String) return value;
  throw FormatException('Campo "$key" inválido o faltante (se esperaba texto).');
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
