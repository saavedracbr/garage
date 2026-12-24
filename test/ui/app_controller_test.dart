import 'dart:async';
import 'dart:typed_data';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:garage/config/app_constants.dart';
import 'package:garage/data/data.dart';
import 'package:garage/domain/domain.dart';
import 'package:garage/services/export_delivery.dart';
import 'package:garage/services/notification_service.dart';
import 'package:garage/state/app_controller.dart';
import 'package:material_ui/material_ui.dart';

class _SpyGarageRepository implements GarageRepository {
  _SpyGarageRepository(this.delegate);

  final InMemoryGarageRepository delegate;
  int totalCalls = 0;
  int watchCalls = 0;
  int writeCalls = 0;
  Object? nextError;
  Duration? writeDelay;
  Duration? streamEmitDelay;
  Completer<void>? nextOdometerGate;
  Completer<void>? nextRestoreGate;
  Completer<void>? nextOnboardingGate;
  Stream<GarageSnapshot> Function(String uid, int attempt)? watchOverride;

  Future<void> _maybeDelayWrite() async {
    if (writeDelay != null) {
      await Future<void>.delayed(writeDelay!);
    }
  }

  void _recordRead() {
    totalCalls++;
    watchCalls++;
  }

  void _recordWrite() {
    totalCalls++;
    writeCalls++;
    if (nextError != null) {
      final Object error = nextError!;
      nextError = null;
      throw error;
    }
  }

  @override
  Stream<GarageSnapshot> watchWorkspace(String uid) {
    _recordRead();
    final Stream<GarageSnapshot> base = watchOverride != null
        ? watchOverride!(uid, watchCalls)
        : delegate.watchWorkspace(uid);
    if (streamEmitDelay == null) {
      return base;
    }
    return base.asyncMap((GarageSnapshot snapshot) async {
      await Future<void>.delayed(streamEmitDelay!);
      return snapshot;
    });
  }

  @override
  Future<GarageSnapshot> loadWorkspace(String uid) {
    _recordRead();
    return delegate.loadWorkspace(uid);
  }

  @override
  Future<void> savePreferences(String uid, UserPreferences prefs) async {
    _recordWrite();
    await _maybeDelayWrite();
    await delegate.savePreferences(uid, prefs);
  }

  @override
  Future<void> initializeVehicleWorkspace({
    required String uid,
    required UserPreferences preferences,
    required Vehicle vehicle,
    required List<MaintenancePlanItem> planItems,
    required OdometerLog initialOdometerLog,
  }) async {
    _recordWrite();
    final Completer<void>? gate = nextOnboardingGate;
    nextOnboardingGate = null;
    if (gate != null) {
      await gate.future;
    }
    await _maybeDelayWrite();
    await delegate.initializeVehicleWorkspace(
      uid: uid,
      preferences: preferences,
      vehicle: vehicle,
      planItems: planItems,
      initialOdometerLog: initialOdometerLog,
    );
  }

  @override
  Future<void> saveVehicle(String uid, Vehicle vehicle) async {
    _recordWrite();
    await _maybeDelayWrite();
    await delegate.saveVehicle(uid, vehicle);
  }

  @override
  Future<void> logOdometerReading({
    required String uid,
    required Vehicle updatedVehicle,
    required OdometerLog log,
  }) async {
    _recordWrite();
    final Completer<void>? gate = nextOdometerGate;
    nextOdometerGate = null;
    if (gate != null) {
      await gate.future;
    }
    await _maybeDelayWrite();
    await delegate.logOdometerReading(
      uid: uid,
      updatedVehicle: updatedVehicle,
      log: log,
    );
  }

  @override
  Future<void> upsertPlanItem(
    String uid,
    String vehicleId,
    MaintenancePlanItem item,
  ) async {
    _recordWrite();
    await _maybeDelayWrite();
    await delegate.upsertPlanItem(uid, vehicleId, item);
  }

  @override
  Future<void> deletePlanItem(
    String uid,
    String vehicleId,
    String itemId,
  ) async {
    _recordWrite();
    await _maybeDelayWrite();
    await delegate.deletePlanItem(uid, vehicleId, itemId);
  }

  @override
  Future<void> saveRecordAtomic({
    required String uid,
    required String vehicleId,
    required MaintenanceRecord record,
    required List<MaintenancePlanItem> updatedPlanItems,
    Vehicle? updatedVehicle,
    OdometerLog? newOdometerLog,
  }) async {
    _recordWrite();
    await _maybeDelayWrite();
    await delegate.saveRecordAtomic(
      uid: uid,
      vehicleId: vehicleId,
      record: record,
      updatedPlanItems: updatedPlanItems,
      updatedVehicle: updatedVehicle,
      newOdometerLog: newOdometerLog,
    );
  }

  @override
  Future<void> deleteRecordAtomic({
    required String uid,
    required String vehicleId,
    required String recordId,
    required List<MaintenancePlanItem> revertedPlanItems,
  }) async {
    _recordWrite();
    await _maybeDelayWrite();
    await delegate.deleteRecordAtomic(
      uid: uid,
      vehicleId: vehicleId,
      recordId: recordId,
      revertedPlanItems: revertedPlanItems,
    );
  }

  @override
  Future<void> restoreBackup({
    required String uid,
    required BackupBundle bundle,
  }) async {
    _recordWrite();
    final Completer<void>? gate = nextRestoreGate;
    nextRestoreGate = null;
    if (gate != null) {
      await gate.future;
    }
    await _maybeDelayWrite();
    await delegate.restoreBackup(uid: uid, bundle: bundle);
  }

  @override
  Future<void> updateOdometerLog({
    required String uid,
    required Vehicle updatedVehicle,
    required OdometerLog updatedLog,
  }) async {
    _recordWrite();
    await _maybeDelayWrite();
    await delegate.updateOdometerLog(
      uid: uid,
      updatedVehicle: updatedVehicle,
      updatedLog: updatedLog,
    );
  }

  @override
  Future<void> deleteOdometerLog({
    required String uid,
    required Vehicle updatedVehicle,
    required String logId,
  }) async {
    _recordWrite();
    await _maybeDelayWrite();
    await delegate.deleteOdometerLog(
      uid: uid,
      updatedVehicle: updatedVehicle,
      logId: logId,
    );
  }

  @override
  Future<void> upsertPlanItemsBatch(
    String uid,
    String vehicleId,
    List<MaintenancePlanItem> items,
  ) async {
    _recordWrite();
    await _maybeDelayWrite();
    await delegate.upsertPlanItemsBatch(uid, vehicleId, items);
  }

  @override
  Future<void> saveFuelLogAtomic({
    required String uid,
    required String vehicleId,
    required FuelLog log,
    Vehicle? updatedVehicle,
    OdometerLog? newOdometerLog,
  }) async {
    _recordWrite();
    await _maybeDelayWrite();
    await delegate.saveFuelLogAtomic(
      uid: uid,
      vehicleId: vehicleId,
      log: log,
      updatedVehicle: updatedVehicle,
      newOdometerLog: newOdometerLog,
    );
  }

  @override
  Future<void> deleteFuelLog({
    required String uid,
    required String vehicleId,
    required String fuelLogId,
  }) async {
    _recordWrite();
    await _maybeDelayWrite();
    await delegate.deleteFuelLog(
      uid: uid,
      vehicleId: vehicleId,
      fuelLogId: fuelLogId,
    );
  }

  @override
  Future<void> upsertPartCatalogItem(
    String uid,
    String vehicleId,
    SparePartItem item,
  ) async {
    _recordWrite();
    await _maybeDelayWrite();
    await delegate.upsertPartCatalogItem(uid, vehicleId, item);
  }

  @override
  Future<void> deletePartCatalogItem(
    String uid,
    String vehicleId,
    String partId,
  ) async {
    _recordWrite();
    await _maybeDelayWrite();
    await delegate.deletePartCatalogItem(uid, vehicleId, partId);
  }

  @override
  Future<void> upsertCheckItem(
    String uid,
    String vehicleId,
    CheckItem item,
  ) async {
    _recordWrite();
    await _maybeDelayWrite();
    await delegate.upsertCheckItem(uid, vehicleId, item);
  }

  @override
  Future<void> deleteCheckItem(
    String uid,
    String vehicleId,
    String checkId,
  ) async {
    _recordWrite();
    await _maybeDelayWrite();
    await delegate.deleteCheckItem(uid, vehicleId, checkId);
  }

  @override
  Future<void> upsertWorkshop(
    String uid,
    String vehicleId,
    Workshop workshop,
  ) async {
    _recordWrite();
    await _maybeDelayWrite();
    await delegate.upsertWorkshop(uid, vehicleId, workshop);
  }

  @override
  Future<void> deleteWorkshop(
    String uid,
    String vehicleId,
    String workshopId,
  ) async {
    _recordWrite();
    await _maybeDelayWrite();
    await delegate.deleteWorkshop(uid, vehicleId, workshopId);
  }
}

class _SpyNotificationScheduler implements NotificationScheduler {
  _SpyNotificationScheduler({this.supported = true});

  final bool supported;
  int initializeCalls = 0;
  int requestPermissionCalls = 0;
  int rescheduleCalls = 0;
  int cancelAllCalls = 0;
  final List<String> events = <String>[];

  @override
  bool get isSupportedOnPlatform => supported;

  @override
  Future<void> initialize() async {
    initializeCalls++;
    events.add('initialize');
  }

  @override
  Future<bool> requestPermission() async {
    requestPermissionCalls++;
    events.add('requestPermission');
    return true;
  }

  @override
  Future<void> rescheduleAll({
    required Vehicle vehicle,
    required UserPreferences preferences,
    required List<EvaluatedPlanItem> evaluatedItems,
    required DateTime now,
  }) async {
    rescheduleCalls++;
    events.add(
      vehicle.plate.isEmpty ? 'rescheduleAll' : 'rescheduleAll:${vehicle.plate}',
    );
  }

  @override
  Future<void> cancelAll() async {
    cancelAllCalls++;
    events.add('cancelAll');
  }
}

