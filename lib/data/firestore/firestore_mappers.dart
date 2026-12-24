import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:garage/domain/models/enums.dart';
import 'package:garage/domain/models/maintenance_part.dart';
import 'package:garage/domain/models/maintenance_plan_item.dart';
import 'package:garage/domain/models/maintenance_record.dart';
import 'package:garage/domain/models/odometer_log.dart';
import 'package:garage/domain/models/user_preferences.dart';
import 'package:garage/domain/models/vehicle.dart';

/// Lossless Firestore `Timestamp` and document-map mappers for all 5 Firestore
/// entities plus nested [MaintenancePart].
///
/// Guarantees:
/// - Exact 1:1 field-set parity with `*.firestoreFields` & `MaintenancePart.wireFields`.
/// - Excludes `'id'` from the 4 subcollection document maps (uses `doc.id` on read).
/// - Emits explicit `null` for nullable [MaintenancePlanItem] fields.
/// - Normalizes all timestamps to millisecond-precision UTC via
///   `Timestamp.fromMillisecondsSinceEpoch(dt.toUtc().millisecondsSinceEpoch)`
///   on write and `DateTime.fromMillisecondsSinceEpoch(..., isUtc: true)` on
///   read so Android VM (microsecond) and Flutter Web (millisecond) produce
///   bit-for-bit identical timestamps and timezone differences never skew dates.
/// - Safely decodes WASM/JS whole-number doubles and `List<dynamic>` fields.
/// - Preserves monetary fields verbatim on read so validators can detect tampering.
abstract final class FirestoreMappers {
  /// Encodes a [DateTime] into a millisecond-precision UTC Firestore [Timestamp]
  /// so Android VM and Flutter Web always serialize bit-for-bit identical values.
  static Timestamp toTimestamp(DateTime value) =>
      Timestamp.fromMillisecondsSinceEpoch(value.toUtc().millisecondsSinceEpoch);

  /// Encodes a nullable [DateTime] into a nullable millisecond-precision UTC
  /// Firestore [Timestamp].
  static Timestamp? toNullableTimestamp(DateTime? value) =>
      value == null ? null : toTimestamp(value);

  /// Decodes a Firestore [Timestamp] (or defensive [DateTime]) into a
  /// millisecond-precision UTC [DateTime].
  static DateTime fromTimestamp(Object? value, String fieldName) {
    if (value is Timestamp) {
      return DateTime.fromMillisecondsSinceEpoch(
        value.millisecondsSinceEpoch,
        isUtc: true,
      );
    }
    if (value is DateTime) {
      return DateTime.fromMillisecondsSinceEpoch(
        value.toUtc().millisecondsSinceEpoch,
        isUtc: true,
      );
    }
    throw FormatException(
      'Campo "$fieldName" inválido o faltante (se esperaba Timestamp).',
    );
  }

  /// Decodes a nullable Firestore [Timestamp] into a nullable UTC [DateTime].
  static DateTime? fromNullableTimestamp(Object? value, String fieldName) {
    if (value == null) return null;
    return fromTimestamp(value, fieldName);
  }

  // ---------------------------------------------------------------------------
  // UserPreferences (`users/{uid}`)
  // ---------------------------------------------------------------------------

  /// Encodes [UserPreferences] into exact `UserPreferences.firestoreFields` (12 keys).
  static Map<String, dynamic> userPreferencesToFirestore(
    UserPreferences prefs,
  ) {
    return <String, dynamic>{
      'uid': prefs.uid,
      'currency': prefs.currency,
      'distanceUnit': prefs.distanceUnit,
      'kmThreshold': prefs.kmThreshold,
      'daysThreshold': prefs.daysThreshold,
      'odometerReminderDays': prefs.odometerReminderDays,
      'defaultKmPerDay': prefs.defaultKmPerDay,
      'themeMode': prefs.themeMode.toWire(),
      'notificationsEnabled': prefs.notificationsEnabled,
      'onboardingCompleted': prefs.onboardingCompleted,
      'createdAt': toTimestamp(prefs.createdAt),
      'updatedAt': toTimestamp(prefs.updatedAt),
    };
  }

