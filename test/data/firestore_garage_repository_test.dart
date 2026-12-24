import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:garage/config/app_constants.dart';
import 'package:garage/data/data.dart';
import 'package:garage/domain/domain.dart';

void main() {
  final DateTime t0 = DateTime.utc(2026, 5, 1, 10, 0);
  final DateTime t1 = DateTime.utc(2026, 5, 15, 14, 0);
  final DateTime t2 = DateTime.utc(2026, 6, 1, 9, 30);

  late FakeFirebaseFirestore fakeFirestore;
  late FirestoreGarageRepository repository;
  late List<FirestoreErrorInfo> loggedErrors;

  setUp(() {
    fakeFirestore = FakeFirebaseFirestore();
    loggedErrors = <FirestoreErrorInfo>[];
    repository = FirestoreGarageRepository(
      firestore: fakeFirestore,
      authInfoProvider: () => FirestoreAuthInfo(
        userId: 'demo-user-1',
        isSignedIn: true,
        emailVerified: true,
        isAnonymous: false,
        tenantId: null,
        providerIds: const <String>['google.com'],
      ),
      clock: () => t0,
      onErrorLog: loggedErrors.add,
    );
  });

  tearDown(() async {
    await fakeFirestore.clearPersistence();
  });

  group('FirestoreGarageRepository — core CRUD, streams & atomic batches', () {
    test(
      'constructor executes zero queries and invalid UIDs fail before touching Firestore',
      () async {
        final _CountingThrowingFirestore spy = _CountingThrowingFirestore(
          FirebaseException(
            plugin: 'cloud_firestore',
            code: 'permission-denied',
            message: 'Should never be invoked.',
          ),
        );
        final FirestoreGarageRepository guardedRepo = FirestoreGarageRepository(
          firestore: spy,
          clock: () => t0,
        );

        expect(spy.accessCount, 0);
        await expectLater(
          guardedRepo.loadWorkspace(''),
          throwsA(isA<GarageValidationException>()),
        );
        await expectLater(
          guardedRepo.loadWorkspace('bad/uid'),
          throwsA(isA<GarageValidationException>()),
        );
        expect(
          guardedRepo.watchWorkspace('__reserved__'),
          emitsError(isA<GarageValidationException>()),
        );
        expect(spy.accessCount, 0);
      },
    );

    test(
      'loadWorkspace returns empty snapshot on brand-new user without throwing',
      () async {
        final GarageSnapshot snapshot = await repository.loadWorkspace(
          'demo-user-new',
        );
        expect(snapshot.preferences.uid, 'demo-user-new');
        expect(snapshot.preferences.currency, 'PEN');
        expect(snapshot.hasVehicle, isFalse);
        expect(snapshot.planItems, isEmpty);
        expect(snapshot.records, isEmpty);
        expect(snapshot.odometerLogs, isEmpty);
      },
    );

    test(
      'initializeVehicleWorkspace commits full 18-item plan atomically and preserves existing users/{uid}.createdAt',
      () async {
        const String uid = 'demo-user-1';
        // Pre-create users/{uid} with t0 createdAt.
        await repository.savePreferences(
          uid,
          UserPreferences.defaults(
            uid: uid,
            now: t0,
            onboardingCompleted: false,
          ),
        );

        final UserPreferences incomingPrefs = UserPreferences.defaults(
          uid: uid,
          now: t1,
          onboardingCompleted: true,
        ).copyWith(kmThreshold: 1500);
        final Vehicle vehicle = KiaRio2012GlpTemplate.defaultVehicle(
          now: t1,
          currentOdometerKm: 116000,
          baselineCompleted: true,
        );
        final List<MaintenancePlanItem> plan =
            KiaRio2012GlpTemplate.defaultPlanItems(now: t1);
        final OdometerLog initialLog = OdometerLog(
          id: 'odo_baseline',
          date: t1,
          odometerKm: 116000,
          source: OdometerLogSource.onboarding,
          createdAt: t1,
        );

        await repository.initializeVehicleWorkspace(
          uid: uid,
          preferences: incomingPrefs,
          vehicle: vehicle,
          planItems: plan,
          initialOdometerLog: initialLog,
        );

        final GarageSnapshot loaded = await repository.loadWorkspace(uid);
        expect(loaded.preferences.uid, uid);
        expect(loaded.preferences.createdAt.toUtc(), t0); // Preserved!
        expect(loaded.preferences.updatedAt.toUtc(), t1);
        expect(loaded.preferences.kmThreshold, 1500);
        expect(loaded.preferences.onboardingCompleted, isTrue);
        expect(loaded.vehicle, vehicle);
        expect(loaded.planItems, hasLength(KiaRio2012GlpTemplate.itemCount));
        expect(loaded.odometerLogs, <OdometerLog>[initialLog]);

        // Verify stored raw Firestore documents match exact field sets and exclude 'id'.
        final DocumentSnapshot<Map<String, dynamic>> rawVehicle =
            await fakeFirestore
                .collection('users')
                .doc(uid)
                .collection('vehicles')
                .doc('primary')
                .get();
        expect(rawVehicle.data()!.keys.toSet(), Vehicle.firestoreFields);
        expect(rawVehicle.data()!.containsKey('id'), isFalse);

        final String soatDocId = plan
            .firstWhere((MaintenancePlanItem i) => i.templateKey == 'soat')
            .id;
        final DocumentSnapshot<Map<String, dynamic>> rawSoat =
            await fakeFirestore
                .collection('users')
                .doc(uid)
                .collection('vehicles')
                .doc('primary')
                .collection('maintenancePlan')
                .doc(soatDocId)
                .get();
        expect(rawSoat.exists, isTrue);
        expect(
          rawSoat.data()!.keys.toSet(),
          MaintenancePlanItem.firestoreFields,
        );
        expect(rawSoat.data()!['intervalKm'], isNull);
      },
    );

    test(
      'supports saveVehicle, logOdometerReading, upsertPlanItem, deletePlanItem, saveRecordAtomic, and deleteRecordAtomic',
      () async {
        const String uid = 'demo-user-crud';
        final Vehicle v0 = KiaRio2012GlpTemplate.defaultVehicle(
          now: t0,
          currentOdometerKm: 116000,
          baselineCompleted: true,
        );
        final List<MaintenancePlanItem> plan =
            KiaRio2012GlpTemplate.defaultPlanItems(now: t0);
        await repository.initializeVehicleWorkspace(
          uid: uid,
          preferences: UserPreferences.defaults(
            uid: uid,
            now: t0,
            onboardingCompleted: true,
          ),
          vehicle: v0,
          planItems: plan,
          initialOdometerLog: OdometerLog(
            id: 'odo_0',
            date: t0,
            odometerKm: 116000,
            source: OdometerLogSource.onboarding,
            createdAt: t0,
          ),
        );

        // saveVehicle updates private fields cleanly.
        final Vehicle vWithPlate = v0.copyWith(
          plate: 'TST-999',
          updatedAt: t1,
        );
        await repository.saveVehicle(uid, vWithPlate);
        expect((await repository.loadWorkspace(uid)).vehicle!.plate, 'TST-999');

        // logOdometerReading writes vehicle & log atomically.
        final Vehicle vOdo = vWithPlate.copyWith(
          currentOdometerKm: 116500,
          lastOdometerDate: t1,
          avgKmPerDay: 38.5,
          updatedAt: t1,
        );
        final OdometerLog odo1 = OdometerLog(
          id: 'odo_1',
          date: t1,
          odometerKm: 116500,
          source: OdometerLogSource.manual,
          createdAt: t1,
        );
        await repository.logOdometerReading(
          uid: uid,
          updatedVehicle: vOdo,
          log: odo1,
        );
        GarageSnapshot snap = await repository.loadWorkspace(uid);
        expect(snap.vehicle!.currentOdometerKm, 116500);
        expect(snap.odometerLogs.map((OdometerLog l) => l.id), <String>[
          'odo_1',
          'odo_0',
        ]);

        // upsertPlanItem & deletePlanItem.
        final MaintenancePlanItem custom = MaintenancePlanItem(
          id: 'custom_check',
          name: 'Inspección mangueras',
          category: MaintenanceCategory.cooling,
          actionType: MaintenanceActionType.inspect,
          intervalMonths: 12,
          sortOrder: 0,
          createdAt: t1,
          updatedAt: t1,
        );
        await repository.upsertPlanItem(uid, v0.id, custom);
        snap = await repository.loadWorkspace(uid);
        expect(snap.planItems.first.id, 'custom_check');
        await repository.deletePlanItem(uid, v0.id, 'custom_check');
        snap = await repository.loadWorkspace(uid);
        expect(snap.planItems, hasLength(KiaRio2012GlpTemplate.itemCount));

        // saveRecordAtomic persists record, synced plan item, advanced vehicle, and odometer log.
        final MaintenancePlanItem lpgItem = snap.planItems.firstWhere(
          (MaintenancePlanItem i) => i.templateKey == 'lpg_filters',
        );
        final MaintenanceRecord rec = MaintenanceRecord.create(
          id: 'rec_lpg_1',
          date: t2,
          odometerKm: 117200,
          type: MaintenanceRecordType.preventive,
          category: MaintenanceCategory.lpg,
          title: 'Cambio de filtros GLP',
          workshop: 'Taller GLP Lima',
          laborCost: 40.0,
          parts: <MaintenancePart>[
            MaintenancePart.create(
              name: 'Filtro fase gaseosa',
              quantity: 1,
              unitCost: 55.0,
            ),
            MaintenancePart.create(
              name: 'Filtro fase líquida',
              quantity: 1,
              unitCost: 35.0,
            ),
          ],
          linkedPlanItemIds: <String>[lpgItem.id],
          createdAt: t2,
        );
        final MaintenancePlanItem syncedLpg = lpgItem.copyWith(
          lastDoneKm: 117200,
          lastDoneDate: t2,
          updatedAt: t2,
        );
        final Vehicle vAfterRec = vOdo.copyWith(
          currentOdometerKm: 117200,
          lastOdometerDate: t2,
          updatedAt: t2,
        );
        final OdometerLog odoRec = OdometerLog(
          id: 'odo_rec_lpg',
          date: t2,
          odometerKm: 117200,
          source: OdometerLogSource.maintenance,
          createdAt: t2,
        );

        await repository.saveRecordAtomic(
          uid: uid,
          vehicleId: v0.id,
          record: rec,
          updatedPlanItems: <MaintenancePlanItem>[syncedLpg],
          updatedVehicle: vAfterRec,
          newOdometerLog: odoRec,
        );

        snap = await repository.loadWorkspace(uid);
        expect(snap.records, <MaintenanceRecord>[rec]);
        expect(snap.vehicle!.currentOdometerKm, 117200);
        expect(snap.odometerLogs, hasLength(3));
        expect(
          snap.planItems
              .firstWhere((MaintenancePlanItem i) => i.id == lpgItem.id)
              .lastDoneKm,
          117200,
        );

        // deleteRecordAtomic removes record & reverts plan item.
        await repository.deleteRecordAtomic(
          uid: uid,
          vehicleId: v0.id,
          recordId: rec.id,
          revertedPlanItems: <MaintenancePlanItem>[lpgItem],
        );
        snap = await repository.loadWorkspace(uid);
        expect(snap.records, isEmpty);
        expect(
          snap.planItems
              .firstWhere((MaintenancePlanItem i) => i.id == lpgItem.id)
              .lastDoneKm,
          isNull,
        );
      },
    );

    test(
      'savePreferences preserves existing users/{uid}.createdAt and clamps updatedAt when incoming preferences carry a different createdAt',
      () async {
        const String uid = 'demo-user-prefs-preserve';
        await repository.savePreferences(
          uid,
          UserPreferences.defaults(
            uid: uid,
            now: t1,
            onboardingCompleted: false,
          ).copyWith(kmThreshold: 1000),
        );

        // Save preferences constructed with a newer createdAt (t2) -> must keep t1!
        await repository.savePreferences(
          uid,
          UserPreferences.defaults(
            uid: uid,
            now: t2,
            onboardingCompleted: true,
          ).copyWith(kmThreshold: 2500),
        );

        GarageSnapshot loaded = await repository.loadWorkspace(uid);
        expect(loaded.preferences.createdAt.toUtc(), t1);
        expect(loaded.preferences.updatedAt.toUtc(), t2);
        expect(loaded.preferences.kmThreshold, 2500);
        expect(loaded.preferences.onboardingCompleted, isTrue);

        // Save preferences with an older createdAt/updatedAt (t0 < t1) -> must keep t1 and clamp updatedAt >= t1!
        final FirestoreGarageRepository repoAtT2 = FirestoreGarageRepository(
          firestore: fakeFirestore,
          clock: () => t2,
        );
        await repoAtT2.savePreferences(
          uid,
          UserPreferences.defaults(
            uid: uid,
            now: t0,
            onboardingCompleted: true,
          ).copyWith(daysThreshold: 45),
        );
        loaded = await repoAtT2.loadWorkspace(uid);
        expect(loaded.preferences.createdAt.toUtc(), t1);
        expect(
          !loaded.preferences.updatedAt.toUtc().isBefore(t1),
          isTrue,
        );
        expect(loaded.preferences.daysThreshold, 45);
      },
    );

    test(
      'deleteRecordAtomic chunks batches <= maxBatchOperations when revertedPlanItems has >= 500 items',
      () async {
        const String uid = 'demo-user-chunked-delete';
        const String vehicleId = AppConstants.defaultVehicleDocId;
        final Vehicle vehicle = KiaRio2012GlpTemplate.defaultVehicle(
          now: t0,
          id: vehicleId,
        );
        final MaintenanceRecord rec = MaintenanceRecord.create(
          id: 'rec_chunked',
          date: t1,
          odometerKm: 116500,
          title: 'Servicio masivo',
          laborCost: 100.0,
          createdAt: t1,
        );
        await repository.saveVehicle(uid, vehicle);
        await repository.saveRecordAtomic(
          uid: uid,
          vehicleId: vehicleId,
          record: rec,
          updatedPlanItems: const <MaintenancePlanItem>[],
        );

        final List<MaintenancePlanItem> revertedItems =
            List<MaintenancePlanItem>.generate(
              500,
              (int i) => MaintenancePlanItem(
                id: 'plan_${i.toString().padLeft(3, '0')}',
                name: 'Regla #$i',
                category: MaintenanceCategory.engine,
                actionType: MaintenanceActionType.inspect,
                intervalKm: 5000 + i * 10,
                sortOrder: i,
                createdAt: t0,
                updatedAt: t1,
              ),
            );

        final List<String> ops = <String>[];
        final List<int> batchSizes = <int>[];
        final _RecordingInterceptingFirestore recordingFs =
            _RecordingInterceptingFirestore(
              fakeFirestore,
              recordedOps: ops,
              recordedBatchSizes: batchSizes,
            );
        final FirestoreGarageRepository recordingRepo =
            FirestoreGarageRepository(
              firestore: recordingFs,
              clock: () => t1,
            );

        await recordingRepo.deleteRecordAtomic(
          uid: uid,
          vehicleId: vehicleId,
          recordId: rec.id,
          revertedPlanItems: revertedItems,
        );

        // 1 delete + 500 sets = 501 ops split cleanly into [450, 51].
        expect(batchSizes, <int>[
          FirestoreGarageRepository.maxBatchOperations,
          501 - FirestoreGarageRepository.maxBatchOperations,
        ]);
        expect(
          batchSizes.every(
            (int size) => size <= FirestoreGarageRepository.maxBatchOperations,
          ),
          isTrue,
        );
        expect(
          ops.first,
          'delete:users/$uid/vehicles/$vehicleId/maintenanceRecords/${rec.id}',
        );

        final GarageSnapshot loaded = await repository.loadWorkspace(uid);
        expect(loaded.records, isEmpty);
        expect(loaded.planItems, hasLength(500));
      },
    );

    test(
      'watchWorkspace emits reactive updates and dynamically resubscribes when active vehicle changes',
      () async {
        const String uid = 'demo-user-stream';
        final List<GarageSnapshot> snapshots = <GarageSnapshot>[];
        final StreamSubscription<GarageSnapshot> sub = repository
            .watchWorkspace(uid)
            .listen(snapshots.add);
        addTearDown(sub.cancel);

        await _pumpUntil(() => snapshots.isNotEmpty);
        expect(snapshots.last.hasVehicle, isFalse);

        // Add non-primary vehicle first -> stream binds its subcollections.
        final Vehicle secondary = KiaRio2012GlpTemplate.defaultVehicle(
          now: t0,
          id: 'alt_vehicle',
          currentOdometerKm: 110000,
        );
        await repository.initializeVehicleWorkspace(
          uid: uid,
          preferences: UserPreferences.defaults(uid: uid, now: t0),
          vehicle: secondary,
          planItems: <MaintenancePlanItem>[
            MaintenancePlanItem(
              id: 'alt_plan_1',
              name: 'Regla alterna',
              category: MaintenanceCategory.engine,
              actionType: MaintenanceActionType.service,
              intervalKm: 5000,
              sortOrder: 1,
              createdAt: t0,
              updatedAt: t0,
            ),
          ],
          initialOdometerLog: OdometerLog(
            id: 'alt_odo_1',
            date: t0,
            odometerKm: 110000,
            source: OdometerLogSource.onboarding,
            createdAt: t0,
          ),
        );

        await _pumpUntil(
          () =>
              snapshots.last.vehicle?.id == 'alt_vehicle' &&
              snapshots.last.planItems.length == 1 &&
              snapshots.last.odometerLogs.length == 1,
        );
        expect(snapshots.last.planItems.single.id, 'alt_plan_1');

        // Now create 'primary' vehicle -> WorkspaceOrdering switches active vehicle to 'primary'!
        final Vehicle primary = KiaRio2012GlpTemplate.defaultVehicle(
          now: t1,
          id: AppConstants.defaultVehicleDocId,
          currentOdometerKm: 116000,
        );
        await repository.saveVehicle(uid, primary);
        await repository.upsertPlanItem(
          uid,
          primary.id,
          MaintenancePlanItem(
            id: 'primary_plan_1',
            name: 'Regla primaria',
            category: MaintenanceCategory.lpg,
            actionType: MaintenanceActionType.replace,
            intervalKm: 12000,
            sortOrder: 1,
            createdAt: t1,
            updatedAt: t1,
          ),
        );

        await _pumpUntil(
          () =>
              snapshots.last.vehicle?.id == AppConstants.defaultVehicleDocId &&
              snapshots.last.planItems.any(
                (MaintenancePlanItem i) => i.id == 'primary_plan_1',
              ),
        );
        expect(
          snapshots.last.planItems.map((MaintenancePlanItem i) => i.id),
          <String>['primary_plan_1'],
        );

        await sub.cancel();
      },
    );

    test(
      'watchWorkspace suppresses late onError from a superseded vehicleId after switching active vehicles',
      () async {
        const String uid = 'demo-user-stale-error';
        final _StaleSubcollectionErrorFirestore staleFs =
            _StaleSubcollectionErrorFirestore(
              fakeFirestore,
              interceptPath: 'users/$uid/vehicles/alt_v/maintenancePlan',
            );
        final List<FirestoreErrorInfo> streamLoggedErrors =
            <FirestoreErrorInfo>[];
        final FirestoreGarageRepository staleRepo = FirestoreGarageRepository(
          firestore: staleFs,
          clock: () => t0,
          onErrorLog: streamLoggedErrors.add,
        );

        await repository.initializeVehicleWorkspace(
          uid: uid,
          preferences: UserPreferences.defaults(uid: uid, now: t0),
          vehicle: KiaRio2012GlpTemplate.defaultVehicle(
            now: t0,
            id: 'alt_v',
            currentOdometerKm: 112000,
          ),
          planItems: <MaintenancePlanItem>[
            MaintenancePlanItem(
              id: 'alt_item',
              name: 'Regla alterna',
              category: MaintenanceCategory.engine,
              actionType: MaintenanceActionType.service,
              intervalKm: 7000,
              sortOrder: 1,
              createdAt: t0,
              updatedAt: t0,
            ),
          ],
          initialOdometerLog: OdometerLog(
            id: 'alt_odo',
            date: t0,
            odometerKm: 112000,
            source: OdometerLogSource.onboarding,
            createdAt: t0,
          ),
        );

        final List<GarageSnapshot> snapshots = <GarageSnapshot>[];
        final List<Object> errors = <Object>[];
        final StreamSubscription<GarageSnapshot> sub = staleRepo
            .watchWorkspace(uid)
            .listen(snapshots.add, onError: errors.add);
        addTearDown(sub.cancel);

        await _pumpUntil(() => snapshots.any((s) => s.vehicle?.id == 'alt_v'));
        expect(staleFs.capturedOnError, isNotNull);

        // Switch active vehicle to 'primary'.
        await repository.saveVehicle(
          uid,
          KiaRio2012GlpTemplate.defaultVehicle(
            now: t1,
            id: AppConstants.defaultVehicleDocId,
            currentOdometerKm: 116000,
          ),
        );
        await _pumpUntil(
          () => snapshots.last.vehicle?.id == AppConstants.defaultVehicleDocId,
        );

        // Deliver a late asynchronous FirebaseException from the superseded alt_v listener.
        staleFs.emitLateError(
          FirebaseException(
            plugin: 'cloud_firestore',
            code: 'permission-denied',
            message: 'Late error from superseded alt_v listener.',
          ),
          StackTrace.current,
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(errors, isEmpty);
        expect(streamLoggedErrors, isEmpty);
        expect(snapshots.last.vehicle?.id, AppConstants.defaultVehicleDocId);

        await sub.cancel();
      },
    );
  });

  group('FirestoreGarageRepository — backup restore (>500-op chunking & cleanup)', () {
    test(
      'restoreBackup rebinds uid, preserves createdAt, cleans stale vehicles/docs, and chunks >500-op restores cleanly',
      () async {
        const String uid = 'demo-user-large-restore';

        // Seed an initial workspace with a stale vehicle ID and older createdAt.
        await repository.initializeVehicleWorkspace(
          uid: uid,
          preferences: UserPreferences.defaults(uid: uid, now: t0),
          vehicle: KiaRio2012GlpTemplate.defaultVehicle(
            now: t0,
            id: 'stale_vehicle',
          ),
          planItems: KiaRio2012GlpTemplate.defaultPlanItems(now: t0),
          initialOdometerLog: OdometerLog(
            id: 'stale_odo',
            date: t0,
            odometerKm: 100000,
            source: OdometerLogSource.onboarding,
            createdAt: t0,
          ),
        );

        // Build a large valid BackupBundle with 532 documents (> Firestore's 500-op batch cap!):
        // 1 user + 1 vehicle + 10 plan items + 260 records + 260 odometer logs = 532 docs.
        final List<MaintenancePlanItem> largePlan = List<MaintenancePlanItem>.generate(
          10,
          (int i) => MaintenancePlanItem(
            id: 'plan_$i',
            name: 'Mantenimiento $i',
            category: MaintenanceCategory.engine,
            actionType: MaintenanceActionType.service,
            intervalKm: 5000 + i * 1000,
            sortOrder: i,
            createdAt: t1,
            updatedAt: t1,
          ),
        );
        final List<MaintenanceRecord> largeRecords =
            List<MaintenanceRecord>.generate(
              260,
              (int i) => MaintenanceRecord.create(
                id: 'rec_${i.toString().padLeft(3, '0')}',
                date: t1.subtract(Duration(days: i)),
                odometerKm: 116000 - i * 10,
                title: 'Servicio #$i',
                laborCost: 50.0,
                createdAt: t1,
              ),
            );
        final List<OdometerLog> largeLogs = List<OdometerLog>.generate(
          260,
          (int i) => OdometerLog(
            id: 'odo_${i.toString().padLeft(3, '0')}',
            date: t1.subtract(Duration(days: i)),
            odometerKm: 116000 - i * 10,
            source: OdometerLogSource.import,
            createdAt: t1,
          ),
        );

        final BackupBundle largeBundle = BackupBundle.create(
          exportedAt: t1,
          // Deliberately exported from Preview Mode with older updatedAt than t0? Use t1 > t0.
          preferences: UserPreferences.defaults(
            uid: AppConstants.previewUserUid,
            now: t1,
            onboardingCompleted: true,
          ).copyWith(kmThreshold: 1800),
          vehicle: KiaRio2012GlpTemplate.defaultVehicle(
            now: t1,
            id: AppConstants.defaultVehicleDocId,
            currentOdometerKm: 116000,
            baselineCompleted: true,
          ),
          maintenancePlan: largePlan,
          maintenanceRecords: largeRecords,
          odometerLogs: largeLogs,
        );

        await repository.restoreBackup(uid: uid, bundle: largeBundle);

        final GarageSnapshot restored = await repository.loadWorkspace(uid);
        expect(restored.preferences.uid, uid);
        expect(restored.preferences.createdAt.toUtc(), t0); // Live createdAt preserved!
        expect(restored.preferences.kmThreshold, 1800);
        expect(restored.vehicle!.id, AppConstants.defaultVehicleDocId);
        expect(restored.planItems, hasLength(10));
        expect(restored.records, hasLength(260));
        expect(restored.odometerLogs, hasLength(260));

        // Confirm stale vehicle & its subcollections were completely purged.
        final QuerySnapshot<Map<String, dynamic>> vehiclesSnap =
            await fakeFirestore
                .collection('users')
                .doc(uid)
                .collection('vehicles')
                .get();
        expect(vehiclesSnap.docs.map((d) => d.id), <String>['primary']);
        final QuerySnapshot<Map<String, dynamic>> stalePlanSnap =
            await fakeFirestore
                .collection('users')
                .doc(uid)
                .collection('vehicles')
                .doc('stale_vehicle')
                .collection('maintenancePlan')
                .get();
        expect(stalePlanSnap.docs, isEmpty);

        // Now restore a small bundle OVER the 532-doc workspace to verify >500-op chunked DELETES too!
        final GarageSnapshot smallSeed = KiaRio2012GlpTemplate.createPreviewSeed(
          now: t2,
        );
        final BackupBundle smallBundle = BackupBundle.create(
          exportedAt: t2,
          preferences: smallSeed.preferences,
          vehicle: smallSeed.vehicle!,
          maintenancePlan: smallSeed.planItems,
          maintenanceRecords: smallSeed.records,
          odometerLogs: smallSeed.odometerLogs,
        );

        await repository.restoreBackup(uid: uid, bundle: smallBundle);

        final GarageSnapshot afterShrink = await repository.loadWorkspace(uid);
        expect(afterShrink.preferences.uid, uid);
        expect(afterShrink.preferences.createdAt.toUtc(), t0);
        expect(afterShrink.planItems, hasLength(KiaRio2012GlpTemplate.itemCount));
        expect(afterShrink.records, hasLength(3));
        expect(afterShrink.odometerLogs, hasLength(4));
      },
    );

    test(
      'restoreBackup preserves createdAt and clamps updatedAt when restoring older backup over newer user doc',
      () async {
        const String uid = 'demo-user-older-backup';
        final FirestoreGarageRepository repoAtT2 = FirestoreGarageRepository(
          firestore: fakeFirestore,
          clock: () => t2,
        );

        await repoAtT2.savePreferences(
          uid,
          UserPreferences.defaults(uid: uid, now: t2),
        );

        final GarageSnapshot olderSeed = KiaRio2012GlpTemplate.createPreviewSeed(
          now: t0,
        );
        final BackupBundle olderBundle = BackupBundle.create(
          exportedAt: t0,
          preferences: olderSeed.preferences,
          vehicle: olderSeed.vehicle!,
          maintenancePlan: olderSeed.planItems,
          maintenanceRecords: olderSeed.records,
          odometerLogs: olderSeed.odometerLogs,
        );

        await repoAtT2.restoreBackup(uid: uid, bundle: olderBundle);

        final GarageSnapshot loaded = await repoAtT2.loadWorkspace(uid);
        expect(loaded.preferences.createdAt.toUtc(), t2);
        expect(
          !loaded.preferences.updatedAt.toUtc().isBefore(
            loaded.preferences.createdAt.toUtc(),
          ),
          isTrue,
        );
      },
    );

    test(
      'restoreBackup writes users/{uid} BEFORE deleting existing vehicles/subcollections so a failed user update never wipes existing data',
      () async {
        const String uid = 'demo-user-safe-restore';

        // Seed an existing workspace with vehicle, plan, record, and odometer log.
        final Vehicle originalVehicle = KiaRio2012GlpTemplate.defaultVehicle(
          now: t0,
          id: AppConstants.defaultVehicleDocId,
          currentOdometerKm: 116000,
          baselineCompleted: true,
        ).copyWith(plate: 'TEST-001');
        final List<MaintenancePlanItem> originalPlan =
            KiaRio2012GlpTemplate.defaultPlanItems(now: t0);
        final OdometerLog originalOdo = OdometerLog(
          id: 'odo_keep',
          date: t0,
          odometerKm: 116000,
          source: OdometerLogSource.onboarding,
          createdAt: t0,
        );
        await repository.initializeVehicleWorkspace(
          uid: uid,
          preferences: UserPreferences.defaults(
            uid: uid,
            now: t0,
            onboardingCompleted: true,
          ).copyWith(kmThreshold: 1200),
          vehicle: originalVehicle,
          planItems: originalPlan,
          initialOdometerLog: originalOdo,
        );

        final MaintenanceRecord originalRecord = MaintenanceRecord.create(
          id: 'rec_keep',
          date: t1,
          odometerKm: 116500,
          title: 'Cambio aceite original',
          laborCost: 60.0,
          createdAt: t1,
        );
        await repository.saveRecordAtomic(
          uid: uid,
          vehicleId: originalVehicle.id,
          record: originalRecord,
          updatedPlanItems: const <MaintenancePlanItem>[],
        );

        // Build an incoming backup bundle with different preferences & data.
        final GarageSnapshot incomingSeed =
            KiaRio2012GlpTemplate.createPreviewSeed(now: t2);
        final BackupBundle incomingBundle = BackupBundle.create(
          exportedAt: t2,
          preferences: incomingSeed.preferences.copyWith(kmThreshold: 2500),
          vehicle: incomingSeed.vehicle!.copyWith(plate: 'DEM-999'),
          maintenancePlan: incomingSeed.planItems,
          maintenanceRecords: incomingSeed.records,
          odometerLogs: incomingSeed.odometerLogs,
        );

        // 1. Simulate failure when writing users/{uid}.
        final List<String> failedOps = <String>[];
        final _RecordingInterceptingFirestore failingFirestore =
            _RecordingInterceptingFirestore(
              fakeFirestore,
              recordedOps: failedOps,
              failSetOnPath: 'users/$uid',
              failureException: FirebaseException(
                plugin: 'cloud_firestore',
                code: 'permission-denied',
                message: 'Simulated users/{uid} write failure.',
              ),
            );
        final FirestoreGarageRepository failingRepo = FirestoreGarageRepository(
          firestore: failingFirestore,
          clock: () => t2,
        );

        await expectLater(
          failingRepo.restoreBackup(uid: uid, bundle: incomingBundle),
          throwsA(
            isA<GarageFirestoreException>()
                .having(
                  (GarageFirestoreException e) => e.isPermissionDenied,
                  'isPermissionDenied',
                  isTrue,
                )
                .having(
                  (GarageFirestoreException e) => e.info.path,
                  'path',
                  'users/$uid',
                ),
          ),
        );

        // Zero deletes may have run before the user doc write succeeded.
        expect(failedOps, contains('set:users/$uid'));
        expect(
          failedOps.where((String op) => op.startsWith('delete:')),
          isEmpty,
        );

        // Existing workspace in Firestore must remain 100% intact!
        final GarageSnapshot intact = await repository.loadWorkspace(uid);
        expect(intact.preferences.kmThreshold, 1200);
        expect(intact.preferences.createdAt.toUtc(), t0);
        expect(intact.vehicle!.plate, 'TEST-001');
        expect(intact.planItems, hasLength(KiaRio2012GlpTemplate.itemCount));
        expect(
          intact.records.map((MaintenanceRecord r) => r.id),
          <String>['rec_keep'],
        );
        expect(
          intact.odometerLogs.map((OdometerLog l) => l.id),
          <String>['odo_keep'],
        );

        // 2. When users/{uid} write succeeds, verify strict ordering:
        //    users/{uid} set -> old vehicle/subcollection deletes -> restored vehicle/subcollection sets.
        final List<String> successOps = <String>[];
        final _RecordingInterceptingFirestore recordingFirestore =
            _RecordingInterceptingFirestore(
              fakeFirestore,
              recordedOps: successOps,
            );
        final FirestoreGarageRepository recordingRepo =
            FirestoreGarageRepository(
              firestore: recordingFirestore,
              clock: () => t2,
            );

        await recordingRepo.restoreBackup(uid: uid, bundle: incomingBundle);

        final int userSetIndex = successOps.indexOf('set:users/$uid');
        final int firstDeleteIndex = successOps.indexWhere(
          (String op) => op.startsWith('delete:'),
        );
        final int lastDeleteIndex = successOps.lastIndexWhere(
          (String op) => op.startsWith('delete:'),
        );
        final int firstVehicleWriteIndex = successOps.indexWhere(
          (String op) => op.startsWith('set:users/$uid/vehicles/'),
        );

        expect(userSetIndex, 0);
        expect(firstDeleteIndex, greaterThan(userSetIndex));
        expect(firstVehicleWriteIndex, greaterThan(lastDeleteIndex));

        final GarageSnapshot restored = await repository.loadWorkspace(uid);
        expect(restored.preferences.createdAt.toUtc(), t0);
        expect(restored.preferences.kmThreshold, 2500);
        expect(restored.vehicle!.plate, 'DEM-999');
        expect(restored.records, hasLength(incomingSeed.records.length));
      },
    );
  });

  group('FirestoreGarageRepository — permission-denied error wrapping', () {
    test(
      'wraps FirebaseException(permission-denied) on reads, writes, batches, and streams into GarageFirestoreException',
      () async {
        final FirebaseException denied = FirebaseException(
          plugin: 'cloud_firestore',
          code: 'permission-denied',
          message: 'Missing or insufficient permissions.',
        );
        final MockFirebaseAuth mockAuth = MockFirebaseAuth(
          signedIn: true,
          mockUser: MockUser(
            uid: 'demo-user-9',
            email: 'never-logged@example.invalid',
            isEmailVerified: true,
          ),
        );
        final List<FirestoreErrorInfo> captured = <FirestoreErrorInfo>[];
        final FirestoreGarageRepository throwingRepo =
            FirestoreGarageRepository(
              firestore: _CountingThrowingFirestore(denied),
              firebaseAuth: mockAuth,
              clock: () => t0,
              onErrorLog: captured.add,
            );

        // Read failure.
        await expectLater(
          throwingRepo.loadWorkspace('demo-user-9'),
          throwsA(
            isA<GarageFirestoreException>()
                .having((GarageFirestoreException e) => e.isPermissionDenied, 'isPermissionDenied', isTrue)
                .having((GarageFirestoreException e) => e.info.operationType, 'op', FirestoreOperationType.get)
                .having((GarageFirestoreException e) => e.info.path, 'path', 'users/demo-user-9')
                .having((GarageFirestoreException e) => e.info.authInfo.userId, 'uid', 'demo-user-9'),
          ),
        );

        // savePreferences pre-read failure reports exact failed get op on users/{uid}.
        await expectLater(
          throwingRepo.savePreferences(
            'demo-user-9',
            UserPreferences.defaults(uid: 'demo-user-9', now: t0),
          ),
          throwsA(
            isA<GarageFirestoreException>()
                .having((GarageFirestoreException e) => e.isPermissionDenied, 'isPermissionDenied', isTrue)
                .having((GarageFirestoreException e) => e.info.operationType, 'op', FirestoreOperationType.get)
                .having((GarageFirestoreException e) => e.info.path, 'path', 'users/demo-user-9'),
          ),
        );

        // Single-doc write failure.
        final Vehicle v = KiaRio2012GlpTemplate.defaultVehicle(now: t0);
        await expectLater(
          throwingRepo.saveVehicle('demo-user-9', v),
          throwsA(
            isA<GarageFirestoreException>()
                .having((GarageFirestoreException e) => e.isPermissionDenied, 'isPermissionDenied', isTrue)
                .having((GarageFirestoreException e) => e.info.operationType, 'op', FirestoreOperationType.write)
                .having((GarageFirestoreException e) => e.info.path, 'path', 'users/demo-user-9/vehicles/primary'),
          ),
        );

        // Batch commit failure.
        await expectLater(
          throwingRepo.logOdometerReading(
            uid: 'demo-user-9',
            updatedVehicle: v,
            log: OdometerLog(
              id: 'odo_denied',
              date: t0,
              odometerKm: 116000,
              source: OdometerLogSource.manual,
              createdAt: t0,
            ),
          ),
          throwsA(
            isA<GarageFirestoreException>().having(
              (GarageFirestoreException e) => e.info.path,
              'path',
              'users/demo-user-9/vehicles/primary/odometerLogs/odo_denied',
            ),
          ),
        );

        // Stream failure.
        await expectLater(
          throwingRepo.watchWorkspace('demo-user-9'),
          emitsError(
            isA<GarageFirestoreException>().having(
              (GarageFirestoreException e) => e.isPermissionDenied,
              'isPermissionDenied',
              isTrue,
            ),
          ),
        );

        // Verify zero email PII leaked into any logged FirestoreErrorInfo!
        expect(captured.length, greaterThanOrEqualTo(5));
        for (final FirestoreErrorInfo info in captured) {
          expect(info.toJsonString(), isNot(contains('never-logged')));
          expect(info.toJsonString(), isNot(contains('example.invalid')));
        }
      },
    );

    test(
      'rethrows GarageFirestoreException directly (never ParallelWaitError) when subcollection reads fail in loadWorkspace or restoreBackup',
      () async {
        const String uid = 'demo-user-subcol-err';
        await repository.initializeVehicleWorkspace(
          uid: uid,
          preferences: UserPreferences.defaults(uid: uid, now: t0),
          vehicle: KiaRio2012GlpTemplate.defaultVehicle(now: t0),
          planItems: KiaRio2012GlpTemplate.defaultPlanItems(now: t0),
          initialOdometerLog: OdometerLog(
            id: 'odo_seed',
            date: t0,
            odometerKm: 116000,
            source: OdometerLogSource.onboarding,
            createdAt: t0,
          ),
        );

        // 1. loadWorkspace fails on maintenancePlan subcollection .get().
        const String planPath = 'users/$uid/vehicles/primary/maintenancePlan';
        final List<FirestoreErrorInfo> loadLogged = <FirestoreErrorInfo>[];
        final FirestoreGarageRepository failingLoadRepo =
            FirestoreGarageRepository(
              firestore: _RecordingInterceptingFirestore(
                fakeFirestore,
                recordedOps: <String>[],
                failCollectionGetOnPath: planPath,
                failureException: FirebaseException(
                  plugin: 'cloud_firestore',
                  code: 'permission-denied',
                  message: 'Missing permissions on maintenancePlan.',
                ),
              ),
              clock: () => t0,
              onErrorLog: loadLogged.add,
            );

        await expectLater(
          failingLoadRepo.loadWorkspace(uid),
          throwsA(
            allOf(
              isA<GarageFirestoreException>(),
              isNot(isA<ParallelWaitError<dynamic, dynamic>>()),
              predicate<Object>(
                (Object e) =>
                    e is GarageFirestoreException &&
                    e.isPermissionDenied &&
                    e.info.operationType == FirestoreOperationType.list &&
                    e.info.path == planPath,
              ),
            ),
          ),
        );
        expect(loadLogged, hasLength(1));
        expect(loadLogged.single.path, planPath);

        // 2. restoreBackup fails on odometerLogs subcollection .get().
        const String odoPath = 'users/$uid/vehicles/primary/odometerLogs';
        final List<FirestoreErrorInfo> restoreLogged = <FirestoreErrorInfo>[];
        final FirestoreGarageRepository failingRestoreRepo =
            FirestoreGarageRepository(
              firestore: _RecordingInterceptingFirestore(
                fakeFirestore,
                recordedOps: <String>[],
                failCollectionGetOnPath: odoPath,
                failureException: FirebaseException(
                  plugin: 'cloud_firestore',
                  code: 'unavailable',
                  message: 'Transient network failure on odometerLogs.',
                ),
              ),
              clock: () => t1,
              onErrorLog: restoreLogged.add,
            );
        final GarageSnapshot seed = KiaRio2012GlpTemplate.createPreviewSeed(
          now: t1,
        );
        final BackupBundle bundle = BackupBundle.create(
          exportedAt: t1,
          preferences: seed.preferences,
          vehicle: seed.vehicle!,
          maintenancePlan: seed.planItems,
          maintenanceRecords: seed.records,
          odometerLogs: seed.odometerLogs,
        );

        await expectLater(
          failingRestoreRepo.restoreBackup(uid: uid, bundle: bundle),
          throwsA(
            allOf(
              isA<GarageFirestoreException>(),
              isNot(isA<ParallelWaitError<dynamic, dynamic>>()),
              predicate<Object>(
                (Object e) =>
                    e is GarageFirestoreException &&
                    e.info.code == 'unavailable' &&
                    e.info.operationType == FirestoreOperationType.list &&
                    e.info.path == odoPath,
              ),
            ),
          ),
        );
        expect(restoreLogged, hasLength(1));
        expect(restoreLogged.single.path, odoPath);
      },
    );
  });
}

Future<void> _pumpUntil(bool Function() condition) async {
  for (int i = 0; i < 50; i++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

/// Lightweight test-only [FirebaseFirestore] double that throws [exception]
/// on reads, writes, snapshots, and batch commits without importing transitive
/// `mock_exceptions`.
class _CountingThrowingFirestore implements FirebaseFirestore {
  final FirebaseException exception;
  int accessCount = 0;

  _CountingThrowingFirestore(this.exception);

  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) {
    accessCount++;
    return _ThrowingCollectionReference(collectionPath, exception);
  }

  @override
  WriteBatch batch() {
    accessCount++;
    return _ThrowingWriteBatch(exception);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

// ignore: subtype_of_sealed_class
class _ThrowingCollectionReference
    implements CollectionReference<Map<String, dynamic>> {
  final String _path;
  final FirebaseException _exception;

  _ThrowingCollectionReference(this._path, this._exception);

  @override
  String get path => _path;

  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) {
    final String resolved = path == null ? '$_path/auto' : '$_path/$path';
    return _ThrowingDocumentReference(resolved, _exception);
  }

  @override
  Future<QuerySnapshot<Map<String, dynamic>>> get([GetOptions? options]) {
    return Future<QuerySnapshot<Map<String, dynamic>>>.error(_exception);
  }

  @override
  Stream<QuerySnapshot<Map<String, dynamic>>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) {
    return Stream<QuerySnapshot<Map<String, dynamic>>>.error(_exception);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

// ignore: subtype_of_sealed_class
class _ThrowingDocumentReference
    implements DocumentReference<Map<String, dynamic>> {
  final String _path;
  final FirebaseException _exception;

  _ThrowingDocumentReference(this._path, this._exception);

  @override
  String get path => _path;

  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) {
    return _ThrowingCollectionReference('$_path/$collectionPath', _exception);
  }

  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([GetOptions? options]) {
    return Future<DocumentSnapshot<Map<String, dynamic>>>.error(_exception);
  }

  @override
  Future<void> set(Map<String, dynamic> data, [SetOptions? options]) {
    return Future<void>.error(_exception);
  }

  @override
  Future<void> delete() => Future<void>.error(_exception);

  @override
  Stream<DocumentSnapshot<Map<String, dynamic>>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) {
    return Stream<DocumentSnapshot<Map<String, dynamic>>>.error(_exception);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ThrowingWriteBatch implements WriteBatch {
  final FirebaseException _exception;

  _ThrowingWriteBatch(this._exception);

  @override
  void set<T>(DocumentReference<T> document, T data, [SetOptions? options]) {}

  @override
  void delete(DocumentReference<Object?> document) {}

  @override
  Future<void> commit() => Future<void>.error(_exception);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Delegating test wrapper around [FakeFirebaseFirestore] that records
/// chronological `set:<path>` and `delete:<path>` operations, per-batch op
/// counts, and can inject a failure on a specific document `set` or collection
/// `get` path.
class _RecordingInterceptingFirestore implements FirebaseFirestore {
  final FirebaseFirestore _inner;
  final List<String> recordedOps;
  final List<int>? recordedBatchSizes;
  final String? failSetOnPath;
  final String? failCollectionGetOnPath;
  final FirebaseException? failureException;

  _RecordingInterceptingFirestore(
    this._inner, {
    required this.recordedOps,
    this.recordedBatchSizes,
    this.failSetOnPath,
    this.failCollectionGetOnPath,
    this.failureException,
  });

  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) {
    return _RecordingCollectionReference(
      _inner.collection(collectionPath),
      recordedOps: recordedOps,
      failSetOnPath: failSetOnPath,
      failCollectionGetOnPath: failCollectionGetOnPath,
      failureException: failureException,
    );
  }

  @override
  WriteBatch batch() {
    return _RecordingWriteBatch(
      _inner.batch(),
      recordedOps: recordedOps,
      recordedBatchSizes: recordedBatchSizes,
      failSetOnPath: failSetOnPath,
      failureException: failureException,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

// ignore: subtype_of_sealed_class
class _RecordingCollectionReference
    implements CollectionReference<Map<String, dynamic>> {
  final CollectionReference<Map<String, dynamic>> _inner;
  final List<String> recordedOps;
  final String? failSetOnPath;
  final String? failCollectionGetOnPath;
  final FirebaseException? failureException;

  _RecordingCollectionReference(
    this._inner, {
    required this.recordedOps,
    this.failSetOnPath,
    this.failCollectionGetOnPath,
    this.failureException,
  });

  @override
  String get path => _inner.path;

  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) {
    return _RecordingDocumentReference(
      _inner.doc(path),
      recordedOps: recordedOps,
      failSetOnPath: failSetOnPath,
      failCollectionGetOnPath: failCollectionGetOnPath,
      failureException: failureException,
    );
  }

  @override
  Future<QuerySnapshot<Map<String, dynamic>>> get([GetOptions? options]) {
    if (failCollectionGetOnPath != null &&
        _inner.path == failCollectionGetOnPath) {
      return Future<QuerySnapshot<Map<String, dynamic>>>.error(
        failureException!,
      );
    }
    return _inner.get(options);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

// ignore: subtype_of_sealed_class
class _RecordingDocumentReference
    implements DocumentReference<Map<String, dynamic>> {
  final DocumentReference<Map<String, dynamic>> inner;
  final List<String> recordedOps;
  final String? failSetOnPath;
  final String? failCollectionGetOnPath;
  final FirebaseException? failureException;

  _RecordingDocumentReference(
    this.inner, {
    required this.recordedOps,
    this.failSetOnPath,
    this.failCollectionGetOnPath,
    this.failureException,
  });

  @override
  String get path => inner.path;

  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) {
    return _RecordingCollectionReference(
      inner.collection(collectionPath),
      recordedOps: recordedOps,
      failSetOnPath: failSetOnPath,
      failCollectionGetOnPath: failCollectionGetOnPath,
      failureException: failureException,
    );
  }

  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([GetOptions? options]) =>
      inner.get(options);

  @override
  Future<void> set(Map<String, dynamic> data, [SetOptions? options]) {
    recordedOps.add('set:${inner.path}');
    if (failSetOnPath != null && inner.path == failSetOnPath) {
      return Future<void>.error(failureException!);
    }
    return inner.set(data, options);
  }

  @override
  Future<void> delete() {
    recordedOps.add('delete:${inner.path}');
    return inner.delete();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RecordingWriteBatch implements WriteBatch {
  final WriteBatch _inner;
  final List<String> recordedOps;
  final List<int>? recordedBatchSizes;
  final String? failSetOnPath;
  final FirebaseException? failureException;
  final List<String> _pendingOps = <String>[];
  bool _hitsFailedSet = false;

  _RecordingWriteBatch(
    this._inner, {
    required this.recordedOps,
    this.recordedBatchSizes,
    this.failSetOnPath,
    this.failureException,
  });

  DocumentReference<Object?> _unwrap(DocumentReference<Object?> doc) =>
      doc is _RecordingDocumentReference ? doc.inner : doc;

  @override
  void set<T>(DocumentReference<T> document, T data, [SetOptions? options]) {
    final String docPath = document.path;
    _pendingOps.add('set:$docPath');
    if (failSetOnPath != null && docPath == failSetOnPath) {
      _hitsFailedSet = true;
    }
    _inner.set(_unwrap(document) as DocumentReference<T>, data, options);
  }

  @override
  void delete(DocumentReference<Object?> document) {
    _pendingOps.add('delete:${document.path}');
    _inner.delete(_unwrap(document));
  }

  @override
  Future<void> commit() {
    recordedOps.addAll(_pendingOps);
    recordedBatchSizes?.add(_pendingOps.length);
    if (_hitsFailedSet) {
      return Future<void>.error(failureException!);
    }
    return _inner.commit();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Delegating test double that captures the `onError` callback registered on a
/// target subcollection's `.snapshots()` stream so a test can simulate a late
/// native error arriving after `watchWorkspace` switches to a new vehicle.
class _StaleSubcollectionErrorFirestore implements FirebaseFirestore {
  final FirebaseFirestore _inner;
  final String interceptPath;
  Function? capturedOnError;

  _StaleSubcollectionErrorFirestore(
    this._inner, {
    required this.interceptPath,
  });

  void emitLateError(Object error, StackTrace stackTrace) {
    final Function? handler = capturedOnError;
    if (handler == null) {
      throw StateError('No onError callback was captured for $interceptPath.');
    }
    if (handler is void Function(Object, StackTrace)) {
      handler(error, stackTrace);
    } else if (handler is void Function(Object)) {
      handler(error);
    }
  }

  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) {
    return _StaleErrorCollectionReference(
      _inner.collection(collectionPath),
      this,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

// ignore: subtype_of_sealed_class
class _StaleErrorCollectionReference
    implements CollectionReference<Map<String, dynamic>> {
  final CollectionReference<Map<String, dynamic>> _inner;
  final _StaleSubcollectionErrorFirestore _owner;

  _StaleErrorCollectionReference(this._inner, this._owner);

  @override
  String get path => _inner.path;

  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) {
    return _StaleErrorDocumentReference(_inner.doc(path), _owner);
  }

  @override
  Stream<QuerySnapshot<Map<String, dynamic>>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) {
    final Stream<QuerySnapshot<Map<String, dynamic>>> base = _inner.snapshots(
      includeMetadataChanges: includeMetadataChanges,
      source: source,
    );
    if (_inner.path != _owner.interceptPath) {
      return base;
    }
    return _CapturingErrorStream<QuerySnapshot<Map<String, dynamic>>>(
      base,
      onCaptureErrorHandler: (Function? onError) {
        _owner.capturedOnError = onError;
      },
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

// ignore: subtype_of_sealed_class
class _StaleErrorDocumentReference
    implements DocumentReference<Map<String, dynamic>> {
  final DocumentReference<Map<String, dynamic>> _inner;
  final _StaleSubcollectionErrorFirestore _owner;

  _StaleErrorDocumentReference(this._inner, this._owner);

  @override
  String get path => _inner.path;

  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) {
    return _StaleErrorCollectionReference(
      _inner.collection(collectionPath),
      _owner,
    );
  }

  @override
  Stream<DocumentSnapshot<Map<String, dynamic>>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) {
    return _inner.snapshots(
      includeMetadataChanges: includeMetadataChanges,
      source: source,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CapturingErrorStream<T> extends Stream<T> {
  final Stream<T> _inner;
  final void Function(Function? onError) onCaptureErrorHandler;

  _CapturingErrorStream(this._inner, {required this.onCaptureErrorHandler});

  @override
  StreamSubscription<T> listen(
    void Function(T event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    onCaptureErrorHandler(onError);
    return _inner.listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }
}