class _SpyFileExportPlatform implements FileExportPlatform {
  final List<({String filename, String content, String mimeType})> textExports =
      <({String filename, String content, String mimeType})>[];
  final List<({String filename, Uint8List bytes})> pdfExports =
      <({String filename, Uint8List bytes})>[];
  final List<({String filename, Uint8List bytes, String mimeType})> byteExports =
      <({String filename, Uint8List bytes, String mimeType})>[];
  String? nextPickedJson;

  @override
  Future<void> shareOrDownloadText({
    required String filename,
    required String content,
    required String mimeType,
  }) async {
    textExports.add((filename: filename, content: content, mimeType: mimeType));
  }

  @override
  Future<void> shareOrDownloadBytes({
    required String filename,
    required Uint8List bytes,
    required String mimeType,
  }) async {
    byteExports.add((filename: filename, bytes: bytes, mimeType: mimeType));
  }

  @override
  Future<void> shareOrPrintPdf({
    required String filename,
    required Uint8List pdfBytes,
  }) async {
    pdfExports.add((filename: filename, bytes: pdfBytes));
  }

  @override
  Future<String?> pickJsonFileContent() async => nextPickedJson;
}

class _ErrorAuthRepository implements AuthRepository {
  @override
  AppUser? get currentUser => null;

  @override
  Stream<AppUser?> authStateChanges() =>
      Stream<AppUser?>.error(Exception('auth unavailable'));

  @override
  Future<AppUser?> signInWithGoogle() async => null;

  @override
  Future<void> signOut() async {}
}

Future<void> _pumpMicrotasks() async {
  await Future<void>.delayed(const Duration(milliseconds: 20));
}

