import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:garage/config/app_constants.dart';
import 'package:garage/config/firebase_config.dart';
import 'package:garage/data/firestore/firestore_error_info.dart';
import 'package:garage/data/firestore/firestore_mappers.dart';
import 'package:garage/data/workspace_ordering.dart';
import 'package:garage/domain/models/backup_bundle.dart';
import 'package:garage/domain/models/maintenance_plan_item.dart';
import 'package:garage/domain/models/maintenance_record.dart';
import 'package:garage/domain/models/odometer_log.dart';
import 'package:garage/domain/models/user_preferences.dart';
import 'package:garage/domain/models/vehicle.dart';
import 'package:garage/domain/repositories/garage_repository.dart';
import 'package:garage/domain/validators/domain_validators.dart';

/// Offline-first Cloud Firestore implementation of [GarageRepository].
///
/// Production instances created via [FirestoreGarageRepository.fromFirebase]
/// strictly bind to the named Enterprise database `garage-db` via
/// `FirebaseConfig.configureFirestore` (NEVER bare `FirebaseFirestore.instance`).
///
/// The primary constructor accepts an injected [FirebaseFirestore] and NEVER
/// reads or mutates `.settings`, `.databaseId`, `.app`, or
/// `.waitForPendingWrites()` so `FakeFirebaseFirestore` works seamlessly in tests.
class FirestoreGarageRepository implements GarageRepository {
  /// Safe per-batch write ceiling well below Cloud Firestore's 500-op limit.
  static const int maxBatchOperations = 450;

  final FirebaseFirestore _firestore;
  final FirestoreAuthInfo Function()? _authInfoProvider;
  final DateTime Function() _clock;
  final void Function(FirestoreErrorInfo info)? _onErrorLog;

  /// Creates a [FirestoreGarageRepository] backed by an already-configured
  /// [FirebaseFirestore] instance. Executes zero queries on construction.
  FirestoreGarageRepository({
    required this._firestore,
    FirebaseAuth? firebaseAuth,
    FirestoreAuthInfo Function()? authInfoProvider,
    DateTime Function()? clock,
    this._onErrorLog,
  }) : _authInfoProvider =
           authInfoProvider ??
           (firebaseAuth != null
               ? () => FirestoreAuthInfo.fromFirebaseUser(
                   firebaseAuth.currentUser,
                 )
               : null),
       _clock = clock ?? DateTime.now;

  /// Creates a live [FirestoreGarageRepository] strictly bound to the named
  /// `garage-db` Firestore database with offline persistence enabled.
  factory FirestoreGarageRepository.fromFirebase({
    FirebaseApp? app,
    FirebaseAuth? firebaseAuth,
    FirestoreAuthInfo Function()? authInfoProvider,
    DateTime Function()? clock,
    void Function(FirestoreErrorInfo info)? onErrorLog,
  }) {
    final FirebaseApp resolvedApp = app ?? Firebase.app();
    final FirebaseFirestore firestore = FirebaseConfig.configureFirestore(
      app: resolvedApp,
    );
    final FirebaseAuth resolvedAuth =
        firebaseAuth ?? FirebaseAuth.instanceFor(app: resolvedApp);
    return FirestoreGarageRepository(
      firestore: firestore,
      firebaseAuth: resolvedAuth,
      authInfoProvider: authInfoProvider,
      clock: clock,
      onErrorLog: onErrorLog,
    );
  }

