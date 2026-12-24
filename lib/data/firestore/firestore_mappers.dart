import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:garage/config/app_constants.dart';
import 'package:garage/domain/models/attachment_ref.dart';
import 'package:garage/domain/models/check_item.dart';
import 'package:garage/domain/models/enums.dart';
import 'package:garage/domain/models/fuel_log.dart';
import 'package:garage/domain/models/maintenance_part.dart';
import 'package:garage/domain/models/maintenance_plan_item.dart';
import 'package:garage/domain/models/maintenance_record.dart';
import 'package:garage/domain/models/odometer_log.dart';
import 'package:garage/domain/models/spare_part_item.dart';
import 'package:garage/domain/models/user_preferences.dart';
import 'package:garage/domain/models/vehicle.dart';
import 'package:garage/domain/models/workshop.dart';

/// Lossless Firestore `Timestamp` and document-map mappers for all 9 Firestore
/// collections plus nested [MaintenancePart] and [AttachmentRef].
///
/// Retrocompatible with Phase 1 live documents: missing optional Phase 2
/// fields on `Vehicle` and `MaintenanceRecord` decode cleanly to safe defaults.
abstract final class FirestoreMappers {
  static Timestamp toTimestamp(DateTime value) =>
      Timestamp.fromMillisecondsSinceEpoch(value.toUtc().millisecondsSinceEpoch);

  static Timestamp? toNullableTimestamp(DateTime? value) =>
      value == null ? null : toTimestamp(value);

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

  static DateTime? fromNullableTimestamp(Object? value, String fieldName) {
    if (value == null) return null;
    return fromTimestamp(value, fieldName);
  }

  // ---------------------------------------------------------------------------
  // AttachmentRef (embedded inside Vehicle.vaultAttachments & Record.attachments)
  // ---------------------------------------------------------------------------

  static Map<String, dynamic> attachmentToFirestore(AttachmentRef ref) {
    return <String, dynamic>{
      'id': ref.id,
      'name': ref.name,
      'storagePath': ref.storagePath,
      'mimeType': ref.mimeType,
      'sizeBytes': ref.sizeBytes,
      'label': ref.label,
      'uploadedAt': toTimestamp(ref.uploadedAt),
    };
  }

  static AttachmentRef attachmentFromFirestore(Map<String, dynamic> data) {
    return AttachmentRef(
      id: _requireString(data, 'id'),
      name: _requireString(data, 'name'),
      storagePath: _requireString(data, 'storagePath'),
      mimeType: _requireString(data, 'mimeType'),
      sizeBytes: _requireInt(data, 'sizeBytes'),
      label: _optionalString(data, 'label'),
      uploadedAt: fromTimestamp(data['uploadedAt'], 'uploadedAt'),
    );
  }

  static List<AttachmentRef> _parseAttachmentList(
    Object? raw,
    String fieldName,
  ) {
    if (raw == null) return const <AttachmentRef>[];
    if (raw is! List<dynamic>) {
      throw FormatException(
        'Campo "$fieldName" inválido (se esperaba lista).',
      );
    }
    final List<AttachmentRef> out = <AttachmentRef>[];
    for (int i = 0; i < raw.length; i++) {
      final Object? entry = raw[i];
      if (entry is! Map<dynamic, dynamic>) {
        throw FormatException(
          'Elemento $fieldName[$i] inválido (se esperaba mapa).',
        );
      }
      out.add(
        attachmentFromFirestore(_castStringKeyMap(entry, '$fieldName[$i]')),
      );
    }
    return List<AttachmentRef>.unmodifiable(out);
  }