void main() {
  final DateTime fixedNow = DateTime.utc(2026, 6, 15, 15, 0);

  late FakeAuthRepository authRepo;
  late InMemoryGarageRepository rawCloudRepo;
  late _SpyGarageRepository cloudRepo;
  late InMemoryGarageRepository previewRepo;
  late _SpyNotificationScheduler notifications;
  late _SpyFileExportPlatform exportPlatform;
  late AppController controller;

  setUp(() {
    authRepo = FakeAuthRepository();
    rawCloudRepo = InMemoryGarageRepository(clock: () => fixedNow);
    cloudRepo = _SpyGarageRepository(rawCloudRepo);
    previewRepo = InMemoryGarageRepository.preview(clock: () => fixedNow);
    notifications = _SpyNotificationScheduler(supported: true);
    exportPlatform = _SpyFileExportPlatform();
    controller = AppController(
      authRepository: authRepo,
      cloudRepository: cloudRepo,
      previewRepository: previewRepo,
      notificationScheduler: notifications,
      fileExportPlatform: exportPlatform,
      clock: () => fixedNow,
    );
  });

  tearDown(() async {
    controller.dispose();
    await authRepo.dispose();
    await rawCloudRepo.dispose();
    await previewRepo.dispose();
  });

  group('Auth & Preview vs Cloud lifecycle', () {
    test('boots in Preview Mode with ZERO pre-auth cloud calls', () async {
      await _pumpMicrotasks();

      expect(controller.state.isLoading, isFalse);
      expect(controller.state.isPreviewMode, isTrue);
      expect(controller.state.isAuthenticated, isFalse);
      expect(controller.state.needsOnboarding, isFalse);
      expect(controller.state.vehicle?.currentOdometerKm, 116000);
      expect(controller.state.planItems, hasLength(KiaRio2012GlpTemplate.itemCount));
      expect(controller.state.records, hasLength(3));
      expect(controller.state.overdueItems, hasLength(2));
      expect(controller.state.dueSoonItems, hasLength(3));
      expect(controller.state.milestoneRadar?.targetKm, 120000);
      expect(controller.state.flutterThemeMode, ThemeMode.system);
      expect(cloudRepo.totalCalls, 0);
    });

    test(
      'sign-in new user triggers onboarding, completion seeds cloud and schedules notifications, sign-out cleans up',
      () async {
        await _pumpMicrotasks();
        expect(cloudRepo.totalCalls, 0);

        final bool signedIn = await controller.signInWithGoogle();
        await _pumpMicrotasks();

        expect(signedIn, isTrue);
        expect(controller.state.isAuthenticated, isTrue);
        expect(controller.state.needsOnboarding, isTrue);
        expect(cloudRepo.watchCalls, 1);

        final Vehicle vehicle = KiaRio2012GlpTemplate.defaultVehicle(
          now: fixedNow,
          currentOdometerKm: 116000,
        ).copyWith(plate: 'TST-007');
        final List<MaintenancePlanItem> plan =
            KiaRio2012GlpTemplate.defaultPlanItems(now: fixedNow);

        final bool completed = await controller.completeOnboarding(
          vehicle: vehicle,
          planItems: plan,
        );
        await _pumpMicrotasks();

        expect(completed, isTrue);
        expect(controller.state.needsOnboarding, isFalse);
        expect(controller.state.vehicle?.plate, 'TST-007');
        expect(controller.state.citvSchedule?.lastDigit, 7);
        expect(controller.state.citvSchedule?.monthRangeLabel, 'Octubre');
        expect(notifications.requestPermissionCalls, 1);
        expect(notifications.rescheduleCalls, 1);

        final int cloudCallsBeforeSignOut = cloudRepo.totalCalls;
        await controller.signOut();
        await _pumpMicrotasks();

        expect(controller.state.isPreviewMode, isTrue);
        expect(controller.state.vehicle?.plate, isEmpty);
        expect(notifications.cancelAllCalls, 1);
        expect(notifications.events.last, 'cancelAll');
        expect(cloudRepo.totalCalls, cloudCallsBeforeSignOut);
      },
    );

    test('sign-in cancellation produces no error and stays in Preview Mode', () async {
      await _pumpMicrotasks();
      authRepo.setCancelNextSignIn(true);

      final bool signedIn = await controller.signInWithGoogle();
      await _pumpMicrotasks();

      expect(signedIn, isFalse);
      expect(controller.state.isPreviewMode, isTrue);
      expect(controller.state.hasError, isFalse);
      expect(cloudRepo.totalCalls, 0);
    });

    test('sign-in existing user skips onboarding and reschedules notifications', () async {
      await _pumpMicrotasks();
      const String uid = 'demo-user-1';
      final GarageSnapshot seeded = KiaRio2012GlpTemplate.createPreviewSeed(
        now: fixedNow,
      );
      await rawCloudRepo.initializeVehicleWorkspace(
        uid: uid,
        preferences: seeded.preferences.copyWith(uid: uid),
        vehicle: seeded.vehicle!,
        planItems: seeded.planItems,
        initialOdometerLog: seeded.odometerLogs.last,
      );
      cloudRepo.totalCalls = 0;

      final bool signedIn = await controller.signInWithGoogle();
      await _pumpMicrotasks();

      expect(signedIn, isTrue);
      expect(controller.state.needsOnboarding, isFalse);
      expect(controller.state.vehicle?.currentOdometerKm, 116000);
      expect(notifications.rescheduleCalls, 1);
    });
  });

  group('Mutations, sync, exports, restore & error capture', () {
    test('updateOdometer logs reading, recomputes rate, and reschedules', () async {
      await _pumpMicrotasks();

      final bool ok = await controller.updateOdometer(odometerKm: 116500);
      await _pumpMicrotasks();

      expect(ok, isTrue);
      expect(controller.state.vehicle?.currentOdometerKm, 116500);
      expect(controller.state.odometerLogs, hasLength(5));
      expect(notifications.rescheduleCalls, 1);
    });

    test('saveRecord create/edit/delete syncs linked plan items and odometer', () async {
      await _pumpMicrotasks();
      final MaintenanceRecord draft = MaintenanceRecord.create(
        id: 'draft',
        date: fixedNow,
        odometerKm: 116800,
        type: MaintenanceRecordType.preventive,
        category: MaintenanceCategory.lpg,
        title: 'Cambio filtros GLP',
        workshop: 'Taller GLP Lima',
        laborCost: 60.0,
        parts: <MaintenancePart>[
          MaintenancePart.create(
            name: 'Filtro GLP fase líquida y gaseosa',
            quantity: 1.0,
            unitCost: 95.5,
          ),
        ],
        linkedPlanItemIds: const <String>['lpg_filters'],
        createdAt: fixedNow,
      );

      final bool created = await controller.saveRecord(draft: draft);
      await _pumpMicrotasks();

      expect(created, isTrue);
      expect(controller.state.vehicle?.currentOdometerKm, 116800);
      expect(
        controller.state.evaluatedItemById('lpg_filters')?.status,
        MaintenanceStatus.ok,
      );

      final MaintenanceRecord saved = controller.state.records.firstWhere(
        (MaintenanceRecord r) => r.title == 'Cambio filtros GLP',
      );
      expect(saved.totalCost, 155.5);

      final bool edited = await controller.saveRecord(
        draft: saved.copyWith(laborCost: 75.0),
        existingRecord: saved,
      );
      await _pumpMicrotasks();
      expect(edited, isTrue);
      final MaintenanceRecord updated = controller.state.records.firstWhere(
        (MaintenanceRecord r) => r.id == saved.id,
      );
      expect(updated.totalCost, 170.5);

      final bool deleted = await controller.deleteRecord(updated);
      await _pumpMicrotasks();
      expect(deleted, isTrue);
      expect(
        controller.state.records.any((MaintenanceRecord r) => r.id == saved.id),
        isFalse,
      );
      expect(
        controller.state.evaluatedItemById('lpg_filters')?.status,
        MaintenanceStatus.uninitialized,
      );
    });

    test('plan CRUD, vehicle profile, preferences & cost year filter', () async {
      await _pumpMicrotasks();

      final MaintenancePlanItem custom = MaintenancePlanItem(
        id: '',
        name: 'Limpieza inyectores GLP',
        category: MaintenanceCategory.lpg,
        actionType: MaintenanceActionType.service,
        intervalKm: 30000,
        criticality: Criticality.medium,
        createdAt: fixedNow,
        updatedAt: fixedNow,
      );
      expect(await controller.upsertPlanItem(custom, isNew: true), isTrue);
      await _pumpMicrotasks();
      final MaintenancePlanItem created = controller.state.planItems.firstWhere(
        (MaintenancePlanItem p) => p.name == 'Limpieza inyectores GLP',
      );

      expect(await controller.togglePlanItemActive(created, false), isTrue);
      await _pumpMicrotasks();
      expect(
        controller.state.evaluatedItemById(created.id)?.status,
        MaintenanceStatus.inactive,
      );

      expect(await controller.deletePlanItem(created.id), isTrue);
      await _pumpMicrotasks();
      expect(controller.state.evaluatedItemById(created.id), isNull);

      expect(
        await controller.saveVehicleProfile(
          controller.state.vehicle!.copyWith(plate: 'ABC-120'),
        ),
        isTrue,
      );
      await _pumpMicrotasks();
      expect(controller.state.citvSchedule?.lastDigit, 0);
      expect(controller.state.citvSchedule?.monthRangeLabel, 'Enero y Febrero');

      // Disabling notifications calls cancelAll()
      expect(
        await controller.savePreferences(
          controller.state.preferences.copyWith(
            themeMode: AppThemePreference.dark,
            notificationsEnabled: false,
          ),
        ),
        isTrue,
      );
      await _pumpMicrotasks();
      expect(controller.state.flutterThemeMode, ThemeMode.dark);
      expect(notifications.cancelAllCalls, 1);

      // Re-enabling requests permission and reschedules
      expect(
        await controller.savePreferences(
          controller.state.preferences.copyWith(notificationsEnabled: true),
        ),
        isTrue,
      );
      await _pumpMicrotasks();
      expect(notifications.requestPermissionCalls, 1);

      // Cost year filter updates synchronously
      final int year = controller.state.availableRecordYears.first;
      controller.setCostYearFilter(year);
      expect(controller.state.selectedCostYear, year);
      controller.setCostYearFilter(null);
      expect(controller.state.selectedCostYear, isNull);
    });

    test('exports all 4 formats and restores valid JSON while rejecting corrupt JSON', () async {
      await _pumpMicrotasks();

      final EvaluatedPlanItem firstItem = controller.state.evaluatedPlan.first;
      expect(await controller.exportSingleEventIcs(firstItem), isTrue);
      expect(await controller.exportScheduleIcs(), isTrue);
      expect(await controller.exportCsv(), isTrue);
      expect(await controller.exportBackupJson(), isTrue);
      expect(await controller.exportPdfReport(), isTrue);

      expect(exportPlatform.textExports, hasLength(4));
      expect(exportPlatform.textExports[0].content, contains('BEGIN:VCALENDAR'));
      expect(exportPlatform.textExports[1].content, contains('BEGIN:VCALENDAR'));
      expect(exportPlatform.textExports[2].content, contains('Fecha'));
      expect(exportPlatform.textExports[3].content, contains('"schemaVersion": 2'));
      expect(exportPlatform.pdfExports, hasLength(1));
      expect(
        String.fromCharCodes(exportPlatform.pdfExports.first.bytes.take(5)),
        '%PDF-',
      );

      // Corrupt JSON rejected without modifying state
      final BackupParseResult bad = controller.parseBackupJson('{bad json');
      expect(bad.isValid, isFalse);
      expect(bad.hasErrors, isTrue);

      // Valid JSON restore succeeds atomically
      final String validJson = exportPlatform.textExports[3].content;
      final BackupParseResult parsed = controller.parseBackupJson(validJson);
      expect(parsed.isValid, isTrue);

      final BackupBundle modified = parsed.bundle!.copyWith(
        vehicle: parsed.bundle!.vehicle.copyWith(currentOdometerKm: 118500),
      );
      expect(await controller.restoreBackup(modified), isTrue);
      await _pumpMicrotasks();
      expect(controller.state.vehicle?.currentOdometerKm, 118500);
    });

    test('captures GarageFirestoreException cleanly without leaking jargon', () async {
      await _pumpMicrotasks();
      await controller.signInWithGoogle();
      await _pumpMicrotasks();

      final FirestoreErrorInfo info = FirestoreErrorInfo(
        error: 'permission-denied',
        code: 'permission-denied',
        operationType: FirestoreOperationType.write,
        path: 'users/demo-user-1',
        authInfo: FirestoreAuthInfo(
          userId: 'demo-user-1',
          isSignedIn: true,
          emailVerified: true,
          isAnonymous: false,
          tenantId: null,
          providerIds: <String>['google.com'],
        ),
      );
      cloudRepo.nextError = GarageFirestoreException(
        info: info,
        cause: Exception('permission-denied'),
      );

      final bool saved = await controller.savePreferences(
        controller.state.preferences.copyWith(kmThreshold: 1500),
      );

      expect(saved, isFalse);
      expect(controller.state.hasError, isTrue);
      expect(controller.state.lastFirestoreError, info);
      expect(
        controller.state.errorMessage!.toLowerCase().contains('firestore'),
        isFalse,
      );

      controller.clearError();
      expect(controller.state.hasError, isFalse);
      expect(controller.state.lastFirestoreError, isNull);
    });

    test('generateUniqueDocId avoids collisions across frozen clock restarts', () {
      final Set<String> existing = <String>{};
      for (int i = 0; i < 5; i++) {
        final String id = controller.generateUniqueDocId('odo', existing);
        expect(DomainValidators.isValidDocId(id), isTrue);
        expect(existing.add(id), isTrue);
      }

      // Fresh controller with exact same frozen clock must skip all existing IDs
      final AppController restarted = AppController(
        authRepository: authRepo,
        cloudRepository: cloudRepo,
        previewRepository: previewRepo,
        notificationScheduler: notifications,
        fileExportPlatform: exportPlatform,
        clock: () => fixedNow,
        autoStart: false,
      );
      addTearDown(restarted.dispose);

      final String nextId = restarted.generateUniqueDocId('odo', existing);
      expect(existing.contains(nextId), isFalse);
      expect(DomainValidators.isValidDocId(nextId), isTrue);
    });
  });

  group('Iteration 2 concurrency, recovery, epoch & sanitization hardening', () {
    test(
      'initial cloud stream error sets needsOnboarding == false and retryWorkspace() recovers cleanly',
      () async {
        await _pumpMicrotasks();
        const String uid = 'demo-user-1';
        final GarageSnapshot seeded = KiaRio2012GlpTemplate.createPreviewSeed(
          now: fixedNow,
        );
        await rawCloudRepo.initializeVehicleWorkspace(
          uid: uid,
          preferences: seeded.preferences.copyWith(uid: uid),
          vehicle: seeded.vehicle!,
          planItems: seeded.planItems,
          initialOdometerLog: seeded.odometerLogs.last,
        );

        cloudRepo.watchOverride = (String targetUid, int attempt) {
          if (attempt == 1) {
            return Stream<GarageSnapshot>.error(
              Exception('cloud unavailable'),
            );
          }
          return rawCloudRepo.watchWorkspace(targetUid);
        };

        await controller.signInWithGoogle();
        await _pumpMicrotasks();

        expect(controller.state.isAuthenticated, isTrue);
        expect(controller.state.isLoading, isFalse);
        expect(controller.state.hasLoadedSnapshot, isFalse);
        expect(controller.state.needsOnboarding, isFalse);
        expect(controller.state.hasError, isTrue);

        controller.retryWorkspace();
        await _pumpMicrotasks();

        expect(controller.state.hasLoadedSnapshot, isTrue);
        expect(controller.state.hasError, isFalse);
        expect(controller.state.needsOnboarding, isFalse);
        expect(controller.state.vehicle?.currentOdometerKm, 116000);
      },
    );

    test(
      'mid-restore transient vehicle == null emission never flips needsOnboarding true',
      () async {
        await _pumpMicrotasks();
        const String uid = 'demo-user-1';
        final GarageSnapshot seeded = KiaRio2012GlpTemplate.createPreviewSeed(
          now: fixedNow,
        );
        await rawCloudRepo.initializeVehicleWorkspace(
          uid: uid,
          preferences: seeded.preferences.copyWith(uid: uid),
          vehicle: seeded.vehicle!,
          planItems: seeded.planItems,
          initialOdometerLog: seeded.odometerLogs.last,
        );

        final StreamController<GarageSnapshot> manualStream =
            StreamController<GarageSnapshot>();
        addTearDown(manualStream.close);
        cloudRepo.watchOverride = (_, _) => manualStream.stream;

        await controller.signInWithGoogle();
        manualStream.add(
          GarageSnapshot(
            preferences: seeded.preferences.copyWith(uid: uid),
            vehicle: seeded.vehicle,
            planItems: seeded.planItems,
            records: seeded.records,
            odometerLogs: seeded.odometerLogs,
          ),
        );
        await _pumpMicrotasks();
        expect(controller.state.hasLoadedSnapshot, isTrue);
        expect(controller.state.needsOnboarding, isFalse);

        final Completer<void> restoreGate = Completer<void>();
        cloudRepo.nextRestoreGate = restoreGate;
        final BackupBundle bundle = BackupBundle.create(
          exportedAt: fixedNow,
          preferences: seeded.preferences.copyWith(uid: uid),
          vehicle: seeded.vehicle!.copyWith(currentOdometerKm: 118900),
          maintenancePlan: seeded.planItems,
          maintenanceRecords: seeded.records,
          odometerLogs: seeded.odometerLogs,
        );

        final Future<bool> restoreFuture = controller.restoreBackup(bundle);
        await _pumpMicrotasks();
        expect(controller.state.isSyncing, isTrue);

        // Simulate Firestore transient emission with vehicle == null mid-restore.
        manualStream.add(GarageSnapshot.empty(uid: uid, now: fixedNow));
        await _pumpMicrotasks();

        expect(controller.state.isSyncing, isTrue);
        expect(controller.state.needsOnboarding, isFalse);

        restoreGate.complete();
        expect(await restoreFuture, isTrue);
        expect(controller.state.isSyncing, isFalse);
        expect(controller.state.needsOnboarding, isFalse);
        expect(controller.state.vehicle?.currentOdometerKm, 118900);
      },
    );

    test(
      'failed signOut() recovers live cloud stream & notifications, and Preview signOut() is a no-op',
      () async {
        await _pumpMicrotasks();

        // 1. Preview Mode signOut() must NOT kill the preview workspace stream.
        await controller.signOut();
        await _pumpMicrotasks();
        expect(notifications.cancelAllCalls, 0);
        expect(await controller.updateOdometer(odometerKm: 118888), isTrue);
        await _pumpMicrotasks();
        expect(controller.state.vehicle?.currentOdometerKm, 118888);

        // 2. Authenticated failed signOut() must restore live cloud subscription.
        const String uid = 'demo-user-1';
        final GarageSnapshot seeded = KiaRio2012GlpTemplate.createPreviewSeed(
          now: fixedNow,
        );
        await rawCloudRepo.initializeVehicleWorkspace(
          uid: uid,
          preferences: seeded.preferences.copyWith(uid: uid),
          vehicle: seeded.vehicle!,
          planItems: seeded.planItems,
          initialOdometerLog: seeded.odometerLogs.last,
        );

        await controller.signInWithGoogle();
        await _pumpMicrotasks();
        final int reschedulesBeforeFailedSignOut = notifications.rescheduleCalls;

        authRepo.setNextSignOutError(Exception('transient signOut failure'));
        await controller.signOut();
        await _pumpMicrotasks();

        expect(controller.state.isAuthenticated, isTrue);
        expect(controller.state.hasError, isTrue);
        expect(
          notifications.rescheduleCalls,
          greaterThan(reschedulesBeforeFailedSignOut),
        );

        // Mutations and live stream updates still work cleanly afterwards.
        expect(await controller.updateOdometer(odometerKm: 117777), isTrue);
        await _pumpMicrotasks();
        expect(controller.state.vehicle?.currentOdometerKm, 117777);
      },
    );

    test(
      'concurrent saveRecord(unlink R2) + deleteRecord(R1) serialize cleanly so lpg_filters reverts to null',
      () async {
        await _pumpMicrotasks();
        const String uid = 'demo-user-1';
        final GarageSnapshot seeded = KiaRio2012GlpTemplate.createPreviewSeed(
          now: fixedNow,
        );
        await rawCloudRepo.initializeVehicleWorkspace(
          uid: uid,
          preferences: seeded.preferences.copyWith(uid: uid),
          vehicle: seeded.vehicle!,
          planItems: seeded.planItems,
          initialOdometerLog: seeded.odometerLogs.last,
        );

        await controller.signInWithGoogle();
        await _pumpMicrotasks();

        final MaintenanceRecord r1Draft = MaintenanceRecord.create(
          id: 'draft_r1',
          date: DateTime.utc(2026, 5, 10),
          odometerKm: 116200,
          type: MaintenanceRecordType.preventive,
          category: MaintenanceCategory.lpg,
          title: 'Filtros GLP #1',
          laborCost: 40,
          parts: const <MaintenancePart>[],
          linkedPlanItemIds: const <String>['lpg_filters'],
          createdAt: fixedNow,
        );
        final MaintenanceRecord r2Draft = MaintenanceRecord.create(
          id: 'draft_r2',
          date: DateTime.utc(2026, 6, 1),
          odometerKm: 116500,
          type: MaintenanceRecordType.preventive,
          category: MaintenanceCategory.lpg,
          title: 'Filtros GLP #2',
          laborCost: 45,
          parts: const <MaintenancePart>[],
          linkedPlanItemIds: const <String>['lpg_filters'],
          createdAt: fixedNow,
        );

        expect(await controller.saveRecord(draft: r1Draft), isTrue);
        expect(await controller.saveRecord(draft: r2Draft), isTrue);
        await _pumpMicrotasks();

        final MaintenanceRecord r1 = controller.state.records.firstWhere(
          (MaintenanceRecord r) => r.title == 'Filtros GLP #1',
        );
        final MaintenanceRecord r2 = controller.state.records.firstWhere(
          (MaintenanceRecord r) => r.title == 'Filtros GLP #2',
        );
        expect(
          controller.state.evaluatedItemById('lpg_filters')?.item.lastDoneKm,
          116500,
        );

        cloudRepo.writeDelay = const Duration(milliseconds: 30);

        final Future<bool> op1 = controller.saveRecord(
          draft: r2.copyWith(linkedPlanItemIds: const <String>[]),
          existingRecord: r2,
        );
        final Future<bool> op2 = controller.deleteRecord(r1);

        final List<bool> results = await Future.wait<bool>(<Future<bool>>[
          op1,
          op2,
        ]);
        await _pumpMicrotasks();

        expect(results, <bool>[true, true]);
        final EvaluatedPlanItem? lpg = controller.state.evaluatedItemById(
          'lpg_filters',
        );
        expect(lpg?.item.lastDoneKm, isNull);
        expect(lpg?.item.lastDoneDate, isNull);
        expect(lpg?.status, MaintenanceStatus.uninitialized);
      },
    );

    test(
      'overlapping updateOdometer + exportCsv keeps isSyncing true via _syncDepth until both settle',
      () async {
        await _pumpMicrotasks();
        const String uid = 'demo-user-1';
        final GarageSnapshot seeded = KiaRio2012GlpTemplate.createPreviewSeed(
          now: fixedNow,
        );
        await rawCloudRepo.initializeVehicleWorkspace(
          uid: uid,
          preferences: seeded.preferences.copyWith(uid: uid),
          vehicle: seeded.vehicle!,
          planItems: seeded.planItems,
          initialOdometerLog: seeded.odometerLogs.last,
        );

        await controller.signInWithGoogle();
        await _pumpMicrotasks();

        final Completer<void> odoGate = Completer<void>();
        cloudRepo.nextOdometerGate = odoGate;

        final Future<bool> odoFuture = controller.updateOdometer(
          odometerKm: 116500,
        );
        await _pumpMicrotasks();
        expect(controller.state.isSyncing, isTrue);

        expect(await controller.exportCsv(), isTrue);
        // Must remain true while updateOdometer is still in-flight!
        expect(controller.state.isSyncing, isTrue);

        odoGate.complete();
        expect(await odoFuture, isTrue);
        expect(controller.state.isSyncing, isFalse);
        expect(controller.state.vehicle?.currentOdometerKm, 116500);
      },
    );

    test(
      'back-to-back savePreferences(false -> true -> false) under delayed stream calls requestPermission()',
      () async {
        await _pumpMicrotasks();
        const String uid = 'demo-user-1';
        final GarageSnapshot seeded = KiaRio2012GlpTemplate.createPreviewSeed(
          now: fixedNow,
        );
        await rawCloudRepo.initializeVehicleWorkspace(
          uid: uid,
          preferences: seeded.preferences.copyWith(uid: uid),
          vehicle: seeded.vehicle!,
          planItems: seeded.planItems,
          initialOdometerLog: seeded.odometerLogs.last,
        );

        cloudRepo.streamEmitDelay = const Duration(milliseconds: 40);
        await controller.signInWithGoogle();
        await Future<void>.delayed(const Duration(milliseconds: 70));

        notifications.events.clear();
        notifications.requestPermissionCalls = 0;

        expect(
          await controller.savePreferences(
            controller.state.preferences.copyWith(notificationsEnabled: false),
          ),
          isTrue,
        );
        expect(
          await controller.savePreferences(
            controller.state.preferences.copyWith(notificationsEnabled: true),
          ),
          isTrue,
        );
        expect(
          await controller.savePreferences(
            controller.state.preferences.copyWith(notificationsEnabled: false),
          ),
          isTrue,
        );

        expect(notifications.requestPermissionCalls, 1);
        expect(notifications.events, <String>[
          'cancelAll',
          'requestPermission',
          'rescheduleAll',
          'cancelAll',
        ]);
      },
    );

    test(
      'savePreferences(notificationsEnabled: false) invokes cancelAll() even when vehicle == null',
      () async {
        await _pumpMicrotasks();
        await controller.signInWithGoogle();
        await _pumpMicrotasks();

        expect(controller.state.vehicle, isNull);
        notifications.cancelAllCalls = 0;

        expect(
          await controller.savePreferences(
            controller.state.preferences.copyWith(notificationsEnabled: false),
          ),
          isTrue,
        );
        expect(notifications.cancelAllCalls, 1);
      },
    );

    test(
      'post-signOut() and post-dispose() discard in-flight notification reschedules and status leaks',
      () async {
        await _pumpMicrotasks();
        const String uid = 'demo-user-1';
        final GarageSnapshot seeded = KiaRio2012GlpTemplate.createPreviewSeed(
          now: fixedNow,
        );
        await rawCloudRepo.initializeVehicleWorkspace(
          uid: uid,
          preferences: seeded.preferences.copyWith(uid: uid),
          vehicle: seeded.vehicle!.copyWith(plate: 'TST-999'),
          planItems: seeded.planItems,
          initialOdometerLog: seeded.odometerLogs.last,
        );

        await controller.signInWithGoogle();
        await _pumpMicrotasks();

        notifications.events.clear();
        cloudRepo.writeDelay = const Duration(milliseconds: 50);

        final Future<bool> inflight = controller.updateOdometer(
          odometerKm: 117000,
        );
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await controller.signOut();
        expect(await inflight, isFalse);
        await _pumpMicrotasks();

        expect(notifications.events, <String>['cancelAll']);
        expect(controller.state.isPreviewMode, isTrue);
        expect(controller.state.statusMessage, isNull);

        // Post-dispose guard on a separate controller instance
        final _SpyNotificationScheduler disposeNotifications =
            _SpyNotificationScheduler(supported: true);
        final _SpyGarageRepository slowPreview = _SpyGarageRepository(
          InMemoryGarageRepository.preview(clock: () => fixedNow),
        );
        final FakeAuthRepository localAuth = FakeAuthRepository();
        addTearDown(() async {
          await localAuth.dispose();
          await slowPreview.delegate.dispose();
        });
        final AppController disposable = AppController(
          authRepository: localAuth,
          cloudRepository: cloudRepo,
          previewRepository: slowPreview,
          notificationScheduler: disposeNotifications,
          fileExportPlatform: exportPlatform,
          clock: () => fixedNow,
        );
        await _pumpMicrotasks();

        disposeNotifications.rescheduleCalls = 0;
        slowPreview.writeDelay = const Duration(milliseconds: 40);
        final Future<bool> pending = disposable.updateOdometer(
          odometerKm: 116888,
        );
        await Future<void>.delayed(const Duration(milliseconds: 10));
        disposable.dispose();
        expect(await pending, isFalse);
        expect(disposeNotifications.rescheduleCalls, 0);
      },
    );

    test(
      'rejecting stream onCancel handlers leak zero unhandled zone errors on auth switch and dispose',
      () async {
        final List<Object> zoneErrors = <Object>[];
        await runZonedGuarded<Future<void>>(
          () async {
            final FakeAuthRepository localAuth = FakeAuthRepository();
            final InMemoryGarageRepository localPreview =
                InMemoryGarageRepository.preview(clock: () => fixedNow);
            final _SpyGarageRepository rejectingCloud = _SpyGarageRepository(
              InMemoryGarageRepository(clock: () => fixedNow),
            );
            rejectingCloud.watchOverride = (String uid, int _) {
              final StreamController<GarageSnapshot> sc =
                  StreamController<GarageSnapshot>(
                    onCancel: () =>
                        Future<void>.error(Exception('cancel failed')),
                  );
              sc.add(GarageSnapshot.empty(uid: uid, now: fixedNow));
              return sc.stream;
            };

            final AppController localController = AppController(
              authRepository: localAuth,
              cloudRepository: rejectingCloud,
              previewRepository: localPreview,
              notificationScheduler: notifications,
              fileExportPlatform: exportPlatform,
              clock: () => fixedNow,
            );
            await _pumpMicrotasks();

            localAuth.setUser(
              const AppUser(uid: 'user-a', displayName: 'A'),
            );
            await _pumpMicrotasks();

            // Transition back to null (triggers _bindWorkspaceForUser cancel)
            localAuth.setUser(null);
            await _pumpMicrotasks();

            // Sign in as user-b then dispose (triggers dispose() cancel)
            localAuth.setUser(
              const AppUser(uid: 'user-b', displayName: 'B'),
            );
            await _pumpMicrotasks();

            localController.dispose();
            await _pumpMicrotasks();

            await localAuth.dispose();
            await localPreview.dispose();
            await rejectingCloud.delegate.dispose();
          },
          (Object error, StackTrace _) {
            zoneErrors.add(error);
          },
        );

        expect(zoneErrors, isEmpty);
      },
    );

    test(
      'generateUniqueDocId handles 60-char prefixes without infinite loop or collisions',
      () {
        final Set<String> existing = <String>{};
        final String longPrefix = 'p' * 60;
        for (int i = 0; i < 20; i++) {
          final String id = controller.generateUniqueDocId(
            longPrefix,
            existing,
          );
          expect(id.length, lessThanOrEqualTo(64));
          expect(DomainValidators.isValidDocId(id), isTrue);
          expect(existing.add(id), isTrue);
        }
      },
    );

    test(
      'sanitizeExportFilename eliminates traversal, dotfiles, empties, and overlong names',
      () {
        expect(sanitizeExportFilename('..'), 'garage_export');
        expect(sanitizeExportFilename('.'), 'garage_export');
        expect(sanitizeExportFilename(''), 'garage_export');
        expect(sanitizeExportFilename('   '), 'garage_export');
        expect(sanitizeExportFilename('../../evil.csv'), 'evil.csv');
        expect(sanitizeExportFilename(r'..\..\evil.csv'), 'evil.csv');
        expect(sanitizeExportFilename('...hidden..file..json'), 'hidden.file.json');
        expect(sanitizeExportFilename('a/b/c/..'), 'garage_export');

        final String overlongCsv = sanitizeExportFilename('${'a' * 300}.csv');
        expect(overlongCsv.length, lessThanOrEqualTo(120));
        expect(overlongCsv.endsWith('.csv'), isTrue);
        expect(overlongCsv.contains('..'), isFalse);

        final String boundaryDot = sanitizeExportFilename(
          '${'a' * 115}.b.csv',
        );
        expect(boundaryDot.length, lessThanOrEqualTo(120));
        expect(boundaryDot.contains('..'), isFalse);
        expect(boundaryDot.endsWith('.csv'), isTrue);

        final String specialChars = sanitizeExportFilename(
          'report:2026*?"<>|.pdf',
        );
        expect(specialChars.contains('/'), isFalse);
        expect(specialChars.contains('\\'), isFalse);
        expect(specialChars.startsWith('.'), isFalse);
        expect(specialChars.endsWith('.pdf'), isTrue);
      },
    );
  });

  group('Iteration 3 surgical state, echo, parity & restoring regressions', () {
    test(
      'startup authStateChanges() stream error clears isLoading and surfaces Spanish error',
      () async {
        final InMemoryGarageRepository localPreview =
            InMemoryGarageRepository.preview(clock: () => fixedNow);
        final InMemoryGarageRepository localCloud = InMemoryGarageRepository(
          clock: () => fixedNow,
        );
        final AppController authErrorController = AppController(
          authRepository: _ErrorAuthRepository(),
          cloudRepository: localCloud,
          previewRepository: localPreview,
          notificationScheduler: notifications,
          fileExportPlatform: exportPlatform,
          clock: () => fixedNow,
        );
        addTearDown(() async {
          authErrorController.dispose();
          await localPreview.dispose();
          await localCloud.dispose();
        });

        await _pumpMicrotasks();

        expect(authErrorController.state.isLoading, isFalse);
        expect(authErrorController.state.hasLoadedSnapshot, isFalse);
        expect(authErrorController.state.needsOnboarding, isFalse);
        expect(authErrorController.state.hasError, isTrue);
        expect(
          authErrorController.state.errorMessage,
          'No se pudo verificar el estado de tu sesión en este momento.',
        );

        // User tapping Reintentar recovers cleanly into Preview Mode
        authErrorController.retryWorkspace();
        await _pumpMicrotasks();
        expect(authErrorController.state.isLoading, isFalse);
        expect(authErrorController.state.hasLoadedSnapshot, isTrue);
        expect(authErrorController.state.vehicle?.currentOdometerKm, 116000);
      },
    );

    test(
      'delayed-stream echo S1 (116,500) after S2 (117,000) does not overwrite state or regress saveRecord(116,800)',
      () async {
        final InMemoryGarageRepository basePreview =
            InMemoryGarageRepository.preview(clock: () => fixedNow);
        final _SpyGarageRepository delayedPreview = _SpyGarageRepository(
          basePreview,
        )..streamEmitDelay = const Duration(milliseconds: 40);
        final FakeAuthRepository localAuth = FakeAuthRepository();
        final InMemoryGarageRepository localCloud = InMemoryGarageRepository(
          clock: () => fixedNow,
        );
        final AppController delayedController = AppController(
          authRepository: localAuth,
          cloudRepository: localCloud,
          previewRepository: delayedPreview,
          notificationScheduler: notifications,
          fileExportPlatform: exportPlatform,
          clock: () => fixedNow,
        );
        addTearDown(() async {
          delayedController.dispose();
          await localAuth.dispose();
          await basePreview.dispose();
          await localCloud.dispose();
        });

        await Future<void>.delayed(const Duration(milliseconds: 70));
        expect(delayedController.state.vehicle?.currentOdometerKm, 116000);

        expect(
          await delayedController.updateOdometer(odometerKm: 116500),
          isTrue,
        );
        expect(
          await delayedController.updateOdometer(odometerKm: 117000),
          isTrue,
        );

        // Wait until delayed echo S1 (116,500) arrives before S2 (117,000).
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(delayedController.state.vehicle?.currentOdometerKm, 117000);

        final MaintenanceRecord backdated = MaintenanceRecord.create(
          id: 'draft_backdated',
          date: fixedNow,
          odometerKm: 116800,
          type: MaintenanceRecordType.preventive,
          category: MaintenanceCategory.engine,
          title: 'Servicio registrado con retraso',
          laborCost: 50.0,
          parts: const <MaintenancePart>[],
          createdAt: fixedNow,
        );
        expect(await delayedController.saveRecord(draft: backdated), isTrue);

        // Wait for all delayed stream events to settle.
        await Future<void>.delayed(const Duration(milliseconds: 160));

        expect(delayedController.state.vehicle?.currentOdometerKm, 117000);
        final GarageSnapshot repoSnap = await basePreview.loadWorkspace(
          AppConstants.previewUserUid,
        );
        expect(repoSnap.vehicle?.currentOdometerKm, 117000);
      },
    );

    test(
      'concurrent saveRecord(engine_oil @ 116,900) + togglePlanItemActive(staleOil, false) preserves lastDoneKm and active=false',
      () async {
        await _pumpMicrotasks();
        const String uid = 'demo-user-1';
        final GarageSnapshot seeded = KiaRio2012GlpTemplate.createPreviewSeed(
          now: fixedNow,
        );
        await rawCloudRepo.initializeVehicleWorkspace(
          uid: uid,
          preferences: seeded.preferences.copyWith(uid: uid),
          vehicle: seeded.vehicle!,
          planItems: seeded.planItems,
          initialOdometerLog: seeded.odometerLogs.last,
        );

        await controller.signInWithGoogle();
        await _pumpMicrotasks();

        final MaintenancePlanItem staleOil = controller.state.planItems
            .firstWhere((MaintenancePlanItem p) => p.id == 'engine_oil');
        expect(staleOil.lastDoneKm, 109600);
        expect(staleOil.active, isTrue);

        cloudRepo.writeDelay = const Duration(milliseconds: 25);

        final MaintenanceRecord oilChange = MaintenanceRecord.create(
          id: 'draft_oil',
          date: fixedNow,
          odometerKm: 116900,
          type: MaintenanceRecordType.preventive,
          category: MaintenanceCategory.engine,
          title: 'Cambio de aceite 5W-30',
          laborCost: 50.0,
          parts: const <MaintenancePart>[],
          linkedPlanItemIds: const <String>['engine_oil'],
          createdAt: fixedNow,
        );

        final Future<bool> op1 = controller.saveRecord(draft: oilChange);
        final Future<bool> op2 = controller.togglePlanItemActive(
          staleOil,
          false,
        );
        final List<bool> results = await Future.wait<bool>(<Future<bool>>[
          op1,
          op2,
        ]);
        await _pumpMicrotasks();

        expect(results, <bool>[true, true]);
        final MaintenancePlanItem stateOil = controller.state.planItems
            .firstWhere((MaintenancePlanItem p) => p.id == 'engine_oil');
        expect(stateOil.active, isFalse);
        expect(stateOil.lastDoneKm, 116900);

        final GarageSnapshot repoSnap = await rawCloudRepo.loadWorkspace(uid);
        final MaintenancePlanItem repoOil = repoSnap.planItems.firstWhere(
          (MaintenancePlanItem p) => p.id == 'engine_oil',
        );
        expect(repoOil.active, isFalse);
        expect(repoOil.lastDoneKm, 116900);
      },
    );

    test(
      '_applyLocalSnapshot matches repo preferences.createdAt/updatedAt field-for-field on restoreBackup and completeOnboarding',
      () async {
        await _pumpMicrotasks();
        const String uid = 'demo-user-1';

        // Hold stream emissions so we assert direct _applyLocalSnapshot parity vs repo.
        final StreamController<GarageSnapshot> heldStream =
            StreamController<GarageSnapshot>();
        addTearDown(heldStream.close);
        cloudRepo.watchOverride = (_, _) => heldStream.stream;

        // Case B: Existing user preferences doc BEFORE onboarding completes
        final DateTime existingCreated = DateTime.utc(2026, 1, 1, 0, 0);
        final UserPreferences existingPrefs = UserPreferences.defaults(
          uid: uid,
          now: existingCreated,
          onboardingCompleted: false,
        );
        await rawCloudRepo.savePreferences(uid, existingPrefs);

        await controller.signInWithGoogle();
        heldStream.add(
          GarageSnapshot(
            preferences: existingPrefs,
            vehicle: null,
            planItems: const <MaintenancePlanItem>[],
            records: const <MaintenanceRecord>[],
            odometerLogs: const <OdometerLog>[],
          ),
        );
        await _pumpMicrotasks();

        final UserPreferences customIncomingPrefs = UserPreferences.defaults(
          uid: uid,
          now: fixedNow,
        ).copyWith(kmThreshold: 2000);
        final Vehicle onboardingVehicle = KiaRio2012GlpTemplate.defaultVehicle(
          now: fixedNow,
          currentOdometerKm: 116000,
        );
        final List<MaintenancePlanItem> onboardingPlan =
            KiaRio2012GlpTemplate.defaultPlanItems(now: fixedNow);

        expect(
          await controller.completeOnboarding(
            vehicle: onboardingVehicle,
            planItems: onboardingPlan,
            preferences: customIncomingPrefs,
          ),
          isTrue,
        );
        final GarageSnapshot repoAfterOnboarding = await rawCloudRepo
            .loadWorkspace(uid);
        expect(
          controller.state.preferences,
          equals(repoAfterOnboarding.preferences),
        );
        expect(
          controller.state.preferences.createdAt.toUtc(),
          existingCreated,
        );
        expect(controller.state.snapshot, equals(repoAfterOnboarding));

        // Case A: Restoring an OLDER backup onto existing user preserves createdAt & clamps updatedAt
        final DateTime oldBackupTime = DateTime.utc(2025, 1, 15, 10, 0);
        final BackupBundle olderBundle = BackupBundle.create(
          exportedAt: oldBackupTime,
          preferences: UserPreferences.defaults(
            uid: 'other-uid',
            now: oldBackupTime,
            onboardingCompleted: true,
          ).copyWith(daysThreshold: 45),
          vehicle: onboardingVehicle.copyWith(currentOdometerKm: 118400),
          maintenancePlan: onboardingPlan,
          maintenanceRecords: const <MaintenanceRecord>[],
          odometerLogs: repoAfterOnboarding.odometerLogs,
        );

        expect(await controller.restoreBackup(olderBundle), isTrue);
        final GarageSnapshot repoAfterRestore = await rawCloudRepo
            .loadWorkspace(uid);
        expect(
          controller.state.preferences,
          equals(repoAfterRestore.preferences),
        );
        expect(
          controller.state.preferences.createdAt.toUtc(),
          existingCreated,
        );
        expect(
          controller.state.preferences.updatedAt.toUtc(),
          fixedNow.toUtc(),
        );
        expect(controller.state.snapshot, equals(repoAfterRestore));
      },
    );

    test(
      'isRestoring is true only during restoreBackup (ignoring transient vehicle == null) while needsOnboarding stays true during in-flight completeOnboarding',
      () async {
        await _pumpMicrotasks();
        const String uid = 'demo-user-1';
        final StreamController<GarageSnapshot> manualStream =
            StreamController<GarageSnapshot>();
        addTearDown(manualStream.close);
        cloudRepo.watchOverride = (_, _) => manualStream.stream;

        await controller.signInWithGoogle();
        manualStream.add(GarageSnapshot.empty(uid: uid, now: fixedNow));
        await _pumpMicrotasks();

        expect(controller.state.needsOnboarding, isTrue);
        expect(controller.state.isRestoring, isFalse);

        // 1. In-flight completeOnboarding MUST keep needsOnboarding == true and isRestoring == false
        final Completer<void> onboardingGate = Completer<void>();
        cloudRepo.nextOnboardingGate = onboardingGate;
        final Vehicle vehicle = KiaRio2012GlpTemplate.defaultVehicle(
          now: fixedNow,
          currentOdometerKm: 116000,
        );
        final List<MaintenancePlanItem> plan =
            KiaRio2012GlpTemplate.defaultPlanItems(now: fixedNow);

        final Future<bool> onboardingFuture = controller.completeOnboarding(
          vehicle: vehicle,
          planItems: plan,
        );
        await _pumpMicrotasks();

        expect(controller.state.isSyncing, isTrue);
        expect(controller.state.isRestoring, isFalse);
        expect(controller.state.needsOnboarding, isTrue);

        onboardingGate.complete();
        expect(await onboardingFuture, isTrue);
        expect(controller.state.isSyncing, isFalse);
        expect(controller.state.isRestoring, isFalse);
        expect(controller.state.needsOnboarding, isFalse);
        expect(controller.state.vehicle?.currentOdometerKm, 116000);

        // 2. In-flight restoreBackup sets isRestoring == true and ignores transient vehicle == null
        final Completer<void> restoreGate = Completer<void>();
        cloudRepo.nextRestoreGate = restoreGate;
        final BackupBundle bundle = BackupBundle.create(
          exportedAt: fixedNow,
          preferences: controller.state.preferences,
          vehicle: controller.state.vehicle!.copyWith(
            currentOdometerKm: 118900,
          ),
          maintenancePlan: controller.state.planItems,
          maintenanceRecords: controller.state.records,
          odometerLogs: controller.state.odometerLogs,
        );

        final Future<bool> restoreFuture = controller.restoreBackup(bundle);
        await _pumpMicrotasks();

        expect(controller.state.isSyncing, isTrue);
        expect(controller.state.isRestoring, isTrue);
        expect(controller.state.needsOnboarding, isFalse);

        // Transient mid-restore empty snapshot is ignored -> vehicle does NOT flicker null!
        manualStream.add(GarageSnapshot.empty(uid: uid, now: fixedNow));
        await _pumpMicrotasks();
        expect(controller.state.vehicle, isNotNull);
        expect(controller.state.vehicle?.currentOdometerKm, 116000);
        expect(controller.state.isRestoring, isTrue);
        expect(controller.state.needsOnboarding, isFalse);

        restoreGate.complete();
        expect(await restoreFuture, isTrue);
        expect(controller.state.isRestoring, isFalse);
        expect(controller.state.isSyncing, isFalse);
        expect(controller.state.needsOnboarding, isFalse);
        expect(controller.state.vehicle?.currentOdometerKm, 118900);
      },
    );

    test(
      'FirestoreGarageRepository with microsecond clock preserves local parity, suppresses delayed & torn partial echoes, and applies genuine remote updates',
      () async {
        const String uid = 'fs-user-1';
        int tick = 0;
        DateTime microClock() =>
            DateTime.utc(2026, 6, 15, 15, 0, ++tick, 123, 456);

        final FakeFirebaseFirestore fakeFs = FakeFirebaseFirestore();
        final FirestoreGarageRepository fsRepo = FirestoreGarageRepository(
          firestore: fakeFs,
          clock: microClock,
        );
        final StreamController<GarageSnapshot> fsStream =
            StreamController<GarageSnapshot>.broadcast();
        addTearDown(fsStream.close);

        final _GenericStreamGarageRepo wrappedFs = _GenericStreamGarageRepo(
          delegate: fsRepo,
          watchOverride: (_) => fsStream.stream,
        );
        final FakeAuthRepository localAuth = FakeAuthRepository(
          initialUser: const AppUser(
            uid: uid,
            email: 'owner@example.com',
            displayName: 'Propietario',
          ),
        );
        final AppController fsController = AppController(
          authRepository: localAuth,
          cloudRepository: wrappedFs,
          previewRepository: InMemoryGarageRepository.preview(clock: microClock),
          notificationScheduler: _SpyNotificationScheduler(),
          fileExportPlatform: _SpyFileExportPlatform(),
          clock: microClock,
        );
        addTearDown(fsController.dispose);
        addTearDown(localAuth.dispose);

        final DateTime seedNow = DateTime.utc(2026, 6, 1, 12, 0);
        final GarageSnapshot seeded = KiaRio2012GlpTemplate.createPreviewSeed(
          now: seedNow,
        );
        await fsRepo.initializeVehicleWorkspace(
          uid: uid,
          preferences: seeded.preferences.copyWith(uid: uid),
          vehicle: seeded.vehicle!,
          planItems: seeded.planItems,
          initialOdometerLog: seeded.odometerLogs.last,
        );
        final GarageSnapshot initialLoaded = await fsRepo.loadWorkspace(uid);
        await _pumpMicrotasks();
        fsStream.add(initialLoaded);
        await _pumpMicrotasks();

        // 1. Back-to-back writes with microsecond clock match Firestore ms truncation.
        expect(await fsController.updateOdometer(odometerKm: 116500), isTrue);
        final GarageSnapshot snapAfterS1 = await fsRepo.loadWorkspace(uid);
        expect(fsController.state.vehicle?.currentOdometerKm, 116500);
        expect(
          fsController.state.vehicle?.updatedAt.microsecond,
          0,
          reason: 'AppController must stamp UTC milliseconds for Firestore parity',
        );

        expect(await fsController.updateOdometer(odometerKm: 117000), isTrue);
        expect(fsController.state.vehicle?.currentOdometerKm, 117000);

        // 2. Torn multi-collection partial echo (new vehicle 116500 + stale initial logs)
        //    AND delayed full S1 echo MUST NOT revert S2 (117000).
        fsStream.add(
          GarageSnapshot(
            preferences: snapAfterS1.preferences,
            vehicle: snapAfterS1.vehicle,
            planItems: snapAfterS1.planItems,
            records: snapAfterS1.records,
            odometerLogs: initialLoaded.odometerLogs,
          ),
        );
        await _pumpMicrotasks();
        expect(fsController.state.vehicle?.currentOdometerKm, 117000);

        fsStream.add(snapAfterS1);
        await _pumpMicrotasks();
        expect(fsController.state.vehicle?.currentOdometerKm, 117000);

        // 3. Genuine remote update (117500 unseen locally) applies immediately.
        final Vehicle remoteVehicle = fsController.state.vehicle!.copyWith(
          currentOdometerKm: 117500,
          updatedAt: DateTime.utc(2026, 6, 15, 16, 0),
        );
        fsStream.add(
          GarageSnapshot(
            preferences: fsController.state.preferences,
            vehicle: remoteVehicle,
            planItems: fsController.state.planItems,
            records: fsController.state.records,
            odometerLogs: fsController.state.odometerLogs,
          ),
        );
        await _pumpMicrotasks();
        expect(fsController.state.vehicle?.currentOdometerKm, 117500);
      },
    );

    test(
      'restoreBackup with advancing clock and pre-existing null-vehicle user doc matches loadWorkspace(uid)',
      () async {
        const String uid = 'demo-user-1';
        int tick = 0;
        DateTime advancingClock() =>
            DateTime.utc(2026, 6, 15, 15, 0, 0, (++tick) * 100);

        final InMemoryGarageRepository advRaw = InMemoryGarageRepository(
          clock: advancingClock,
        );
        final _SpyGarageRepository advCloud = _SpyGarageRepository(advRaw);
        final StreamController<GarageSnapshot> held =
            StreamController<GarageSnapshot>();
        addTearDown(held.close);
        advCloud.watchOverride = (_, _) => held.stream;

        final FakeAuthRepository advAuth = FakeAuthRepository(
          initialUser: const AppUser(
            uid: uid,
            email: 'owner@example.com',
            displayName: 'Propietario',
          ),
        );
        final AppController advController = AppController(
          authRepository: advAuth,
          cloudRepository: advCloud,
          previewRepository: InMemoryGarageRepository.preview(
            clock: advancingClock,
          ),
          notificationScheduler: _SpyNotificationScheduler(),
          fileExportPlatform: _SpyFileExportPlatform(),
          clock: advancingClock,
        );
        addTearDown(advController.dispose);
        addTearDown(advAuth.dispose);

        final DateTime preExistingCreated = DateTime.utc(2025, 5, 1, 10, 0);
        final UserPreferences preExistingPrefs = UserPreferences.defaults(
          uid: uid,
          now: preExistingCreated,
          onboardingCompleted: false,
        );
        await advRaw.savePreferences(uid, preExistingPrefs);
        await _pumpMicrotasks();
        held.add(
          GarageSnapshot(
            preferences: preExistingPrefs,
            vehicle: null,
            planItems: const <MaintenancePlanItem>[],
            records: const <MaintenanceRecord>[],
            odometerLogs: const <OdometerLog>[],
          ),
        );
        await _pumpMicrotasks();

        final DateTime oldBackupTime = DateTime.utc(2024, 1, 15, 10, 0);
        final BackupBundle bundle = BackupBundle.create(
          exportedAt: oldBackupTime,
          preferences: UserPreferences.defaults(
            uid: 'other-uid',
            now: oldBackupTime,
            onboardingCompleted: true,
          ),
          vehicle: KiaRio2012GlpTemplate.defaultVehicle(
            now: oldBackupTime,
            currentOdometerKm: 116000,
          ),
          maintenancePlan: KiaRio2012GlpTemplate.defaultPlanItems(
            now: oldBackupTime,
          ),
          maintenanceRecords: const <MaintenanceRecord>[],
          odometerLogs: const <OdometerLog>[],
        );

        expect(await advController.restoreBackup(bundle), isTrue);
        final GarageSnapshot repoSnap = await advRaw.loadWorkspace(uid);
        expect(advController.state.preferences, equals(repoSnap.preferences));
        expect(
          advController.state.preferences.createdAt.toUtc(),
          preExistingCreated,
        );
        expect(advController.state.snapshot, equals(repoSnap));
      },
    );

    test(
      'failed signOut() mid-restore clears isRestoring even when rebound stream errors',
      () async {
        await _pumpMicrotasks();
        const String uid = 'demo-user-1';
        int attempt = 0;
        final StreamController<GarageSnapshot> firstStream =
            StreamController<GarageSnapshot>();
        final StreamController<GarageSnapshot> secondStream =
            StreamController<GarageSnapshot>();
        addTearDown(firstStream.close);
        addTearDown(secondStream.close);
        cloudRepo.watchOverride = (_, _) {
          attempt++;
          return attempt == 1 ? firstStream.stream : secondStream.stream;
        };

        await controller.signInWithGoogle();
        final GarageSnapshot seeded = KiaRio2012GlpTemplate.createPreviewSeed(
          now: fixedNow,
        );
        firstStream.add(
          GarageSnapshot(
            preferences: seeded.preferences.copyWith(uid: uid),
            vehicle: seeded.vehicle,
            planItems: seeded.planItems,
            records: seeded.records,
            odometerLogs: seeded.odometerLogs,
          ),
        );
        await _pumpMicrotasks();

        final Completer<void> restoreGate = Completer<void>();
        cloudRepo.nextRestoreGate = restoreGate;
        final BackupBundle bundle = BackupBundle.create(
          exportedAt: fixedNow,
          preferences: controller.state.preferences,
          vehicle: controller.state.vehicle!,
          maintenancePlan: controller.state.planItems,
          maintenanceRecords: controller.state.records,
          odometerLogs: controller.state.odometerLogs,
        );

        final Future<bool> restoreFuture = controller.restoreBackup(bundle);
        await _pumpMicrotasks();
        expect(controller.state.isRestoring, isTrue);

        authRepo.setNextSignOutError(Exception('network outage'));
        await controller.signOut();
        secondStream.addError(Exception('rebind stream failed'));
        restoreGate.complete();
        await restoreFuture;
        await _pumpMicrotasks();

        expect(controller.state.isRestoring, isFalse);
        expect(controller.state.hasError, isTrue);
      },
    );

    test(
      'concurrent updateOdometer(117000) + saveVehicleProfile(staleVehicle) preserves 117000 and updated plate',
      () async {
        await _pumpMicrotasks();
        const String uid = 'demo-user-1';
        final GarageSnapshot seeded = KiaRio2012GlpTemplate.createPreviewSeed(
          now: fixedNow,
        );
        await rawCloudRepo.initializeVehicleWorkspace(
          uid: uid,
          preferences: seeded.preferences.copyWith(uid: uid),
          vehicle: seeded.vehicle!,
          planItems: seeded.planItems,
          initialOdometerLog: seeded.odometerLogs.last,
        );
        await controller.signInWithGoogle();
        await _pumpMicrotasks();

        final Vehicle staleVehicle = controller.state.vehicle!;
        cloudRepo.writeDelay = const Duration(milliseconds: 25);

        final List<bool> results = await Future.wait<bool>(<Future<bool>>[
          controller.updateOdometer(odometerKm: 117000),
          controller.saveVehicleProfile(staleVehicle.copyWith(plate: 'TST-120')),
        ]);
        await _pumpMicrotasks();

        expect(results, <bool>[true, true]);
        expect(controller.state.vehicle?.currentOdometerKm, 117000);
        expect(controller.state.vehicle?.plate, 'TST-120');

        final GarageSnapshot repoSnap = await rawCloudRepo.loadWorkspace(uid);
        expect(repoSnap.vehicle?.currentOdometerKm, 117000);
        expect(repoSnap.vehicle?.plate, 'TST-120');
      },
    );
  });

  group('Phase 2 controller flows', () {
    test('covers fuel logs, odometer edit/delete, template upgrade, check item auto-resolve, parts catalog, workshops, attachments & fuel CSV', () async {
      final InMemoryAttachmentRepository attachmentRepo =
          InMemoryAttachmentRepository();
      final AppController p2Controller = AppController(
        authRepository: authRepo,
        cloudRepository: cloudRepo,
        previewRepository: previewRepo,
        previewAttachmentRepository: attachmentRepo,
        notificationScheduler: notifications,
        fileExportPlatform: exportPlatform,
        clock: () => fixedNow,
      );
      addTearDown(p2Controller.dispose);
      await _pumpMicrotasks();

      // Fuel log create + delete
      final FuelLog fuel = FuelLog.create(
        id: 'fuel_test_1',
        date: fixedNow,
        odometerKm: 116250,
        fuelKind: FuelKind.glp,
        volumeGallons: 9.2,
        inputUnit: FuelVolumeUnit.gallons,
        totalCost: 62.56,
        fullTank: true,
        station: 'Grifo Demo Lima',
        createdAt: fixedNow,
      );
      expect(await p2Controller.saveFuelLog(draft: fuel), isTrue);
      await _pumpMicrotasks();
      expect(p2Controller.state.fuelLogs.any((FuelLog f) => f.station == 'Grifo Demo Lima'), isTrue);
      expect(p2Controller.state.fuelAnalytics.overfillWarnings, isNotEmpty);
      expect(await p2Controller.exportFuelCsv(), isTrue);
      expect(exportPlatform.textExports.last.filename, contains('tanqueadas'));
      final FuelLog savedFuel = p2Controller.state.fuelLogs.firstWhere(
        (FuelLog f) => f.station == 'Grifo Demo Lima',
      );
      expect(await p2Controller.deleteFuelLog(savedFuel), isTrue);
      await _pumpMicrotasks();

      // Odometer log edit
      final OdometerLog firstOdo = p2Controller.state.odometerLogs.first;
      expect(
        await p2Controller.editOdometerLog(
          existingLog: firstOdo,
          odometerKm: firstOdo.odometerKm + 50,
          date: firstOdo.date,
        ),
        isTrue,
      );
      await _pumpMicrotasks();

      // Add missing template plan items (inserts missing on 19-item plan)
      final List<MaintenancePlanItem> phase1Items = p2Controller.state.planItems
          .where((MaintenancePlanItem p) => p.templateKey == 'glp_tank_retest')
          .toList();
      if (phase1Items.isNotEmpty) {
        expect(await p2Controller.deletePlanItem(phase1Items.first.id), isTrue);
        await _pumpMicrotasks();
        expect(p2Controller.state.missingTemplatePlanItems, isNotEmpty);
        expect(await p2Controller.addMissingTemplatePlanItems(), isTrue);
        await _pumpMicrotasks();
        expect(p2Controller.state.missingTemplatePlanItems, isEmpty);
      }

      // Check item + auto-resolve via saveRecord
      final CheckItem check = CheckItem(
        id: 'chk_noise_1',
        title: 'Ruido leve al frenar',
        category: MaintenanceCategory.brakes,
        priority: Criticality.medium,
        status: CheckItemStatus.open,
        reportedDate: fixedNow,
        reportedOdometerKm: 116000,
        createdAt: fixedNow,
        updatedAt: fixedNow,
      );
      expect(await p2Controller.saveCheckItem(check, isNew: true), isTrue);
      await _pumpMicrotasks();
      final CheckItem createdCheck = p2Controller.state.checkItems.firstWhere(
        (CheckItem c) => c.title == 'Ruido leve al frenar',
      );
      expect(createdCheck.status, CheckItemStatus.open);
      final MaintenanceRecord resolveRec = MaintenanceRecord.create(
        id: 'rec_resolve_chk',
        date: fixedNow,
        odometerKm: 116260,
        category: MaintenanceCategory.brakes,
        title: 'Cambio de pastillas delanteras',
        laborCost: 50,
        createdAt: fixedNow,
      );
      expect(
        await p2Controller.saveRecord(
          draft: resolveRec,
          sourceCheckItemId: createdCheck.id,
        ),
        isTrue,
      );
      await _pumpMicrotasks();
      expect(
        p2Controller.state.checkItems
            .firstWhere((CheckItem c) => c.id == createdCheck.id)
            .status,
        CheckItemStatus.resolved,
      );

      // Custom spare part CRUD
      final SparePartItem part = SparePartItem(
        id: 'part_custom_1',
        name: 'Foco H4 Osram',
        category: MaintenanceCategory.electrical,
        unitLabel: 'ud',
        referencePricePen: 35.0,
        isCustom: true,
        createdAt: fixedNow,
        updatedAt: fixedNow,
      );
      expect(await p2Controller.saveCustomPart(part, isNew: true), isTrue);
      await _pumpMicrotasks();
      final SparePartItem savedPart = p2Controller.state.customParts.firstWhere(
        (SparePartItem p) => p.name == 'Foco H4 Osram',
      );
      expect(await p2Controller.deleteCustomPart(savedPart.id), isTrue);
      await _pumpMicrotasks();

      // Workshop CRUD
      final Workshop shop = Workshop(
        id: 'ws_1',
        name: 'Taller Surquillo Test',
        district: 'Surquillo',
        specialties: const <String>['GLP', 'Frenos'],
        isFavorite: true,
        createdAt: fixedNow,
        updatedAt: fixedNow,
      );
      expect(await p2Controller.saveWorkshop(shop, isNew: true), isTrue);
      await _pumpMicrotasks();
      final Workshop savedShop = p2Controller.state.workshops.firstWhere(
        (Workshop w) => w.name == 'Taller Surquillo Test',
      );
      expect(await p2Controller.deleteWorkshop(savedShop.id), isTrue);
      await _pumpMicrotasks();

      // Attachment upload + delete
      final AttachmentRef? ref = await p2Controller.uploadAttachment(
        rawBytes: Uint8List.fromList(<int>[0x25, 0x50, 0x44, 0x46, 0x2D]),
        filename: 'boleta_test.pdf',
        mimeType: 'application/pdf',
        label: 'Boleta Taller',
      );
      expect(ref, isNotNull);
      await p2Controller.deleteAttachment(ref!);
    });
  });
}