  @override
  Stream<GarageSnapshot> watchWorkspace(String uid) {
    if (!DomainValidators.isValidUid(uid)) {
      return Stream<GarageSnapshot>.error(
        GarageValidationException.single(
          const ValidationError(
            field: 'uid',
            message: 'El identificador de usuario (uid) es inválido.',
            code: 'invalid_id',
          ),
          context: 'watchWorkspace',
        ),
      );
    }

    late StreamController<GarageSnapshot> controller;
    StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? prefsSub;
    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? vehiclesSub;
    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? planSub;
    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? recordsSub;
    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? odometerSub;

    bool isCancelled = false;
    bool hasPrefs = false;
    bool hasVehicles = false;
    UserPreferences? latestPrefs;
    Vehicle? activeVehicle;
    String? subscribedVehicleId;
    bool hasPlan = false;
    bool hasRecords = false;
    bool hasOdometerLogs = false;
    List<MaintenancePlanItem> latestPlan = const <MaintenancePlanItem>[];
    List<MaintenanceRecord> latestRecords = const <MaintenanceRecord>[];
    List<OdometerLog> latestOdometerLogs = const <OdometerLog>[];

    void reportStreamError(
      Object error,
      StackTrace stackTrace,
      FirestoreOperationType operationType,
      String path,
    ) {
      if (isCancelled || controller.isClosed) return;
      if (error is FirebaseException) {
        final FirestoreErrorInfo info = buildFirestoreErrorInfo(
          error: error,
          operationType: operationType,
          path: path,
          authInfo: _currentAuthInfo(),
        );
        _onErrorLog?.call(info);
        controller.addError(
          GarageFirestoreException(
            info: info,
            cause: error,
            stackTrace: stackTrace,
          ),
          stackTrace,
        );
      } else {
        controller.addError(error, stackTrace);
      }
    }

    void emitIfReady() {
      if (isCancelled || controller.isClosed) return;
      if (!hasPrefs || !hasVehicles) return;
      final Vehicle? vehicle = activeVehicle;
      if (vehicle != null && (!hasPlan || !hasRecords || !hasOdometerLogs)) {
        return;
      }

      final UserPreferences resolvedPrefs =
          latestPrefs ?? UserPreferences.defaults(uid: uid, now: _clock());
      if (vehicle == null) {
        controller.add(
          GarageSnapshot(
            preferences: resolvedPrefs,
            vehicle: null,
            planItems: const <MaintenancePlanItem>[],
            records: const <MaintenanceRecord>[],
            odometerLogs: const <OdometerLog>[],
          ),
        );
      } else {
        controller.add(
          GarageSnapshot(
            preferences: resolvedPrefs,
            vehicle: vehicle,
            planItems: WorkspaceOrdering.sortPlanItems(latestPlan),
            records: WorkspaceOrdering.sortRecords(latestRecords),
            odometerLogs: WorkspaceOrdering.sortOdometerLogs(
              latestOdometerLogs,
            ),
          ),
        );
      }
    }

    Future<void> cancelSubcollections() async {
      final List<Future<void>> cancellations = <Future<void>>[];
      if (planSub != null) cancellations.add(planSub!.cancel());
      if (recordsSub != null) cancellations.add(recordsSub!.cancel());
      if (odometerSub != null) cancellations.add(odometerSub!.cancel());
      planSub = null;
      recordsSub = null;
      odometerSub = null;
      if (cancellations.isNotEmpty) {
        await Future.wait(cancellations);
      }
    }

    void bindSubcollections(String vehicleId) {
      unawaited(cancelSubcollections());
      subscribedVehicleId = vehicleId;
      hasPlan = false;
      hasRecords = false;
      hasOdometerLogs = false;
      latestPlan = const <MaintenancePlanItem>[];
      latestRecords = const <MaintenanceRecord>[];
      latestOdometerLogs = const <OdometerLog>[];

      final String planPath = _planCollectionPath(uid, vehicleId);
      final String recordsPath = _recordsCollectionPath(uid, vehicleId);
      final String odometerPath = _odometerCollectionPath(uid, vehicleId);

      try {
        planSub = _planCol(uid, vehicleId).snapshots().listen(
          (QuerySnapshot<Map<String, dynamic>> snapshot) {
            if (isCancelled || subscribedVehicleId != vehicleId) return;
            try {
              latestPlan = snapshot.docs
                  .map(
                    (QueryDocumentSnapshot<Map<String, dynamic>> doc) =>
                        FirestoreMappers.planItemFromFirestore(
                          doc.id,
                          doc.data(),
                        ),
                  )
                  .toList(growable: false);
              hasPlan = true;
              emitIfReady();
            } catch (e, st) {
              reportStreamError(e, st, FirestoreOperationType.list, planPath);
            }
          },
          onError: (Object error, StackTrace stackTrace) {
            if (isCancelled || subscribedVehicleId != vehicleId) return;
            reportStreamError(
              error,
              stackTrace,
              FirestoreOperationType.list,
              planPath,
            );
          },
        );

        recordsSub = _recordsCol(uid, vehicleId).snapshots().listen(
          (QuerySnapshot<Map<String, dynamic>> snapshot) {
            if (isCancelled || subscribedVehicleId != vehicleId) return;
            try {
              latestRecords = snapshot.docs
                  .map(
                    (QueryDocumentSnapshot<Map<String, dynamic>> doc) =>
                        FirestoreMappers.recordFromFirestore(
                          doc.id,
                          doc.data(),
                        ),
                  )
                  .toList(growable: false);
              hasRecords = true;
              emitIfReady();
            } catch (e, st) {
              reportStreamError(
                e,
                st,
                FirestoreOperationType.list,
                recordsPath,
              );
            }
          },
          onError: (Object error, StackTrace stackTrace) {
            if (isCancelled || subscribedVehicleId != vehicleId) return;
            reportStreamError(
              error,
              stackTrace,
              FirestoreOperationType.list,
              recordsPath,
            );
          },
        );

        odometerSub = _odometerCol(uid, vehicleId).snapshots().listen(
          (QuerySnapshot<Map<String, dynamic>> snapshot) {
            if (isCancelled || subscribedVehicleId != vehicleId) return;
            try {
              latestOdometerLogs = snapshot.docs
                  .map(
                    (QueryDocumentSnapshot<Map<String, dynamic>> doc) =>
                        FirestoreMappers.odometerLogFromFirestore(
                          doc.id,
                          doc.data(),
                        ),
                  )
                  .toList(growable: false);
              hasOdometerLogs = true;
              emitIfReady();
            } catch (e, st) {
              reportStreamError(
                e,
                st,
                FirestoreOperationType.list,
                odometerPath,
              );
            }
          },
          onError: (Object error, StackTrace stackTrace) {
            if (isCancelled || subscribedVehicleId != vehicleId) return;
            reportStreamError(
              error,
              stackTrace,
              FirestoreOperationType.list,
              odometerPath,
            );
          },
        );
      } catch (e, st) {
        reportStreamError(
          e,
          st,
          FirestoreOperationType.list,
          _vehicleDocPath(uid, vehicleId),
        );
      }
    }

    controller = StreamController<GarageSnapshot>(
      onListen: () {
        final String userPath = _userDocPath(uid);
        final String vehiclesPath = _vehiclesCollectionPath(uid);
        try {
          prefsSub = _userDoc(uid).snapshots().listen(
            (DocumentSnapshot<Map<String, dynamic>> snapshot) {
              if (isCancelled) return;
              try {
                final Map<String, dynamic>? data = snapshot.data();
                latestPrefs = (snapshot.exists && data != null)
                    ? FirestoreMappers.userPreferencesFromFirestore(
                        data,
                        uidOverride: uid,
                      )
                    : null;
                hasPrefs = true;
                emitIfReady();
              } catch (e, st) {
                reportStreamError(e, st, FirestoreOperationType.get, userPath);
              }
            },
            onError: (Object error, StackTrace stackTrace) {
              reportStreamError(
                error,
                stackTrace,
                FirestoreOperationType.get,
                userPath,
              );
            },
          );

          vehiclesSub = _vehiclesCol(uid).snapshots().listen(
            (QuerySnapshot<Map<String, dynamic>> snapshot) {
              if (isCancelled) return;
              try {
                final List<Vehicle> vehicles = snapshot.docs
                    .map(
                      (QueryDocumentSnapshot<Map<String, dynamic>> doc) =>
                          FirestoreMappers.vehicleFromFirestore(
                            doc.id,
                            doc.data(),
                          ),
                    )
                    .toList(growable: false);
                final Vehicle? selected =
                    WorkspaceOrdering.selectPrimaryVehicle(vehicles);
                hasVehicles = true;
                activeVehicle = selected;
                if (selected == null) {
                  if (subscribedVehicleId != null) {
                    subscribedVehicleId = null;
                    hasPlan = false;
                    hasRecords = false;
                    hasOdometerLogs = false;
                    latestPlan = const <MaintenancePlanItem>[];
                    latestRecords = const <MaintenanceRecord>[];
                    latestOdometerLogs = const <OdometerLog>[];
                    unawaited(cancelSubcollections());
                  }
                  emitIfReady();
                } else if (selected.id != subscribedVehicleId) {
                  bindSubcollections(selected.id);
                } else {
                  emitIfReady();
                }
              } catch (e, st) {
                reportStreamError(
                  e,
                  st,
                  FirestoreOperationType.list,
                  vehiclesPath,
                );
              }
            },
            onError: (Object error, StackTrace stackTrace) {
              reportStreamError(
                error,
                stackTrace,
                FirestoreOperationType.list,
                vehiclesPath,
              );
            },
          );
        } catch (e, st) {
          reportStreamError(e, st, FirestoreOperationType.get, userPath);
        }
      },
      onCancel: () async {
        isCancelled = true;
        final List<Future<void>> cancellations = <Future<void>>[];
        if (prefsSub != null) cancellations.add(prefsSub!.cancel());
        if (vehiclesSub != null) cancellations.add(vehiclesSub!.cancel());
        if (planSub != null) cancellations.add(planSub!.cancel());
        if (recordsSub != null) cancellations.add(recordsSub!.cancel());
        if (odometerSub != null) cancellations.add(odometerSub!.cancel());
        prefsSub = null;
        vehiclesSub = null;
        planSub = null;
        recordsSub = null;
        odometerSub = null;
        if (cancellations.isNotEmpty) {
          await Future.wait(cancellations);
        }
        if (!controller.isClosed) {
          await controller.close();
        }
      },
    );

    return controller.stream;
  }

