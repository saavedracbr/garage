import 'package:garage/config/app_constants.dart';
import 'package:garage/domain/models/attachment_ref.dart';
import 'package:garage/domain/models/enums.dart';

/// Vehicle profile persisted at `users/{uid}/vehicles/{vehicleId}`.
///
/// PRIVACY: [plate], [vin], [engineSerial], [glpTankSerial],
/// [soatPolicyNumber], and [insurancePolicyNumber] MUST ALWAYS default to `''`.
/// Real vehicle identifiers belong exclusively in the authenticated user's
/// private Firestore workspace.
class Vehicle {
  /// Required Phase 1 keys stored in every `vehicles/{vehicleId}` document.
  static const Set<String> requiredFirestoreFields = <String>{
    'make',
    'model',
    'trim',
    'yearFabrication',
    'yearModel',
    'color',
    'fuelType',
    'engineCode',
    'transmission',
    'plate',
    'vin',
    'engineSerial',
    'currentOdometerKm',
    'lastOdometerDate',
    'avgKmPerDay',
    'baselineCompleted',
    'createdAt',
    'updatedAt',
  };

  /// All allowed keys stored inside a Firestore `vehicles/{vehicleId}` document
  /// (18 required Phase 1 keys + 11 optional Phase 2 keys).
  static const Set<String> firestoreFields = <String>{
    ...requiredFirestoreFields,
    'glpSystemBrand',
    'glpTankBrand',
    'glpTankSerial',
    'glpTankCapacityLiters',
    'glpTankManufactureDate',
    'soatProvider',
    'soatPolicyNumber',
    'insuranceProvider',
    'insurancePolicyNumber',
    'roadsidePhone',
    'vaultAttachments',
  };

  /// Firestore document ID (e.g., `'primary'`).
  final String id;

  /// Vehicle manufacturer (e.g., `'Kia'`).
  final String make;

  /// Vehicle model name (e.g., `'Rio Hatchback'`).
  final String model;

  /// Trim or generation variant (e.g., `'1.4 HB AT (UB)'`).
  final String trim;

  /// Manufacturing year (e.g., `2011`).
  final int yearFabrication;

  /// Model year (e.g., `2012`).
  final int yearModel;

  /// Exterior color label (e.g., `'Rojo Señal'`).
  final String color;

  /// Fuel configuration (e.g., `'Bi-combustible GLP'`).
  final String fuelType;

  /// Public engine code (e.g., `'Gamma 1.4L MPI G4FA'`).
  final String engineCode;

  /// Transmission description (e.g., `'Automática 4AT (A4CF1)'`).
  final String transmission;

  /// Private user-supplied license plate (always `''` by default).
  final String plate;

  /// Private user-supplied VIN (always `''` by default).
  final String vin;

  /// Private user-supplied engine serial number (always `''` by default).
  final String engineSerial;

  /// Current odometer reading in kilometers.
  final int currentOdometerKm;

  /// Date of the most recent odometer update.
  final DateTime lastOdometerDate;

  /// Estimated or default daily usage rate in `km/día`.
  final double avgKmPerDay;

  /// Whether the user has completed the initial baseline setup.
  final bool baselineCompleted;

  /// Optional private GLP reducer/system label (e.g., `'STAG AC R02'`).
  final String glpSystemBrand;

  /// Optional private GLP tank brand.
  final String glpTankBrand;

  /// Optional private GLP cylinder serial number (always `''` by default).
  final String glpTankSerial;

  /// Nominal GLP cylinder capacity in liters (default `42.0` L toroidal).
  final double glpTankCapacityLiters;

  /// Optional GLP cylinder manufacture date (used for cylinder lifecycle checks).
  final DateTime? glpTankManufactureDate;

  /// Optional SOAT insurer name.
  final String soatProvider;

  /// Optional private SOAT policy number (always `''` by default).
  final String soatPolicyNumber;

  /// Optional comprehensive insurance provider name.
  final String insuranceProvider;

  /// Optional private comprehensive policy number (always `''` by default).
  final String insurancePolicyNumber;

  /// Optional roadside assistance phone number.
  final String roadsidePhone;

