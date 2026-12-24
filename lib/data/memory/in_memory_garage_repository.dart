import 'dart:async';

import 'package:garage/config/app_constants.dart';
import 'package:garage/data/firestore/firestore_error_info.dart';
import 'package:garage/data/workspace_ordering.dart';
import 'package:garage/domain/models/backup_bundle.dart';
import 'package:garage/domain/models/maintenance_plan_item.dart';
import 'package:garage/domain/models/maintenance_record.dart';
import 'package:garage/domain/models/odometer_log.dart';
import 'package:garage/domain/models/user_preferences.dart';
import 'package:garage/domain/models/vehicle.dart';
import 'package:garage/domain/repositories/garage_repository.dart';
import 'package:garage/domain/templates/kia_rio_2012_glp_template.dart';
import 'package:garage/domain/validators/domain_validators.dart';

/// Pure-Dart reactive in-memory implementation of [GarageRepository].
///
/// Powers unauthenticated Preview Mode (zero pre-auth Firestore calls) and
/// deterministic unit/widget/E2E tests with identical validation, immutability,
/// and deterministic sorting semantics to `FirestoreGarageRepository`.
class InMemoryGarageRepository implements GarageRepository {
  final DateTime Function() _clock;
  final Map<String, _WorkspaceData> _workspaces = <String, _WorkspaceData>{};
  final Map<String, Set<StreamController<GarageSnapshot>>> _subscribers =
      <String, Set<StreamController<GarageSnapshot>>>{};
  bool _isDisposed = false;

