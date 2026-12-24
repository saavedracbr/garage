import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../config/app_constants.dart';
import '../data/data.dart';
import '../domain/domain.dart';
import '../services/attachment_processor.dart';
import '../services/export_delivery.dart';
import '../services/export_service.dart';
import '../services/notification_service.dart';
import 'garage_state.dart';

/// Application state controller coordinating authentication, Preview vs Cloud
/// workspace streams, atomic maintenance mutations, fuel tracking, attachments,
/// parts catalog, check items, workshops, exports, JSON v2 restore, and Android
/// offline local notifications.
class AppController extends ChangeNotifier {
  AppController({
    required this._authRepository,
    required this._cloudRepository,
    required this._previewRepository,
    AttachmentRepository? cloudAttachmentRepository,
    AttachmentRepository? previewAttachmentRepository,
    required this._notificationScheduler,
    required this._fileExportPlatform,
    this._exportService = const ExportService(),
    DateTime Function()? clock,
    bool autoStart = true,
  }) : _clock = clock ?? DateTime.now,
       _cloudAttachmentRepository =
           cloudAttachmentRepository ??
           InMemoryAttachmentRepository(clock: clock ?? DateTime.now),
       _previewAttachmentRepository =
           previewAttachmentRepository ??
           InMemoryAttachmentRepository(clock: clock ?? DateTime.now) {
    _state = GarageState.initial(
      now: _clock(),
      notificationsSupported: _notificationScheduler.isSupportedOnPlatform,
    );
    if (autoStart) {
      start();
    }
  }

  final AuthRepository _authRepository;
  final GarageRepository _cloudRepository;
  final GarageRepository _previewRepository;
  final AttachmentRepository _cloudAttachmentRepository;
  final AttachmentRepository _previewAttachmentRepository;
  final NotificationScheduler _notificationScheduler;
  final FileExportPlatform _fileExportPlatform;
  final ExportService _exportService;
  final DateTime Function() _clock;

  late GarageState _state;
  StreamSubscription<AppUser?>? _authSub;
  StreamSubscription<GarageSnapshot>? _workspaceSub;
  Future<void> _mutationTail = Future<void>.value();
  final List<GarageSnapshot> _pendingLocalSnapshots = <GarageSnapshot>[];
  GarageSnapshot? _pendingLocalBaseSnapshot;
  int _workspaceEpoch = 0;
  int? _restoringEpoch;
  int _syncDepth = 0;
  int _idSequence = 0;
  bool _started = false;
  bool _hasReceivedFirstAuth = false;
  bool _hasPersistedPreferencesInEpoch = false;
  bool _isDisposed = false;

  bool get _isRestoringCurrentEpoch =>
      _restoringEpoch != null && _restoringEpoch == _workspaceEpoch;

  DateTime _utcNowMillis() => DateTime.fromMillisecondsSinceEpoch(
    _clock().toUtc().millisecondsSinceEpoch,
    isUtc: true,
  );

  GarageState get state => _state;

  /// Current clock reading used by UI forms, date pickers, and previews.
  DateTime get now => _clock();

  GarageRepository get _activeRepository =>
      _state.isPreviewMode ? _previewRepository : _cloudRepository;

  AttachmentRepository get _activeAttachmentRepository => _state.isPreviewMode
      ? _previewAttachmentRepository
      : _cloudAttachmentRepository;

  /// Subscribes to `authStateChanges()` and binds the Preview or Cloud
  /// workspace stream. Guaranteed to make ZERO pre-auth calls to
  /// [_cloudRepository].
  void start() {
    if (_started || _isDisposed) {
      return;
    }
    _started = true;
    unawaited(_safeInitializeNotifications());
    _authSub = _authRepository.authStateChanges().listen(
      _onAuthChanged,
      onError: (Object error, StackTrace stackTrace) {
        if (_isDisposed) {
          return;
        }
        _state = _state.copyWith(isLoading: false);
        _captureError(
          error,
          fallbackMessage:
              'No se pudo verificar el estado de tu sesión en este momento.',
        );
      },
    );
  }

  Future<void> _safeInitializeNotifications() async {
    try {
      await _notificationScheduler.initialize();
    } catch (_) {
      // Non-fatal: app stays fully functional even if local notifications fail.
    }
  }

  void _onAuthChanged(AppUser? user) {
    if (_isDisposed) {
      return;
    }
    _bindWorkspaceForUser(user);
  }

  /// Clears any active sync error and re-subscribes to the workspace stream
  /// for the current session (authenticated or Preview Mode).
  void retryWorkspace() {
    if (_isDisposed) {
      return;
    }
    _bindWorkspaceForUser(_state.currentUser, forceRebind: true);
  }

  void _bindWorkspaceForUser(
    AppUser? user, {
    bool forceRebind = false,
    bool preserveState = false,
  }) {
    if (_isDisposed) {
      return;
    }
    if (!forceRebind &&
        _hasReceivedFirstAuth &&
        _workspaceSub != null &&
        _state.currentUser?.uid == user?.uid) {
      return;
    }
    _hasReceivedFirstAuth = true;
    _workspaceEpoch++;
    _pendingLocalSnapshots.clear();
    _pendingLocalBaseSnapshot = null;
    _hasPersistedPreferencesInEpoch = false;
    final int epoch = _workspaceEpoch;

    final StreamSubscription<GarageSnapshot>? previousSub = _workspaceSub;
    _workspaceSub = null;
    if (previousSub != null) {
      unawaited(previousSub.cancel().catchError((Object _) {}));
    }

    if (!preserveState) {
      _state = GarageState.initial(
        now: _clock(),
        notificationsSupported: _notificationScheduler.isSupportedOnPlatform,
        currentUser: user,
      ).copyWith(isSyncing: _syncDepth > 0, isRestoring: false);
      _safeNotify();
    } else if (_state.isRestoring) {
      _state = _state.copyWith(isRestoring: false);
      _safeNotify();
    }

    final GarageRepository targetRepo = user == null
        ? _previewRepository
        : _cloudRepository;
    final String targetUid = user?.uid ?? AppConstants.previewUserUid;
    bool isFirstEmissionForEpoch = true;

    _workspaceSub = targetRepo
        .watchWorkspace(targetUid)
        .listen(
          (GarageSnapshot snapshot) {
            if (_isDisposed || epoch != _workspaceEpoch) {
              return;
            }
            if (_isRestoringCurrentEpoch && snapshot.vehicle == null) {
              return;
            }
            if (_pendingLocalSnapshots.isNotEmpty) {
              if (_sameSnapshotMs(snapshot, _pendingLocalSnapshots.last)) {
                _pendingLocalSnapshots.clear();
                _pendingLocalBaseSnapshot = null;
              } else {
                final List<GarageSnapshot> candidates = <GarageSnapshot>[
                  ?_pendingLocalBaseSnapshot,
                  ..._pendingLocalSnapshots,
                ];
                final bool allSlicesSeenLocally =
                    candidates.any(
                      (GarageSnapshot c) => _samePreferencesMs(
                        snapshot.preferences,
                        c.preferences,
                      ),
                    ) &&
                    candidates.any(
                      (GarageSnapshot c) =>
                          _sameVehicleMs(snapshot.vehicle, c.vehicle),
                    ) &&
                    candidates.any(
                      (GarageSnapshot c) =>
                          _samePlanItemsMs(snapshot.planItems, c.planItems),
                    ) &&
                    candidates.any(
                      (GarageSnapshot c) =>
                          _sameRecordsMs(snapshot.records, c.records),
                    ) &&
                    candidates.any(
                      (GarageSnapshot c) => _sameOdometerLogsMs(
                        snapshot.odometerLogs,
                        c.odometerLogs,
                      ),
                    ) &&
                    candidates.any(
                      (GarageSnapshot c) =>
                          _sameFuelLogsMs(snapshot.fuelLogs, c.fuelLogs),
                    ) &&
                    candidates.any(
                      (GarageSnapshot c) =>
                          _samePartsMs(snapshot.customParts, c.customParts),
                    ) &&
                    candidates.any(
                      (GarageSnapshot c) =>
                          _sameCheckItemsMs(snapshot.checkItems, c.checkItems),
                    ) &&
                    candidates.any(
                      (GarageSnapshot c) =>
                          _sameWorkshopsMs(snapshot.workshops, c.workshops),
                    );
                if (allSlicesSeenLocally) {
                  // Superseded full echo or torn multi-collection partial echo
                  // of our own pending writes; ignore without reverting state.
                  return;
                }
                // At least one slice is genuinely unseen locally: remote update.
                _pendingLocalSnapshots.clear();
                _pendingLocalBaseSnapshot = null;
              }
            }
            final GarageState nextState = GarageState.fromSnapshot(
              snapshot: snapshot,
              currentUser: user,
              now: _clock(),
              notificationsSupported:
                  _notificationScheduler.isSupportedOnPlatform,
              isSyncing: _syncDepth > 0,
              isRestoring: _isRestoringCurrentEpoch,
              selectedCostYear: _state.selectedCostYear,
              errorMessage: _state.errorMessage,
              statusMessage: _state.statusMessage,
              lastFirestoreError: _state.lastFirestoreError,
            );
            _state = nextState;
            _safeNotify();

            if (isFirstEmissionForEpoch) {
              isFirstEmissionForEpoch = false;
              if (user != null && snapshot.vehicle != null) {
                unawaited(
                  _rescheduleNotificationsForState(nextState, epoch: epoch),
                );
              }
            }
          },
          onError: (Object error, StackTrace stackTrace) {
            if (_isDisposed || epoch != _workspaceEpoch) {
              return;
            }
            _pendingLocalSnapshots.clear();
            _pendingLocalBaseSnapshot = null;
            _state = _state.copyWith(
              isLoading: false,
              isRestoring: _isRestoringCurrentEpoch,
            );
            _captureError(
              error,
              fallbackMessage:
                  'No se pudo cargar tu información sincronizada. '
                  'Verifica tu conexión e inténtalo nuevamente.',
            );
          },
        );
  }