  /// Optional legal document attachments stored in Cloud Storage (max 10).
  final List<AttachmentRef> vaultAttachments;

  /// Creation timestamp (immutable once created).
  final DateTime createdAt;

  /// Last update timestamp.
  final DateTime updatedAt;

  /// Creates an immutable [Vehicle] instance.
  const Vehicle({
    required this.id,
    required this.make,
    required this.model,
    this.trim = '',
    required this.yearFabrication,
    required this.yearModel,
    this.color = '',
    required this.fuelType,
    this.engineCode = '',
    this.transmission = '',
    this.plate = '',
    this.vin = '',
    this.engineSerial = '',
    required this.currentOdometerKm,
    required this.lastOdometerDate,
    this.avgKmPerDay = AppConstants.defaultKmPerDay,
    this.baselineCompleted = false,
    this.glpSystemBrand = '',
    this.glpTankBrand = '',
    this.glpTankSerial = '',
    this.glpTankCapacityLiters = AppConstants.defaultGlpTankCapacityLiters,
    this.glpTankManufactureDate,
    this.soatProvider = '',
    this.soatPolicyNumber = '',
    this.insuranceProvider = '',
    this.insurancePolicyNumber = '',
    this.roadsidePhone = '',
    this.vaultAttachments = const <AttachmentRef>[],
    required this.createdAt,
    required this.updatedAt,
  });

  /// Returns `true` when the user has entered a non-blank license plate.
  bool get hasPlate => plate.trim().isNotEmpty;

  /// Usable 80% GLP tank fill limit in liters (`~33.6 L` for a `42 L` tank).
  double get glpUsableTankLiters =>
      glpTankCapacityLiters * AppConstants.glpUsableFillRatio;

  /// Usable 80% GLP tank fill limit in US gallons (`~8.88 gal` for a `42 L` tank).
  double get glpUsableTankGallons =>
      glpUsableTankLiters / AppConstants.litersPerUsGallon;

  /// Friendly display title combining make, model, optional trim, and year.
  String get displayName =>
      trim.isEmpty ? '$make $model $yearModel' : '$make $model $trim ($yearModel)';