  @override
  Future<GarageSnapshot> loadWorkspace(String uid) async {
    _validateUid(uid, context: 'loadWorkspace');

    final DocumentSnapshot<Map<String, dynamic>> userSnap = await _guardOp(
      operationType: FirestoreOperationType.get,
      path: _userDocPath(uid),
      action: () => _userDoc(uid).get(),
    );

    final QuerySnapshot<Map<String, dynamic>> vehiclesSnap = await _guardOp(
      operationType: FirestoreOperationType.list,
      path: _vehiclesCollectionPath(uid),
      action: () => _vehiclesCol(uid).get(),
    );

    final Map<String, dynamic>? userData = userSnap.data();
    final UserPreferences preferences = (userSnap.exists && userData != null)
        ? FirestoreMappers.userPreferencesFromFirestore(
            userData,
            uidOverride: uid,
          )
        : UserPreferences.defaults(uid: uid, now: _clock());

    final List<Vehicle> vehicles = vehiclesSnap.docs
        .map(
          (QueryDocumentSnapshot<Map<String, dynamic>> doc) =>
              FirestoreMappers.vehicleFromFirestore(doc.id, doc.data()),
        )
        .toList(growable: false);
    final Vehicle? activeVehicle = WorkspaceOrdering.selectPrimaryVehicle(
      vehicles,
    );

    if (activeVehicle == null) {
      return GarageSnapshot(
        preferences: preferences,
        vehicle: null,
        planItems: const <MaintenancePlanItem>[],
        records: const <MaintenanceRecord>[],
        odometerLogs: const <OdometerLog>[],
      );
    }

    final String vehicleId = activeVehicle.id;
    final (
      QuerySnapshot<Map<String, dynamic>> planSnap,
      QuerySnapshot<Map<String, dynamic>> recordsSnap,
      QuerySnapshot<Map<String, dynamic>> odometerSnap,
    ) = await _fetchVehicleSubcollections(uid, vehicleId);

    final List<MaintenancePlanItem> planItems = WorkspaceOrdering.sortPlanItems(
      planSnap.docs.map(
        (QueryDocumentSnapshot<Map<String, dynamic>> doc) =>
            FirestoreMappers.planItemFromFirestore(doc.id, doc.data()),
      ),
    );
    final List<MaintenanceRecord> records = WorkspaceOrdering.sortRecords(
      recordsSnap.docs.map(
        (QueryDocumentSnapshot<Map<String, dynamic>> doc) =>
            FirestoreMappers.recordFromFirestore(doc.id, doc.data()),
      ),
    );
    final List<OdometerLog> odometerLogs = WorkspaceOrdering.sortOdometerLogs(
      odometerSnap.docs.map(
        (QueryDocumentSnapshot<Map<String, dynamic>> doc) =>
            FirestoreMappers.odometerLogFromFirestore(doc.id, doc.data()),
      ),
    );

    return GarageSnapshot(
      preferences: preferences,
      vehicle: activeVehicle,
      planItems: planItems,
      records: records,
      odometerLogs: odometerLogs,
    );
  }