  /// Creates an [InMemoryGarageRepository], optionally pre-populated with
  /// [initialWorkspaces] keyed by UID.
  InMemoryGarageRepository({
    Map<String, GarageSnapshot>? initialWorkspaces,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    if (initialWorkspaces != null) {
      for (final MapEntry<String, GarageSnapshot> entry
          in initialWorkspaces.entries) {
        _workspaces[entry.key] = _WorkspaceData.fromSnapshot(entry.value);
      }
    }
  }

  /// Creates an [InMemoryGarageRepository] pre-seeded with the zero-PII
  /// Kia Rio 2012 GLP Preview Mode workspace at `116,000 km` under
  /// `AppConstants.previewUserUid` (`'preview'`).
  factory InMemoryGarageRepository.preview({DateTime Function()? clock}) {
    final DateTime Function() resolvedClock = clock ?? DateTime.now;
    final GarageSnapshot seed = KiaRio2012GlpTemplate.createPreviewSeed(
      now: resolvedClock(),
    );
    return InMemoryGarageRepository(
      initialWorkspaces: <String, GarageSnapshot>{
        AppConstants.previewUserUid: seed,
      },
      clock: resolvedClock,
    );
  }

  /// Closes all active workspace stream controllers cleanly without blocking on
  /// paused single-subscription listeners.
  Future<void> dispose() async {
    if (_isDisposed) return;
    _isDisposed = true;
    final List<StreamController<GarageSnapshot>> controllers =
        <StreamController<GarageSnapshot>>[
          for (final Set<StreamController<GarageSnapshot>> set
              in _subscribers.values)
            ...set,
        ];
    _subscribers.clear();

    final List<Future<void>> closings = <Future<void>>[];
    for (final StreamController<GarageSnapshot> controller in controllers) {
      if (controller.isClosed) continue;
      if (controller.isPaused || !controller.hasListener) {
        unawaited(controller.close());
      } else {
        closings.add(controller.close());
      }
    }
    if (closings.isNotEmpty) {
      await Future.wait(closings);
    }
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
    controller = StreamController<GarageSnapshot>(
      onListen: () {
        if (_isDisposed) {
          controller.close();
          return;
        }
        _subscribers
            .putIfAbsent(uid, () => <StreamController<GarageSnapshot>>{})
            .add(controller);
        controller.add(_snapshotFor(uid));
      },
      onCancel: () {
        final Set<StreamController<GarageSnapshot>>? set = _subscribers[uid];
        set?.remove(controller);
        if (set != null && set.isEmpty) {
          _subscribers.remove(uid);
        }
        if (!controller.isClosed) {
          return controller.close();
        }
        return null;
      },
    );

    return controller.stream;
  }

  @override
  Future<GarageSnapshot> loadWorkspace(String uid) async {
    _validateUid(uid, context: 'loadWorkspace');
    return _snapshotFor(uid);
  }

  @override
  Future<void> savePreferences(String uid, UserPreferences prefs) async {
    _validateUid(uid, context: 'savePreferences');
    _throwIfInvalid(
      DomainValidators.validateUserPreferences(prefs, expectedUid: uid),
      context: 'savePreferences',
    );

    final _WorkspaceData? existing = _workspaces[uid];
    if (existing == null) {
      _workspaces[uid] = _WorkspaceData(preferences: prefs);
    } else {
      final UserPreferences normalized = _preserveCreatedAt(
        existingCreatedAt: existing.preferences.createdAt,
        incoming: prefs,
      );
      existing.preferences = normalized;
    }
    _notify(uid);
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

    final _WorkspaceData? existing = _workspaces[uid];
    final UserPreferences effectivePrefs = existing == null
        ? preferences
        : _preserveCreatedAt(
            existingCreatedAt: existing.preferences.createdAt,
            incoming: preferences,
          );

    final _WorkspaceData workspace = existing ?? _WorkspaceData(
      preferences: effectivePrefs,
    );
    workspace.preferences = effectivePrefs;
    workspace.vehicles[vehicle.id] = vehicle;
    final Map<String, MaintenancePlanItem> planMap = workspace.planItemsFor(
      vehicle.id,
    );
    for (final MaintenancePlanItem item in planItems) {
      planMap[item.id] = item;
    }
    workspace.odometerLogsFor(vehicle.id)[initialOdometerLog.id] =
        initialOdometerLog;

    _workspaces[uid] = workspace;
    _notify(uid);
  }

  @override
  Future<void> saveVehicle(String uid, Vehicle vehicle) async {
    _validateUid(uid, context: 'saveVehicle');
    _throwIfInvalid(
      DomainValidators.validateVehicle(vehicle),
      context: 'saveVehicle',
    );

    final _WorkspaceData workspace = _workspaces.putIfAbsent(
      uid,
      () => _WorkspaceData(
        preferences: UserPreferences.defaults(uid: uid, now: _clock()),
      ),
    );
    workspace.vehicles[vehicle.id] = vehicle;
    _notify(uid);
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

    final _WorkspaceData? existing = _workspaces[uid];
    if (existing != null &&
        existing.odometerLogsByVehicle[updatedVehicle.id]?.containsKey(
              log.id,
            ) ==
            true) {
      errors.add(
        ValidationError(
          field: 'log.id',
          message:
              'El registro de odómetro "${log.id}" ya existe y no puede '
              'modificarse.',
          code: 'duplicate_id',
        ),
      );
    }

    if (errors.isNotEmpty) {
      throw GarageValidationException(errors, context: 'logOdometerReading');
    }

    final _WorkspaceData workspace = _workspaces.putIfAbsent(
      uid,
      () => _WorkspaceData(
        preferences: UserPreferences.defaults(uid: uid, now: _clock()),
      ),
    );
    workspace.vehicles[updatedVehicle.id] = updatedVehicle;
    workspace.odometerLogsFor(updatedVehicle.id)[log.id] = log;
    _notify(uid);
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

    final _WorkspaceData workspace = _workspaces.putIfAbsent(
      uid,
      () => _WorkspaceData(
        preferences: UserPreferences.defaults(uid: uid, now: _clock()),
      ),
    );
    workspace.planItemsFor(vehicleId)[item.id] = item;
    _notify(uid);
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

    final _WorkspaceData? workspace = _workspaces[uid];
    if (workspace == null) return;
    final bool removed =
        workspace.planItemsByVehicle[vehicleId]?.remove(itemId) != null;
    if (removed) {
      _notify(uid);
    }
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
      final _WorkspaceData? existing = _workspaces[uid];
      if (existing != null &&
          existing.odometerLogsByVehicle[vehicleId]?.containsKey(
                newOdometerLog.id,
              ) ==
              true) {
        errors.add(
          ValidationError(
            field: 'newOdometerLog.id',
            message:
                'El registro de odómetro "${newOdometerLog.id}" ya existe y '
                'no puede modificarse.',
            code: 'duplicate_id',
          ),
        );
      }
    }

    if (errors.isNotEmpty) {
      throw GarageValidationException(errors, context: 'saveRecordAtomic');
    }

    final _WorkspaceData workspace = _workspaces.putIfAbsent(
      uid,
      () => _WorkspaceData(
        preferences: UserPreferences.defaults(uid: uid, now: _clock()),
      ),
    );
    workspace.recordsFor(vehicleId)[record.id] = record;
    final Map<String, MaintenancePlanItem> planMap = workspace.planItemsFor(
      vehicleId,
    );
    for (final MaintenancePlanItem item in updatedPlanItems) {
      planMap[item.id] = item;
    }
    if (updatedVehicle != null) {
      workspace.vehicles[vehicleId] = updatedVehicle;
    }
    if (newOdometerLog != null) {
      workspace.odometerLogsFor(vehicleId)[newOdometerLog.id] = newOdometerLog;
    }
    _notify(uid);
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

    final _WorkspaceData? workspace = _workspaces[uid];
    if (workspace == null) return;
    workspace.recordsByVehicle[vehicleId]?.remove(recordId);
    final Map<String, MaintenancePlanItem> planMap = workspace.planItemsFor(
      vehicleId,
    );
    for (final MaintenancePlanItem item in revertedPlanItems) {
      planMap[item.id] = item;
    }
    _notify(uid);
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

    final _WorkspaceData? existing = _workspaces[uid];
    UserPreferences reboundPrefs = bundle.preferences.copyWith(uid: uid);
    if (existing != null) {
      reboundPrefs = _preserveCreatedAt(
        existingCreatedAt: existing.preferences.createdAt,
        incoming: reboundPrefs,
      );
    }

    final _WorkspaceData replacement = _WorkspaceData(
      preferences: reboundPrefs,
    );
    final String vehicleId = bundle.vehicle.id;
    replacement.vehicles[vehicleId] = bundle.vehicle;
    final Map<String, MaintenancePlanItem> planMap = replacement.planItemsFor(
      vehicleId,
    );
    for (final MaintenancePlanItem item in bundle.maintenancePlan) {
      planMap[item.id] = item;
    }
    final Map<String, MaintenanceRecord> recordMap = replacement.recordsFor(
      vehicleId,
    );
    for (final MaintenanceRecord record in bundle.maintenanceRecords) {
      recordMap[record.id] = record;
    }
    final Map<String, OdometerLog> logMap = replacement.odometerLogsFor(
      vehicleId,
    );
    for (final OdometerLog log in bundle.odometerLogs) {
      logMap[log.id] = log;
    }

    _workspaces[uid] = replacement;
    _notify(uid);
  }