  /// Generates a collision-free, Firestore-valid document ID (`1..64` chars,
  /// `^[a-zA-Z0-9_-]+$`, never `__*__`), safe even across frozen clocks and
  /// arbitrarily long prefixes.
  String generateUniqueDocId(String prefix, Set<String> existingIds) {
    final String cleaned = prefix.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '');
    final String normalizedPrefix =
        (cleaned.isEmpty || cleaned.startsWith('__')) ? 'doc' : cleaned;
    final String safePrefix = normalizedPrefix.length <= 24
        ? normalizedPrefix
        : normalizedPrefix.substring(0, 24);
    final String tsBase36 = _clock()
        .toUtc()
        .microsecondsSinceEpoch
        .abs()
        .toRadixString(36);
    while (true) {
      final int seq = ++_idSequence;
      final String suffix = '_${tsBase36}_${seq.toRadixString(36)}';
      final int maxPrefixLen = math.max(
        1,
        AppConstants.maxDocIdLength - suffix.length,
      );
      final String boundedPrefix = safePrefix.length <= maxPrefixLen
          ? safePrefix
          : safePrefix.substring(0, maxPrefixLen);
      final String candidate = '$boundedPrefix$suffix';
      if (candidate.length <= AppConstants.maxDocIdLength &&
          !existingIds.contains(candidate) &&
          DomainValidators.isValidDocId(candidate)) {
        return candidate;
      }
    }
  }

  /// Initiates Google Sign-In. Returns `true` if authenticated, `false` on
  /// user cancellation or error.
  Future<bool> signInWithGoogle() {
    return _runSync<bool>(
      fallbackResult: false,
      fallbackError:
          'No se pudo iniciar sesión con tu cuenta de Google. '
          'Inténtalo nuevamente.',
      guardEpoch: false,
      action: (int _) async {
        final AppUser? user = await _authRepository.signInWithGoogle();
        return user != null;
      },
    );
  }

  /// Cancels active cloud subscriptions FIRST, wipes local notifications, and
  /// signs out cleanly so the app returns to Preview Mode. Safe to call in
  /// Preview Mode (no-op) and recovers live stream + notifications if sign-out
  /// fails.
  Future<void> signOut() async {
    if (_isDisposed || _state.currentUser == null) {
      return;
    }
    await _runSync<void>(
      fallbackResult: null,
      fallbackError: 'No se pudo cerrar sesión en este momento.',
      guardEpoch: false,
      action: (int _) async {
        final AppUser? signedInUser = _state.currentUser;
        if (signedInUser == null) {
          return;
        }
        _workspaceEpoch++;
        _pendingLocalSnapshots.clear();
        _pendingLocalBaseSnapshot = null;
        _restoringEpoch = null;
        _hasPersistedPreferencesInEpoch = false;
        if (_state.isRestoring) {
          _state = _state.copyWith(isRestoring: false);
          _safeNotify();
        }
        final StreamSubscription<GarageSnapshot>? activeSub = _workspaceSub;
        _workspaceSub = null;
        if (activeSub != null) {
          unawaited(activeSub.cancel().catchError((Object _) {}));
        }
        try {
          await _notificationScheduler.cancelAll();
        } catch (_) {
          // Best-effort cleanup on sign-out.
        }
        try {
          await _authRepository.signOut();
        } catch (_) {
          // Sign-out failed while the session is still authenticated: restore
          // the workspace subscription and notifications immediately.
          if (!_isDisposed && _state.currentUser?.uid == signedInUser.uid) {
            _bindWorkspaceForUser(
              signedInUser,
              forceRebind: true,
              preserveState: true,
            );
          }
          rethrow;
        }
      },
    );
  }

  /// Completes the Baseline Onboarding Wizard (116,000 km) atomically.
  Future<bool> completeOnboarding({
    required Vehicle vehicle,
    required List<MaintenancePlanItem> planItems,
    UserPreferences? preferences,
    bool requestNotificationPermission = true,
  }) {
    return _runMutation<bool>(
      fallbackResult: false,
      fallbackError: 'No se pudo activar tu plan inicial de mantenimiento.',
      action: (int epoch) async {
        final DateTime current = _clock();
        final DateTime utcNow = _utcNowMillis();
        final String uid = _state.activeUid;

        final DateTime preservedCreatedAt = _state.preferences.createdAt
            .toUtc();
        final DateTime effectiveUpdatedAt = utcNow.isBefore(preservedCreatedAt)
            ? preservedCreatedAt
            : utcNow;
        final UserPreferences normalizedPrefs =
            (preferences ?? _state.preferences).copyWith(
              uid: uid,
              onboardingCompleted: true,
              createdAt: preservedCreatedAt,
              updatedAt: effectiveUpdatedAt,
            );
        _throwIfInvalid(
          DomainValidators.validateUserPreferences(
            normalizedPrefs,
            expectedUid: uid,
          ),
          context: 'completeOnboarding.preferences',
        );

        final String vehicleId = vehicle.id.trim().isEmpty
            ? AppConstants.defaultVehicleDocId
            : vehicle.id.trim();
        final DateTime todayCal = normalizeCalendarDate(current, utc: true);
        final Vehicle normalizedVehicle = vehicle.copyWith(
          id: vehicleId,
          make: vehicle.make.trim(),
          model: vehicle.model.trim(),
          trim: vehicle.trim.trim(),
          color: vehicle.color.trim(),
          fuelType: vehicle.fuelType.trim(),
          engineCode: vehicle.engineCode.trim(),
          transmission: vehicle.transmission.trim(),
          plate: vehicle.plate.trim().toUpperCase(),
          vin: vehicle.vin.trim().toUpperCase(),
          engineSerial: vehicle.engineSerial.trim().toUpperCase(),
          lastOdometerDate: todayCal,
          avgKmPerDay: normalizedPrefs.defaultKmPerDay,
          baselineCompleted: true,
          createdAt: utcNow,
          updatedAt: utcNow,
        );
        _throwIfInvalid(
          DomainValidators.validateVehicle(normalizedVehicle),
          context: 'completeOnboarding.vehicle',
        );

        final List<MaintenancePlanItem> normalizedPlan =
            <MaintenancePlanItem>[];
        for (final MaintenancePlanItem item in planItems) {
          final MaintenancePlanItem clean = item.copyWith(
            name: item.name.trim(),
            specNote: item.specNote.trim(),
            createdAt: utcNow,
            updatedAt: utcNow,
          );
          _throwIfInvalid(
            DomainValidators.validatePlanItem(clean),
            context: 'completeOnboarding.planItem.${clean.id}',
          );
          normalizedPlan.add(clean);
        }

        final OdometerLog initialLog = OdometerLog(
          id: generateUniqueDocId('odo_init', const <String>{}),
          date: todayCal,
          odometerKm: normalizedVehicle.currentOdometerKm,
          source: OdometerLogSource.onboarding,
          createdAt: utcNow,
        );
        _throwIfInvalid(
          DomainValidators.validateOdometerLog(initialLog, now: current),
          context: 'completeOnboarding.odometerLog',
        );

        await _activeRepository.initializeVehicleWorkspace(
          uid: uid,
          preferences: normalizedPrefs,
          vehicle: normalizedVehicle,
          planItems: normalizedPlan,
          initialOdometerLog: initialLog,
        );
        if (_isDisposed || epoch != _workspaceEpoch) {
          return false;
        }
        _hasPersistedPreferencesInEpoch = true;

        final List<MaintenancePlanItem> sortedPlan =
            WorkspaceOrdering.sortPlanItems(normalizedPlan);
        final List<OdometerLog> sortedLogs = WorkspaceOrdering.sortOdometerLogs(
          <OdometerLog>[initialLog],
        );
        _applyLocalSnapshot(
          GarageSnapshot(
            preferences: normalizedPrefs,
            vehicle: normalizedVehicle,
            planItems: sortedPlan,
            records: const <MaintenanceRecord>[],
            odometerLogs: sortedLogs,
          ),
          epoch: epoch,
          hasLoadedSnapshot: true,
        );

        if (requestNotificationPermission &&
            normalizedPrefs.notificationsEnabled &&
            _notificationScheduler.isSupportedOnPlatform) {
          try {
            await _notificationScheduler.requestPermission();
          } catch (_) {
            // Permission denial does not block onboarding completion.
          }
          if (_isDisposed || epoch != _workspaceEpoch) {
            return false;
          }
        }

        await _rescheduleNotificationsFromParts(
          epoch: epoch,
          vehicle: normalizedVehicle,
          preferences: normalizedPrefs,
          planItems: sortedPlan,
          odometerLogs: sortedLogs,
        );
        if (_isDisposed || epoch != _workspaceEpoch) {
          return false;
        }

        _setStatusMessage(
          'Plan de mantenimiento activado correctamente.',
          epoch: epoch,
        );
        return true;
      },
    );
  }

  /// Logs a new odometer reading, recalculates `avgKmPerDay`, persists
  /// atomically, and reschedules local notifications.
  Future<bool> updateOdometer({required int odometerKm, DateTime? date}) {
    return _runMutation<bool>(
      fallbackResult: false,
      fallbackError: 'No se pudo actualizar el odómetro.',
      action: (int epoch) async {
        final Vehicle? vehicle = _state.vehicle;
        if (vehicle == null) {
          return false;
        }
        final DateTime current = _clock();
        final DateTime utcNow = _utcNowMillis();
        final DateTime readingDate = normalizeCalendarDate(
          date ?? current,
          utc: true,
        );
        final Set<String> existingLogIds = _state.odometerLogs
            .map((OdometerLog l) => l.id)
            .toSet();

        final OdometerLog log = OdometerLog(
          id: generateUniqueDocId('odo', existingLogIds),
          date: readingDate,
          odometerKm: odometerKm,
          source: OdometerLogSource.manual,
          createdAt: utcNow,
        );
        _throwIfInvalid(
          DomainValidators.validateOdometerLog(log, now: current),
          context: 'updateOdometer.log',
        );

        final List<OdometerLog> mergedLogs = WorkspaceOrdering.sortOdometerLogs(
          <OdometerLog>[..._state.odometerLogs, log],
        );
        final OdometerRateResult rate = estimateAvgKmPerDay(
          mergedLogs,
          defaultKmPerDay: _state.preferences.defaultKmPerDay,
        );

        final DateTime nextLastDate =
            compareCalendarDates(readingDate, vehicle.lastOdometerDate) >= 0
            ? readingDate
            : vehicle.lastOdometerDate;

        final Vehicle updatedVehicle = vehicle.copyWith(
          currentOdometerKm: odometerKm,
          lastOdometerDate: nextLastDate,
          avgKmPerDay: rate.kmPerDay,
          updatedAt: utcNow,
        );
        _throwIfInvalid(
          DomainValidators.validateVehicle(updatedVehicle),
          context: 'updateOdometer.vehicle',
        );

        final UserPreferences currentPrefs = _state.preferences;
        final List<MaintenancePlanItem> currentPlan = _state.planItems;
        final List<MaintenanceRecord> currentRecords = _state.records;

        await _activeRepository.logOdometerReading(
          uid: _state.activeUid,
          updatedVehicle: updatedVehicle,
          log: log,
        );
        if (_isDisposed || epoch != _workspaceEpoch) {
          return false;
        }

        _applyLocalSnapshot(
          _state.snapshot.copyWith(
            preferences: currentPrefs,
            vehicle: updatedVehicle,
            planItems: currentPlan,
            records: currentRecords,
            odometerLogs: mergedLogs,
          ),
          epoch: epoch,
        );

        await _rescheduleNotificationsFromParts(
          epoch: epoch,
          vehicle: updatedVehicle,
          preferences: currentPrefs,
          planItems: currentPlan,
          odometerLogs: mergedLogs,
        );
        if (_isDisposed || epoch != _workspaceEpoch) {
          return false;
        }

        _setStatusMessage(
          'Odómetro actualizado a '
          '${formatKm(odometerKm, unit: currentPrefs.distanceUnit)}.',
          epoch: epoch,
        );
        return true;
      },
    );
  }

  /// Creates or edits a maintenance record, atomically syncing linked
  /// `maintenancePlan` items and odometer progression. Optionally resolves a
  /// pending [sourceCheckItemId] once the record is persisted and cleans up
  /// removed attachment binaries best-effort.
  Future<bool> saveRecord({
    required MaintenanceRecord draft,
    MaintenanceRecord? existingRecord,
    String? sourceCheckItemId,
  }) {
    return _runMutation<bool>(
      fallbackResult: false,
      fallbackError: 'No se pudo guardar el registro de mantenimiento.',
      action: (int epoch) async {
        final Vehicle? vehicle = _state.vehicle;
        if (vehicle == null) {
          return false;
        }
        final DateTime current = _clock();
        final DateTime utcNow = _utcNowMillis();

        final List<MaintenancePart> normalizedParts = draft.parts
            .map(
              (MaintenancePart part) => MaintenancePart.create(
                name: part.name.trim(),
                brand: part.brand.trim(),
                partNumber: part.partNumber.trim(),
                quantity: part.quantity,
                unitCost: part.unitCost,
              ),
            )
            .toList();

        final List<String> dedupedLinks = draft.linkedPlanItemIds
            .map((String id) => id.trim())
            .where((String id) => id.isNotEmpty)
            .toSet()
            .toList();

        final List<AttachmentRef> cleanAttachments = List<AttachmentRef>.unmodifiable(
          draft.attachments,
        );

        final Set<String> existingRecordIds = _state.records
            .map((MaintenanceRecord r) => r.id)
            .toSet();
        final Set<String> existingLogIds = _state.odometerLogs
            .map((OdometerLog l) => l.id)
            .toSet();
        final String newOdometerLogId = generateUniqueDocId(
          'odo_rec',
          existingLogIds,
        );

        final MaintenanceRecord? latestExisting = existingRecord == null
            ? null
            : _state.records.cast<MaintenanceRecord?>().firstWhere(
                (MaintenanceRecord? r) => r?.id == existingRecord.id,
                orElse: () => existingRecord,
              );

        final MaintenanceRecord record;
        final RecordSyncResult sync;

        if (latestExisting == null) {
          final String recordId = generateUniqueDocId('rec', existingRecordIds);
          record = MaintenanceRecord.create(
            id: recordId,
            date: normalizeCalendarDate(draft.date, utc: true),
            odometerKm: draft.odometerKm,
            type: draft.type,
            category: draft.category,
            title: draft.title.trim(),
            workshop: draft.workshop.trim(),
            laborCost: draft.laborCost,
            parts: normalizedParts,
            linkedPlanItemIds: dedupedLinks,
            notes: draft.notes.trim(),
            attachments: cleanAttachments,
            createdAt: utcNow,
            updatedAt: utcNow,
          );
          _throwIfInvalid(
            DomainValidators.validateRecord(record, now: current),
            context: 'saveRecord.create',
          );
          sync = syncOnRecordCreate(
            newRecord: record,
            vehicle: vehicle,
            planItems: _state.planItems,
            existingOdometerLogs: _state.odometerLogs,
            now: utcNow,
            newOdometerLogId: newOdometerLogId,
            defaultKmPerDay: _state.preferences.defaultKmPerDay,
          );
        } else {
          record = MaintenanceRecord.create(
            id: latestExisting.id,
            date: normalizeCalendarDate(draft.date, utc: true),
            odometerKm: draft.odometerKm,
            type: draft.type,
            category: draft.category,
            title: draft.title.trim(),
            workshop: draft.workshop.trim(),
            laborCost: draft.laborCost,
            parts: normalizedParts,
            linkedPlanItemIds: dedupedLinks,
            notes: draft.notes.trim(),
            attachments: cleanAttachments,
            createdAt: latestExisting.createdAt,
            updatedAt: utcNow,
          );
          _throwIfInvalid(
            DomainValidators.validateRecord(record, now: current),
            context: 'saveRecord.update',
          );
          sync = syncOnRecordUpdate(
            oldRecord: latestExisting,
            newRecord: record,
            vehicle: vehicle,
            planItems: _state.planItems,
            existingRecords: _state.records,
            existingOdometerLogs: _state.odometerLogs,
            now: utcNow,
            newOdometerLogId: newOdometerLogId,
            defaultKmPerDay: _state.preferences.defaultKmPerDay,
          );
        }

        final UserPreferences currentPrefs = _state.preferences;
        final List<MaintenancePlanItem> mergedPlan =
            WorkspaceOrdering.sortPlanItems(
              _mergePlanItems(_state.planItems, sync.updatedPlanItems),
            );
        final List<MaintenanceRecord> mergedRecords =
            WorkspaceOrdering.sortRecords(<MaintenanceRecord>[
              ..._state.records.where(
                (MaintenanceRecord r) => r.id != record.id,
              ),
              record,
            ]);
        final List<OdometerLog> mergedLogs = WorkspaceOrdering.sortOdometerLogs(
          <OdometerLog>[..._state.odometerLogs, ?sync.newOdometerLog],
        );
        final Vehicle effectiveVehicle = sync.updatedVehicle ?? vehicle;

        await _activeRepository.saveRecordAtomic(
          uid: _state.activeUid,
          vehicleId: vehicle.id,
          record: record,
          updatedPlanItems: sync.updatedPlanItems,
          updatedVehicle: sync.updatedVehicle,
          newOdometerLog: sync.newOdometerLog,
        );
        if (_isDisposed || epoch != _workspaceEpoch) {
          return false;
        }

        List<CheckItem> nextCheckItems = _state.checkItems;
        if (sourceCheckItemId != null && sourceCheckItemId.isNotEmpty) {
          final CheckItem? sourceCheck = _state.checkItems
              .cast<CheckItem?>()
              .firstWhere(
                (CheckItem? c) => c?.id == sourceCheckItemId,
                orElse: () => null,
              );
          if (sourceCheck != null && sourceCheck.isOpen) {
            final CheckItem resolved = sourceCheck.copyWith(
              status: CheckItemStatus.resolved,
              resolvedRecordId: record.id,
              resolvedAt: utcNow,
              updatedAt: utcNow,
            );
            try {
              await _activeRepository.upsertCheckItem(
                _state.activeUid,
                vehicle.id,
                resolved,
              );
              nextCheckItems = WorkspaceOrdering.sortCheckItems(<CheckItem>[
                ..._state.checkItems.where((CheckItem c) => c.id != resolved.id),
                resolved,
              ]);
            } catch (_) {
              // Record is already saved; do not roll back on check-item follow-up.
            }
          }
        }

        if (latestExisting != null && latestExisting.attachments.isNotEmpty) {
          final Set<String> keptPaths = record.attachments
              .map((AttachmentRef a) => a.storagePath)
              .toSet();
          for (final AttachmentRef oldAtt in latestExisting.attachments) {
            if (!keptPaths.contains(oldAtt.storagePath)) {
              unawaited(
                _activeAttachmentRepository
                    .deleteAttachment(oldAtt)
                    .catchError((Object _) {}),
              );
            }
          }
        }

        _applyLocalSnapshot(
          _state.snapshot.copyWith(
            preferences: currentPrefs,
            vehicle: effectiveVehicle,
            planItems: mergedPlan,
            records: mergedRecords,
            odometerLogs: mergedLogs,
            checkItems: nextCheckItems,
          ),
          epoch: epoch,
        );

        await _rescheduleNotificationsFromParts(
          epoch: epoch,
          vehicle: effectiveVehicle,
          preferences: currentPrefs,
          planItems: mergedPlan,
          odometerLogs: mergedLogs,
        );
        if (_isDisposed || epoch != _workspaceEpoch) {
          return false;
        }

        _setStatusMessage(
          existingRecord == null
              ? 'Mantenimiento registrado correctamente.'
              : 'Mantenimiento actualizado correctamente.',
          epoch: epoch,
        );
        return true;
      },
    );
  }

  /// Deletes a maintenance record atomically, reverts affected linked
  /// `maintenancePlan` items to the latest remaining record (or uninitialized),
  /// and best-effort deletes attached binaries from Cloud Storage.
  Future<bool> deleteRecord(MaintenanceRecord record) {
    return _runMutation<bool>(
      fallbackResult: false,
      fallbackError: 'No se pudo eliminar el registro de mantenimiento.',
      action: (int epoch) async {
        final Vehicle? vehicle = _state.vehicle;
        if (vehicle == null) {
          return false;
        }
        final DateTime utcNow = _utcNowMillis();
        final MaintenanceRecord targetRecord = _state.records.firstWhere(
          (MaintenanceRecord r) => r.id == record.id,
          orElse: () => record,
        );
        final List<MaintenanceRecord> remainingRecords =
            WorkspaceOrdering.sortRecords(
              _state.records.where(
                (MaintenanceRecord r) => r.id != targetRecord.id,
              ),
            );

        final RecordSyncResult sync = syncOnRecordDelete(
          deletedRecord: targetRecord,
          planItems: _state.planItems,
          remainingRecords: remainingRecords,
          now: utcNow,
        );

        final UserPreferences currentPrefs = _state.preferences;
        final List<OdometerLog> currentLogs = _state.odometerLogs;
        final List<MaintenancePlanItem> mergedPlan =
            WorkspaceOrdering.sortPlanItems(
              _mergePlanItems(_state.planItems, sync.updatedPlanItems),
            );

        await _activeRepository.deleteRecordAtomic(
          uid: _state.activeUid,
          vehicleId: vehicle.id,
          recordId: targetRecord.id,
          revertedPlanItems: sync.updatedPlanItems,
        );
        if (_isDisposed || epoch != _workspaceEpoch) {
          return false;
        }

        for (final AttachmentRef att in targetRecord.attachments) {
          unawaited(
            _activeAttachmentRepository
                .deleteAttachment(att)
                .catchError((Object _) {}),
          );
        }

        _applyLocalSnapshot(
          _state.snapshot.copyWith(
            preferences: currentPrefs,
            vehicle: vehicle,
            planItems: mergedPlan,
            records: remainingRecords,
            odometerLogs: currentLogs,
          ),
          epoch: epoch,
        );

        await _rescheduleNotificationsFromParts(
          epoch: epoch,
          vehicle: vehicle,
          preferences: currentPrefs,
          planItems: mergedPlan,
          odometerLogs: currentLogs,
        );
        if (_isDisposed || epoch != _workspaceEpoch) {
          return false;
        }

        _setStatusMessage(
          'Registro eliminado y plan recalculado.',
          epoch: epoch,
        );
        return true;
      },
    );
  }

  /// Creates or updates a lifecycle maintenance rule and reschedules alerts.
  Future<bool> upsertPlanItem(MaintenancePlanItem item, {bool isNew = false}) {
    return _runMutation<bool>(
      fallbackResult: false,
      fallbackError: 'No se pudo guardar la regla de mantenimiento.',
      action: (int epoch) async {
        final Vehicle? vehicle = _state.vehicle;
        if (vehicle == null) {
          return false;
        }
        final DateTime utcNow = _utcNowMillis();

        final MaintenancePlanItem normalized;
        if (isNew || item.id.trim().isEmpty) {
          final Set<String> existingIds = _state.planItems
              .map((MaintenancePlanItem p) => p.id)
              .toSet();
          final int maxOrder = _state.planItems.fold<int>(
            0,
            (int prev, MaintenancePlanItem p) =>
                p.sortOrder > prev ? p.sortOrder : prev,
          );
          final int nextOrder = math.min(
            AppConstants.maxSortOrder,
            maxOrder + 1,
          );
          normalized = item.copyWith(
            id: generateUniqueDocId('plan', existingIds),
            name: item.name.trim(),
            specNote: item.specNote.trim(),
            sortOrder: item.sortOrder == 100 ? nextOrder : item.sortOrder,
            createdAt: utcNow,
            updatedAt: utcNow,
          );
        } else {
          normalized = item.copyWith(
            name: item.name.trim(),
            specNote: item.specNote.trim(),
            updatedAt: utcNow,
          );
        }

        _throwIfInvalid(
          DomainValidators.validatePlanItem(normalized),
          context: 'upsertPlanItem',
        );

        final UserPreferences currentPrefs = _state.preferences;
        final List<MaintenanceRecord> currentRecords = _state.records;
        final List<OdometerLog> currentLogs = _state.odometerLogs;
        final List<MaintenancePlanItem> mergedPlan =
            WorkspaceOrdering.sortPlanItems(
              _mergePlanItems(_state.planItems, <MaintenancePlanItem>[
                normalized,
              ]),
            );

        await _activeRepository.upsertPlanItem(
          _state.activeUid,
          vehicle.id,
          normalized,
        );
        if (_isDisposed || epoch != _workspaceEpoch) {
          return false;
        }

        _applyLocalSnapshot(
          _state.snapshot.copyWith(
            preferences: currentPrefs,
            vehicle: vehicle,
            planItems: mergedPlan,
            records: currentRecords,
            odometerLogs: currentLogs,
          ),
          epoch: epoch,
        );

        await _rescheduleNotificationsFromParts(
          epoch: epoch,
          vehicle: vehicle,
          preferences: currentPrefs,
          planItems: mergedPlan,
          odometerLogs: currentLogs,
        );
        if (_isDisposed || epoch != _workspaceEpoch) {
          return false;
        }

        _setStatusMessage(
          isNew
              ? 'Regla de mantenimiento agregada.'
              : 'Regla de mantenimiento actualizada.',
          epoch: epoch,
        );
        return true;
      },
    );
  }

  /// Enables or disables a lifecycle maintenance rule, refreshing the latest
  /// item state after acquiring the mutation queue so concurrent `saveRecord`
  /// updates to `lastDoneKm`/`lastDoneDate` are preserved.
  Future<bool> togglePlanItemActive(MaintenancePlanItem item, bool active) {
    return _runMutation<bool>(
      fallbackResult: false,
      fallbackError: 'No se pudo guardar la regla de mantenimiento.',
      action: (int epoch) async {
        final Vehicle? vehicle = _state.vehicle;
        if (vehicle == null) {
          return false;
        }
        final DateTime utcNow = _utcNowMillis();
        final MaintenancePlanItem latest = _state.planItems.firstWhere(
          (MaintenancePlanItem p) => p.id == item.id,
          orElse: () => item,
        );
        final MaintenancePlanItem normalized = latest.copyWith(
          name: latest.name.trim(),
          specNote: latest.specNote.trim(),
          active: active,
          updatedAt: utcNow,
        );
        _throwIfInvalid(
          DomainValidators.validatePlanItem(normalized),
          context: 'togglePlanItemActive',
        );

        final UserPreferences currentPrefs = _state.preferences;
        final List<MaintenanceRecord> currentRecords = _state.records;
        final List<OdometerLog> currentLogs = _state.odometerLogs;
        final List<MaintenancePlanItem> mergedPlan =
            WorkspaceOrdering.sortPlanItems(
              _mergePlanItems(_state.planItems, <MaintenancePlanItem>[
                normalized,
              ]),
            );

        await _activeRepository.upsertPlanItem(
          _state.activeUid,
          vehicle.id,
          normalized,
        );
        if (_isDisposed || epoch != _workspaceEpoch) {
          return false;
        }

        _applyLocalSnapshot(
          _state.snapshot.copyWith(
            preferences: currentPrefs,
            vehicle: vehicle,
            planItems: mergedPlan,
            records: currentRecords,
            odometerLogs: currentLogs,
          ),
          epoch: epoch,
        );

        await _rescheduleNotificationsFromParts(
          epoch: epoch,
          vehicle: vehicle,
          preferences: currentPrefs,
          planItems: mergedPlan,
          odometerLogs: currentLogs,
        );
        if (_isDisposed || epoch != _workspaceEpoch) {
          return false;
        }

        _setStatusMessage('Regla de mantenimiento actualizada.', epoch: epoch);
        return true;
      },
    );
  }

  /// Deletes a maintenance plan rule by [itemId].
  Future<bool> deletePlanItem(String itemId) {
    return _runMutation<bool>(
      fallbackResult: false,
      fallbackError: 'No se pudo eliminar la regla de mantenimiento.',
      action: (int epoch) async {
        final Vehicle? vehicle = _state.vehicle;
        if (vehicle == null) {
          return false;
        }
        if (!DomainValidators.isValidDocId(itemId)) {
          throw GarageValidationException.single(
            const ValidationError(
              field: 'itemId',
              message: 'Identificador de regla inválido.',
              code: 'invalid_id',
            ),
            context: 'deletePlanItem',
          );
        }

        final UserPreferences currentPrefs = _state.preferences;
        final List<MaintenanceRecord> currentRecords = _state.records;
        final List<OdometerLog> currentLogs = _state.odometerLogs;
        final List<MaintenancePlanItem> remaining =
            WorkspaceOrdering.sortPlanItems(
              _state.planItems.where(
                (MaintenancePlanItem p) => p.id != itemId,
              ),
            );

        await _activeRepository.deletePlanItem(
          _state.activeUid,
          vehicle.id,
          itemId,
        );
        if (_isDisposed || epoch != _workspaceEpoch) {
          return false;
        }

        _applyLocalSnapshot(
          _state.snapshot.copyWith(
            preferences: currentPrefs,
            vehicle: vehicle,
            planItems: remaining,
            records: currentRecords,
            odometerLogs: currentLogs,
          ),
          epoch: epoch,
        );

        await _rescheduleNotificationsFromParts(
          epoch: epoch,
          vehicle: vehicle,
          preferences: currentPrefs,
          planItems: remaining,
          odometerLogs: currentLogs,
        );
        if (_isDisposed || epoch != _workspaceEpoch) {
          return false;
        }

        _setStatusMessage('Regla de mantenimiento eliminada.', epoch: epoch);
        return true;
      },
    );
  }

  /// Updates the vehicle profile (including optional private plate/VIN/serial,
  /// GLP tank specs, legal vault fields, and vault document attachments).
  Future<bool> saveVehicleProfile(Vehicle updated) {
    return _runMutation<bool>(
      fallbackResult: false,
      fallbackError: 'No se pudo actualizar el perfil del vehículo.',
      action: (int epoch) async {
        final Vehicle? existing = _state.vehicle;
        if (existing == null) {
          return false;
        }
        final DateTime utcNow = _utcNowMillis();
        final Vehicle normalized = updated.copyWith(
          id: existing.id,
          make: updated.make.trim(),
          model: updated.model.trim(),
          trim: updated.trim.trim(),
          color: updated.color.trim(),
          fuelType: updated.fuelType.trim(),
          engineCode: updated.engineCode.trim(),
          transmission: updated.transmission.trim(),
          plate: updated.plate.trim().toUpperCase(),
          vin: updated.vin.trim().toUpperCase(),
          engineSerial: updated.engineSerial.trim().toUpperCase(),
          glpSystemBrand: updated.glpSystemBrand.trim(),
          glpTankBrand: updated.glpTankBrand.trim(),
          glpTankSerial: updated.glpTankSerial.trim().toUpperCase(),
          glpTankCapacityLiters: updated.glpTankCapacityLiters,
          glpTankManufactureDate: updated.glpTankManufactureDate == null
              ? null
              : normalizeCalendarDate(updated.glpTankManufactureDate!, utc: true),
          soatProvider: updated.soatProvider.trim(),
          soatPolicyNumber: updated.soatPolicyNumber.trim(),
          insuranceProvider: updated.insuranceProvider.trim(),
          insurancePolicyNumber: updated.insurancePolicyNumber.trim(),
          roadsidePhone: updated.roadsidePhone.trim(),
          vaultAttachments: List<AttachmentRef>.unmodifiable(
            updated.vaultAttachments,
          ),
          currentOdometerKm: existing.currentOdometerKm,
          lastOdometerDate: existing.lastOdometerDate,
          avgKmPerDay: existing.avgKmPerDay,
          baselineCompleted: existing.baselineCompleted,
          createdAt: existing.createdAt,
          updatedAt: utcNow,
        );
        _throwIfInvalid(
          DomainValidators.validateVehicle(normalized),
          context: 'saveVehicleProfile',
        );

        final UserPreferences currentPrefs = _state.preferences;
        final List<MaintenancePlanItem> currentPlan = _state.planItems;
        final List<MaintenanceRecord> currentRecords = _state.records;
        final List<OdometerLog> currentLogs = _state.odometerLogs;

        await _activeRepository.saveVehicle(_state.activeUid, normalized);
        if (_isDisposed || epoch != _workspaceEpoch) {
          return false;
        }

        if (existing.vaultAttachments.isNotEmpty) {
          final Set<String> keptPaths = normalized.vaultAttachments
              .map((AttachmentRef a) => a.storagePath)
              .toSet();
          for (final AttachmentRef oldAtt in existing.vaultAttachments) {
            if (!keptPaths.contains(oldAtt.storagePath)) {
              unawaited(
                _activeAttachmentRepository
                    .deleteAttachment(oldAtt)
                    .catchError((Object _) {}),
              );
            }
          }
        }

        _applyLocalSnapshot(
          _state.snapshot.copyWith(
            preferences: currentPrefs,
            vehicle: normalized,
            planItems: currentPlan,
            records: currentRecords,
            odometerLogs: currentLogs,
          ),
          epoch: epoch,
        );

        await _rescheduleNotificationsFromParts(
          epoch: epoch,
          vehicle: normalized,
          preferences: currentPrefs,
          planItems: currentPlan,
          odometerLogs: currentLogs,
        );
        if (_isDisposed || epoch != _workspaceEpoch) {
          return false;
        }

        _setStatusMessage('Perfil del vehículo actualizado.', epoch: epoch);
        return true;
      },
    );
  }

  /// Updates user preferences, alert thresholds, theme mode, and local
  /// notification configuration.
  Future<bool> savePreferences(UserPreferences updated) {
    return _runMutation<bool>(
      fallbackResult: false,
      fallbackError: 'No se pudieron guardar las preferencias.',
      action: (int epoch) async {
        final DateTime utcNow = _utcNowMillis();
        final String uid = _state.activeUid;
        final bool wasNotificationsEnabled =
            _state.preferences.notificationsEnabled;

        final DateTime preservedCreatedAt = _state.preferences.createdAt
            .toUtc();
        final DateTime effectiveUpdatedAt = utcNow.isBefore(preservedCreatedAt)
            ? preservedCreatedAt
            : utcNow;
        final UserPreferences normalized = updated.copyWith(
          uid: uid,
          createdAt: preservedCreatedAt,
          updatedAt: effectiveUpdatedAt,
        );
        _throwIfInvalid(
          DomainValidators.validateUserPreferences(normalized, expectedUid: uid),
          context: 'savePreferences',
        );

        final Vehicle? vehicle = _state.vehicle;
        final List<MaintenancePlanItem> currentPlan = _state.planItems;
        final List<MaintenanceRecord> currentRecords = _state.records;
        final List<OdometerLog> currentLogs = _state.odometerLogs;

        await _activeRepository.savePreferences(uid, normalized);
        if (_isDisposed || epoch != _workspaceEpoch) {
          return false;
        }
        _hasPersistedPreferencesInEpoch = true;

        _applyLocalSnapshot(
          _state.snapshot.copyWith(
            preferences: normalized,
            vehicle: vehicle,
            planItems: currentPlan,
            records: currentRecords,
            odometerLogs: currentLogs,
          ),
          epoch: epoch,
        );

        if (!wasNotificationsEnabled &&
            normalized.notificationsEnabled &&
            _notificationScheduler.isSupportedOnPlatform) {
          try {
            await _notificationScheduler.requestPermission();
          } catch (_) {
            // Permission denial does not block saving preferences.
          }
          if (_isDisposed || epoch != _workspaceEpoch) {
            return false;
          }
        }

        if (!normalized.notificationsEnabled) {
          try {
            await _notificationScheduler.cancelAll();
          } catch (_) {}
        } else if (vehicle != null) {
          await _rescheduleNotificationsFromParts(
            epoch: epoch,
            vehicle: vehicle,
            preferences: normalized,
            planItems: currentPlan,
            odometerLogs: currentLogs,
          );
        }
        if (_isDisposed || epoch != _workspaceEpoch) {
          return false;
        }

        _setStatusMessage('Preferencias guardadas.', epoch: epoch);
        return true;
      },
    );
  }

  /// Changes the local year filter on the Costs & Backup screen without making
  /// any repository call.
  void setCostYearFilter(int? year) {
    if (_isDisposed) {
      return;
    }
    final int? effectiveYear =
        (year != null && _state.availableRecordYears.contains(year))
        ? year
        : null;
    if (effectiveYear == _state.selectedCostYear) {
      return;
    }
    final CostAnalyticsSummary recomputed = computeCostAnalytics(
      records: _state.records,
      odometerLogs: _state.odometerLogs,
      yearFilter: effectiveYear,
    );
    final double tankCapacity =
        _state.vehicle?.glpTankCapacityLiters ??
        AppConstants.defaultGlpTankCapacityLiters;
    final FuelAnalyticsSummary recomputedFuel = computeFuelAnalytics(
      fuelLogs: _state.fuelLogs,
      odometerLogs: _state.odometerLogs,
      tankCapacityLiters: tankCapacity,
      yearFilter: effectiveYear,
    );
    final TcoAnalyticsSummary recomputedTco = computeTcoAnalytics(
      records: _state.records,
      fuelLogs: _state.fuelLogs,
      odometerLogs: _state.odometerLogs,
      yearFilter: effectiveYear,
    );
    _state = _state.copyWith(
      selectedCostYear: effectiveYear,
      clearSelectedCostYear: effectiveYear == null,
      analytics: recomputed,
      fuelAnalytics: recomputedFuel,
      tcoAnalytics: recomputedTco,
    );
    _safeNotify();
  }

  /// Edits an existing [OdometerLog] date/km (keeping `source` immutable),
  /// recalculates the vehicle odometer and `avgKmPerDay`, and reschedules alerts.
  Future<bool> editOdometerLog({
    required OdometerLog existingLog,
    required DateTime date,
    required int odometerKm,
  }) {
    return _runMutation<bool>(
      fallbackResult: false,
      fallbackError: 'No se pudo actualizar la lectura de odómetro.',
      action: (int epoch) async {
        final Vehicle? vehicle = _state.vehicle;
        if (vehicle == null) return false;
        final DateTime utcNow = _utcNowMillis();
        final OdometerLog updatedLog = existingLog.copyWith(
          date: normalizeCalendarDate(date, utc: true),
          odometerKm: odometerKm,
        );
        _throwIfInvalid(
          DomainValidators.validateOdometerLog(updatedLog, now: _clock()),
          context: 'editOdometerLog.log',
        );

        final List<OdometerLog> nextLogs = WorkspaceOrdering.sortOdometerLogs(
          <OdometerLog>[
            ..._state.odometerLogs.where((OdometerLog l) => l.id != existingLog.id),
            updatedLog,
          ],
        );
        final Vehicle updatedVehicle = recalculateVehicleFromOdometerLogs(
          vehicle: vehicle,
          remainingLogs: nextLogs,
          defaultKmPerDay: _state.preferences.defaultKmPerDay,
          now: utcNow,
        );
        _throwIfInvalid(
          DomainValidators.validateVehicle(updatedVehicle),
          context: 'editOdometerLog.vehicle',
        );

        await _activeRepository.updateOdometerLog(
          uid: _state.activeUid,
          updatedVehicle: updatedVehicle,
          updatedLog: updatedLog,
        );
        if (_isDisposed || epoch != _workspaceEpoch) return false;

        _applyLocalSnapshot(
          _state.snapshot.copyWith(
            vehicle: updatedVehicle,
            odometerLogs: nextLogs,
          ),
          epoch: epoch,
        );
        await _rescheduleNotificationsFromParts(
          epoch: epoch,
          vehicle: updatedVehicle,
          preferences: _state.preferences,
          planItems: _state.planItems,
          odometerLogs: nextLogs,
        );
        if (_isDisposed || epoch != _workspaceEpoch) return false;

        _setStatusMessage('Lectura de odómetro actualizada.', epoch: epoch);
        return true;
      },
    );
  }

  /// Deletes an [OdometerLog], recalculates the vehicle odometer from remaining
  /// logs, and reschedules local notifications.
  Future<bool> deleteOdometerLog(OdometerLog log) {
    return _runMutation<bool>(
      fallbackResult: false,
      fallbackError: 'No se pudo eliminar la lectura de odómetro.',
      action: (int epoch) async {
        final Vehicle? vehicle = _state.vehicle;
        if (vehicle == null) return false;
        final DateTime utcNow = _utcNowMillis();
        final List<OdometerLog> remainingLogs = WorkspaceOrdering.sortOdometerLogs(
          _state.odometerLogs.where((OdometerLog l) => l.id != log.id),
        );
        final Vehicle updatedVehicle = recalculateVehicleFromOdometerLogs(
          vehicle: vehicle,
          remainingLogs: remainingLogs,
          defaultKmPerDay: _state.preferences.defaultKmPerDay,
          now: utcNow,
        );
        _throwIfInvalid(
          DomainValidators.validateVehicle(updatedVehicle),
          context: 'deleteOdometerLog.vehicle',
        );

        await _activeRepository.deleteOdometerLog(
          uid: _state.activeUid,
          updatedVehicle: updatedVehicle,
          logId: log.id,
        );
        if (_isDisposed || epoch != _workspaceEpoch) return false;

        _applyLocalSnapshot(
          _state.snapshot.copyWith(
            vehicle: updatedVehicle,
            odometerLogs: remainingLogs,
          ),
          epoch: epoch,
        );
        await _rescheduleNotificationsFromParts(
          epoch: epoch,
          vehicle: updatedVehicle,
          preferences: _state.preferences,
          planItems: _state.planItems,
          odometerLogs: remainingLogs,
        );
        if (_isDisposed || epoch != _workspaceEpoch) return false;

        _setStatusMessage('Lectura de odómetro eliminada.', epoch: epoch);
        return true;
      },
    );
  }

  /// Adds any newly introduced template plan items (e.g. Phase 2 GLP rules)
  /// without modifying existing user plan items.
  Future<bool> addMissingTemplatePlanItems() {
    return _runMutation<bool>(
      fallbackResult: false,
      fallbackError: 'No se pudieron agregar las nuevas reglas al plan.',
      action: (int epoch) async {
        final Vehicle? vehicle = _state.vehicle;
        if (vehicle == null) return false;
        final DateTime utcNow = _utcNowMillis();
        final List<MaintenancePlanItem> missing =
            KiaRio2012GlpTemplate.missingTemplatePlanItems(
              _state.planItems,
              now: utcNow,
            );
        if (missing.isEmpty) return true;

        final List<MaintenancePlanItem> normalized = missing
            .map(
              (MaintenancePlanItem item) =>
                  item.copyWith(createdAt: utcNow, updatedAt: utcNow),
            )
            .toList(growable: false);
        await _activeRepository.upsertPlanItemsBatch(
          _state.activeUid,
          vehicle.id,
          normalized,
        );
        if (_isDisposed || epoch != _workspaceEpoch) return false;

        final List<MaintenancePlanItem> mergedPlan =
            WorkspaceOrdering.sortPlanItems(
              _mergePlanItems(_state.planItems, normalized),
            );
        _applyLocalSnapshot(
          _state.snapshot.copyWith(planItems: mergedPlan),
          epoch: epoch,
        );
        await _rescheduleNotificationsFromParts(
          epoch: epoch,
          vehicle: vehicle,
          preferences: _state.preferences,
          planItems: mergedPlan,
          odometerLogs: _state.odometerLogs,
        );
        if (_isDisposed || epoch != _workspaceEpoch) return false;

        _setStatusMessage(
          'Se agregaron ${normalized.length} reglas GLP recomendadas.',
          epoch: epoch,
        );
        return true;
      },
    );
  }

  /// Creates or updates a GLP/Gasolina fill-up log, advancing vehicle odometer
  /// forward and logging an `OdometerLogSource.fuel` reading when higher.
  Future<bool> saveFuelLog({
    required FuelLog draft,
    FuelLog? existingLog,
  }) {
    return _runMutation<bool>(
      fallbackResult: false,
      fallbackError: 'No se pudo guardar la tanqueada.',
      action: (int epoch) async {
        final Vehicle? vehicle = _state.vehicle;
        if (vehicle == null) return false;
        final DateTime current = _clock();
        final DateTime utcNow = _utcNowMillis();
        final Set<String> existingIds = _state.fuelLogs
            .map((FuelLog f) => f.id)
            .toSet();
        final String logId =
            existingLog?.id ?? generateUniqueDocId('fuel', existingIds);

        final FuelLog log = FuelLog.create(
          id: logId,
          date: normalizeCalendarDate(draft.date, utc: true),
          odometerKm: draft.odometerKm,
          fuelKind: draft.fuelKind,
          octane: draft.octane.trim(),
          volumeGallons: draft.volumeGallons,
          inputUnit: draft.inputUnit,
          totalCost: draft.totalCost,
          fullTank: draft.fullTank,
          station: draft.station.trim(),
          notes: draft.notes.trim(),
          createdAt: existingLog?.createdAt ?? utcNow,
          updatedAt: utcNow,
        );
        _throwIfInvalid(
          DomainValidators.validateFuelLog(log, now: current),
          context: 'saveFuelLog',
        );

        Vehicle? updatedVehicle;
        OdometerLog? newOdoLog;
        List<OdometerLog> nextOdoLogs = _state.odometerLogs;
        if (log.odometerKm > vehicle.currentOdometerKm) {
          final Set<String> existingLogIds = _state.odometerLogs
              .map((OdometerLog l) => l.id)
              .toSet();
          newOdoLog = OdometerLog(
            id: generateUniqueDocId('odo_fuel', existingLogIds),
            date: log.date,
            odometerKm: log.odometerKm,
            source: OdometerLogSource.fuel,
            createdAt: utcNow,
          );
          nextOdoLogs = WorkspaceOrdering.sortOdometerLogs(<OdometerLog>[
            ..._state.odometerLogs,
            newOdoLog,
          ]);
          final OdometerRateResult rate = estimateAvgKmPerDay(
            nextOdoLogs,
            defaultKmPerDay: _state.preferences.defaultKmPerDay,
          );
          final DateTime nextDate =
              compareCalendarDates(log.date, vehicle.lastOdometerDate) >= 0
              ? log.date
              : vehicle.lastOdometerDate;
          updatedVehicle = vehicle.copyWith(
            currentOdometerKm: log.odometerKm,
            lastOdometerDate: nextDate,
            avgKmPerDay: rate.kmPerDay,
            updatedAt: utcNow,
          );
        }

        await _activeRepository.saveFuelLogAtomic(
          uid: _state.activeUid,
          vehicleId: vehicle.id,
          log: log,
          updatedVehicle: updatedVehicle,
          newOdometerLog: newOdoLog,
        );
        if (_isDisposed || epoch != _workspaceEpoch) return false;

        final List<FuelLog> nextFuelLogs = WorkspaceOrdering.sortFuelLogs(
          <FuelLog>[
            ..._state.fuelLogs.where((FuelLog f) => f.id != log.id),
            log,
          ],
        );
        final Vehicle effectiveVehicle = updatedVehicle ?? vehicle;
        _applyLocalSnapshot(
          _state.snapshot.copyWith(
            vehicle: effectiveVehicle,
            odometerLogs: nextOdoLogs,
            fuelLogs: nextFuelLogs,
          ),
          epoch: epoch,
        );
        if (updatedVehicle != null) {
          await _rescheduleNotificationsFromParts(
            epoch: epoch,
            vehicle: effectiveVehicle,
            preferences: _state.preferences,
            planItems: _state.planItems,
            odometerLogs: nextOdoLogs,
          );
        }
        if (_isDisposed || epoch != _workspaceEpoch) return false;

        _setStatusMessage(
          existingLog == null
              ? 'Tanqueada registrada correctamente.'
              : 'Tanqueada actualizada correctamente.',
          epoch: epoch,
        );
        return true;
      },
    );
  }

  /// Deletes a [FuelLog] entry.
  Future<bool> deleteFuelLog(FuelLog log) {
    return _runMutation<bool>(
      fallbackResult: false,
      fallbackError: 'No se pudo eliminar la tanqueada.',
      action: (int epoch) async {
        final Vehicle? vehicle = _state.vehicle;
        if (vehicle == null) return false;
        await _activeRepository.deleteFuelLog(
          uid: _state.activeUid,
          vehicleId: vehicle.id,
          fuelLogId: log.id,
        );
        if (_isDisposed || epoch != _workspaceEpoch) return false;
        final List<FuelLog> nextFuelLogs = WorkspaceOrdering.sortFuelLogs(
          _state.fuelLogs.where((FuelLog f) => f.id != log.id),
        );
        _applyLocalSnapshot(
          _state.snapshot.copyWith(fuelLogs: nextFuelLogs),
          epoch: epoch,
        );
        _setStatusMessage('Tanqueada eliminada.', epoch: epoch);
        return true;
      },
    );
  }

  /// Saves a custom spare part or price/brand override for a built-in part.
  Future<bool> saveCustomPart(SparePartItem item, {bool isNew = false}) {
    return _runMutation<bool>(
      fallbackResult: false,
      fallbackError: 'No se pudo guardar el repuesto.',
      action: (int epoch) async {
        final Vehicle? vehicle = _state.vehicle;
        if (vehicle == null) return false;
        final DateTime utcNow = _utcNowMillis();
        final Set<String> existingIds = _state.customParts
            .map((SparePartItem p) => p.id)
            .toSet();
        final String id = (isNew || item.id.trim().isEmpty)
            ? generateUniqueDocId('part', existingIds)
            : item.id.trim();
        final SparePartItem? existing = _state.customParts
            .cast<SparePartItem?>()
            .firstWhere(
              (SparePartItem? p) => p?.id == id,
              orElse: () => null,
            );
        final SparePartItem normalized = item.copyWith(
          id: id,
          name: item.name.trim(),
          oemCode: item.oemCode.trim(),
          aftermarketEquivalents: item.aftermarketEquivalents.trim(),
          specDetail: item.specDetail.trim(),
          unitLabel: item.unitLabel.trim().isEmpty ? 'ud' : item.unitLabel.trim(),
          preferredBrand: item.preferredBrand.trim(),
          buyingTip: item.buyingTip.trim(),
          createdAt: existing?.createdAt ?? utcNow,
          updatedAt: utcNow,
        );
        _throwIfInvalid(
          DomainValidators.validateSparePartItem(normalized),
          context: 'saveCustomPart',
        );

        await _activeRepository.upsertPartCatalogItem(
          _state.activeUid,
          vehicle.id,
          normalized,
        );
        if (_isDisposed || epoch != _workspaceEpoch) return false;
        final List<SparePartItem> nextParts = WorkspaceOrdering.sortParts(
          <SparePartItem>[
            ..._state.customParts.where((SparePartItem p) => p.id != normalized.id),
            normalized,
          ],
        );
        _applyLocalSnapshot(
          _state.snapshot.copyWith(customParts: nextParts),
          epoch: epoch,
        );
        _setStatusMessage('Catálogo de repuestos actualizado.', epoch: epoch);
        return true;
      },
    );
  }

  /// Deletes a custom part or reverts a built-in part override.
  Future<bool> deleteCustomPart(String partId) {
    return _runMutation<bool>(
      fallbackResult: false,
      fallbackError: 'No se pudo eliminar el repuesto.',
      action: (int epoch) async {
        final Vehicle? vehicle = _state.vehicle;
        if (vehicle == null) return false;
        await _activeRepository.deletePartCatalogItem(
          _state.activeUid,
          vehicle.id,
          partId,
        );
        if (_isDisposed || epoch != _workspaceEpoch) return false;
        final List<SparePartItem> nextParts = WorkspaceOrdering.sortParts(
          _state.customParts.where((SparePartItem p) => p.id != partId),
        );
        _applyLocalSnapshot(
          _state.snapshot.copyWith(customParts: nextParts),
          epoch: epoch,
        );
        _setStatusMessage('Repuesto eliminado.', epoch: epoch);
        return true;
      },
    );
  }

  /// Creates or updates a [CheckItem] ("Por revisar").
  Future<bool> saveCheckItem(CheckItem item, {bool isNew = false}) {
    return _runMutation<bool>(
      fallbackResult: false,
      fallbackError: 'No se pudo guardar el punto por revisar.',
      action: (int epoch) async {
        final Vehicle? vehicle = _state.vehicle;
        if (vehicle == null) return false;
        final DateTime utcNow = _utcNowMillis();
        final Set<String> existingIds = _state.checkItems
            .map((CheckItem c) => c.id)
            .toSet();
        final String id = (isNew || item.id.trim().isEmpty)
            ? generateUniqueDocId('chk', existingIds)
            : item.id.trim();
        final CheckItem? existing = _state.checkItems
            .cast<CheckItem?>()
            .firstWhere((CheckItem? c) => c?.id == id, orElse: () => null);
        final CheckItem normalized = item.copyWith(
          id: id,
          title: item.title.trim(),
          reportedDate: normalizeCalendarDate(item.reportedDate, utc: true),
          notes: item.notes.trim(),
          createdAt: existing?.createdAt ?? utcNow,
          updatedAt: utcNow,
        );
        _throwIfInvalid(
          DomainValidators.validateCheckItem(normalized),
          context: 'saveCheckItem',
        );

        await _activeRepository.upsertCheckItem(
          _state.activeUid,
          vehicle.id,
          normalized,
        );
        if (_isDisposed || epoch != _workspaceEpoch) return false;
        final List<CheckItem> next = WorkspaceOrdering.sortCheckItems(<CheckItem>[
          ..._state.checkItems.where((CheckItem c) => c.id != normalized.id),
          normalized,
        ]);
        _applyLocalSnapshot(
          _state.snapshot.copyWith(checkItems: next),
          epoch: epoch,
        );
        _setStatusMessage(
          isNew ? 'Punto agregado a Por revisar.' : 'Punto actualizado.',
          epoch: epoch,
        );
        return true;
      },
    );
  }

  /// Toggles a [CheckItem] between open and resolved.
  Future<bool> toggleCheckItemResolved(CheckItem item, bool resolved) {
    final DateTime utcNow = _utcNowMillis();
    final CheckItem updated = resolved
        ? item.copyWith(
            status: CheckItemStatus.resolved,
            resolvedAt: utcNow,
            updatedAt: utcNow,
          )
        : item.copyWith(
            status: CheckItemStatus.open,
            clearResolvedRecordId: true,
            clearResolvedAt: true,
            updatedAt: utcNow,
          );
    return saveCheckItem(updated);
  }

  /// Deletes a [CheckItem] by [checkId].
  Future<bool> deleteCheckItem(String checkId) {
    return _runMutation<bool>(
      fallbackResult: false,
      fallbackError: 'No se pudo eliminar el punto por revisar.',
      action: (int epoch) async {
        final Vehicle? vehicle = _state.vehicle;
        if (vehicle == null) return false;
        await _activeRepository.deleteCheckItem(
          _state.activeUid,
          vehicle.id,
          checkId,
        );
        if (_isDisposed || epoch != _workspaceEpoch) return false;
        final List<CheckItem> next = WorkspaceOrdering.sortCheckItems(
          _state.checkItems.where((CheckItem c) => c.id != checkId),
        );
        _applyLocalSnapshot(
          _state.snapshot.copyWith(checkItems: next),
          epoch: epoch,
        );
        _setStatusMessage('Punto eliminado.', epoch: epoch);
        return true;
      },
    );
  }

  /// Creates or updates a [Workshop] directory entry.
  Future<bool> saveWorkshop(Workshop workshop, {bool isNew = false}) {
    return _runMutation<bool>(
      fallbackResult: false,
      fallbackError: 'No se pudo guardar el taller.',
      action: (int epoch) async {
        final Vehicle? vehicle = _state.vehicle;
        if (vehicle == null) return false;
        final DateTime utcNow = _utcNowMillis();
        final Set<String> existingIds = _state.workshops
            .map((Workshop w) => w.id)
            .toSet();
        final String id = (isNew || workshop.id.trim().isEmpty)
            ? generateUniqueDocId('shop', existingIds)
            : workshop.id.trim();
        final Workshop? existing = _state.workshops
            .cast<Workshop?>()
            .firstWhere((Workshop? w) => w?.id == id, orElse: () => null);
        final List<String> cleanSpecs = workshop.specialties
            .map((String s) => s.trim())
            .where((String s) => s.isNotEmpty)
            .toSet()
            .take(AppConstants.maxWorkshopSpecialties)
            .toList(growable: false);
        final Workshop normalized = workshop.copyWith(
          id: id,
          name: workshop.name.trim(),
          district: workshop.district.trim(),
          address: workshop.address.trim(),
          phone: workshop.phone.trim(),
          whatsapp: workshop.whatsapp.trim(),
          specialties: cleanSpecs,
          notes: workshop.notes.trim(),
          createdAt: existing?.createdAt ?? utcNow,
          updatedAt: utcNow,
        );
        _throwIfInvalid(
          DomainValidators.validateWorkshop(normalized),
          context: 'saveWorkshop',
        );

        await _activeRepository.upsertWorkshop(
          _state.activeUid,
          vehicle.id,
          normalized,
        );
        if (_isDisposed || epoch != _workspaceEpoch) return false;
        final List<Workshop> next = WorkspaceOrdering.sortWorkshops(<Workshop>[
          ..._state.workshops.where((Workshop w) => w.id != normalized.id),
          normalized,
        ]);
        _applyLocalSnapshot(
          _state.snapshot.copyWith(workshops: next),
          epoch: epoch,
        );
        _setStatusMessage(
          isNew ? 'Taller guardado en tu directorio.' : 'Taller actualizado.',
          epoch: epoch,
        );
        return true;
      },
    );
  }

  /// Deletes a [Workshop] by [workshopId].
  Future<bool> deleteWorkshop(String workshopId) {
    return _runMutation<bool>(
      fallbackResult: false,
      fallbackError: 'No se pudo eliminar el taller.',
      action: (int epoch) async {
        final Vehicle? vehicle = _state.vehicle;
        if (vehicle == null) return false;
        await _activeRepository.deleteWorkshop(
          _state.activeUid,
          vehicle.id,
          workshopId,
        );
        if (_isDisposed || epoch != _workspaceEpoch) return false;
        final List<Workshop> next = WorkspaceOrdering.sortWorkshops(
          _state.workshops.where((Workshop w) => w.id != workshopId),
        );
        _applyLocalSnapshot(
          _state.snapshot.copyWith(workshops: next),
          epoch: epoch,
        );
        _setStatusMessage('Taller eliminado.', epoch: epoch);
        return true;
      },
    );
  }

  /// Uploads an image or PDF attachment to Cloud Storage (or memory in Preview
  /// Mode), optionally compressing images client-side. Returns `null` on error.
  Future<AttachmentRef?> uploadAttachment({
    required Uint8List rawBytes,
    required String filename,
    String? mimeType,
    String label = '',
    bool compressImage = true,
    void Function(double progress)? onProgress,
  }) async {
    final Vehicle? vehicle = _state.vehicle;
    if (vehicle == null) return null;
    if (rawBytes.isEmpty) {
      _captureError(
        GarageValidationException.single(
          const ValidationError(
            field: 'attachment',
            message: 'El archivo seleccionado está vacío.',
            code: 'empty_file',
          ),
          context: 'uploadAttachment',
        ),
        fallbackMessage: 'No se pudo subir el adjunto.',
      );
      return null;
    }
    final String resolvedMime = AttachmentProcessor.inferMimeType(
      filename,
      fallback: mimeType,
    );
    final ({Uint8List bytes, String filename, String mimeType}) processed =
        AttachmentProcessor.processForUpload(
          bytes: rawBytes,
          filename: filename,
          mimeType: resolvedMime,
          compressImage: compressImage,
        );
    if (processed.bytes.length > AppConstants.maxAttachmentBytes) {
      _captureError(
        GarageValidationException.single(
          const ValidationError(
            field: 'attachment',
            message: 'El archivo supera el límite máximo de 10 MB.',
            code: 'file_too_large',
          ),
          context: 'uploadAttachment',
        ),
        fallbackMessage: 'El archivo supera el límite de 10 MB.',
      );
      return null;
    }
    return _runSync<AttachmentRef?>(
      fallbackResult: null,
      fallbackError:
          'No se pudo subir el archivo. Verifica tu conexión a internet e inténtalo de nuevo.',
      action: (int _) async {
        final String attachmentId = generateUniqueDocId(
          'att',
          const <String>{},
        );
        final AttachmentRef uploaded = await _activeAttachmentRepository
            .uploadAttachment(
              uid: _state.activeUid,
              vehicleId: vehicle.id,
              attachmentId: attachmentId,
              payload: AttachmentUploadPayload(
                bytes: processed.bytes,
                filename: processed.filename,
                mimeType: processed.mimeType,
                label: label.trim(),
              ),
              onProgress: onProgress,
            );
        return uploaded;
      },
    );
  }

  /// Downloads raw bytes for an [AttachmentRef] (for preview zoom viewer).
  Future<Uint8List> downloadAttachmentBytes(AttachmentRef ref) {
    return _activeAttachmentRepository.downloadBytes(ref);
  }

  /// Downloads and shares (Android) or downloads (Web) an attachment file.
  Future<bool> shareOrDownloadAttachment(AttachmentRef ref) {
    return _runSync<bool>(
      fallbackResult: false,
      fallbackError:
          'No se pudo descargar el archivo. Verifica tu conexión e inténtalo nuevamente.',
      action: (int epoch) async {
        final Uint8List bytes = await _activeAttachmentRepository.downloadBytes(
          ref,
        );
        await _fileExportPlatform.shareOrDownloadBytes(
          filename: ref.name,
          bytes: bytes,
          mimeType: ref.mimeType,
        );
        if (_isDisposed || epoch != _workspaceEpoch) return false;
        _setStatusMessage('Archivo "${ref.name}" listo.', epoch: epoch);
        return true;
      },
    );
  }

  /// Best-effort deletion of a stored attachment binary.
  Future<void> deleteAttachment(AttachmentRef ref) async {
    try {
      await _activeAttachmentRepository.deleteAttachment(ref);
    } catch (_) {
      // Best-effort cleanup; never blocks metadata update.
    }
  }

  /// Generates and delivers a single-item RFC 5545 `.ics` calendar event.
  Future<bool> exportSingleEventIcs(EvaluatedPlanItem evaluatedItem) {
    return _runSync<bool>(
      fallbackResult: false,
      fallbackError: 'No se pudo generar el evento de calendario (.ics).',
      action: (int epoch) async {
        final Vehicle? vehicle = _state.vehicle;
        if (vehicle == null) {
          return false;
        }
        final String ics = _exportService.generateSingleEventIcs(
          vehicle: vehicle,
          evaluatedItem: evaluatedItem,
          now: _clock(),
        );
        await _fileExportPlatform.shareOrDownloadText(
          filename: 'garage_${evaluatedItem.item.id}.ics',
          content: ics,
          mimeType: 'text/calendar; charset=utf-8',
        );
        if (_isDisposed || epoch != _workspaceEpoch) {
          return false;
        }
        _setStatusMessage(
          'Recordatorio .ics generado para tu calendario.',
          epoch: epoch,
        );
        return true;
      },
    );
  }

  /// Generates and delivers a multi-event RFC 5545 `.ics` schedule for all
  /// active items with a known due/projected date.
  Future<bool> exportScheduleIcs({bool includeOkItems = true}) {
    return _runSync<bool>(
      fallbackResult: false,
      fallbackError: 'No se pudo exportar la agenda de mantenimientos (.ics).',
      action: (int epoch) async {
        final Vehicle? vehicle = _state.vehicle;
        if (vehicle == null) {
          return false;
        }
        final String ics = _exportService.generateScheduleIcs(
          vehicle: vehicle,
          evaluatedItems: _state.evaluatedPlan,
          now: _clock(),
          includeOkItems: includeOkItems,
        );
        await _fileExportPlatform.shareOrDownloadText(
          filename: 'garage_agenda_mantenimientos.ics',
          content: ics,
          mimeType: 'text/calendar; charset=utf-8',
        );
        if (_isDisposed || epoch != _workspaceEpoch) {
          return false;
        }
        _setStatusMessage(
          'Agenda .ics lista para Google Calendar.',
          epoch: epoch,
        );
        return true;
      },
    );
  }

  /// Builds a direct Google Calendar template URL for [evaluatedItem].
  String? googleCalendarUrlFor(EvaluatedPlanItem evaluatedItem) {
    final Vehicle? vehicle = _state.vehicle;
    if (vehicle == null) {
      return null;
    }
    return _exportService.generateGoogleCalendarWebUrl(
      vehicle: vehicle,
      evaluatedItem: evaluatedItem,
      now: _clock(),
    );
  }

  /// Generates and delivers an RFC 4180 UTF-8 BOM CSV of maintenance history.
  Future<bool> exportCsv() {
    return _runSync<bool>(
      fallbackResult: false,
      fallbackError: 'No se pudo exportar el historial en formato CSV.',
      action: (int epoch) async {
        final String csv = _exportService.generateCsv(
          records: _state.records,
          planItems: _state.planItems,
        );
        await _fileExportPlatform.shareOrDownloadText(
          filename: 'garage_historial_mantenimientos.csv',
          content: csv,
          mimeType: 'text/csv; charset=utf-8',
        );
        if (_isDisposed || epoch != _workspaceEpoch) {
          return false;
        }
        _setStatusMessage(
          'Historial CSV exportado correctamente.',
          epoch: epoch,
        );
        return true;
      },
    );
  }

  /// Generates and delivers an RFC 4180 UTF-8 BOM CSV of GLP/Gasolina fills.
  Future<bool> exportFuelCsv() {
    return _runSync<bool>(
      fallbackResult: false,
      fallbackError: 'No se pudo exportar el historial de tanqueadas CSV.',
      action: (int epoch) async {
        final String csv = _exportService.generateFuelCsv(
          fuelLogs: _state.fuelLogs,
        );
        await _fileExportPlatform.shareOrDownloadText(
          filename: 'garage_tanqueadas.csv',
          content: csv,
          mimeType: 'text/csv; charset=utf-8',
        );
        if (_isDisposed || epoch != _workspaceEpoch) {
          return false;
        }
        _setStatusMessage(
          'Tanqueadas CSV exportadas correctamente.',
          epoch: epoch,
        );
        return true;
      },
    );
  }

  /// Generates and delivers a versioned full JSON v2 workspace backup
  /// (lightweight metadata & Storage paths only — zero base64 blobs).
  Future<bool> exportBackupJson() {
    return _runSync<bool>(
      fallbackResult: false,
      fallbackError: 'No se pudo generar el respaldo JSON.',
      action: (int epoch) async {
        final Vehicle? vehicle = _state.vehicle;
        if (vehicle == null) {
          return false;
        }
        final BackupBundle bundle = BackupBundle.create(
          exportedAt: _clock().toUtc(),
          preferences: _state.preferences,
          vehicle: vehicle,
          maintenancePlan: _state.planItems,
          maintenanceRecords: _state.records,
          odometerLogs: _state.odometerLogs,
          fuelLogs: _state.fuelLogs,
          partCatalog: _state.customParts,
          checkItems: _state.checkItems,
          workshops: _state.workshops,
        );
        final String jsonText = _exportService.generateBackupJson(
          bundle: bundle,
        );
        await _fileExportPlatform.shareOrDownloadText(
          filename: 'garage_respaldo_v2.json',
          content: jsonText,
          mimeType: 'application/json; charset=utf-8',
        );
        if (_isDisposed || epoch != _workspaceEpoch) {
          return false;
        }
        _setStatusMessage(
          'Respaldo JSON v2 exportado correctamente.',
          epoch: epoch,
        );
        return true;
      },
    );
  }

  /// Generates and delivers an offline printable PDF lifecycle dossier,
  /// optionally fetching and embedding receipt image attachments.
  Future<bool> exportPdfReport({bool includeReceiptPhotos = false}) {
    return _runSync<bool>(
      fallbackResult: false,
      fallbackError: 'No se pudo generar el reporte PDF.',
      action: (int epoch) async {
        final Vehicle? vehicle = _state.vehicle;
        if (vehicle == null) {
          return false;
        }
        final CostAnalyticsSummary allTimeAnalytics = computeCostAnalytics(
          records: _state.records,
          odometerLogs: _state.odometerLogs,
        );
        final FuelAnalyticsSummary allTimeFuel = computeFuelAnalytics(
          fuelLogs: _state.fuelLogs,
          odometerLogs: _state.odometerLogs,
          tankCapacityLiters: vehicle.glpTankCapacityLiters,
        );
        final TcoAnalyticsSummary allTimeTco = computeTcoAnalytics(
          records: _state.records,
          fuelLogs: _state.fuelLogs,
          odometerLogs: _state.odometerLogs,
        );

        final Map<String, Uint8List> attachmentImages = <String, Uint8List>{};
        if (includeReceiptPhotos) {
          for (final MaintenanceRecord record in _state.records) {
            for (final AttachmentRef att in record.attachments) {
              if (!att.isImage) continue;
              try {
                final Uint8List raw = await _activeAttachmentRepository
                    .downloadBytes(att);
                final Uint8List? embeddable =
                    AttachmentProcessor.ensurePdfEmbeddableImage(
                      raw,
                      att.mimeType,
                    );
                if (embeddable != null) {
                  attachmentImages[att.storagePath] = embeddable;
                }
              } catch (_) {
                // Skip unreadable/offline receipt images gracefully.
              }
            }
          }
        }

        final Uint8List pdfBytes = await _exportService.generatePdfReport(
          vehicle: vehicle,
          preferences: _state.preferences,
          evaluatedPlan: _state.evaluatedPlan,
          records: _state.records,
          analytics: allTimeAnalytics,
          now: _clock(),
          citvSchedule: _state.citvSchedule,
          milestoneRadar: _state.milestoneRadar,
          fuelAnalytics: allTimeFuel,
          tcoAnalytics: allTimeTco,
          attachmentImages: attachmentImages,
        );
        if (_isDisposed || epoch != _workspaceEpoch) {
          return false;
        }
        await _fileExportPlatform.shareOrPrintPdf(
          filename: 'garage_reporte_vehicular.pdf',
          pdfBytes: pdfBytes,
        );
        if (_isDisposed || epoch != _workspaceEpoch) {
          return false;
        }
        _setStatusMessage(
          'Reporte PDF generado correctamente.',
          epoch: epoch,
        );
        return true;
      },
    );
  }

  /// Prompts the platform file picker for a `.json` backup file, returning
  /// `null` on cancellation or when manual paste fallback should be shown.
  Future<String?> pickBackupJsonContent() async {
    try {
      return await _fileExportPlatform.pickJsonFileContent();
    } catch (_) {
      return null;
    }
  }

  /// Parses and validates raw JSON backup text synchronously without modifying
  /// workspace state.
  BackupParseResult parseBackupJson(String raw) =>
      _exportService.parseAndValidateBackupJson(raw);

  /// Atomically restores a validated [BackupBundle] into the active workspace
  /// and reschedules local notifications.
  Future<bool> restoreBackup(BackupBundle bundle) {
    return _runMutation<bool>(
      fallbackResult: false,
      fallbackError: 'No se pudo restaurar el respaldo seleccionado.',
      action: (int epoch) async {
        _throwIfInvalid(
          DomainValidators.validateBackupBundle(bundle),
          context: 'restoreBackup',
        );

        final String uid = _state.activeUid;
        final bool hasExistingUserDoc =
            _state.hasLoadedSnapshot &&
            (_state.vehicle != null ||
                _state.preferences.onboardingCompleted ||
                _hasPersistedPreferencesInEpoch);
        final DateTime? existingCreatedAt = hasExistingUserDoc
            ? _state.preferences.createdAt.toUtc()
            : null;

        _restoringEpoch = epoch;
        _state = _state.copyWith(isRestoring: true);
        _safeNotify();

        try {
          await _activeRepository.restoreBackup(uid: uid, bundle: bundle);
          if (_isDisposed || epoch != _workspaceEpoch) {
            return false;
          }
          _hasPersistedPreferencesInEpoch = true;

          UserPreferences reboundPrefs = bundle.preferences.copyWith(uid: uid);
          if (existingCreatedAt != null) {
            reboundPrefs = _preserveCreatedAt(
              existingCreatedAt: existingCreatedAt,
              incoming: reboundPrefs,
            );
          }
          final GarageSnapshot fallbackSnapshot = GarageSnapshot(
            preferences: reboundPrefs,
            vehicle: bundle.vehicle,
            planItems: WorkspaceOrdering.sortPlanItems(bundle.maintenancePlan),
            records: WorkspaceOrdering.sortRecords(bundle.maintenanceRecords),
            odometerLogs: WorkspaceOrdering.sortOdometerLogs(
              bundle.odometerLogs,
            ),
            fuelLogs: WorkspaceOrdering.sortFuelLogs(bundle.fuelLogs),
            customParts: WorkspaceOrdering.sortParts(bundle.partCatalog),
            checkItems: WorkspaceOrdering.sortCheckItems(bundle.checkItems),
            workshops: WorkspaceOrdering.sortWorkshops(bundle.workshops),
          );

          GarageSnapshot authoritative = fallbackSnapshot;
          try {
            authoritative = await _activeRepository.loadWorkspace(uid);
          } catch (_) {
            // Fall back to the locally assembled snapshot if reload fails.
          }
          if (_isDisposed || epoch != _workspaceEpoch) {
            return false;
          }

          _applyLocalSnapshot(
            authoritative,
            epoch: epoch,
            hasLoadedSnapshot: true,
          );

          final Vehicle? restoredVehicle = authoritative.vehicle;
          if (restoredVehicle != null) {
            await _rescheduleNotificationsFromParts(
              epoch: epoch,
              vehicle: restoredVehicle,
              preferences: authoritative.preferences,
              planItems: authoritative.planItems,
              odometerLogs: authoritative.odometerLogs,
            );
            if (_isDisposed || epoch != _workspaceEpoch) {
              return false;
            }
          }

          _setStatusMessage('Respaldo restaurado correctamente.', epoch: epoch);
          return true;
        } finally {
          if (_restoringEpoch == epoch) {
            _restoringEpoch = null;
            if (!_isDisposed && epoch == _workspaceEpoch) {
              _state = _state.copyWith(isRestoring: false);
              _safeNotify();
            }
          }
        }
      },
    );
  }

  /// Clears any currently surfaced error banner and diagnostic payload.
  void clearError() {
    if (_isDisposed ||
        (_state.errorMessage == null && _state.lastFirestoreError == null)) {
      return;
    }
    _state = _state.copyWith(clearError: true, clearFirestoreError: true);
    _safeNotify();
  }

  /// Clears the latest transient status message after UI consumption.
  void clearStatusMessage() {
    if (_isDisposed || _state.statusMessage == null) {
      return;
    }
    _state = _state.copyWith(clearStatusMessage: true);
    _safeNotify();
  }

  Future<T> _runMutation<T>({
    required Future<T> Function(int epoch) action,
    required T fallbackResult,
    required String fallbackError,
  }) async {
    if (_isDisposed) {
      return fallbackResult;
    }
    final int capturedEpoch = _workspaceEpoch;
    _syncDepth++;
    _state = _state.copyWith(
      isSyncing: _syncDepth > 0,
      clearError: true,
      clearFirestoreError: true,
    );
    _safeNotify();

    final Future<void> previous = _mutationTail;
    final Completer<void> slot = Completer<void>();
    _mutationTail = slot.future;

    try {
      await previous;
      if (_isDisposed || capturedEpoch != _workspaceEpoch) {
        return fallbackResult;
      }
      return await action(capturedEpoch);
    } catch (error) {
      if (!_isDisposed && capturedEpoch == _workspaceEpoch) {
        _captureError(error, fallbackMessage: fallbackError);
      }
      return fallbackResult;
    } finally {
      if (!slot.isCompleted) {
        slot.complete();
      }
      _syncDepth = math.max(0, _syncDepth - 1);
      if (!_isDisposed) {
        _state = _state.copyWith(isSyncing: _syncDepth > 0);
        _safeNotify();
      }
    }
  }

  Future<T> _runSync<T>({
    required Future<T> Function(int epoch) action,
    required T fallbackResult,
    required String fallbackError,
    bool guardEpoch = true,
  }) async {
    if (_isDisposed) {
      return fallbackResult;
    }
    final int capturedEpoch = _workspaceEpoch;
    _syncDepth++;
    _state = _state.copyWith(
      isSyncing: _syncDepth > 0,
      clearError: true,
      clearFirestoreError: true,
    );
    _safeNotify();

    try {
      return await action(capturedEpoch);
    } catch (error) {
      if (!_isDisposed && (!guardEpoch || capturedEpoch == _workspaceEpoch)) {
        _captureError(error, fallbackMessage: fallbackError);
      }
      return fallbackResult;
    } finally {
      _syncDepth = math.max(0, _syncDepth - 1);
      if (!_isDisposed) {
        _state = _state.copyWith(isSyncing: _syncDepth > 0);
        _safeNotify();
      }
    }
  }

  void _applyLocalSnapshot(
    GarageSnapshot snapshot, {
    required int epoch,
    bool? hasLoadedSnapshot,
  }) {
    if (_isDisposed || epoch != _workspaceEpoch) {
      return;
    }
    if (_pendingLocalSnapshots.isEmpty) {
      _pendingLocalBaseSnapshot = _state.snapshot;
    }
    _pendingLocalSnapshots.add(snapshot);
    _state = GarageState.fromSnapshot(
      snapshot: snapshot,
      currentUser: _state.currentUser,
      now: _clock(),
      notificationsSupported: _notificationScheduler.isSupportedOnPlatform,
      isSyncing: _syncDepth > 0,
      isRestoring: _isRestoringCurrentEpoch,
      hasLoadedSnapshot: hasLoadedSnapshot ?? _state.hasLoadedSnapshot,
      selectedCostYear: _state.selectedCostYear,
      errorMessage: _state.errorMessage,
      statusMessage: _state.statusMessage,
      lastFirestoreError: _state.lastFirestoreError,
    );
    _safeNotify();
  }

  /// Mirrors the exact repository `_preserveCreatedAt` invariant used by both
  /// `InMemoryGarageRepository` and `FirestoreGarageRepository`.
  UserPreferences _preserveCreatedAt({
    required DateTime existingCreatedAt,
    required UserPreferences incoming,
  }) {
    final DateTime preservedCreated = existingCreatedAt.toUtc();
    DateTime effectiveUpdated = incoming.updatedAt.toUtc();
    if (effectiveUpdated.isBefore(preservedCreated)) {
      final DateTime nowUtc = _utcNowMillis();
      effectiveUpdated = nowUtc.isBefore(preservedCreated)
          ? preservedCreated
          : nowUtc;
    }
    return incoming.copyWith(
      createdAt: preservedCreated,
      updatedAt: effectiveUpdated,
    );
  }

  void _captureError(Object error, {required String fallbackMessage}) {
    if (_isDisposed) {
      return;
    }
    if (error is GarageFirestoreException) {
      _state = _state.copyWith(
        errorMessage: error.userMessageEs,
        lastFirestoreError: error.info,
      );
    } else if (error is GarageValidationException) {
      _state = _state.copyWith(
        errorMessage: error.userMessageEs,
        clearFirestoreError: true,
      );
    } else {
      _state = _state.copyWith(
        errorMessage: fallbackMessage,
        clearFirestoreError: true,
      );
    }
    _safeNotify();
  }

  void _setStatusMessage(String message, {int? epoch}) {
    if (_isDisposed || (epoch != null && epoch != _workspaceEpoch)) {
      return;
    }
    _state = _state.copyWith(statusMessage: message);
    _safeNotify();
  }

  void _throwIfInvalid(ValidationResult result, {required String context}) {
    if (result.hasErrors) {
      throw GarageValidationException.fromResult(result, context: context);
    }
  }

  List<MaintenancePlanItem> _mergePlanItems(
    List<MaintenancePlanItem> current,
    List<MaintenancePlanItem> updates,
  ) {
    final Map<String, MaintenancePlanItem> byId = <String, MaintenancePlanItem>{
      for (final MaintenancePlanItem item in current) item.id: item,
    };
    for (final MaintenancePlanItem item in updates) {
      byId[item.id] = item;
    }
    return byId.values.toList();
  }

  Future<void> _rescheduleNotificationsForState(
    GarageState state, {
    required int epoch,
  }) async {
    if (_isDisposed || epoch != _workspaceEpoch) {
      return;
    }
    final Vehicle? vehicle = state.vehicle;
    if (vehicle == null) {
      return;
    }
    try {
      if (!state.preferences.notificationsEnabled) {
        await _notificationScheduler.cancelAll();
        return;
      }
      await _notificationScheduler.rescheduleAll(
        vehicle: vehicle,
        preferences: state.preferences,
        evaluatedItems: state.evaluatedPlan,
        now: _clock(),
      );
    } catch (_) {
      // Notification scheduling failures never break data persistence.
    }
  }

  Future<void> _rescheduleNotificationsFromParts({
    required int epoch,
    required Vehicle vehicle,
    required UserPreferences preferences,
    required List<MaintenancePlanItem> planItems,
    required List<OdometerLog> odometerLogs,
  }) async {
    if (_isDisposed || epoch != _workspaceEpoch) {
      return;
    }
    try {
      if (!preferences.notificationsEnabled) {
        await _notificationScheduler.cancelAll();
        return;
      }
      final DateTime current = _clock();
      final OdometerRateResult rate = estimateAvgKmPerDay(
        odometerLogs,
        defaultKmPerDay: preferences.defaultKmPerDay,
      );
      final List<EvaluatedPlanItem> evaluated = evaluateAndSortPlan(
        planItems,
        currentOdometerKm: vehicle.currentOdometerKm,
        now: current,
        avgKmPerDay: rate.kmPerDay,
        kmThreshold: preferences.kmThreshold,
        daysThreshold: preferences.daysThreshold,
      );
      if (_isDisposed || epoch != _workspaceEpoch) {
        return;
      }
      await _notificationScheduler.rescheduleAll(
        vehicle: vehicle,
        preferences: preferences,
        evaluatedItems: evaluated,
        now: current,
      );
    } catch (_) {
      // Notification scheduling failures never break data persistence.
    }
  }

  void _safeNotify() {
    if (!_isDisposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    _workspaceEpoch++;
    _restoringEpoch = null;
    _pendingLocalSnapshots.clear();
    _pendingLocalBaseSnapshot = null;
    _hasPersistedPreferencesInEpoch = false;
    final StreamSubscription<AppUser?>? authSub = _authSub;
    final StreamSubscription<GarageSnapshot>? workspaceSub = _workspaceSub;
    _authSub = null;
    _workspaceSub = null;
    if (authSub != null) {
      unawaited(authSub.cancel().catchError((Object _) {}));
    }
    if (workspaceSub != null) {
      unawaited(workspaceSub.cancel().catchError((Object _) {}));
    }
    super.dispose();
  }
}