class _GenericStreamGarageRepo implements GarageRepository {
  _GenericStreamGarageRepo({
    required this.delegate,
    required this.watchOverride,
  });

  final GarageRepository delegate;
  final Stream<GarageSnapshot> Function(String uid) watchOverride;

  @override
  Stream<GarageSnapshot> watchWorkspace(String uid) => watchOverride(uid);

  @override
  Future<GarageSnapshot> loadWorkspace(String uid) =>
      delegate.loadWorkspace(uid);

  @override
  Future<void> savePreferences(String uid, UserPreferences preferences) =>
      delegate.savePreferences(uid, preferences);

  @override
  Future<void> initializeVehicleWorkspace({
    required String uid,
    required UserPreferences preferences,
    required Vehicle vehicle,
    required List<MaintenancePlanItem> planItems,
    required OdometerLog initialOdometerLog,
  }) => delegate.initializeVehicleWorkspace(
    uid: uid,
    preferences: preferences,
    vehicle: vehicle,
    planItems: planItems,
    initialOdometerLog: initialOdometerLog,
  );

  @override
  Future<void> saveVehicle(String uid, Vehicle vehicle) =>
      delegate.saveVehicle(uid, vehicle);

  @override
  Future<void> logOdometerReading({
    required String uid,
    required Vehicle updatedVehicle,
    required OdometerLog log,
  }) => delegate.logOdometerReading(
    uid: uid,
    updatedVehicle: updatedVehicle,
    log: log,
  );