  /// Decodes a Firestore `users/{uid}` map into [UserPreferences].
  static UserPreferences userPreferencesFromFirestore(
    Map<String, dynamic> data, {
    String? uidOverride,
  }) {
    final String uid = data.containsKey('uid')
        ? _requireString(data, 'uid')
        : (uidOverride ?? _requireString(data, 'uid'));
    return UserPreferences(
      uid: uid,
      currency: _requireString(data, 'currency'),
      distanceUnit: _requireString(data, 'distanceUnit'),
      kmThreshold: _requireInt(data, 'kmThreshold'),
      daysThreshold: _requireInt(data, 'daysThreshold'),
      odometerReminderDays: _requireInt(data, 'odometerReminderDays'),
      defaultKmPerDay: _requireDouble(data, 'defaultKmPerDay'),
      themeMode: AppThemePreference.fromWire(_requireString(data, 'themeMode')),
      notificationsEnabled: _requireBool(data, 'notificationsEnabled'),
      onboardingCompleted: _requireBool(data, 'onboardingCompleted'),
      createdAt: fromTimestamp(data['createdAt'], 'createdAt'),
      updatedAt: fromTimestamp(data['updatedAt'], 'updatedAt'),
    );
  }

  // ---------------------------------------------------------------------------
  // Vehicle (`users/{uid}/vehicles/{vehicleId}`)
  // ---------------------------------------------------------------------------

  /// Encodes [Vehicle] into exact `Vehicle.firestoreFields` (18 keys, excluding `'id'`).
  static Map<String, dynamic> vehicleToFirestore(Vehicle vehicle) {
    return <String, dynamic>{
      'make': vehicle.make,
      'model': vehicle.model,
      'trim': vehicle.trim,
      'yearFabrication': vehicle.yearFabrication,
      'yearModel': vehicle.yearModel,
      'color': vehicle.color,
      'fuelType': vehicle.fuelType,
      'engineCode': vehicle.engineCode,
      'transmission': vehicle.transmission,
      'plate': vehicle.plate,
      'vin': vehicle.vin,
      'engineSerial': vehicle.engineSerial,
      'currentOdometerKm': vehicle.currentOdometerKm,
      'lastOdometerDate': toTimestamp(vehicle.lastOdometerDate),
      'avgKmPerDay': vehicle.avgKmPerDay,
      'baselineCompleted': vehicle.baselineCompleted,
      'createdAt': toTimestamp(vehicle.createdAt),
      'updatedAt': toTimestamp(vehicle.updatedAt),
    };
  }

  /// Decodes a Firestore `vehicles/{vehicleId}` document into [Vehicle].
  static Vehicle vehicleFromFirestore(String id, Map<String, dynamic> data) {
    return Vehicle(
      id: id,
      make: _requireString(data, 'make'),
      model: _requireString(data, 'model'),
      trim: _optionalString(data, 'trim'),
      yearFabrication: _requireInt(data, 'yearFabrication'),
      yearModel: _requireInt(data, 'yearModel'),
      color: _optionalString(data, 'color'),
      fuelType: _requireString(data, 'fuelType'),
      engineCode: _optionalString(data, 'engineCode'),
      transmission: _optionalString(data, 'transmission'),
      plate: _optionalString(data, 'plate'),
      vin: _optionalString(data, 'vin'),
      engineSerial: _optionalString(data, 'engineSerial'),
      currentOdometerKm: _requireInt(data, 'currentOdometerKm'),
      lastOdometerDate: fromTimestamp(
        data['lastOdometerDate'],
        'lastOdometerDate',
      ),
      avgKmPerDay: _requireDouble(data, 'avgKmPerDay'),
      baselineCompleted: _requireBool(data, 'baselineCompleted'),
      createdAt: fromTimestamp(data['createdAt'], 'createdAt'),
      updatedAt: fromTimestamp(data['updatedAt'], 'updatedAt'),
    );
  }

  // ---------------------------------------------------------------------------
  // MaintenancePlanItem (`.../maintenancePlan/{itemId}`)
  // ---------------------------------------------------------------------------

  /// Encodes [MaintenancePlanItem] into exact `MaintenancePlanItem.firestoreFields`
  /// (14 keys, excluding `'id'`, emitting explicit `null` for unset nullable fields).
  static Map<String, dynamic> planItemToFirestore(MaintenancePlanItem item) {
    return <String, dynamic>{
      'templateKey': item.templateKey,
      'name': item.name,
      'category': item.category.toWire(),
      'actionType': item.actionType.toWire(),
      'intervalKm': item.intervalKm,
      'intervalMonths': item.intervalMonths,
      'specNote': item.specNote,
      'criticality': item.criticality.toWire(),
      'lastDoneKm': item.lastDoneKm,
      'lastDoneDate': toNullableTimestamp(item.lastDoneDate),
      'active': item.active,
      'sortOrder': item.sortOrder,
      'createdAt': toTimestamp(item.createdAt),
      'updatedAt': toTimestamp(item.updatedAt),
    };
  }

