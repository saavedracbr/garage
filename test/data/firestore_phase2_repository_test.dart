import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:garage/config/app_constants.dart';
import 'package:garage/data/data.dart';
import 'package:garage/domain/domain.dart';

void main() {
  final DateTime t0 = DateTime.utc(2026, 5, 1, 10, 0);
  final DateTime t1 = DateTime.utc(2026, 5, 15, 14, 0);

  late FakeFirebaseFirestore fakeFirestore;
  late FirestoreGarageRepository repository;

  setUp(() {
    fakeFirestore = FakeFirebaseFirestore();
    repository = FirestoreGarageRepository(
      firestore: fakeFirestore,
      authInfoProvider: () => FirestoreAuthInfo(
        userId: 'phase2-user',
        isSignedIn: true,
        emailVerified: true,
        isAnonymous: false,
        tenantId: null,
        providerIds: const <String>['google.com'],
      ),
      clock: () => t0,
    );
  });

  tearDown(() async {
    await fakeFirestore.clearPersistence();
  });

  group('FirestoreGarageRepository — Phase 2 subcollections & Phase 1 retrocompatibility', () {
    test('reads raw Phase 1 Vehicle (18 keys) and MaintenanceRecord (14 keys) seamlessly with Phase 2 defaults', () async {
      const String uid = 'phase1-live-user';
      final DocumentReference<Map<String, dynamic>> userRef =
          fakeFirestore.collection('users').doc(uid);
      final DocumentReference<Map<String, dynamic>> vehicleRef =
          userRef.collection('vehicles').doc(AppConstants.defaultVehicleDocId);

      await userRef.set(<String, dynamic>{
        'uid': uid,
        'currency': 'PEN',
        'distanceUnit': 'km',
        'kmThreshold': 1000,
        'daysThreshold': 30,
        'odometerReminderDays': 14,
        'defaultKmPerDay': 40.0,
        'themeMode': 'system',
        'notificationsEnabled': true,
        'onboardingCompleted': true,
        'createdAt': Timestamp.fromDate(t0),
        'updatedAt': Timestamp.fromDate(t0),
      });

      // Exact 18-key Phase 1 Vehicle doc (ZERO Phase 2 fields)
      final Map<String, dynamic> rawPhase1Vehicle = <String, dynamic>{
        'make': 'Kia',
        'model': 'Rio Hatchback',
        'trim': '1.4 UB',
        'yearFabrication': 2011,
        'yearModel': 2012,
        'color': 'Rojo Señal',
        'fuelType': 'Bi-combustible GLP',
        'engineCode': 'G4FA',
        'transmission': 'A4CF1 4AT',
        'plate': '',
        'vin': '',
        'engineSerial': '',
        'currentOdometerKm': 116000,
        'lastOdometerDate': Timestamp.fromDate(t0),
        'avgKmPerDay': 40.0,
        'baselineCompleted': true,
        'createdAt': Timestamp.fromDate(t0),
        'updatedAt': Timestamp.fromDate(t0),
      };
      expect(rawPhase1Vehicle.keys.toSet(), Vehicle.requiredFirestoreFields);
      await vehicleRef.set(rawPhase1Vehicle);

      // Exact 14-key Phase 1 MaintenanceRecord doc (NO attachments field)
      final Map<String, dynamic> rawPhase1Record = <String, dynamic>{
        'date': Timestamp.fromDate(t0),
        'odometerKm': 115500,
        'type': 'preventive',
        'category': 'engine',
        'title': 'Cambio aceite Fase 1',
        'workshop': 'Taller Lima',
        'laborCost': 60.0,
        'partsCost': 100.0,
        'totalCost': 160.0,
        'parts': <Map<String, dynamic>>[
          <String, dynamic>{
            'name': 'Aceite 5W-30',
            'brand': '',
            'partNumber': '',
            'quantity': 1.0,
            'unitCost': 100.0,
            'subtotal': 100.0,
          },
        ],
        'linkedPlanItemIds': const <String>['engine_oil'],
        'notes': 'Sin adjuntos',
        'createdAt': Timestamp.fromDate(t0),
        'updatedAt': Timestamp.fromDate(t0),
      };
      expect(
        rawPhase1Record.keys.toSet(),
        MaintenanceRecord.requiredFirestoreFields,
      );
      await vehicleRef
          .collection('maintenanceRecords')
          .doc('rec_p1')
          .set(rawPhase1Record);

      final GarageSnapshot snap = await repository.loadWorkspace(uid);
      expect(snap.hasVehicle, isTrue);
      expect(snap.vehicle!.currentOdometerKm, 116000);
      expect(snap.vehicle!.glpTankCapacityLiters, 42.0);
      expect(snap.vehicle!.vaultAttachments, isEmpty);
      expect(snap.records, hasLength(1));
      expect(snap.records.first.attachments, isEmpty);
      expect(snap.fuelLogs, isEmpty);
      expect(snap.customParts, isEmpty);
      expect(snap.checkItems, isEmpty);
      expect(snap.workshops, isEmpty);
    });

    test('round-trips fuelLogs, partCatalog, checkItems, workshops, odometerLog edit/delete, batch plan upgrade & v2 restoreBackup', () async {
      const String uid = 'phase2-user';
      final Vehicle v0 = KiaRio2012GlpTemplate.defaultVehicle(
        now: t0,
        currentOdometerKm: 116000,
        baselineCompleted: true,
      );
      final OdometerLog odo0 = OdometerLog(
        id: 'odo_0',
        date: t0,
        odometerKm: 116000,
        source: OdometerLogSource.onboarding,
        createdAt: t0,
      );
      final List<MaintenancePlanItem> phase1Plan =
          KiaRio2012GlpTemplate.defaultPlanItems(now: t0)
              .where(
                (MaintenancePlanItem i) =>
                    i.templateKey != 'stag_r02_diaphragms' &&
                    i.templateKey != 'glp_tank_retest',
              )
              .toList();

      await repository.initializeVehicleWorkspace(
        uid: uid,
        preferences: UserPreferences.defaults(
          uid: uid,
          now: t0,
          onboardingCompleted: true,
        ),
        vehicle: v0,
        planItems: phase1Plan,
        initialOdometerLog: odo0,
      );

      // Batch upgrade plan with missing Phase 2 rules
      final List<MaintenancePlanItem> missing =
          KiaRio2012GlpTemplate.missingTemplatePlanItems(phase1Plan, now: t1);
      expect(missing, hasLength(2));
      await repository.upsertPlanItemsBatch(uid, v0.id, missing);

      // Edit & delete odometer log (preserving createdAt and source)
      final OdometerLog editedOdo = odo0.copyWith(odometerKm: 116100, date: t1);
      await repository.updateOdometerLog(
        uid: uid,
        updatedVehicle: v0.copyWith(currentOdometerKm: 116100, updatedAt: t1),
        updatedLog: editedOdo,
      );
      GarageSnapshot snap = await repository.loadWorkspace(uid);
      expect(snap.planItems, hasLength(20));
      expect(snap.odometerLogs.first.odometerKm, 116100);
      expect(snap.odometerLogs.first.source, OdometerLogSource.onboarding);
      expect(snap.odometerLogs.first.createdAt.toUtc(), t0);

      // Fuel log CRUD
      final FuelLog fuel = FuelLog.create(
        id: 'fuel_1',
        date: t1,
        odometerKm: 116350,
        fuelKind: FuelKind.glp,
        volumeGallons: 7.5,
        inputUnit: FuelVolumeUnit.gallons,
        totalCost: 52.5,
        fullTank: true,
        station: 'Grifo Surquillo',
        createdAt: t1,
      );
      await repository.saveFuelLogAtomic(
        uid: uid,
        vehicleId: v0.id,
        log: fuel,
        updatedVehicle: v0.copyWith(currentOdometerKm: 116350, updatedAt: t1),
      );

      // Custom part CRUD
      final SparePartItem part = SparePartItem(
        id: 'part_custom_1',
        name: 'Plumillas traseras',
        category: MaintenanceCategory.other,
        unitLabel: 'ud',
        referencePricePen: 28.0,
        isCustom: true,
        createdAt: t1,
        updatedAt: t1,
      );
      await repository.upsertPartCatalogItem(uid, v0.id, part);

      // Check item CRUD
      final CheckItem check = CheckItem(
        id: 'chk_1',
        title: 'Revisar amortiguador',
        category: MaintenanceCategory.tiresSuspension,
        priority: Criticality.medium,
        status: CheckItemStatus.open,
        reportedDate: t1,
        reportedOdometerKm: 116350,
        createdAt: t1,
        updatedAt: t1,
      );
      await repository.upsertCheckItem(uid, v0.id, check);

      // Workshop CRUD
      final Workshop shop = Workshop(
        id: 'ws_1',
        name: 'Taller Lima Sur',
        district: 'Surquillo',
        specialties: const <String>['GLP'],
        isFavorite: true,
        createdAt: t1,
        updatedAt: t1,
      );
      await repository.upsertWorkshop(uid, v0.id, shop);

      snap = await repository.loadWorkspace(uid);
      expect(snap.fuelLogs, hasLength(1));
      expect(snap.customParts, hasLength(1));
      expect(snap.checkItems, hasLength(1));
      expect(snap.workshops, hasLength(1));

      // Backup v2 restore replaces all 7 subcollections cleanly
      final BackupBundle v2Bundle = BackupBundle.create(
        exportedAt: t1,
        preferences: snap.preferences,
        vehicle: snap.vehicle!,
        maintenancePlan: snap.planItems,
        maintenanceRecords: snap.records,
        odometerLogs: snap.odometerLogs,
        fuelLogs: snap.fuelLogs,
        partCatalog: snap.customParts,
        checkItems: snap.checkItems,
        workshops: snap.workshops,
      );
      const String restoreUid = 'phase2-restore-target';
      await repository.restoreBackup(uid: restoreUid, bundle: v2Bundle);
      final GarageSnapshot restored = await repository.loadWorkspace(restoreUid);
      expect(restored.fuelLogs, hasLength(1));
      expect(restored.customParts, hasLength(1));
      expect(restored.checkItems, hasLength(1));
      expect(restored.workshops, hasLength(1));

      // Delete helpers
      await repository.deleteFuelLog(uid: uid, vehicleId: v0.id, fuelLogId: fuel.id);
      await repository.deletePartCatalogItem(uid, v0.id, part.id);
      await repository.deleteCheckItem(uid, v0.id, check.id);
      await repository.deleteWorkshop(uid, v0.id, shop.id);
      await repository.deleteOdometerLog(
        uid: uid,
        updatedVehicle: v0.copyWith(currentOdometerKm: 116000, updatedAt: t1),
        logId: odo0.id,
      );
      final GarageSnapshot cleared = await repository.loadWorkspace(uid);
      expect(cleared.fuelLogs, isEmpty);
      expect(cleared.customParts, isEmpty);
      expect(cleared.checkItems, isEmpty);
      expect(cleared.workshops, isEmpty);
      expect(cleared.odometerLogs, isEmpty);
    });
  });
}