bool _sameDateMs(DateTime? a, DateTime? b) {
  if (a == null && b == null) return true;
  if (a == null || b == null) return false;
  return a.toUtc().millisecondsSinceEpoch == b.toUtc().millisecondsSinceEpoch;
}

bool _samePreferencesMs(UserPreferences a, UserPreferences b) {
  return a.uid == b.uid &&
      a.currency == b.currency &&
      a.distanceUnit == b.distanceUnit &&
      a.kmThreshold == b.kmThreshold &&
      a.daysThreshold == b.daysThreshold &&
      a.odometerReminderDays == b.odometerReminderDays &&
      a.defaultKmPerDay == b.defaultKmPerDay &&
      a.themeMode == b.themeMode &&
      a.notificationsEnabled == b.notificationsEnabled &&
      a.onboardingCompleted == b.onboardingCompleted &&
      _sameDateMs(a.createdAt, b.createdAt) &&
      _sameDateMs(a.updatedAt, b.updatedAt);
}

bool _sameVehicleMs(Vehicle? a, Vehicle? b) {
  if (a == null && b == null) return true;
  if (a == null || b == null) return false;
  return a.id == b.id &&
      a.make == b.make &&
      a.model == b.model &&
      a.trim == b.trim &&
      a.yearFabrication == b.yearFabrication &&
      a.yearModel == b.yearModel &&
      a.color == b.color &&
      a.fuelType == b.fuelType &&
      a.engineCode == b.engineCode &&
      a.transmission == b.transmission &&
      a.plate == b.plate &&
      a.vin == b.vin &&
      a.engineSerial == b.engineSerial &&
      a.currentOdometerKm == b.currentOdometerKm &&
      _sameDateMs(a.lastOdometerDate, b.lastOdometerDate) &&
      a.avgKmPerDay == b.avgKmPerDay &&
      a.baselineCompleted == b.baselineCompleted &&
      a.glpSystemBrand == b.glpSystemBrand &&
      a.glpTankBrand == b.glpTankBrand &&
      a.glpTankSerial == b.glpTankSerial &&
      a.glpTankCapacityLiters == b.glpTankCapacityLiters &&
      _sameDateMs(a.glpTankManufactureDate, b.glpTankManufactureDate) &&
      a.soatProvider == b.soatProvider &&
      a.soatPolicyNumber == b.soatPolicyNumber &&
      a.insuranceProvider == b.insuranceProvider &&
      a.insurancePolicyNumber == b.insurancePolicyNumber &&
      a.roadsidePhone == b.roadsidePhone &&
      _sameAttachmentsMs(a.vaultAttachments, b.vaultAttachments) &&
      _sameDateMs(a.createdAt, b.createdAt) &&
      _sameDateMs(a.updatedAt, b.updatedAt);
}