  @override
  Future<void> savePreferences(String uid, UserPreferences prefs) async {
    _validateUid(uid, context: 'savePreferences');
    _throwIfInvalid(
      DomainValidators.validateUserPreferences(prefs, expectedUid: uid),
      context: 'savePreferences',
    );

    final DateTime? existingCreatedAt = await _readExistingUserCreatedAt(
      uid,
      allowOfflineFallback: true,
    );
    final UserPreferences effectivePrefs = existingCreatedAt == null
        ? prefs
        : _preserveCreatedAt(
            existingCreatedAt: existingCreatedAt,
            incoming: prefs,
          );

    final Map<String, dynamic> payload =
        FirestoreMappers.userPreferencesToFirestore(effectivePrefs);
    await _guardOp(
      operationType: FirestoreOperationType.write,
      path: _userDocPath(uid),
      action: () => _userDoc(uid).set(payload),
    );
  }

  @override
  Future<void> initializeVehicleWorkspace({
    required String uid,
    required UserPreferences preferences,
    required Vehicle vehicle,
    required List<MaintenancePlanItem> planItems,
    required OdometerLog initialOdometerLog,
  }) async {
    final List<ValidationError> errors = <ValidationError>[];
    if (!DomainValidators.isValidUid(uid)) {
      errors.add(
        const ValidationError(
          field: 'uid',
          message: 'El identificador de usuario (uid) es inválido.',
          code: 'invalid_id',
        ),
      );
    }
    errors.addAll(
      DomainValidators.validateUserPreferences(
        preferences,
        expectedUid: DomainValidators.isValidUid(uid) ? uid : null,
      ).errors,
    );
    errors.addAll(DomainValidators.validateVehicle(vehicle).errors);
    _validatePlanItemList(planItems, errors, fieldPrefix: 'planItems');
    errors.addAll(
      DomainValidators.validateOdometerLog(initialOdometerLog).errors,
    );
    if (errors.isNotEmpty) {
      throw GarageValidationException(
        errors,
        context: 'initializeVehicleWorkspace',
      );
    }

    final DateTime? existingCreatedAt = await _readExistingUserCreatedAt(
      uid,
      allowOfflineFallback: true,
    );
    final UserPreferences effectivePrefs = existingCreatedAt == null
        ? preferences
        : _preserveCreatedAt(
            existingCreatedAt: existingCreatedAt,
            incoming: preferences,
          );

    final List<
      ({
        DocumentReference<Map<String, dynamic>> ref,
        Map<String, dynamic> data,
      })
    >
    writes =
        <
          ({
            DocumentReference<Map<String, dynamic>> ref,
            Map<String, dynamic> data,
          })
        >[
          (
            ref: _userDoc(uid),
            data: FirestoreMappers.userPreferencesToFirestore(effectivePrefs),
          ),
          (
            ref: _vehicleDoc(uid, vehicle.id),
            data: FirestoreMappers.vehicleToFirestore(vehicle),
          ),
          for (final MaintenancePlanItem item in planItems)
            (
              ref: _planCol(uid, vehicle.id).doc(item.id),
              data: FirestoreMappers.planItemToFirestore(item),
            ),
          (
            ref: _odometerCol(uid, vehicle.id).doc(initialOdometerLog.id),
            data: FirestoreMappers.odometerLogToFirestore(initialOdometerLog),
          ),
        ];

    await _commitSetChunks(
      writes,
      fallbackPath: _vehicleDocPath(uid, vehicle.id),
    );
  }

  @override
  Future<void> saveVehicle(String uid, Vehicle vehicle) async {
    _validateUid(uid, context: 'saveVehicle');
    _throwIfInvalid(
      DomainValidators.validateVehicle(vehicle),
      context: 'saveVehicle',
    );

    final Map<String, dynamic> payload = FirestoreMappers.vehicleToFirestore(
      vehicle,
    );
    await _guardOp(
      operationType: FirestoreOperationType.write,
      path: _vehicleDocPath(uid, vehicle.id),
      action: () => _vehicleDoc(uid, vehicle.id).set(payload),
    );
  }

