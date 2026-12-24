import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:garage/config/app_constants.dart';
import 'package:garage/data/data.dart';
import 'package:garage/domain/domain.dart';

void main() {
  final DateTime t0 = DateTime.utc(2026, 6, 1, 12, 0);
  final DateTime t1 = DateTime.utc(2026, 6, 10, 15, 30);
  final DateTime t2 = DateTime.utc(2026, 6, 20, 9, 0);

  group('InMemoryGarageRepository', () {
    test(
      'preview factory seeds zero-PII Kia Rio 2012 GLP workspace at 116,000 km',
      () async {
        final InMemoryGarageRepository repo = InMemoryGarageRepository.preview(
          clock: () => t0,
        );
        addTearDown(repo.dispose);

        final GarageSnapshot snapshot = await repo.loadWorkspace(
          AppConstants.previewUserUid,
        );

        expect(snapshot.preferences.uid, AppConstants.previewUserUid);
        expect(snapshot.preferences.currency, 'PEN');
        expect(snapshot.preferences.onboardingCompleted, isTrue);
        expect(snapshot.vehicle, isNotNull);
        expect(snapshot.vehicle!.id, AppConstants.defaultVehicleDocId);
        expect(snapshot.vehicle!.currentOdometerKm, 116000);
        expect(snapshot.vehicle!.plate, isEmpty);
        expect(snapshot.vehicle!.vin, isEmpty);
        expect(snapshot.vehicle!.engineSerial, isEmpty);
        expect(snapshot.planItems, hasLength(KiaRio2012GlpTemplate.itemCount));
        expect(snapshot.records, hasLength(3));
        expect(snapshot.odometerLogs, hasLength(4));

        // Verify unmodifiable lists.
        expect(() => snapshot.planItems.clear(), throwsUnsupportedError);
        expect(() => snapshot.records.clear(), throwsUnsupportedError);
        expect(() => snapshot.odometerLogs.clear(), throwsUnsupportedError);

        // Verify deterministic sorting of plan items (sortOrder asc) and logs/records (date desc).
        for (int i = 1; i < snapshot.planItems.length; i++) {
          expect(
            snapshot.planItems[i - 1].sortOrder <=
                snapshot.planItems[i].sortOrder,
            isTrue,
          );
        }
        for (int i = 1; i < snapshot.records.length; i++) {
          expect(
            !snapshot.records[i - 1].date.toUtc().isBefore(
              snapshot.records[i].date.toUtc(),
            ),
            isTrue,
          );
        }
        for (int i = 1; i < snapshot.odometerLogs.length; i++) {
          expect(
            !snapshot.odometerLogs[i - 1].date.toUtc().isBefore(
              snapshot.odometerLogs[i].date.toUtc(),
            ),
            isTrue,
          );
        }
      },
    );

    test(
      'watchWorkspace immediately replays current state to multiple subscribers and streams mutations',
      () async {
        final InMemoryGarageRepository repo = InMemoryGarageRepository(
          clock: () => t0,
        );
        addTearDown(repo.dispose);

        const String uid = 'demo-user-1';
        final List<GarageSnapshot> sub1Events = <GarageSnapshot>[];
        final List<GarageSnapshot> sub2Events = <GarageSnapshot>[];

        final StreamSubscription<GarageSnapshot> sub1 = repo
            .watchWorkspace(uid)
            .listen(sub1Events.add);
        final StreamSubscription<GarageSnapshot> sub2 = repo
            .watchWorkspace(uid)
            .listen(sub2Events.add);
        addTearDown(sub1.cancel);
        addTearDown(sub2.cancel);

        await Future<void>.delayed(Duration.zero);
        expect(sub1Events, hasLength(1));
        expect(sub2Events, hasLength(1));
        expect(sub1Events.first.hasVehicle, isFalse);

        final UserPreferences prefs = UserPreferences.defaults(
          uid: uid,
          now: t0,
        ).copyWith(kmThreshold: 1500, updatedAt: t1);
        await repo.savePreferences(uid, prefs);
        await Future<void>.delayed(Duration.zero);

        expect(sub1Events, hasLength(2));
        expect(sub2Events, hasLength(2));
        expect(sub1Events.last.preferences.kmThreshold, 1500);

        await sub2.cancel();
        await repo.savePreferences(
          uid,
          prefs.copyWith(daysThreshold: 45, updatedAt: t2),
        );
        await Future<void>.delayed(Duration.zero);

        expect(sub1Events, hasLength(3));
        expect(sub1Events.last.preferences.daysThreshold, 45);
        expect(sub2Events, hasLength(2));
      },
    );

    test(
      'supports full CRUD, atomic record sync, odometer append-only enforcement, and createdAt preservation',
      () async {
        final InMemoryGarageRepository repo = InMemoryGarageRepository(
          clock: () => t0,
        );
        addTearDown(repo.dispose);

        const String uid = 'demo-user-2';
        final UserPreferences prefs = UserPreferences.defaults(
          uid: uid,
          now: t0,
          onboardingCompleted: true,
        );
        final Vehicle vehicle = KiaRio2012GlpTemplate.defaultVehicle(
          now: t0,
          currentOdometerKm: 116000,
          baselineCompleted: true,
        );
        final List<MaintenancePlanItem> plan =
            KiaRio2012GlpTemplate.defaultPlanItems(now: t0);
        final OdometerLog initialLog = OdometerLog(
          id: 'odo_init',
          date: t0,
          odometerKm: 116000,
          source: OdometerLogSource.onboarding,
          createdAt: t0,
        );

        await repo.initializeVehicleWorkspace(
          uid: uid,
          preferences: prefs,
          vehicle: vehicle,
          planItems: plan,
          initialOdometerLog: initialLog,
        );

        // Saving preferences with a newer createdAt still preserves original createdAt.
        await repo.savePreferences(
          uid,
          UserPreferences.defaults(
            uid: uid,
            now: t1,
            onboardingCompleted: true,
          ).copyWith(kmThreshold: 2000),
        );
        GarageSnapshot snap = await repo.loadWorkspace(uid);
        expect(snap.preferences.createdAt.toUtc(), t0);
        expect(snap.preferences.kmThreshold, 2000);

        // Log odometer reading atomically.
        final Vehicle advancedVehicle = vehicle.copyWith(
          currentOdometerKm: 116400,
          lastOdometerDate: t1,
          avgKmPerDay: 40.0,
          updatedAt: t1,
        );
        final OdometerLog secondLog = OdometerLog(
          id: 'odo_2',
          date: t1,
          odometerKm: 116400,
          source: OdometerLogSource.manual,
          createdAt: t1,
        );
        await repo.logOdometerReading(
          uid: uid,
          updatedVehicle: advancedVehicle,
          log: secondLog,
        );

        // Reusing an existing odometer log ID fails without mutating vehicle.
        await expectLater(
          repo.logOdometerReading(
            uid: uid,
            updatedVehicle: advancedVehicle.copyWith(currentOdometerKm: 117000),
            log: secondLog,
          ),
          throwsA(isA<GarageValidationException>()),
        );
        snap = await repo.loadWorkspace(uid);
        expect(snap.vehicle!.currentOdometerKm, 116400);
        expect(snap.odometerLogs.map((OdometerLog l) => l.id), <String>[
          'odo_2',
          'odo_init',
        ]);

        // Upsert custom plan item & delete it.
        final MaintenancePlanItem customItem = MaintenancePlanItem(
          id: 'custom_rule_1',
          name: 'Limpieza de inyectores GLP',
          category: MaintenanceCategory.lpg,
          actionType: MaintenanceActionType.service,
          intervalKm: 30000,
          sortOrder: 0,
          createdAt: t1,
          updatedAt: t1,
        );
        await repo.upsertPlanItem(uid, vehicle.id, customItem);
        snap = await repo.loadWorkspace(uid);
        expect(snap.planItems.first.id, 'custom_rule_1');
        expect(snap.planItems, hasLength(KiaRio2012GlpTemplate.itemCount + 1));

        await repo.deletePlanItem(uid, vehicle.id, 'custom_rule_1');
        snap = await repo.loadWorkspace(uid);
        expect(snap.planItems, hasLength(KiaRio2012GlpTemplate.itemCount));

        // Atomic record creation updating linked plan item, vehicle, and odometer log.
        final MaintenancePlanItem oilItem = snap.planItems.firstWhere(
          (MaintenancePlanItem i) => i.templateKey == 'engine_oil',
        );
        final MaintenanceRecord oilRecord = MaintenanceRecord.create(
          id: 'rec_oil_1',
          date: t2,
          odometerKm: 117000,
          category: MaintenanceCategory.engine,
          title: 'Cambio de aceite 5W-30',
          workshop: 'Taller Lima',
          laborCost: 60.0,
          parts: <MaintenancePart>[
            MaintenancePart.create(
              name: 'Aceite 5W-30 API SP',
              quantity: 3.6,
              unitCost: 45.0,
            ),
          ],
          linkedPlanItemIds: <String>[oilItem.id],
          createdAt: t2,
        );
        final MaintenancePlanItem syncedOilItem = oilItem.copyWith(
          lastDoneKm: 117000,
          lastDoneDate: t2,
          updatedAt: t2,
        );
        final Vehicle vAfterRecord = advancedVehicle.copyWith(
          currentOdometerKm: 117000,
          lastOdometerDate: t2,
          updatedAt: t2,
        );
        final OdometerLog recordLog = OdometerLog(
          id: 'odo_rec_1',
          date: t2,
          odometerKm: 117000,
          source: OdometerLogSource.maintenance,
          createdAt: t2,
        );

        await repo.saveRecordAtomic(
          uid: uid,
          vehicleId: vehicle.id,
          record: oilRecord,
          updatedPlanItems: <MaintenancePlanItem>[syncedOilItem],
          updatedVehicle: vAfterRecord,
          newOdometerLog: recordLog,
        );

        snap = await repo.loadWorkspace(uid);
        expect(snap.records, hasLength(1));
        expect(snap.records.first.totalCost, 222.0);
        expect(snap.vehicle!.currentOdometerKm, 117000);
        expect(snap.odometerLogs, hasLength(3));
        expect(
          snap.planItems
              .firstWhere((MaintenancePlanItem i) => i.id == oilItem.id)
              .lastDoneKm,
          117000,
        );

        // Atomic record deletion reverting plan item.
        await repo.deleteRecordAtomic(
          uid: uid,
          vehicleId: vehicle.id,
          recordId: oilRecord.id,
          revertedPlanItems: <MaintenancePlanItem>[oilItem],
        );

        snap = await repo.loadWorkspace(uid);
        expect(snap.records, isEmpty);
        expect(
          snap.planItems
              .firstWhere((MaintenancePlanItem i) => i.id == oilItem.id)
              .lastDoneKm,
          isNull,
        );
      },
    );

    test(
      'rejects invalid inputs before mutating state (zero partial mutations)',
      () async {
        final InMemoryGarageRepository repo = InMemoryGarageRepository.preview(
          clock: () => t0,
        );
        addTearDown(repo.dispose);

        const String uid = AppConstants.previewUserUid;
        final GarageSnapshot before = await repo.loadWorkspace(uid);

        // Invalid UID on stream & reads.
        expect(
          repo.watchWorkspace(''),
          emitsError(isA<GarageValidationException>()),
        );
        await expectLater(
          repo.loadWorkspace('bad/uid'),
          throwsA(isA<GarageValidationException>()),
        );

        // Invalid record (mismatched totalCost) alongside valid vehicle update -> zero partial mutation!
        final MaintenanceRecord invalidRecord = MaintenanceRecord(
          id: 'rec_bad',
          date: t1,
          odometerKm: 117500,
          type: MaintenanceRecordType.preventive,
          category: MaintenanceCategory.engine,
          title: 'Servicio con total alterado',
          laborCost: 100.0,
          partsCost: 0.0,
          totalCost: 999.0,
          createdAt: t1,
          updatedAt: t1,
        );
        await expectLater(
          repo.saveRecordAtomic(
            uid: uid,
            vehicleId: before.vehicle!.id,
            record: invalidRecord,
            updatedPlanItems: const <MaintenancePlanItem>[],
            updatedVehicle: before.vehicle!.copyWith(
              currentOdometerKm: 117500,
              updatedAt: t1,
            ),
          ),
          throwsA(isA<GarageValidationException>()),
        );

        // Mismatched vehicleId vs updatedVehicle.id rejected cleanly.
        await expectLater(
          repo.saveRecordAtomic(
            uid: uid,
            vehicleId: before.vehicle!.id,
            record: MaintenanceRecord.create(
              id: 'rec_ok',
              date: t1,
              odometerKm: 117500,
              title: 'Servicio válido',
              createdAt: t1,
            ),
            updatedPlanItems: const <MaintenancePlanItem>[],
            updatedVehicle: before.vehicle!.copyWith(id: 'other_vehicle'),
          ),
          throwsA(isA<GarageValidationException>()),
        );

        final GarageSnapshot after = await repo.loadWorkspace(uid);
        expect(after, before);
      },
    );

    test(
      'restoreBackup rebinds uid, preserves createdAt, and removes stale vehicle/docs',
      () async {
        final InMemoryGarageRepository repo = InMemoryGarageRepository(
          clock: () => t2,
        );
        addTearDown(repo.dispose);

        const String targetUid = 'demo-user-restore';
        await repo.savePreferences(
          targetUid,
          UserPreferences.defaults(uid: targetUid, now: t0),
        );
        await repo.saveVehicle(
          targetUid,
          KiaRio2012GlpTemplate.defaultVehicle(now: t0, id: 'old_vehicle'),
        );

        final GarageSnapshot previewSeed =
            KiaRio2012GlpTemplate.createPreviewSeed(now: t1);
        final BackupBundle bundle = BackupBundle.create(
          exportedAt: t1,
          preferences: previewSeed.preferences, // uid == 'preview'
          vehicle: previewSeed.vehicle!,
          maintenancePlan: previewSeed.planItems,
          maintenanceRecords: previewSeed.records,
          odometerLogs: previewSeed.odometerLogs,
        );

        await repo.restoreBackup(uid: targetUid, bundle: bundle);

        final GarageSnapshot restored = await repo.loadWorkspace(targetUid);
        expect(restored.preferences.uid, targetUid);
        expect(restored.preferences.createdAt.toUtc(), t0);
        expect(restored.vehicle!.id, AppConstants.defaultVehicleDocId);
        expect(restored.planItems, hasLength(KiaRio2012GlpTemplate.itemCount));
        expect(restored.records, hasLength(3));
        expect(restored.odometerLogs, hasLength(4));
      },
    );

    test(
      'dispose completes promptly even when a workspace subscriber is paused',
      () async {
        final InMemoryGarageRepository repo = InMemoryGarageRepository.preview(
          clock: () => t0,
        );
        final List<GarageSnapshot> activeEvents = <GarageSnapshot>[];
        bool activeDone = false;
        bool pausedDone = false;

        final StreamSubscription<GarageSnapshot> activeSub = repo
            .watchWorkspace(AppConstants.previewUserUid)
            .listen(activeEvents.add, onDone: () => activeDone = true);
        final StreamSubscription<GarageSnapshot> pausedSub = repo
            .watchWorkspace(AppConstants.previewUserUid)
            .listen((_) {}, onDone: () => pausedDone = true);
        addTearDown(activeSub.cancel);
        addTearDown(pausedSub.cancel);

        await Future<void>.delayed(Duration.zero);
        pausedSub.pause();

        await expectLater(
          repo.dispose().timeout(const Duration(milliseconds: 200)),
          completes,
        );
        expect(activeDone, isTrue);

        // Resuming the paused subscription cleanly delivers done.
        pausedSub.resume();
        await Future<void>.delayed(Duration.zero);
        expect(pausedDone, isTrue);
      },
    );
  });

  group('FakeAuthRepository', () {
    test(
      'replays current user immediately, supports sign-in, cancel, errors, sign-out, and disposal',
      () async {
        final FakeAuthRepository auth = FakeAuthRepository();
        addTearDown(auth.dispose);

        final List<AppUser?> events = <AppUser?>[];
        final StreamSubscription<AppUser?> sub = auth.authStateChanges().listen(
          events.add,
        );
        addTearDown(sub.cancel);

        await Future<void>.delayed(Duration.zero);
        expect(auth.currentUser, isNull);
        expect(events, <AppUser?>[null]);

        // Simulated cancellation returns null and does not emit signed-in user.
        auth.setCancelNextSignIn(true);
        expect(await auth.signInWithGoogle(), isNull);
        expect(auth.currentUser, isNull);
        expect(auth.signInCallCount, 1);

        // Queued sign-in error throws once and resets.
        auth.setNextSignInError(StateError('network-error'));
        await expectLater(auth.signInWithGoogle(), throwsA(isA<StateError>()));

        // Normal sign-in updates currentUser and notifies listeners.
        final AppUser? signedIn = await auth.signInWithGoogle();
        expect(signedIn, FakeAuthRepository.defaultSyntheticUser);
        expect(auth.currentUser, signedIn);

        // Late subscriber immediately receives signed-in user.
        final AppUser? lateFirst = await auth.authStateChanges().first;
        expect(lateFirst, signedIn);

        // Queued sign-out error throws once, then normal sign-out succeeds.
        auth.setNextSignOutError(StateError('signout-fail'));
        await expectLater(auth.signOut(), throwsA(isA<StateError>()));
        await auth.signOut();
        expect(auth.currentUser, isNull);
        expect(auth.signOutCallCount, 2);

        await Future<void>.delayed(Duration.zero);
        expect(events, <AppUser?>[null, signedIn, null]);
      },
    );

    test(
      'dispose completes promptly even when an authStateChanges subscriber is paused',
      () async {
        final FakeAuthRepository auth = FakeAuthRepository();
        bool activeDone = false;
        bool pausedDone = false;

        final StreamSubscription<AppUser?> activeSub = auth
            .authStateChanges()
            .listen((_) {}, onDone: () => activeDone = true);
        final StreamSubscription<AppUser?> pausedSub = auth
            .authStateChanges()
            .listen((_) {}, onDone: () => pausedDone = true);
        addTearDown(activeSub.cancel);
        addTearDown(pausedSub.cancel);

        await Future<void>.delayed(Duration.zero);
        pausedSub.pause();

        await expectLater(
          auth.dispose().timeout(const Duration(milliseconds: 200)),
          completes,
        );
        expect(activeDone, isTrue);

        pausedSub.resume();
        await Future<void>.delayed(Duration.zero);
        expect(pausedDone, isTrue);
      },
    );
  });
}