  /// Decodes a Firestore `maintenancePlan/{itemId}` document into [MaintenancePlanItem].
  static MaintenancePlanItem planItemFromFirestore(
    String id,
    Map<String, dynamic> data,
  ) {
    return MaintenancePlanItem(
      id: id,
      templateKey: _nullableString(data, 'templateKey'),
      name: _requireString(data, 'name'),
      category: MaintenanceCategory.fromWire(_requireString(data, 'category')),
      actionType: MaintenanceActionType.fromWire(
        _requireString(data, 'actionType'),
      ),
      intervalKm: _nullableInt(data, 'intervalKm'),
      intervalMonths: _nullableInt(data, 'intervalMonths'),
      specNote: _optionalString(data, 'specNote'),
      criticality: Criticality.fromWire(_requireString(data, 'criticality')),
      lastDoneKm: _nullableInt(data, 'lastDoneKm'),
      lastDoneDate: fromNullableTimestamp(data['lastDoneDate'], 'lastDoneDate'),
      active: _requireBool(data, 'active'),
      sortOrder: _requireInt(data, 'sortOrder'),
      createdAt: fromTimestamp(data['createdAt'], 'createdAt'),
      updatedAt: fromTimestamp(data['updatedAt'], 'updatedAt'),
    );
  }

  // ---------------------------------------------------------------------------
  // MaintenancePart (nested inside `maintenanceRecords/{recordId}.parts`)
  // ---------------------------------------------------------------------------

  /// Encodes [MaintenancePart] into exact `MaintenancePart.wireFields` (6 keys).
  static Map<String, dynamic> partToFirestore(MaintenancePart part) {
    return <String, dynamic>{
      'name': part.name,
      'brand': part.brand,
      'partNumber': part.partNumber,
      'quantity': part.quantity,
      'unitCost': part.unitCost,
      'subtotal': part.subtotal,
    };
  }

  /// Decodes a Firestore map entry into [MaintenancePart], preserving monetary
  /// fields verbatim so domain validators catch tampered values.
  static MaintenancePart partFromFirestore(Map<String, dynamic> data) {
    return MaintenancePart(
      name: _requireString(data, 'name'),
      brand: _optionalString(data, 'brand'),
      partNumber: _optionalString(data, 'partNumber'),
      quantity: _requireDouble(data, 'quantity'),
      unitCost: _requireDouble(data, 'unitCost'),
      subtotal: _requireDouble(data, 'subtotal'),
    );
  }

  // ---------------------------------------------------------------------------
  // MaintenanceRecord (`.../maintenanceRecords/{recordId}`)
  // ---------------------------------------------------------------------------

  /// Encodes [MaintenanceRecord] into exact `MaintenanceRecord.firestoreFields`
  /// (14 keys, excluding `'id'`).
  static Map<String, dynamic> recordToFirestore(MaintenanceRecord record) {
    return <String, dynamic>{
      'date': toTimestamp(record.date),
      'odometerKm': record.odometerKm,
      'type': record.type.toWire(),
      'category': record.category.toWire(),
      'title': record.title,
      'workshop': record.workshop,
      'laborCost': record.laborCost,
      'partsCost': record.partsCost,
      'totalCost': record.totalCost,
      'parts': record.parts.map(partToFirestore).toList(growable: false),
      'linkedPlanItemIds': List<String>.from(record.linkedPlanItemIds),
      'notes': record.notes,
      'createdAt': toTimestamp(record.createdAt),
      'updatedAt': toTimestamp(record.updatedAt),
    };
  }