  /// Returns a copy with selectively updated fields.
  Vehicle copyWith({
    String? id,
    String? make,
    String? model,
    String? trim,
    int? yearFabrication,
    int? yearModel,
    String? color,
    String? fuelType,
    String? engineCode,
    String? transmission,
    String? plate,
    String? vin,
    String? engineSerial,
    int? currentOdometerKm,
    DateTime? lastOdometerDate,
    double? avgKmPerDay,
    bool? baselineCompleted,
    String? glpSystemBrand,
    String? glpTankBrand,
    String? glpTankSerial,
    double? glpTankCapacityLiters,
    DateTime? glpTankManufactureDate,
    bool clearGlpTankManufactureDate = false,
    String? soatProvider,
    String? soatPolicyNumber,
    String? insuranceProvider,
    String? insurancePolicyNumber,
    String? roadsidePhone,
    List<AttachmentRef>? vaultAttachments,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Vehicle(
      id: id ?? this.id,
      make: make ?? this.make,
      model: model ?? this.model,
      trim: trim ?? this.trim,
      yearFabrication: yearFabrication ?? this.yearFabrication,
      yearModel: yearModel ?? this.yearModel,
      color: color ?? this.color,
      fuelType: fuelType ?? this.fuelType,
      engineCode: engineCode ?? this.engineCode,
      transmission: transmission ?? this.transmission,
      plate: plate ?? this.plate,
      vin: vin ?? this.vin,
      engineSerial: engineSerial ?? this.engineSerial,
      currentOdometerKm: currentOdometerKm ?? this.currentOdometerKm,
      lastOdometerDate: lastOdometerDate ?? this.lastOdometerDate,
      avgKmPerDay: avgKmPerDay ?? this.avgKmPerDay,
      baselineCompleted: baselineCompleted ?? this.baselineCompleted,
      glpSystemBrand: glpSystemBrand ?? this.glpSystemBrand,
      glpTankBrand: glpTankBrand ?? this.glpTankBrand,
      glpTankSerial: glpTankSerial ?? this.glpTankSerial,
      glpTankCapacityLiters:
          glpTankCapacityLiters ?? this.glpTankCapacityLiters,
      glpTankManufactureDate: clearGlpTankManufactureDate
          ? null
          : (glpTankManufactureDate ?? this.glpTankManufactureDate),
      soatProvider: soatProvider ?? this.soatProvider,
      soatPolicyNumber: soatPolicyNumber ?? this.soatPolicyNumber,
      insuranceProvider: insuranceProvider ?? this.insuranceProvider,
      insurancePolicyNumber:
          insurancePolicyNumber ?? this.insurancePolicyNumber,
      roadsidePhone: roadsidePhone ?? this.roadsidePhone,
      vaultAttachments: List<AttachmentRef>.unmodifiable(
        vaultAttachments ?? this.vaultAttachments,
      ),
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  /// Serializes to JSON including `'id'` and all Firestore fields.
  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'make': make,
      'model': model,
      'trim': trim,
      'yearFabrication': yearFabrication,
      'yearModel': yearModel,
      'color': color,
      'fuelType': fuelType,
      'engineCode': engineCode,
      'transmission': transmission,
      'plate': plate,
      'vin': vin,
      'engineSerial': engineSerial,
      'currentOdometerKm': currentOdometerKm,
      'lastOdometerDate': lastOdometerDate.toUtc().toIso8601String(),
      'avgKmPerDay': avgKmPerDay,
      'baselineCompleted': baselineCompleted,
      'glpSystemBrand': glpSystemBrand,
      'glpTankBrand': glpTankBrand,
      'glpTankSerial': glpTankSerial,
      'glpTankCapacityLiters': glpTankCapacityLiters,
      'glpTankManufactureDate': glpTankManufactureDate
          ?.toUtc()
          .toIso8601String(),
      'soatProvider': soatProvider,
      'soatPolicyNumber': soatPolicyNumber,
      'insuranceProvider': insuranceProvider,
      'insurancePolicyNumber': insurancePolicyNumber,
      'roadsidePhone': roadsidePhone,
      'vaultAttachments': vaultAttachments
          .map((AttachmentRef a) => a.toJson())
          .toList(),
      'createdAt': createdAt.toUtc().toIso8601String(),
      'updatedAt': updatedAt.toUtc().toIso8601String(),
    };
  }

  /// Deserializes from JSON, tolerating missing Phase 2 fields for backward
  /// compatibility with Phase 1 documents and backups.
  factory Vehicle.fromJson(Map<String, dynamic> json, {String? idOverride}) {
    final List<AttachmentRef> parsedVault = <AttachmentRef>[];
    final Object? rawVault = json['vaultAttachments'];
    if (rawVault != null) {
      if (rawVault is! List) {
        throw const FormatException(
          'Campo "vaultAttachments" inválido (se esperaba lista).',
        );
      }
      for (int i = 0; i < rawVault.length; i++) {
        final Object? entry = rawVault[i];
        if (entry is! Map<String, dynamic>) {
          throw FormatException(
            'Elemento vaultAttachments[$i] inválido (se esperaba objeto JSON).',
          );
        }
        parsedVault.add(AttachmentRef.fromJson(entry));
      }
    }

    return Vehicle(
      id: idOverride ?? _requireString(json, 'id'),
      make: _requireString(json, 'make'),
      model: _requireString(json, 'model'),
      trim: _optionalString(json, 'trim'),
      yearFabrication: _requireInt(json, 'yearFabrication'),
      yearModel: _requireInt(json, 'yearModel'),
      color: _optionalString(json, 'color'),
      fuelType: _requireString(json, 'fuelType'),
      engineCode: _optionalString(json, 'engineCode'),
      transmission: _optionalString(json, 'transmission'),
      plate: _optionalString(json, 'plate'),
      vin: _optionalString(json, 'vin'),
      engineSerial: _optionalString(json, 'engineSerial'),
      currentOdometerKm: _requireInt(json, 'currentOdometerKm'),
      lastOdometerDate: _requireUtcDateTime(json, 'lastOdometerDate'),
      avgKmPerDay: _requireDouble(json, 'avgKmPerDay'),
      baselineCompleted: _requireBool(json, 'baselineCompleted'),
      glpSystemBrand: _optionalString(json, 'glpSystemBrand'),
      glpTankBrand: _optionalString(json, 'glpTankBrand'),
      glpTankSerial: _optionalString(json, 'glpTankSerial'),
      glpTankCapacityLiters: _optionalDouble(
        json,
        'glpTankCapacityLiters',
        AppConstants.defaultGlpTankCapacityLiters,
      ),
      glpTankManufactureDate: _nullableUtcDateTime(
        json,
        'glpTankManufactureDate',
      ),
      soatProvider: _optionalString(json, 'soatProvider'),
      soatPolicyNumber: _optionalString(json, 'soatPolicyNumber'),
      insuranceProvider: _optionalString(json, 'insuranceProvider'),
      insurancePolicyNumber: _optionalString(json, 'insurancePolicyNumber'),
      roadsidePhone: _optionalString(json, 'roadsidePhone'),
      vaultAttachments: List<AttachmentRef>.unmodifiable(parsedVault),
      createdAt: _requireUtcDateTime(json, 'createdAt'),
      updatedAt: _requireUtcDateTime(json, 'updatedAt'),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Vehicle &&
        other.id == id &&
        other.make == make &&
        other.model == model &&
        other.trim == trim &&
        other.yearFabrication == yearFabrication &&
        other.yearModel == yearModel &&
        other.color == color &&
        other.fuelType == fuelType &&
        other.engineCode == engineCode &&
        other.transmission == transmission &&
        other.plate == plate &&
        other.vin == vin &&
        other.engineSerial == engineSerial &&
        other.currentOdometerKm == currentOdometerKm &&
        other.lastOdometerDate.toUtc() == lastOdometerDate.toUtc() &&
        other.avgKmPerDay == avgKmPerDay &&
        other.baselineCompleted == baselineCompleted &&
        other.glpSystemBrand == glpSystemBrand &&
        other.glpTankBrand == glpTankBrand &&
        other.glpTankSerial == glpTankSerial &&
        other.glpTankCapacityLiters == glpTankCapacityLiters &&
        other.glpTankManufactureDate?.toUtc() ==
            glpTankManufactureDate?.toUtc() &&
        other.soatProvider == soatProvider &&
        other.soatPolicyNumber == soatPolicyNumber &&
        other.insuranceProvider == insuranceProvider &&
        other.insurancePolicyNumber == insurancePolicyNumber &&
        other.roadsidePhone == roadsidePhone &&
        _listEquals(other.vaultAttachments, vaultAttachments) &&
        other.createdAt.toUtc() == createdAt.toUtc() &&
        other.updatedAt.toUtc() == updatedAt.toUtc();
  }

  @override
  int get hashCode => Object.hashAll(<Object?>[
    id,
    make,
    model,
    trim,
    yearFabrication,
    yearModel,
    color,
    fuelType,
    engineCode,
    transmission,
    plate,
    vin,
    engineSerial,
    currentOdometerKm,
    lastOdometerDate.toUtc(),
    avgKmPerDay,
    baselineCompleted,
    glpSystemBrand,
    glpTankBrand,
    glpTankSerial,
    glpTankCapacityLiters,
    glpTankManufactureDate?.toUtc(),
    soatProvider,
    soatPolicyNumber,
    insuranceProvider,
    insurancePolicyNumber,
    roadsidePhone,
    Object.hashAll(vaultAttachments),
    createdAt.toUtc(),
    updatedAt.toUtc(),
  ]);

  @override
  String toString() =>
      'Vehicle(id: $id, displayName: $displayName, '
      'currentOdometerKm: $currentOdometerKm, avgKmPerDay: $avgKmPerDay, '
      'baselineCompleted: $baselineCompleted)';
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

double _optionalDouble(
  Map<String, dynamic> json,
  String key,
  double fallback,
) {
  final Object? value = json[key];
  if (value == null) return fallback;
  if (value is num) return value.toDouble();
  throw FormatException('Campo "$key" inválido (se esperaba número).');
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
