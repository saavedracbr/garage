import 'package:garage/config/app_constants.dart';
import 'package:garage/domain/models/check_item.dart';
import 'package:garage/domain/models/enums.dart';
import 'package:garage/domain/models/fuel_log.dart';
import 'package:garage/domain/models/maintenance_plan_item.dart';
import 'package:garage/domain/models/maintenance_record.dart';
import 'package:garage/domain/models/odometer_log.dart';
import 'package:garage/domain/models/spare_part_item.dart';
import 'package:garage/domain/models/user_preferences.dart';
import 'package:garage/domain/models/vehicle.dart';
import 'package:garage/domain/models/workshop.dart';

/// Structured validation error reported while parsing or validating a JSON backup.
class BackupValidationError {
  /// Dotted path to the offending JSON field (e.g., `'vehicle.currentOdometerKm'`).
  final String field;

  /// Clear Spanish (Perú) explanation for the user.
  final String message;

  /// Machine-readable error code.
  final String code;

  /// Creates an immutable [BackupValidationError].
  const BackupValidationError({
    required this.field,
    required this.message,
    this.code = 'validation_error',
  });

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is BackupValidationError &&
        other.field == field &&
        other.message == message &&
        other.code == code;
  }

  @override
  int get hashCode => Object.hash(field, message, code);

  @override
  String toString() =>
      'BackupValidationError(field: $field, code: $code, message: $message)';
}

/// Complete versioned JSON backup envelope for a user's vehicle workspace.
///
/// Supports reading both `schemaVersion: 1` (Phase 1) and `schemaVersion: 2`
/// (Phase 2). Always exports `schemaVersion: 2` by default. Note: backups store
/// lightweight attachment metadata/paths only (never embedded raw binaries).
class BackupBundle {
  /// Top-level envelope keys for legacy `schemaVersion: 1` backups.
  static const Set<String> envelopeFieldsV1 = <String>{
    'schemaVersion',
    'app',
    'exportedAt',
    'preferences',
    'vehicle',
    'maintenancePlan',
    'maintenanceRecords',
    'odometerLogs',
  };

  /// Top-level envelope keys for `schemaVersion: 2` backups.
  static const Set<String> envelopeFields = <String>{
    ...envelopeFieldsV1,
    'fuelLogs',
    'partCatalog',
    'checkItems',
    'workshops',
  };

  /// Backup schema version (`2`).
  final int schemaVersion;

  /// Application identifier (`'garage-saavedracbr'`).
  final String app;

  /// UTC timestamp when the backup was generated.
  final DateTime exportedAt;

  /// Persisted user preferences.
  final UserPreferences preferences;

  /// Primary vehicle profile.
  final Vehicle vehicle;

  /// Full list of maintenance plan items.
  final List<MaintenancePlanItem> maintenancePlan;

  /// Full list of maintenance records.
  final List<MaintenanceRecord> maintenanceRecords;

  /// Full list of odometer readings.
  final List<OdometerLog> odometerLogs;

  /// Full list of GLP / Gasoline fill-up logs.
  final List<FuelLog> fuelLogs;

  /// Full list of user custom/overridden spare part catalog entries.
  final List<SparePartItem> partCatalog;

  /// Full list of "Por revisar" check items.
  final List<CheckItem> checkItems;

  /// Full list of saved workshops and spare parts stores.
  final List<Workshop> workshops;

  /// Creates an immutable [BackupBundle].
  const BackupBundle({
    this.schemaVersion = AppConstants.backupSchemaVersion,
    this.app = AppConstants.backupAppIdentifier,
    required this.exportedAt,
    required this.preferences,
    required this.vehicle,
    required this.maintenancePlan,
    required this.maintenanceRecords,
    required this.odometerLogs,
    this.fuelLogs = const <FuelLog>[],
    this.partCatalog = const <SparePartItem>[],
    this.checkItems = const <CheckItem>[],
    this.workshops = const <Workshop>[],
  });

  /// Creates a [BackupBundle] wrapping all collections in unmodifiable lists.
  factory BackupBundle.create({
    int schemaVersion = AppConstants.backupSchemaVersion,
    String app = AppConstants.backupAppIdentifier,
    required DateTime exportedAt,
    required UserPreferences preferences,
    required Vehicle vehicle,
    required List<MaintenancePlanItem> maintenancePlan,
    required List<MaintenanceRecord> maintenanceRecords,
    required List<OdometerLog> odometerLogs,
    List<FuelLog> fuelLogs = const <FuelLog>[],
    List<SparePartItem> partCatalog = const <SparePartItem>[],
    List<CheckItem> checkItems = const <CheckItem>[],
    List<Workshop> workshops = const <Workshop>[],
  }) {
    return BackupBundle(
      schemaVersion: schemaVersion,
      app: app,
      exportedAt: exportedAt.toUtc(),
      preferences: preferences,
      vehicle: vehicle,
      maintenancePlan: List<MaintenancePlanItem>.unmodifiable(maintenancePlan),
      maintenanceRecords: List<MaintenanceRecord>.unmodifiable(
        maintenanceRecords,
      ),
      odometerLogs: List<OdometerLog>.unmodifiable(odometerLogs),
      fuelLogs: List<FuelLog>.unmodifiable(fuelLogs),
      partCatalog: List<SparePartItem>.unmodifiable(partCatalog),
      checkItems: List<CheckItem>.unmodifiable(checkItems),
      workshops: List<Workshop>.unmodifiable(workshops),
    );
  }