bool _sameAttachmentMs(AttachmentRef a, AttachmentRef b) {
  return a.id == b.id &&
      a.name == b.name &&
      a.storagePath == b.storagePath &&
      a.mimeType == b.mimeType &&
      a.sizeBytes == b.sizeBytes &&
      a.label == b.label &&
      _sameDateMs(a.uploadedAt, b.uploadedAt);
}

bool _sameAttachmentsMs(List<AttachmentRef> a, List<AttachmentRef> b) {
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (!_sameAttachmentMs(a[i], b[i])) return false;
  }
  return true;
}

bool _samePlanItemMs(MaintenancePlanItem a, MaintenancePlanItem b) {
  return a.id == b.id &&
      a.templateKey == b.templateKey &&
      a.name == b.name &&
      a.category == b.category &&
      a.actionType == b.actionType &&
      a.intervalKm == b.intervalKm &&
      a.intervalMonths == b.intervalMonths &&
      a.specNote == b.specNote &&
      a.criticality == b.criticality &&
      a.lastDoneKm == b.lastDoneKm &&
      _sameDateMs(a.lastDoneDate, b.lastDoneDate) &&
      a.active == b.active &&
      a.sortOrder == b.sortOrder &&
      _sameDateMs(a.createdAt, b.createdAt) &&
      _sameDateMs(a.updatedAt, b.updatedAt);
}

