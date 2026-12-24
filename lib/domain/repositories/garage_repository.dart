import 'package:garage/domain/models/backup_bundle.dart';
import 'package:garage/domain/models/check_item.dart';
import 'package:garage/domain/models/fuel_log.dart';
import 'package:garage/domain/models/maintenance_plan_item.dart';
import 'package:garage/domain/models/maintenance_record.dart';
import 'package:garage/domain/models/odometer_log.dart';
import 'package:garage/domain/models/spare_part_item.dart';
import 'package:garage/domain/models/user_preferences.dart';
import 'package:garage/domain/models/vehicle.dart';
import 'package:garage/domain/models/workshop.dart';

/// Complete immutable snapshot of a user's garage workspace across all 9
/// Firestore collections/documents.
class GarageSnapshot {
  /// User preferences (`users/{uid}`).
  final UserPreferences preferences;

  /// Primary vehicle profile (`users/{uid}/vehicles/{vehicleId}`), or `null`
  /// before onboarding completes.
  final Vehicle? vehicle;

  /// Active and inactive maintenance plan rules.
  final List<MaintenancePlanItem> planItems;

  /// Maintenance service history records.
  final List<MaintenanceRecord> records;

  /// Editable odometer readings.
  final List<OdometerLog> odometerLogs;

  /// GLP and gasoline fill-up logs.
  final List<FuelLog> fuelLogs;

  /// User custom parts and overrides for the built-in catalog.
  final List<SparePartItem> customParts;

  /// Pending symptoms and inspection notes ("Por revisar").
  final List<CheckItem> checkItems;

  /// Saved Lima workshops and spare parts stores directory.
  final List<Workshop> workshops;

  /// Creates an immutable [GarageSnapshot].
  const GarageSnapshot({
    required this.preferences,
    required this.vehicle,
    required this.planItems,
    required this.records,
    required this.odometerLogs,
    this.fuelLogs = const <FuelLog>[],
    this.customParts = const <SparePartItem>[],
    this.checkItems = const <CheckItem>[],
    this.workshops = const <Workshop>[],
  });

  /// Creates an empty pre-onboarding snapshot with default Peru preferences.
  factory GarageSnapshot.empty({required String uid, required DateTime now}) {
    return GarageSnapshot(
      preferences: UserPreferences.defaults(uid: uid, now: now),
      vehicle: null,
      planItems: const <MaintenancePlanItem>[],
      records: const <MaintenanceRecord>[],
      odometerLogs: const <OdometerLog>[],
      fuelLogs: const <FuelLog>[],
      customParts: const <SparePartItem>[],
      checkItems: const <CheckItem>[],
      workshops: const <Workshop>[],
    );
  }

  /// Whether this workspace has an initialized primary vehicle.
  bool get hasVehicle => vehicle != null;

  /// Returns a copy with selectively updated fields and unmodifiable lists.
  GarageSnapshot copyWith({
    UserPreferences? preferences,
    Vehicle? vehicle,
    bool clearVehicle = false,
    List<MaintenancePlanItem>? planItems,
    List<MaintenanceRecord>? records,
    List<OdometerLog>? odometerLogs,
    List<FuelLog>? fuelLogs,
    List<SparePartItem>? customParts,
    List<CheckItem>? checkItems,
    List<Workshop>? workshops,
  }) {
    return GarageSnapshot(
      preferences: preferences ?? this.preferences,
      vehicle: clearVehicle ? null : (vehicle ?? this.vehicle),
      planItems: List<MaintenancePlanItem>.unmodifiable(
        planItems ?? this.planItems,
      ),
      records: List<MaintenanceRecord>.unmodifiable(records ?? this.records),
      odometerLogs: List<OdometerLog>.unmodifiable(
        odometerLogs ?? this.odometerLogs,
      ),
      fuelLogs: List<FuelLog>.unmodifiable(fuelLogs ?? this.fuelLogs),
      customParts: List<SparePartItem>.unmodifiable(
        customParts ?? this.customParts,
      ),
      checkItems: List<CheckItem>.unmodifiable(checkItems ?? this.checkItems),
      workshops: List<Workshop>.unmodifiable(workshops ?? this.workshops),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is GarageSnapshot &&
        other.preferences == preferences &&
        other.vehicle == vehicle &&
        _listEquals(other.planItems, planItems) &&
        _listEquals(other.records, records) &&
        _listEquals(other.odometerLogs, odometerLogs) &&
        _listEquals(other.fuelLogs, fuelLogs) &&
        _listEquals(other.customParts, customParts) &&
        _listEquals(other.checkItems, checkItems) &&
        _listEquals(other.workshops, workshops);
  }

  @override
  int get hashCode => Object.hash(
    preferences,
    vehicle,
    Object.hashAll(planItems),
    Object.hashAll(records),
    Object.hashAll(odometerLogs),
    Object.hashAll(fuelLogs),
    Object.hashAll(customParts),
    Object.hashAll(checkItems),
    Object.hashAll(workshops),
  );

  @override
  String toString() =>
      'GarageSnapshot(uid: ${preferences.uid}, hasVehicle: $hasVehicle, '
      'planItems: ${planItems.length}, records: ${records.length}, '
      'odometerLogs: ${odometerLogs.length}, fuelLogs: ${fuelLogs.length}, '
      'customParts: ${customParts.length}, checkItems: ${checkItems.length}, '
      'workshops: ${workshops.length})';
}

/// Abstract persistence contract implemented by `InMemoryGarageRepository`
/// (Preview Mode & tests) and `FirestoreGarageRepository` (named DB `garage-db`).
abstract interface class GarageRepository {
  /// Watches live updates to the workspace owned by [uid].
  Stream<GarageSnapshot> watchWorkspace(String uid);