  @override
  Future<void> updateOdometerLog({
    required String uid,
    required Vehicle updatedVehicle,
    required OdometerLog updatedLog,
  }) => delegate.updateOdometerLog(
    uid: uid,
    updatedVehicle: updatedVehicle,
    updatedLog: updatedLog,
  );

  @override
  Future<void> deleteOdometerLog({
    required String uid,
    required Vehicle updatedVehicle,
    required String logId,
  }) => delegate.deleteOdometerLog(
    uid: uid,
    updatedVehicle: updatedVehicle,
    logId: logId,
  );

  @override
  Future<void> upsertPlanItem(
    String uid,
    String vehicleId,
    MaintenancePlanItem item,
  ) => delegate.upsertPlanItem(uid, vehicleId, item);

  @override
  Future<void> upsertPlanItemsBatch(
    String uid,
    String vehicleId,
    List<MaintenancePlanItem> items,
  ) => delegate.upsertPlanItemsBatch(uid, vehicleId, items);

  @override
  Future<void> deletePlanItem(String uid, String vehicleId, String itemId) =>
      delegate.deletePlanItem(uid, vehicleId, itemId);

  @override
  Future<void> saveRecordAtomic({
    required String uid,
    required String vehicleId,
    required MaintenanceRecord record,
    required List<MaintenancePlanItem> updatedPlanItems,
    Vehicle? updatedVehicle,
    OdometerLog? newOdometerLog,
  }) => delegate.saveRecordAtomic(
    uid: uid,
    vehicleId: vehicleId,
    record: record,
    updatedPlanItems: updatedPlanItems,
    updatedVehicle: updatedVehicle,
    newOdometerLog: newOdometerLog,
  );