  @override
  Future<void> logOdometerReading({
    required String uid,
    required Vehicle updatedVehicle,
    required OdometerLog log,
  }) async {
    final List<ValidationError> errors = <ValidationError>[];
    if (!DomainValidators.isValidUid(uid)) {
      errors.add(
        const ValidationError(
          field: 'uid',
          message: 'El identificador de usuario (uid) es inválido.',
          code: 'invalid_id',
        ),
      );
    }
    errors.addAll(DomainValidators.validateVehicle(updatedVehicle).errors);
    errors.addAll(DomainValidators.validateOdometerLog(log).errors);
    if (errors.isNotEmpty) {
      throw GarageValidationException(errors, context: 'logOdometerReading');
    }

    await _guardOp(
      operationType: FirestoreOperationType.write,
      path: '${_odometerCollectionPath(uid, updatedVehicle.id)}/${log.id}',
      action: () {
        final WriteBatch batch = _firestore.batch();
        batch.set(
          _vehicleDoc(uid, updatedVehicle.id),
          FirestoreMappers.vehicleToFirestore(updatedVehicle),
        );
        batch.set(
          _odometerCol(uid, updatedVehicle.id).doc(log.id),
          FirestoreMappers.odometerLogToFirestore(log),
        );
        return batch.commit();
      },
    );
  }

  @override
  Future<void> upsertPlanItem(
    String uid,
    String vehicleId,
    MaintenancePlanItem item,
  ) async {
    final List<ValidationError> errors = <ValidationError>[];
    if (!DomainValidators.isValidUid(uid)) {
      errors.add(
        const ValidationError(
          field: 'uid',
          message: 'El identificador de usuario (uid) es inválido.',
          code: 'invalid_id',
        ),
      );
    }
    if (!DomainValidators.isValidDocId(vehicleId)) {
      errors.add(
        const ValidationError(
          field: 'vehicleId',
          message: 'El identificador de vehículo es inválido.',
          code: 'invalid_id',
        ),
      );
    }
    errors.addAll(DomainValidators.validatePlanItem(item).errors);
    if (errors.isNotEmpty) {
      throw GarageValidationException(errors, context: 'upsertPlanItem');
    }

    final Map<String, dynamic> payload = FirestoreMappers.planItemToFirestore(
      item,
    );
    await _guardOp(
      operationType: FirestoreOperationType.write,
      path: '${_planCollectionPath(uid, vehicleId)}/${item.id}',
      action: () => _planCol(uid, vehicleId).doc(item.id).set(payload),
    );
  }

  @override
  Future<void> deletePlanItem(
    String uid,
    String vehicleId,
    String itemId,
  ) async {
    _validateUid(uid, context: 'deletePlanItem');
    _validateDocId(vehicleId, field: 'vehicleId', context: 'deletePlanItem');
    _validateDocId(itemId, field: 'itemId', context: 'deletePlanItem');

    await _guardOp(
      operationType: FirestoreOperationType.delete,
      path: '${_planCollectionPath(uid, vehicleId)}/$itemId',
      action: () => _planCol(uid, vehicleId).doc(itemId).delete(),
    );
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
    final List<ValidationError> errors = <ValidationError>[];
    if (!DomainValidators.isValidUid(uid)) {
      errors.add(
        const ValidationError(
          field: 'uid',
          message: 'El identificador de usuario (uid) es inválido.',
          code: 'invalid_id',
        ),
      );
    }
    if (!DomainValidators.isValidDocId(vehicleId)) {
      errors.add(
        const ValidationError(
          field: 'vehicleId',
          message: 'El identificador de vehículo es inválido.',
          code: 'invalid_id',
        ),
      );
    }
    errors.addAll(DomainValidators.validateRecord(record).errors);
    _validatePlanItemList(
      updatedPlanItems,
      errors,
      fieldPrefix: 'updatedPlanItems',
    );
    if (updatedVehicle != null) {
      errors.addAll(DomainValidators.validateVehicle(updatedVehicle).errors);
      if (updatedVehicle.id != vehicleId) {
        errors.add(
          const ValidationError(
            field: 'updatedVehicle.id',
            message:
                'El vehículo actualizado no coincide con el vehicleId indicado.',
            code: 'invalid_id',
          ),
        );
      }
    }
    if (newOdometerLog != null) {
      errors.addAll(DomainValidators.validateOdometerLog(newOdometerLog).errors);
    }
    if (errors.isNotEmpty) {
      throw GarageValidationException(errors, context: 'saveRecordAtomic');
    }

    final List<
      ({
        DocumentReference<Map<String, dynamic>> ref,
        Map<String, dynamic> data,
      })
    >
    writes =
        <
          ({
            DocumentReference<Map<String, dynamic>> ref,
            Map<String, dynamic> data,
          })
        >[
          (
            ref: _recordsCol(uid, vehicleId).doc(record.id),
            data: FirestoreMappers.recordToFirestore(record),
          ),
          for (final MaintenancePlanItem item in updatedPlanItems)
            (
              ref: _planCol(uid, vehicleId).doc(item.id),
              data: FirestoreMappers.planItemToFirestore(item),
            ),
          if (updatedVehicle != null)
            (
              ref: _vehicleDoc(uid, vehicleId),
              data: FirestoreMappers.vehicleToFirestore(updatedVehicle),
            ),
          if (newOdometerLog != null)
            (
              ref: _odometerCol(uid, vehicleId).doc(newOdometerLog.id),
              data: FirestoreMappers.odometerLogToFirestore(newOdometerLog),
            ),
        ];

    await _commitSetChunks(
      writes,
      fallbackPath: '${_recordsCollectionPath(uid, vehicleId)}/${record.id}',
    );
  }