  /// Returns a copy with selectively updated fields.
  BackupBundle copyWith({
    int? schemaVersion,
    String? app,
    DateTime? exportedAt,
    UserPreferences? preferences,
    Vehicle? vehicle,
    List<MaintenancePlanItem>? maintenancePlan,
    List<MaintenanceRecord>? maintenanceRecords,
    List<OdometerLog>? odometerLogs,
    List<FuelLog>? fuelLogs,
    List<SparePartItem>? partCatalog,
    List<CheckItem>? checkItems,
    List<Workshop>? workshops,
  }) {
    return BackupBundle(
      schemaVersion: schemaVersion ?? this.schemaVersion,
      app: app ?? this.app,
      exportedAt: exportedAt ?? this.exportedAt,
      preferences: preferences ?? this.preferences,
      vehicle: vehicle ?? this.vehicle,
      maintenancePlan: List<MaintenancePlanItem>.unmodifiable(
        maintenancePlan ?? this.maintenancePlan,
      ),
      maintenanceRecords: List<MaintenanceRecord>.unmodifiable(
        maintenanceRecords ?? this.maintenanceRecords,
      ),
      odometerLogs: List<OdometerLog>.unmodifiable(
        odometerLogs ?? this.odometerLogs,
      ),
      fuelLogs: List<FuelLog>.unmodifiable(fuelLogs ?? this.fuelLogs),
      partCatalog: List<SparePartItem>.unmodifiable(
        partCatalog ?? this.partCatalog,
      ),
      checkItems: List<CheckItem>.unmodifiable(checkItems ?? this.checkItems),
      workshops: List<Workshop>.unmodifiable(workshops ?? this.workshops),
    );
  }