bool _samePlanItemsMs(
  List<MaintenancePlanItem> a,
  List<MaintenancePlanItem> b,
) {
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (!_samePlanItemMs(a[i], b[i])) return false;
  }
  return true;
}

bool _samePart(MaintenancePart a, MaintenancePart b) {
  return a.name == b.name &&
      a.brand == b.brand &&
      a.partNumber == b.partNumber &&
      a.quantity == b.quantity &&
      a.unitCost == b.unitCost &&
      a.subtotal == b.subtotal;
}

bool _sameRecordMs(MaintenanceRecord a, MaintenanceRecord b) {
  if (a.id != b.id ||
      !_sameDateMs(a.date, b.date) ||
      a.odometerKm != b.odometerKm ||
      a.type != b.type ||
      a.category != b.category ||
      a.title != b.title ||
      a.workshop != b.workshop ||
      a.laborCost != b.laborCost ||
      a.partsCost != b.partsCost ||
      a.totalCost != b.totalCost ||
      a.notes != b.notes ||
      !_sameAttachmentsMs(a.attachments, b.attachments) ||
      !_sameDateMs(a.createdAt, b.createdAt) ||
      !_sameDateMs(a.updatedAt, b.updatedAt) ||
      a.parts.length != b.parts.length ||
      a.linkedPlanItemIds.length != b.linkedPlanItemIds.length) {
    return false;
  }
  for (int i = 0; i < a.parts.length; i++) {
    if (!_samePart(a.parts[i], b.parts[i])) return false;
  }
  for (int i = 0; i < a.linkedPlanItemIds.length; i++) {
    if (a.linkedPlanItemIds[i] != b.linkedPlanItemIds[i]) return false;
  }
  return true;
}