  @override
  Future<void> deleteRecordAtomic({
    required String uid,
    required String vehicleId,
    required String recordId,
    required List<MaintenancePlanItem> revertedPlanItems,
  }) async {
    final List<ValidationError> errors = <ValidationError>[];
    if (!DomainValidators.isValidUid(uid)) {
      errors.add(
        const ValidationError(
          field: 'uid',
          message: 'El identificador de usuario (uid) es inválido.',
          code: 'invalid_id',
        ),
      );
    }
    if (!DomainValidators.isValidDocId(vehicleId)) {
      errors.add(
        const ValidationError(
          field: 'vehicleId',
          message: 'El identificador de vehículo es inválido.',
          code: 'invalid_id',
        ),
      );
    }
    if (!DomainValidators.isValidDocId(recordId)) {
      errors.add(
        const ValidationError(
          field: 'recordId',
          message: 'El identificador de registro es inválido.',
          code: 'invalid_id',
        ),
      );
    }
    _validatePlanItemList(
      revertedPlanItems,
      errors,
      fieldPrefix: 'revertedPlanItems',
    );
    if (errors.isNotEmpty) {
      throw GarageValidationException(errors, context: 'deleteRecordAtomic');
    }

    final String recordPath =
        '${_recordsCollectionPath(uid, vehicleId)}/$recordId';
    final int firstBatchSetLimit = maxBatchOperations - 1;
    final int firstBatchSetCount = revertedPlanItems.length < firstBatchSetLimit
        ? revertedPlanItems.length
        : firstBatchSetLimit;

    await _guardOp(
      operationType: FirestoreOperationType.delete,
      path: recordPath,
      action: () {
        final WriteBatch batch = _firestore.batch();
        batch.delete(_recordsCol(uid, vehicleId).doc(recordId));
        for (int i = 0; i < firstBatchSetCount; i++) {
          final MaintenancePlanItem item = revertedPlanItems[i];
          batch.set(
            _planCol(uid, vehicleId).doc(item.id),
            FirestoreMappers.planItemToFirestore(item),
          );
        }
        return batch.commit();
      },
    );

    if (firstBatchSetCount < revertedPlanItems.length) {
      final List<
        ({
          DocumentReference<Map<String, dynamic>> ref,
          Map<String, dynamic> data,
        })
      >
      remainingWrites =
          <
            ({
              DocumentReference<Map<String, dynamic>> ref,
              Map<String, dynamic> data,
            })
          >[
            for (int i = firstBatchSetCount; i < revertedPlanItems.length; i++)
              (
                ref: _planCol(uid, vehicleId).doc(revertedPlanItems[i].id),
                data: FirestoreMappers.planItemToFirestore(
                  revertedPlanItems[i],
                ),
              ),
          ];
      await _commitSetChunks(remainingWrites, fallbackPath: recordPath);
    }
  }

  @override
  Future<void> restoreBackup({
    required String uid,
    required BackupBundle bundle,
  }) async {
    _validateUid(uid, context: 'restoreBackup');
    _throwIfInvalid(
      DomainValidators.validateBackupBundle(bundle),
      context: 'restoreBackup',
    );

    final DateTime? existingCreatedAt = await _readExistingUserCreatedAt(
      uid,
      allowOfflineFallback: false,
    );
    UserPreferences reboundPrefs = bundle.preferences.copyWith(uid: uid);
    if (existingCreatedAt != null) {
      reboundPrefs = _preserveCreatedAt(
        existingCreatedAt: existingCreatedAt,
        incoming: reboundPrefs,
      );
    }

    // 1. Write/update `users/{uid}` FIRST (preserving live `createdAt` when
    //    present) BEFORE deleting any existing vehicles or subcollections.
    //    If updating `users/{uid}` fails (e.g., `permission-denied` or an
    //    offline/network error), existing garage data is never wiped.
    await _guardOp(
      operationType: FirestoreOperationType.write,
      path: _userDocPath(uid),
      action: () => _userDoc(uid).set(
        FirestoreMappers.userPreferencesToFirestore(reboundPrefs),
      ),
    );

    // 2. Collect all existing vehicles and their subcollections and delete
    //    them in chunked batches (`<= maxBatchOperations`). This guarantees
    //    restored odometerLogs are pure creates (compliant with
    //    `allow update: if false;`), recreated docs never collide with
    //    `isCreatedAtUnchanged()`, and stale vehicles/orphan docs are purged.
    final QuerySnapshot<Map<String, dynamic>> existingVehiclesSnap =
        await _guardOp(
          operationType: FirestoreOperationType.list,
          path: _vehiclesCollectionPath(uid),
          action: () => _vehiclesCol(uid).get(),
        );

    final List<DocumentReference<Map<String, dynamic>>> deleteRefs =
        <DocumentReference<Map<String, dynamic>>>[];

    for (final QueryDocumentSnapshot<Map<String, dynamic>> vehicleDoc
        in existingVehiclesSnap.docs) {
      final String oldVehicleId = vehicleDoc.id;
      final (
        QuerySnapshot<Map<String, dynamic>> planSnap,
        QuerySnapshot<Map<String, dynamic>> recordsSnap,
        QuerySnapshot<Map<String, dynamic>> odometerSnap,
      ) = await _fetchVehicleSubcollections(uid, oldVehicleId);

      for (final QueryDocumentSnapshot<Map<String, dynamic>> doc
          in planSnap.docs) {
        deleteRefs.add(doc.reference);
      }
      for (final QueryDocumentSnapshot<Map<String, dynamic>> doc
          in recordsSnap.docs) {
        deleteRefs.add(doc.reference);
      }
      for (final QueryDocumentSnapshot<Map<String, dynamic>> doc
          in odometerSnap.docs) {
        deleteRefs.add(doc.reference);
      }
      deleteRefs.add(vehicleDoc.reference);
    }

    if (deleteRefs.isNotEmpty) {
      await _commitDeleteChunks(
        deleteRefs,
        fallbackPath: _vehiclesCollectionPath(uid),
      );
    }

    // 3. Commit restored `vehicles/{vehicleId}` and child subcollections in
    //    strict parent-before-child order in chunked batches (`<= maxBatchOperations`).
    final String vehicleId = bundle.vehicle.id;
    final List<
      ({
        DocumentReference<Map<String, dynamic>> ref,
        Map<String, dynamic> data,
      })
    >
    writes =
        <
          ({
            DocumentReference<Map<String, dynamic>> ref,
            Map<String, dynamic> data,
          })
        >[
          (
            ref: _vehicleDoc(uid, vehicleId),
            data: FirestoreMappers.vehicleToFirestore(bundle.vehicle),
          ),
          for (final MaintenancePlanItem item in bundle.maintenancePlan)
            (
              ref: _planCol(uid, vehicleId).doc(item.id),
              data: FirestoreMappers.planItemToFirestore(item),
            ),
          for (final MaintenanceRecord record in bundle.maintenanceRecords)
            (
              ref: _recordsCol(uid, vehicleId).doc(record.id),
              data: FirestoreMappers.recordToFirestore(record),
            ),
          for (final OdometerLog log in bundle.odometerLogs)
            (
              ref: _odometerCol(uid, vehicleId).doc(log.id),
              data: FirestoreMappers.odometerLogToFirestore(log),
            ),
        ];

    await _commitSetChunks(
      writes,
      fallbackPath: _vehicleDocPath(uid, vehicleId),
    );
  }