  /// Loads a one-shot snapshot of the workspace owned by [uid].
  Future<GarageSnapshot> loadWorkspace(String uid);

  /// Persists updated [UserPreferences] at `users/{uid}`.
  Future<void> savePreferences(String uid, UserPreferences prefs);

  /// Atomically initializes a new user's preferences, vehicle, 20-item plan,
  /// and initial baseline odometer log.
  Future<void> initializeVehicleWorkspace({
    required String uid,
    required UserPreferences preferences,
    required Vehicle vehicle,
    required List<MaintenancePlanItem> planItems,
    required OdometerLog initialOdometerLog,
  });

  /// Persists updated [Vehicle] metadata (including GLP & legal vault fields).
  Future<void> saveVehicle(String uid, Vehicle vehicle);

  /// Atomically appends [log] and updates [updatedVehicle] odometer & rate.
  Future<void> logOdometerReading({
    required String uid,
    required Vehicle updatedVehicle,
    required OdometerLog log,
  });

  /// Atomically updates an existing [OdometerLog] and recalculates [updatedVehicle].
  Future<void> updateOdometerLog({
    required String uid,
    required Vehicle updatedVehicle,
    required OdometerLog updatedLog,
  });

  /// Atomically deletes [logId] and recalculates [updatedVehicle].
  Future<void> deleteOdometerLog({
    required String uid,
    required Vehicle updatedVehicle,
    required String logId,
  });

  /// Creates or updates a single [MaintenancePlanItem].
  Future<void> upsertPlanItem(
    String uid,
    String vehicleId,
    MaintenancePlanItem item,
  );

  /// Atomically creates/updates multiple [MaintenancePlanItem]s (e.g., template upgrade).
  Future<void> upsertPlanItemsBatch(
    String uid,
    String vehicleId,
    List<MaintenancePlanItem> items,
  );

  /// Deletes a [MaintenancePlanItem] by [itemId].
  Future<void> deletePlanItem(String uid, String vehicleId, String itemId);

  /// Atomically saves [record], syncs [updatedPlanItems], and optionally
  /// advances [updatedVehicle] and appends [newOdometerLog].
  Future<void> saveRecordAtomic({
    required String uid,
    required String vehicleId,
    required MaintenanceRecord record,
    required List<MaintenancePlanItem> updatedPlanItems,
    Vehicle? updatedVehicle,
    OdometerLog? newOdometerLog,
  });

  /// Atomically deletes [recordId] and persists [revertedPlanItems].
  Future<void> deleteRecordAtomic({
    required String uid,
    required String vehicleId,
    required String recordId,
    required List<MaintenancePlanItem> revertedPlanItems,
  });

  /// Atomically saves [log] and optionally advances [updatedVehicle] + [newOdometerLog].
  Future<void> saveFuelLogAtomic({
    required String uid,
    required String vehicleId,
    required FuelLog log,
    Vehicle? updatedVehicle,
    OdometerLog? newOdometerLog,
  });

  /// Deletes a [FuelLog] by [fuelLogId].
  Future<void> deleteFuelLog({
    required String uid,
    required String vehicleId,
    required String fuelLogId,
  });

  /// Creates or updates a custom/overridden [SparePartItem].
  Future<void> upsertPartCatalogItem(
    String uid,
    String vehicleId,
    SparePartItem item,
  );

  /// Deletes a custom/overridden [SparePartItem] by [partId].
  Future<void> deletePartCatalogItem(
    String uid,
    String vehicleId,
    String partId,
  );

  /// Creates or updates a [CheckItem] ("Por revisar").
  Future<void> upsertCheckItem(
    String uid,
    String vehicleId,
    CheckItem item,
  );

  /// Deletes a [CheckItem] by [checkId].
  Future<void> deleteCheckItem(
    String uid,
    String vehicleId,
    String checkId,
  );

  /// Creates or updates a [Workshop] directory entry.
  Future<void> upsertWorkshop(
    String uid,
    String vehicleId,
    Workshop workshop,
  );

  /// Deletes a [Workshop] by [workshopId].
  Future<void> deleteWorkshop(
    String uid,
    String vehicleId,
    String workshopId,
  );

  /// Atomically replaces the workspace owned by [uid] with a validated [bundle].
  Future<void> restoreBackup({
    required String uid,
    required BackupBundle bundle,
  });
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