bool _sameRecordsMs(List<MaintenanceRecord> a, List<MaintenanceRecord> b) {
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (!_sameRecordMs(a[i], b[i])) return false;
  }
  return true;
}

bool _sameOdometerLogMs(OdometerLog a, OdometerLog b) {
  return a.id == b.id &&
      _sameDateMs(a.date, b.date) &&
      a.odometerKm == b.odometerKm &&
      a.source == b.source &&
      _sameDateMs(a.createdAt, b.createdAt);
}

bool _sameOdometerLogsMs(List<OdometerLog> a, List<OdometerLog> b) {
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (!_sameOdometerLogMs(a[i], b[i])) return false;
  }
  return true;
}

bool _sameFuelLogMs(FuelLog a, FuelLog b) {
  return a.id == b.id &&
      _sameDateMs(a.date, b.date) &&
      a.odometerKm == b.odometerKm &&
      a.fuelKind == b.fuelKind &&
      a.octane == b.octane &&
      a.volumeGallons == b.volumeGallons &&
      a.inputUnit == b.inputUnit &&
      a.totalCost == b.totalCost &&
      a.pricePerGallon == b.pricePerGallon &&
      a.fullTank == b.fullTank &&
      a.station == b.station &&
      a.notes == b.notes &&
      _sameDateMs(a.createdAt, b.createdAt) &&
      _sameDateMs(a.updatedAt, b.updatedAt);
}