  // ---------------------------------------------------------------------------
  // Private Firestore Path & Batch Helpers
  // ---------------------------------------------------------------------------

  String _userDocPath(String uid) => '${AppConstants.usersCollection}/$uid';

  String _vehiclesCollectionPath(String uid) =>
      '${_userDocPath(uid)}/${AppConstants.vehiclesCollection}';

  String _vehicleDocPath(String uid, String vehicleId) =>
      '${_vehiclesCollectionPath(uid)}/$vehicleId';

  String _planCollectionPath(String uid, String vehicleId) =>
      '${_vehicleDocPath(uid, vehicleId)}/${AppConstants.maintenancePlanCollection}';

  String _recordsCollectionPath(String uid, String vehicleId) =>
      '${_vehicleDocPath(uid, vehicleId)}/${AppConstants.maintenanceRecordsCollection}';

  String _odometerCollectionPath(String uid, String vehicleId) =>
      '${_vehicleDocPath(uid, vehicleId)}/${AppConstants.odometerLogsCollection}';

  DocumentReference<Map<String, dynamic>> _userDoc(String uid) =>
      _firestore.collection(AppConstants.usersCollection).doc(uid);

  CollectionReference<Map<String, dynamic>> _vehiclesCol(String uid) =>
      _userDoc(uid).collection(AppConstants.vehiclesCollection);

  DocumentReference<Map<String, dynamic>> _vehicleDoc(
    String uid,
    String vehicleId,
  ) => _vehiclesCol(uid).doc(vehicleId);

  CollectionReference<Map<String, dynamic>> _planCol(
    String uid,
    String vehicleId,
  ) => _vehicleDoc(
    uid,
    vehicleId,
  ).collection(AppConstants.maintenancePlanCollection);

  CollectionReference<Map<String, dynamic>> _recordsCol(
    String uid,
    String vehicleId,
  ) => _vehicleDoc(
    uid,
    vehicleId,
  ).collection(AppConstants.maintenanceRecordsCollection);

  CollectionReference<Map<String, dynamic>> _odometerCol(
    String uid,
    String vehicleId,
  ) => _vehicleDoc(
    uid,
    vehicleId,
  ).collection(AppConstants.odometerLogsCollection);

  FirestoreAuthInfo _currentAuthInfo() {
    return _authInfoProvider?.call() ??
        const FirestoreAuthInfo.unauthenticated();
  }

  Future<T> _guardOp<T>({
    required FirestoreOperationType operationType,
    required String path,
    required Future<T> Function() action,
  }) async {
    try {
      return await action();
    } on FirebaseException catch (e, st) {
      handleFirestoreError(
        error: e,
        operationType: operationType,
        path: path,
        authInfo: _currentAuthInfo(),
        stackTrace: st,
        onErrorLog: _onErrorLog,
      );
    }
  }

  /// Fetches the three vehicle subcollections concurrently using [Future.wait]
  /// (rather than Dart 3's `Record.wait`) so any subcollection `_guardOp`
  /// [GarageFirestoreException] is rethrown directly with its original stack
  /// trace instead of being wrapped in a `ParallelWaitError`.
  Future<
    (
      QuerySnapshot<Map<String, dynamic>>,
      QuerySnapshot<Map<String, dynamic>>,
      QuerySnapshot<Map<String, dynamic>>,
    )
  >
  _fetchVehicleSubcollections(String uid, String vehicleId) async {
    final List<QuerySnapshot<Map<String, dynamic>>> results =
        await Future.wait<QuerySnapshot<Map<String, dynamic>>>(
          <Future<QuerySnapshot<Map<String, dynamic>>>>[
            _guardOp(
              operationType: FirestoreOperationType.list,
              path: _planCollectionPath(uid, vehicleId),
              action: () => _planCol(uid, vehicleId).get(),
            ),
            _guardOp(
              operationType: FirestoreOperationType.list,
              path: _recordsCollectionPath(uid, vehicleId),
              action: () => _recordsCol(uid, vehicleId).get(),
            ),
            _guardOp(
              operationType: FirestoreOperationType.list,
              path: _odometerCollectionPath(uid, vehicleId),
              action: () => _odometerCol(uid, vehicleId).get(),
            ),
          ],
        );
    return (results[0], results[1], results[2]);
  }