  GarageSnapshot _snapshotFor(String uid) {
    final _WorkspaceData? data = _workspaces[uid];
    if (data == null) {
      return GarageSnapshot.empty(uid: uid, now: _clock());
    }
    final Vehicle? activeVehicle = WorkspaceOrdering.selectPrimaryVehicle(
      data.vehicles.values,
    );
    if (activeVehicle == null) {
      return GarageSnapshot(
        preferences: data.preferences,
        vehicle: null,
        planItems: const <MaintenancePlanItem>[],
        records: const <MaintenanceRecord>[],
        odometerLogs: const <OdometerLog>[],
      );
    }
    return GarageSnapshot(
      preferences: data.preferences,
      vehicle: activeVehicle,
      planItems: WorkspaceOrdering.sortPlanItems(
        data.planItemsByVehicle[activeVehicle.id]?.values ??
            const <MaintenancePlanItem>[],
      ),
      records: WorkspaceOrdering.sortRecords(
        data.recordsByVehicle[activeVehicle.id]?.values ??
            const <MaintenanceRecord>[],
      ),
      odometerLogs: WorkspaceOrdering.sortOdometerLogs(
        data.odometerLogsByVehicle[activeVehicle.id]?.values ??
            const <OdometerLog>[],
      ),
    );
  }

  void _notify(String uid) {
    if (_isDisposed) return;
    final Set<StreamController<GarageSnapshot>>? controllers =
        _subscribers[uid];
    if (controllers == null || controllers.isEmpty) return;
    final GarageSnapshot snapshot = _snapshotFor(uid);
    for (final StreamController<GarageSnapshot> controller
        in List<StreamController<GarageSnapshot>>.of(controllers)) {
      if (!controller.isClosed) {
        controller.add(snapshot);
      }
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

class _WorkspaceData {
  UserPreferences preferences;
  final Map<String, Vehicle> vehicles = <String, Vehicle>{};
  final Map<String, Map<String, MaintenancePlanItem>> planItemsByVehicle =
      <String, Map<String, MaintenancePlanItem>>{};
  final Map<String, Map<String, MaintenanceRecord>> recordsByVehicle =
      <String, Map<String, MaintenanceRecord>>{};
  final Map<String, Map<String, OdometerLog>> odometerLogsByVehicle =
      <String, Map<String, OdometerLog>>{};

  _WorkspaceData({required this.preferences});

  factory _WorkspaceData.fromSnapshot(GarageSnapshot snapshot) {
    final _WorkspaceData data = _WorkspaceData(
      preferences: snapshot.preferences,
    );
    final Vehicle? vehicle = snapshot.vehicle;
    if (vehicle != null) {
      data.vehicles[vehicle.id] = vehicle;
      final Map<String, MaintenancePlanItem> planMap = data.planItemsFor(
        vehicle.id,
      );
      for (final MaintenancePlanItem item in snapshot.planItems) {
        planMap[item.id] = item;
      }
      final Map<String, MaintenanceRecord> recordMap = data.recordsFor(
        vehicle.id,
      );
      for (final MaintenanceRecord record in snapshot.records) {
        recordMap[record.id] = record;
      }
      final Map<String, OdometerLog> logMap = data.odometerLogsFor(vehicle.id);
      for (final OdometerLog log in snapshot.odometerLogs) {
        logMap[log.id] = log;
      }
    }
    return data;
  }

  Map<String, MaintenancePlanItem> planItemsFor(String vehicleId) =>
      planItemsByVehicle.putIfAbsent(
        vehicleId,
        () => <String, MaintenancePlanItem>{},
      );

  Map<String, MaintenanceRecord> recordsFor(String vehicleId) =>
      recordsByVehicle.putIfAbsent(
        vehicleId,
        () => <String, MaintenanceRecord>{},
      );

  Map<String, OdometerLog> odometerLogsFor(String vehicleId) =>
      odometerLogsByVehicle.putIfAbsent(
        vehicleId,
        () => <String, OdometerLog>{},
      );
}