  // ---------------------------------------------------------------------------
  // UserPreferences (`users/{uid}`)
  // ---------------------------------------------------------------------------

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
      'glpSystemBrand': vehicle.glpSystemBrand,
      'glpTankBrand': vehicle.glpTankBrand,
      'glpTankSerial': vehicle.glpTankSerial,
      'glpTankCapacityLiters': vehicle.glpTankCapacityLiters,
      'glpTankManufactureDate': toNullableTimestamp(
        vehicle.glpTankManufactureDate,
      ),
      'soatProvider': vehicle.soatProvider,
      'soatPolicyNumber': vehicle.soatPolicyNumber,
      'insuranceProvider': vehicle.insuranceProvider,
      'insurancePolicyNumber': vehicle.insurancePolicyNumber,
      'roadsidePhone': vehicle.roadsidePhone,
      'vaultAttachments': vehicle.vaultAttachments
          .map(attachmentToFirestore)
          .toList(growable: false),
      'createdAt': toTimestamp(vehicle.createdAt),
      'updatedAt': toTimestamp(vehicle.updatedAt),
    };
  }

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
      glpSystemBrand: _optionalString(data, 'glpSystemBrand'),
      glpTankBrand: _optionalString(data, 'glpTankBrand'),
      glpTankSerial: _optionalString(data, 'glpTankSerial'),
      glpTankCapacityLiters: _optionalDouble(
        data,
        'glpTankCapacityLiters',
        AppConstants.defaultGlpTankCapacityLiters,
      ),
      glpTankManufactureDate: fromNullableTimestamp(
        data['glpTankManufactureDate'],
        'glpTankManufactureDate',
      ),
      soatProvider: _optionalString(data, 'soatProvider'),
      soatPolicyNumber: _optionalString(data, 'soatPolicyNumber'),
      insuranceProvider: _optionalString(data, 'insuranceProvider'),
      insurancePolicyNumber: _optionalString(data, 'insurancePolicyNumber'),
      roadsidePhone: _optionalString(data, 'roadsidePhone'),
      vaultAttachments: _parseAttachmentList(
        data['vaultAttachments'],
        'vaultAttachments',
      ),
      createdAt: fromTimestamp(data['createdAt'], 'createdAt'),
      updatedAt: fromTimestamp(data['updatedAt'], 'updatedAt'),
    );
  }

  // ---------------------------------------------------------------------------
  // MaintenancePlanItem (`.../maintenancePlan/{itemId}`)
  // ---------------------------------------------------------------------------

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
      'attachments': record.attachments
          .map(attachmentToFirestore)
          .toList(growable: false),
      'createdAt': toTimestamp(record.createdAt),
      'updatedAt': toTimestamp(record.updatedAt),
    };
  }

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
      parsedParts.add(partFromFirestore(_castStringKeyMap(entry, 'parts[$i]')));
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
      attachments: _parseAttachmentList(data['attachments'], 'attachments'),
      createdAt: fromTimestamp(data['createdAt'], 'createdAt'),
      updatedAt: fromTimestamp(data['updatedAt'], 'updatedAt'),
    );
  }

  // ---------------------------------------------------------------------------
  // OdometerLog (`.../odometerLogs/{logId}`)
  // ---------------------------------------------------------------------------

  static Map<String, dynamic> odometerLogToFirestore(OdometerLog log) {
    return <String, dynamic>{
      'date': toTimestamp(log.date),
      'odometerKm': log.odometerKm,
      'source': log.source.toWire(),
      'createdAt': toTimestamp(log.createdAt),
    };
  }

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

  // ---------------------------------------------------------------------------
  // FuelLog (`.../fuelLogs/{fuelLogId}`)
  // ---------------------------------------------------------------------------

  static Map<String, dynamic> fuelLogToFirestore(FuelLog log) {
    return <String, dynamic>{
      'date': toTimestamp(log.date),
      'odometerKm': log.odometerKm,
      'fuelKind': log.fuelKind.toWire(),
      'octane': log.octane,
      'volumeGallons': log.volumeGallons,
      'inputUnit': log.inputUnit.toWire(),
      'totalCost': log.totalCost,
      'pricePerGallon': log.pricePerGallon,
      'fullTank': log.fullTank,
      'station': log.station,
      'notes': log.notes,
      'createdAt': toTimestamp(log.createdAt),
      'updatedAt': toTimestamp(log.updatedAt),
    };
  }

  static FuelLog fuelLogFromFirestore(String id, Map<String, dynamic> data) {
    return FuelLog(
      id: id,
      date: fromTimestamp(data['date'], 'date'),
      odometerKm: _requireInt(data, 'odometerKm'),
      fuelKind: FuelKind.fromWire(_requireString(data, 'fuelKind')),
      octane: _optionalString(data, 'octane'),
      volumeGallons: _requireDouble(data, 'volumeGallons'),
      inputUnit: FuelVolumeUnit.fromWire(_requireString(data, 'inputUnit')),
      totalCost: _requireDouble(data, 'totalCost'),
      pricePerGallon: _requireDouble(data, 'pricePerGallon'),
      fullTank: _requireBool(data, 'fullTank'),
      station: _optionalString(data, 'station'),
      notes: _optionalString(data, 'notes'),
      createdAt: fromTimestamp(data['createdAt'], 'createdAt'),
      updatedAt: fromTimestamp(data['updatedAt'], 'updatedAt'),
    );
  }

  // ---------------------------------------------------------------------------
  // SparePartItem (`.../partCatalog/{partId}`)
  // ---------------------------------------------------------------------------

  static Map<String, dynamic> sparePartToFirestore(SparePartItem item) {
    return <String, dynamic>{
      'catalogKey': item.catalogKey,
      'name': item.name,
      'category': item.category.toWire(),
      'oemCode': item.oemCode,
      'aftermarketEquivalents': item.aftermarketEquivalents,
      'specDetail': item.specDetail,
      'defaultQuantity': item.defaultQuantity,
      'unitLabel': item.unitLabel,
      'referencePricePen': item.referencePricePen,
      'lastPaidPricePen': item.lastPaidPricePen,
      'preferredBrand': item.preferredBrand,
      'buyingTip': item.buyingTip,
      'linkedPlanTemplateKey': item.linkedPlanTemplateKey,
      'includeIn120kList': item.includeIn120kList,
      'isCustom': item.isCustom,
      'createdAt': toTimestamp(item.createdAt),
      'updatedAt': toTimestamp(item.updatedAt),
    };
  }

  static SparePartItem sparePartFromFirestore(
    String id,
    Map<String, dynamic> data,
  ) {
    return SparePartItem(
      id: id,
      catalogKey: _nullableString(data, 'catalogKey'),
      name: _requireString(data, 'name'),
      category: MaintenanceCategory.fromWire(_requireString(data, 'category')),
      oemCode: _optionalString(data, 'oemCode'),
      aftermarketEquivalents: _optionalString(data, 'aftermarketEquivalents'),
      specDetail: _optionalString(data, 'specDetail'),
      defaultQuantity: _requireDouble(data, 'defaultQuantity'),
      unitLabel: _requireString(data, 'unitLabel'),
      referencePricePen: _requireDouble(data, 'referencePricePen'),
      lastPaidPricePen: _nullableDouble(data, 'lastPaidPricePen'),
      preferredBrand: _optionalString(data, 'preferredBrand'),
      buyingTip: _optionalString(data, 'buyingTip'),
      linkedPlanTemplateKey: _nullableString(data, 'linkedPlanTemplateKey'),
      includeIn120kList: _requireBool(data, 'includeIn120kList'),
      isCustom: _requireBool(data, 'isCustom'),
      createdAt: fromTimestamp(data['createdAt'], 'createdAt'),
      updatedAt: fromTimestamp(data['updatedAt'], 'updatedAt'),
    );
  }

  // ---------------------------------------------------------------------------
  // CheckItem (`.../checkItems/{checkId}`)
  // ---------------------------------------------------------------------------

  static Map<String, dynamic> checkItemToFirestore(CheckItem item) {
    return <String, dynamic>{
      'title': item.title,
      'category': item.category.toWire(),
      'priority': item.priority.toWire(),
      'status': item.status.toWire(),
      'reportedDate': toTimestamp(item.reportedDate),
      'reportedOdometerKm': item.reportedOdometerKm,
      'notes': item.notes,
      'resolvedRecordId': item.resolvedRecordId,
      'resolvedAt': toNullableTimestamp(item.resolvedAt),
      'createdAt': toTimestamp(item.createdAt),
      'updatedAt': toTimestamp(item.updatedAt),
    };
  }

  static CheckItem checkItemFromFirestore(
    String id,
    Map<String, dynamic> data,
  ) {
    return CheckItem(
      id: id,
      title: _requireString(data, 'title'),
      category: MaintenanceCategory.fromWire(_requireString(data, 'category')),
      priority: Criticality.fromWire(_requireString(data, 'priority')),
      status: CheckItemStatus.fromWire(_requireString(data, 'status')),
      reportedDate: fromTimestamp(data['reportedDate'], 'reportedDate'),
      reportedOdometerKm: _requireInt(data, 'reportedOdometerKm'),
      notes: _optionalString(data, 'notes'),
      resolvedRecordId: _nullableString(data, 'resolvedRecordId'),
      resolvedAt: fromNullableTimestamp(data['resolvedAt'], 'resolvedAt'),
      createdAt: fromTimestamp(data['createdAt'], 'createdAt'),
      updatedAt: fromTimestamp(data['updatedAt'], 'updatedAt'),
    );
  }

  // ---------------------------------------------------------------------------
  // Workshop (`.../workshops/{workshopId}`)
  // ---------------------------------------------------------------------------

  static Map<String, dynamic> workshopToFirestore(Workshop workshop) {
    return <String, dynamic>{
      'name': workshop.name,
      'district': workshop.district,
      'address': workshop.address,
      'phone': workshop.phone,
      'whatsapp': workshop.whatsapp,
      'specialties': List<String>.from(workshop.specialties),
      'isFavorite': workshop.isFavorite,
      'notes': workshop.notes,
      'createdAt': toTimestamp(workshop.createdAt),
      'updatedAt': toTimestamp(workshop.updatedAt),
    };
  }

  static Workshop workshopFromFirestore(String id, Map<String, dynamic> data) {
    final Object? rawSpecs = data['specialties'];
    if (rawSpecs is! List<dynamic>) {
      throw const FormatException(
        'Campo "specialties" inválido o faltante (se esperaba lista).',
      );
    }
    final List<String> specs = <String>[
      for (int i = 0; i < rawSpecs.length; i++)
        if (rawSpecs[i] is String)
          rawSpecs[i] as String
        else
          throw FormatException(
            'Elemento specialties[$i] inválido (se esperaba texto).',
          ),
    ];
    return Workshop(
      id: id,
      name: _requireString(data, 'name'),
      district: _optionalString(data, 'district'),
      address: _optionalString(data, 'address'),
      phone: _optionalString(data, 'phone'),
      whatsapp: _optionalString(data, 'whatsapp'),
      specialties: List<String>.unmodifiable(specs),
      isFavorite: _requireBool(data, 'isFavorite'),
      notes: _optionalString(data, 'notes'),
      createdAt: fromTimestamp(data['createdAt'], 'createdAt'),
      updatedAt: fromTimestamp(data['updatedAt'], 'updatedAt'),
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

double _optionalDouble(Map<String, dynamic> map, String key, double fallback) {
  final Object? value = map[key];
  if (value == null) return fallback;
  if (value is num) return value.toDouble();
  throw FormatException('Campo "$key" inválido (se esperaba número).');
}

double? _nullableDouble(Map<String, dynamic> map, String key) {
  final Object? value = map[key];
  if (value == null) return null;
  if (value is num) return value.toDouble();
  throw FormatException(
    'Campo "$key" inválido (se esperaba número o null).',
  );
}

bool _requireBool(Map<String, dynamic> map, String key) {
  final Object? value = map[key];
  if (value is bool) return value;
  throw FormatException(
    'Campo "$key" inválido o faltante (se esperaba booleano).',
  );
}