  Future<DateTime?> _readExistingUserCreatedAt(
    String uid, {
    required bool allowOfflineFallback,
  }) async {
    final String path = _userDocPath(uid);
    try {
      final DocumentSnapshot<Map<String, dynamic>> snap = await _userDoc(
        uid,
      ).get();
      final Map<String, dynamic>? data = snap.data();
      if (snap.exists && data != null && data['createdAt'] != null) {
        return FirestoreMappers.fromTimestamp(data['createdAt'], 'createdAt');
      }
      return null;
    } on FirebaseException catch (e, st) {
      if (allowOfflineFallback && e.code == 'unavailable') {
        return null;
      }
      handleFirestoreError(
        error: e,
        operationType: FirestoreOperationType.get,
        path: path,
        authInfo: _currentAuthInfo(),
        stackTrace: st,
        onErrorLog: _onErrorLog,
      );
    }
  }

  UserPreferences _preserveCreatedAt({
    required DateTime existingCreatedAt,
    required UserPreferences incoming,
  }) {
    final DateTime preservedCreated = existingCreatedAt.toUtc();
    DateTime effectiveUpdated = incoming.updatedAt.toUtc();
    if (effectiveUpdated.isBefore(preservedCreated)) {
      final DateTime nowUtc = _clock().toUtc();
      effectiveUpdated = nowUtc.isBefore(preservedCreated)
          ? preservedCreated
          : nowUtc;
    }
    return incoming.copyWith(
      createdAt: preservedCreated,
      updatedAt: effectiveUpdated,
    );
  }

  Future<void> _commitDeleteChunks(
    List<DocumentReference<Map<String, dynamic>>> refs, {
    required String fallbackPath,
  }) async {
    for (int offset = 0; offset < refs.length; offset += maxBatchOperations) {
      final int end = (offset + maxBatchOperations < refs.length)
          ? offset + maxBatchOperations
          : refs.length;
      final String chunkPath = refs[offset].path.isNotEmpty
          ? refs[offset].path
          : fallbackPath;
      await _guardOp(
        operationType: FirestoreOperationType.delete,
        path: chunkPath,
        action: () {
          final WriteBatch batch = _firestore.batch();
          for (int i = offset; i < end; i++) {
            batch.delete(refs[i]);
          }
          return batch.commit();
        },
      );
    }
  }

  Future<void> _commitSetChunks(
    List<
      ({
        DocumentReference<Map<String, dynamic>> ref,
        Map<String, dynamic> data,
      })
    >
    writes, {
    required String fallbackPath,
  }) async {
    for (int offset = 0; offset < writes.length; offset += maxBatchOperations) {
      final int end = (offset + maxBatchOperations < writes.length)
          ? offset + maxBatchOperations
          : writes.length;
      final String chunkPath = writes[offset].ref.path.isNotEmpty
          ? writes[offset].ref.path
          : fallbackPath;
      await _guardOp(
        operationType: FirestoreOperationType.write,
        path: chunkPath,
        action: () {
          final WriteBatch batch = _firestore.batch();
          for (int i = offset; i < end; i++) {
            batch.set(writes[i].ref, writes[i].data);
          }
          return batch.commit();
        },
      );
    }
  }

  void _validateUid(String uid, {required String context}) {
    if (!DomainValidators.isValidUid(uid)) {
      throw GarageValidationException.single(
        const ValidationError(
          field: 'uid',
          message: 'El identificador de usuario (uid) es inválido.',
          code: 'invalid_id',
        ),
        context: context,
      );
    }
  }

  void _validateDocId(
    String id, {
    required String field,
    required String context,
  }) {
    if (!DomainValidators.isValidDocId(id)) {
      throw GarageValidationException.single(
        ValidationError(
          field: field,
          message: 'El identificador "$field" es inválido.',
          code: 'invalid_id',
        ),
        context: context,
      );
    }
  }

  void _throwIfInvalid(ValidationResult result, {required String context}) {
    if (result.hasErrors) {
      throw GarageValidationException.fromResult(result, context: context);
    }
  }

  void _validatePlanItemList(
    List<MaintenancePlanItem> items,
    List<ValidationError> target, {
    required String fieldPrefix,
  }) {
    final Set<String> seenIds = <String>{};
    for (int i = 0; i < items.length; i++) {
      final MaintenancePlanItem item = items[i];
      if (!seenIds.add(item.id)) {
        target.add(
          ValidationError(
            field: '$fieldPrefix[$i].id',
            message: 'Identificador de ítem de plan duplicado: "${item.id}".',
            code: 'duplicate_id',
          ),
        );
      }
      final ValidationResult result = DomainValidators.validatePlanItem(item);
      for (final ValidationError err in result.errors) {
        target.add(
          ValidationError(
            field: '$fieldPrefix[$i].${err.field}',
            message: err.message,
            code: err.code,
          ),
        );
      }
    }
  }
}