bool _sameFuelLogsMs(List<FuelLog> a, List<FuelLog> b) {
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (!_sameFuelLogMs(a[i], b[i])) return false;
  }
  return true;
}

bool _sameSparePartMs(SparePartItem a, SparePartItem b) {
  return a.id == b.id &&
      a.catalogKey == b.catalogKey &&
      a.name == b.name &&
      a.category == b.category &&
      a.oemCode == b.oemCode &&
      a.aftermarketEquivalents == b.aftermarketEquivalents &&
      a.specDetail == b.specDetail &&
      a.defaultQuantity == b.defaultQuantity &&
      a.unitLabel == b.unitLabel &&
      a.referencePricePen == b.referencePricePen &&
      a.lastPaidPricePen == b.lastPaidPricePen &&
      a.preferredBrand == b.preferredBrand &&
      a.buyingTip == b.buyingTip &&
      a.linkedPlanTemplateKey == b.linkedPlanTemplateKey &&
      a.includeIn120kList == b.includeIn120kList &&
      a.isCustom == b.isCustom &&
      _sameDateMs(a.createdAt, b.createdAt) &&
      _sameDateMs(a.updatedAt, b.updatedAt);
}

bool _samePartsMs(List<SparePartItem> a, List<SparePartItem> b) {
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (!_sameSparePartMs(a[i], b[i])) return false;
  }
  return true;
}