  /// Decodes a Firestore `maintenanceRecords/{recordId}` document into
  /// [MaintenanceRecord], preserving monetary values verbatim.
  static MaintenanceRecord recordFromFirestore(
    String id,
    Map<String, dynamic> data,
  ) {
    final Object? rawParts = data['parts'];
    if (rawParts is! List<dynamic>) {
      throw const FormatException(
        'Campo "parts" inválido o faltante (se esperaba lista).',
      );
    }
    final List<MaintenancePart> parsedParts = <MaintenancePart>[];
    for (int i = 0; i < rawParts.length; i++) {
      final Object? entry = rawParts[i];
      if (entry is! Map<dynamic, dynamic>) {
        throw FormatException(
          'Elemento parts[$i] inválido (se esperaba mapa).',
        );
      }
      final Map<String, dynamic> partMap = _castStringKeyMap(
        entry,
        'parts[$i]',
      );
      parsedParts.add(partFromFirestore(partMap));
    }

    final Object? rawLinked = data['linkedPlanItemIds'];
    if (rawLinked is! List<dynamic>) {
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

    return MaintenanceRecord(
      id: id,
      date: fromTimestamp(data['date'], 'date'),
      odometerKm: _requireInt(data, 'odometerKm'),
      type: MaintenanceRecordType.fromWire(_requireString(data, 'type')),
      category: MaintenanceCategory.fromWire(_requireString(data, 'category')),
      title: _requireString(data, 'title'),
      workshop: _optionalString(data, 'workshop'),
      laborCost: _requireDouble(data, 'laborCost'),
      partsCost: _requireDouble(data, 'partsCost'),
      totalCost: _requireDouble(data, 'totalCost'),
      parts: List<MaintenancePart>.unmodifiable(parsedParts),
      linkedPlanItemIds: List<String>.unmodifiable(parsedLinked),
      notes: _optionalString(data, 'notes'),
      createdAt: fromTimestamp(data['createdAt'], 'createdAt'),
      updatedAt: fromTimestamp(data['updatedAt'], 'updatedAt'),
    );
  }

  // ---------------------------------------------------------------------------
  // OdometerLog (`.../odometerLogs/{logId}`)
  // ---------------------------------------------------------------------------

  /// Encodes [OdometerLog] into exact `OdometerLog.firestoreFields`
  /// (4 keys, excluding `'id'`).
  static Map<String, dynamic> odometerLogToFirestore(OdometerLog log) {
    return <String, dynamic>{
      'date': toTimestamp(log.date),
      'odometerKm': log.odometerKm,
      'source': log.source.toWire(),
      'createdAt': toTimestamp(log.createdAt),
    };
  }

  /// Decodes a Firestore `odometerLogs/{logId}` document into [OdometerLog].
  static OdometerLog odometerLogFromFirestore(
    String id,
    Map<String, dynamic> data,
  ) {
    return OdometerLog(
      id: id,
      date: fromTimestamp(data['date'], 'date'),
      odometerKm: _requireInt(data, 'odometerKm'),
      source: OdometerLogSource.fromWire(_requireString(data, 'source')),
      createdAt: fromTimestamp(data['createdAt'], 'createdAt'),
    );
  }
}

Map<String, dynamic> _castStringKeyMap(
  Map<dynamic, dynamic> raw,
  String fieldName,
) {
  final Map<String, dynamic> result = <String, dynamic>{};
  for (final MapEntry<dynamic, dynamic> entry in raw.entries) {
    if (entry.key is! String) {
      throw FormatException(
        'Clave inválida en "$fieldName" (se esperaba texto).',
      );
    }
    result[entry.key as String] = entry.value;
  }
  return result;
}

String _requireString(Map<String, dynamic> map, String key) {
  final Object? value = map[key];
  if (value is String) return value;
  throw FormatException('Campo "$key" inválido o faltante (se esperaba texto).');
}

String _optionalString(Map<String, dynamic> map, String key) {
  final Object? value = map[key];
  if (value == null) return '';
  if (value is String) return value;
  throw FormatException('Campo "$key" inválido (se esperaba texto).');
}

String? _nullableString(Map<String, dynamic> map, String key) {
  final Object? value = map[key];
  if (value == null) return null;
  if (value is String) return value;
  throw FormatException('Campo "$key" inválido (se esperaba texto o null).');
}

const double _minSafeExactIntDouble = -9007199254740992.0;
const double _maxSafeExactIntDouble = 9007199254740992.0;

int _requireInt(Map<String, dynamic> map, String key) {
  final Object? value = map[key];
  if (value is int) return value;
  if (value is num &&
      value.isFinite &&
      value >= _minSafeExactIntDouble &&
      value <= _maxSafeExactIntDouble &&
      value == value.truncateToDouble()) {
    return value.toInt();
  }
  throw FormatException(
    'Campo "$key" inválido o faltante (se esperaba entero).',
  );
}

int? _nullableInt(Map<String, dynamic> map, String key) {
  final Object? value = map[key];
  if (value == null) return null;
  return _requireInt(map, key);
}

double _requireDouble(Map<String, dynamic> map, String key) {
  final Object? value = map[key];
  if (value is num) return value.toDouble();
  throw FormatException(
    'Campo "$key" inválido o faltante (se esperaba número).',
  );
}

bool _requireBool(Map<String, dynamic> map, String key) {
  final Object? value = map[key];
  if (value is bool) return value;
  throw FormatException(
    'Campo "$key" inválido o faltante (se esperaba booleano).',
  );
}