  @override
  Future<void> deleteRecordAtomic({
    required String uid,
    required String vehicleId,
    required String recordId,
    required List<MaintenancePlanItem> revertedPlanItems,
  }) => delegate.deleteRecordAtomic(
    uid: uid,
    vehicleId: vehicleId,
    recordId: recordId,
    revertedPlanItems: revertedPlanItems,
  );

  @override
  Future<void> saveFuelLogAtomic({
    required String uid,
    required String vehicleId,
    required FuelLog log,
    Vehicle? updatedVehicle,
    OdometerLog? newOdometerLog,
  }) => delegate.saveFuelLogAtomic(
    uid: uid,
    vehicleId: vehicleId,
    log: log,
    updatedVehicle: updatedVehicle,
    newOdometerLog: newOdometerLog,
  );

  @override
  Future<void> deleteFuelLog({
    required String uid,
    required String vehicleId,
    required String fuelLogId,
  }) => delegate.deleteFuelLog(
    uid: uid,
    vehicleId: vehicleId,
    fuelLogId: fuelLogId,
  );

  @override
  Future<void> upsertPartCatalogItem(
    String uid,
    String vehicleId,
    SparePartItem item,
  ) => delegate.upsertPartCatalogItem(uid, vehicleId, item);

  @override
  Future<void> deletePartCatalogItem(
    String uid,
    String vehicleId,
    String partId,
  ) => delegate.deletePartCatalogItem(uid, vehicleId, partId);

  @override
  Future<void> upsertCheckItem(
    String uid,
    String vehicleId,
    CheckItem item,
  ) => delegate.upsertCheckItem(uid, vehicleId, item);

  @override
  Future<void> deleteCheckItem(
    String uid,
    String vehicleId,
    String checkId,
  ) => delegate.deleteCheckItem(uid, vehicleId, checkId);

  @override
  Future<void> upsertWorkshop(
    String uid,
    String vehicleId,
    Workshop workshop,
  ) => delegate.upsertWorkshop(uid, vehicleId, workshop);

  @override
  Future<void> deleteWorkshop(
    String uid,
    String vehicleId,
    String workshopId,
  ) => delegate.deleteWorkshop(uid, vehicleId, workshopId);

  @override
  Future<void> restoreBackup({
    required String uid,
    required BackupBundle bundle,
  }) => delegate.restoreBackup(uid: uid, bundle: bundle);
}