bool _sameCheckItemMs(CheckItem a, CheckItem b) {
  return a.id == b.id &&
      a.title == b.title &&
      a.category == b.category &&
      a.priority == b.priority &&
      a.status == b.status &&
      _sameDateMs(a.reportedDate, b.reportedDate) &&
      a.reportedOdometerKm == b.reportedOdometerKm &&
      a.notes == b.notes &&
      a.resolvedRecordId == b.resolvedRecordId &&
      _sameDateMs(a.resolvedAt, b.resolvedAt) &&
      _sameDateMs(a.createdAt, b.createdAt) &&
      _sameDateMs(a.updatedAt, b.updatedAt);
}

bool _sameCheckItemsMs(List<CheckItem> a, List<CheckItem> b) {
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (!_sameCheckItemMs(a[i], b[i])) return false;
  }
  return true;
}

bool _sameWorkshopMs(Workshop a, Workshop b) {
  if (a.id != b.id ||
      a.name != b.name ||
      a.district != b.district ||
      a.address != b.address ||
      a.phone != b.phone ||
      a.whatsapp != b.whatsapp ||
      a.isFavorite != b.isFavorite ||
      a.notes != b.notes ||
      !_sameDateMs(a.createdAt, b.createdAt) ||
      !_sameDateMs(a.updatedAt, b.updatedAt) ||
      a.specialties.length != b.specialties.length) {
    return false;
  }
  for (int i = 0; i < a.specialties.length; i++) {
    if (a.specialties[i] != b.specialties[i]) return false;
  }
  return true;
}

bool _sameWorkshopsMs(List<Workshop> a, List<Workshop> b) {
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (!_sameWorkshopMs(a[i], b[i])) return false;
  }
  return true;
}

bool _sameSnapshotMs(GarageSnapshot a, GarageSnapshot b) {
  return _samePreferencesMs(a.preferences, b.preferences) &&
      _sameVehicleMs(a.vehicle, b.vehicle) &&
      _samePlanItemsMs(a.planItems, b.planItems) &&
      _sameRecordsMs(a.records, b.records) &&
      _sameOdometerLogsMs(a.odometerLogs, b.odometerLogs) &&
      _sameFuelLogsMs(a.fuelLogs, b.fuelLogs) &&
      _samePartsMs(a.customParts, b.customParts) &&
      _sameCheckItemsMs(a.checkItems, b.checkItems) &&
      _sameWorkshopsMs(a.workshops, b.workshops);
}