  /// Serializes the full envelope to JSON with ISO-8601 UTC timestamps.
  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'schemaVersion': schemaVersion,
      'app': app,
      'exportedAt': exportedAt.toUtc().toIso8601String(),
      'preferences': preferences.toJson(),
      'vehicle': vehicle.toJson(),
      'maintenancePlan': maintenancePlan
          .map((MaintenancePlanItem item) => item.toJson())
          .toList(),
      'maintenanceRecords': maintenanceRecords
          .map((MaintenanceRecord record) => record.toJson())
          .toList(),
      'odometerLogs': odometerLogs
          .map((OdometerLog log) => log.toJson())
          .toList(),
      'fuelLogs': fuelLogs.map((FuelLog f) => f.toJson()).toList(),
      'partCatalog': partCatalog.map((SparePartItem p) => p.toJson()).toList(),
      'checkItems': checkItems.map((CheckItem c) => c.toJson()).toList(),
      'workshops': workshops.map((Workshop w) => w.toJson()).toList(),
    };
  }

  /// Deserializes a [BackupBundle] from v1 or v2 decoded JSON.
  factory BackupBundle.fromJson(Map<String, dynamic> json) {
    final Object? rawPrefs = json['preferences'];
    if (rawPrefs is! Map<String, dynamic>) {
      throw const FormatException(
        'Sección "preferences" inválida o faltante (se esperaba objeto JSON).',
      );
    }
    final Object? rawVehicle = json['vehicle'];
    if (rawVehicle is! Map<String, dynamic>) {
      throw const FormatException(
        'Sección "vehicle" inválida o faltante (se esperaba objeto JSON).',
      );
    }
    final List<MaintenancePlanItem> plan = _parseList(
      json['maintenancePlan'],
      'maintenancePlan',
      MaintenancePlanItem.fromJson,
      required: true,
    );
    final List<MaintenanceRecord> records = _parseList(
      json['maintenanceRecords'],
      'maintenanceRecords',
      MaintenanceRecord.fromJson,
      required: true,
    );
    final List<OdometerLog> logs = _parseList(
      json['odometerLogs'],
      'odometerLogs',
      OdometerLog.fromJson,
      required: true,
    );
    final List<FuelLog> fuel = _parseList(
      json['fuelLogs'],
      'fuelLogs',
      FuelLog.fromJson,
      required: false,
    );
    final List<SparePartItem> parts = _parseList(
      json['partCatalog'],
      'partCatalog',
      SparePartItem.fromJson,
      required: false,
    );
    final List<CheckItem> checks = _parseList(
      json['checkItems'],
      'checkItems',
      CheckItem.fromJson,
      required: false,
    );
    final List<Workshop> shops = _parseList(
      json['workshops'],
      'workshops',
      Workshop.fromJson,
      required: false,
    );

    return BackupBundle(
      schemaVersion: _requireInt(json, 'schemaVersion'),
      app: _requireString(json, 'app'),
      exportedAt: _requireUtcDateTime(json, 'exportedAt'),
      preferences: UserPreferences.fromJson(rawPrefs),
      vehicle: Vehicle.fromJson(rawVehicle),
      maintenancePlan: List<MaintenancePlanItem>.unmodifiable(plan),
      maintenanceRecords: List<MaintenanceRecord>.unmodifiable(records),
      odometerLogs: List<OdometerLog>.unmodifiable(logs),
      fuelLogs: List<FuelLog>.unmodifiable(fuel),
      partCatalog: List<SparePartItem>.unmodifiable(parts),
      checkItems: List<CheckItem>.unmodifiable(checks),
      workshops: List<Workshop>.unmodifiable(shops),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is BackupBundle &&
        other.schemaVersion == schemaVersion &&
        other.app == app &&
        other.exportedAt.toUtc() == exportedAt.toUtc() &&
        other.preferences == preferences &&
        other.vehicle == vehicle &&
        _listEquals(other.maintenancePlan, maintenancePlan) &&
        _listEquals(other.maintenanceRecords, maintenanceRecords) &&
        _listEquals(other.odometerLogs, odometerLogs) &&
        _listEquals(other.fuelLogs, fuelLogs) &&
        _listEquals(other.partCatalog, partCatalog) &&
        _listEquals(other.checkItems, checkItems) &&
        _listEquals(other.workshops, workshops);
  }

  @override
  int get hashCode => Object.hash(
    schemaVersion,
    app,
    exportedAt.toUtc(),
    preferences,
    vehicle,
    Object.hashAll(maintenancePlan),
    Object.hashAll(maintenanceRecords),
    Object.hashAll(odometerLogs),
    Object.hashAll(fuelLogs),
    Object.hashAll(partCatalog),
    Object.hashAll(checkItems),
    Object.hashAll(workshops),
  );

  @override
  String toString() =>
      'BackupBundle(schemaVersion: $schemaVersion, app: $app, '
      'plan: ${maintenancePlan.length}, records: ${maintenanceRecords.length}, '
      'odometerLogs: ${odometerLogs.length}, fuelLogs: ${fuelLogs.length}, '
      'partCatalog: ${partCatalog.length}, checkItems: ${checkItems.length}, '
      'workshops: ${workshops.length})';
}

/// Result of parsing and validating a backup JSON payload.
class BackupParseResult {
  /// Validated backup bundle, or `null` when validation failed.
  final BackupBundle? bundle;

  /// Non-empty list of Spanish validation errors when [isValid] is `false`.
  final List<BackupValidationError> errors;

  /// Creates a successful parse result.
  const BackupParseResult.success(BackupBundle this.bundle)
    : errors = const <BackupValidationError>[];

  /// Creates a failed parse result with immutable [errors].
  BackupParseResult.failure(List<BackupValidationError> errors)
    : bundle = null,
      errors = List<BackupValidationError>.unmodifiable(errors);

  /// Whether parsing and domain validation succeeded cleanly.
  bool get isValid => bundle != null && errors.isEmpty;

  /// Whether one or more errors were detected.
  bool get hasErrors => !isValid;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is BackupParseResult &&
        other.bundle == bundle &&
        _listEquals(other.errors, errors);
  }

  @override
  int get hashCode => Object.hash(bundle, Object.hashAll(errors));

  @override
  String toString() => isValid
      ? 'BackupParseResult.success($bundle)'
      : 'BackupParseResult.failure(errors: ${errors.length})';
}

List<T> _parseList<T>(
  Object? raw,
  String key,
  T Function(Map<String, dynamic>) parser, {
  required bool required,
}) {
  if (raw == null) {
    if (!required) return <T>[];
    throw FormatException(
      'Sección "$key" inválida o faltante (se esperaba lista).',
    );
  }
  if (raw is! List) {
    throw FormatException('Sección "$key" inválida (se esperaba lista).');
  }
  final List<T> result = <T>[];
  for (int i = 0; i < raw.length; i++) {
    final Object? entry = raw[i];
    if (entry is! Map<String, dynamic>) {
      throw FormatException(
        'Elemento $key[$i] inválido (se esperaba objeto JSON).',
      );
    }
    result.add(parser(entry));
  }
  return result;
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
