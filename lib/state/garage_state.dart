import 'package:material_ui/material_ui.dart';

import '../config/app_constants.dart';
import '../data/data.dart';
import '../domain/domain.dart';

/// Immutable UI state snapshot pre-computing all pure-Dart maintenance engine
/// projections and cost analytics so widgets stay declarative and cheap.
@immutable
class GarageState {
  const GarageState({
    required this.isLoading,
    required this.isSyncing,
    this.isRestoring = false,
    required this.hasLoadedSnapshot,
    required this.currentUser,
    required this.snapshot,
    required this.odometerRate,
    required this.evaluatedPlan,
    required this.milestoneRadar,
    required this.citvSchedule,
    required this.analytics,
    required this.fuelAnalytics,
    required this.tcoAnalytics,
    required this.vehicleHealth,
    required this.mergedPartsCatalog,
    required this.missingTemplatePlanItems,
    required this.openCheckItems,
    required this.selectedCostYear,
    required this.availableRecordYears,
    required this.notificationsSupported,
    this.errorMessage,
    this.statusMessage,
    this.lastFirestoreError,
  });

  /// Initial loading state before the first workspace snapshot arrives.
  factory GarageState.initial({
    required DateTime now,
    required bool notificationsSupported,
    AppUser? currentUser,
  }) {
    final DateTime utcNow = now.toUtc();
    final String uid = currentUser?.uid ?? AppConstants.previewUserUid;
    final GarageSnapshot empty = GarageSnapshot.empty(uid: uid, now: utcNow);
    final List<SparePartItem> defaultParts = WorkspaceOrdering.sortParts(
      KiaRio2012PartsCatalog.defaults(now: utcNow),
    );
    return GarageState(
      isLoading: true,
      isSyncing: false,
      isRestoring: false,
      hasLoadedSnapshot: false,
      currentUser: currentUser,
      snapshot: empty,
      odometerRate: const OdometerRateResult(
        kmPerDay: AppConstants.defaultKmPerDay,
        isFromLogs: false,
        sampleDays: 0,
        sampleKm: 0,
      ),
      evaluatedPlan: const <EvaluatedPlanItem>[],
      milestoneRadar: null,
      citvSchedule: null,
      analytics: computeCostAnalytics(
        records: const <MaintenanceRecord>[],
        odometerLogs: const <OdometerLog>[],
      ),
      fuelAnalytics: computeFuelAnalytics(
        fuelLogs: const <FuelLog>[],
        odometerLogs: const <OdometerLog>[],
      ),
      tcoAnalytics: computeTcoAnalytics(
        records: const <MaintenanceRecord>[],
        fuelLogs: const <FuelLog>[],
        odometerLogs: const <OdometerLog>[],
      ),
      vehicleHealth: computeVehicleHealth(
        evaluatedPlan: const <EvaluatedPlanItem>[],
        checkItems: const <CheckItem>[],
      ),
      mergedPartsCatalog: defaultParts,
      missingTemplatePlanItems: const <MaintenancePlanItem>[],
      openCheckItems: const <CheckItem>[],
      selectedCostYear: null,
      availableRecordYears: const <int>[],
      notificationsSupported: notificationsSupported,
    );
  }

  /// Computes a full immutable [GarageState] from a workspace [snapshot].
  factory GarageState.fromSnapshot({
    required GarageSnapshot snapshot,
    required AppUser? currentUser,
    required DateTime now,
    required bool notificationsSupported,
    required bool isSyncing,
    bool isRestoring = false,
    bool hasLoadedSnapshot = true,
    int? selectedCostYear,
    String? errorMessage,
    String? statusMessage,
    FirestoreErrorInfo? lastFirestoreError,
  }) {
    final OdometerRateResult rate = estimateAvgKmPerDay(
      snapshot.odometerLogs,
      defaultKmPerDay: snapshot.preferences.defaultKmPerDay,
    );

    final Vehicle? vehicle = snapshot.vehicle;
    final List<EvaluatedPlanItem> evaluatedPlan;
    final MilestoneRadar? milestoneRadar;
    final CitvScheduleInfo? citvSchedule;
    final List<MaintenancePlanItem> missingTemplate;

    if (vehicle != null) {
      evaluatedPlan = List<EvaluatedPlanItem>.unmodifiable(
        evaluateAndSortPlan(
          snapshot.planItems,
          currentOdometerKm: vehicle.currentOdometerKm,
          now: now,
          avgKmPerDay: rate.kmPerDay,
          kmThreshold: snapshot.preferences.kmThreshold,
          daysThreshold: snapshot.preferences.daysThreshold,
        ),
      );
      milestoneRadar = evaluateMilestoneRadar(
        currentOdometerKm: vehicle.currentOdometerKm,
        now: now,
        avgKmPerDay: rate.kmPerDay,
        evaluatedItems: evaluatedPlan,
        kmThreshold: snapshot.preferences.kmThreshold,
      );
      citvSchedule = citvScheduleForPlate(vehicle.plate, now);
      missingTemplate = KiaRio2012GlpTemplate.missingTemplatePlanItems(
        snapshot.planItems,
        now: now,
      );
    } else {
      evaluatedPlan = const <EvaluatedPlanItem>[];
      milestoneRadar = null;
      citvSchedule = null;
      missingTemplate = const <MaintenancePlanItem>[];
    }

    final Set<int> yearSet = <int>{
      for (final MaintenanceRecord record in snapshot.records) record.date.year,
      for (final FuelLog log in snapshot.fuelLogs) log.date.year,
    };
    final List<int> years = yearSet.toList()
      ..sort((int a, int b) => b.compareTo(a));
    final List<int> immutableYears = List<int>.unmodifiable(years);

    final int? effectiveYear =
        (selectedCostYear != null && immutableYears.contains(selectedCostYear))
        ? selectedCostYear
        : null;

    final CostAnalyticsSummary analytics = computeCostAnalytics(
      records: snapshot.records,
      odometerLogs: snapshot.odometerLogs,
      yearFilter: effectiveYear,
    );

    final double tankCapacity =
        vehicle?.glpTankCapacityLiters ?? AppConstants.defaultGlpTankCapacityLiters;
    final FuelAnalyticsSummary fuelAnalytics = computeFuelAnalytics(
      fuelLogs: snapshot.fuelLogs,
      odometerLogs: snapshot.odometerLogs,
      tankCapacityLiters: tankCapacity,
      yearFilter: effectiveYear,
    );

    final TcoAnalyticsSummary tcoAnalytics = computeTcoAnalytics(
      records: snapshot.records,
      fuelLogs: snapshot.fuelLogs,
      odometerLogs: snapshot.odometerLogs,
      yearFilter: effectiveYear,
    );

    final VehicleHealthSummary health = computeVehicleHealth(
      evaluatedPlan: evaluatedPlan,
      checkItems: snapshot.checkItems,
    );

    final List<SparePartItem> mergedParts = mergePartsCatalog(
      defaults: KiaRio2012PartsCatalog.defaults(now: now),
      overridesAndCustom: snapshot.customParts,
    );

    final List<CheckItem> openChecks = List<CheckItem>.unmodifiable(
      snapshot.checkItems.where((CheckItem item) => item.isOpen),
    );

    return GarageState(
      isLoading: false,
      isSyncing: isSyncing,
      isRestoring: isRestoring,
      hasLoadedSnapshot: hasLoadedSnapshot,
      currentUser: currentUser,
      snapshot: snapshot,
      odometerRate: rate,
      evaluatedPlan: evaluatedPlan,
      milestoneRadar: milestoneRadar,
      citvSchedule: citvSchedule,
      analytics: analytics,
      fuelAnalytics: fuelAnalytics,
      tcoAnalytics: tcoAnalytics,
      vehicleHealth: health,
      mergedPartsCatalog: mergedParts,
      missingTemplatePlanItems: missingTemplate,
      openCheckItems: openChecks,
      selectedCostYear: effectiveYear,
      availableRecordYears: immutableYears,
      notificationsSupported: notificationsSupported,
      errorMessage: errorMessage,
      statusMessage: statusMessage,
      lastFirestoreError: lastFirestoreError,
    );
  }

  /// Merges built-in Kia Rio catalog items with user overrides (matched by
  /// `catalogKey`) and custom user entries, sorted deterministically.
  static List<SparePartItem> mergePartsCatalog({
    required List<SparePartItem> defaults,
    required List<SparePartItem> overridesAndCustom,
  }) {
    final Map<String, SparePartItem> overrideByKey = <String, SparePartItem>{};
    final List<SparePartItem> customOnly = <SparePartItem>[];
    for (final SparePartItem item in overridesAndCustom) {
      final String? key = item.catalogKey;
      if (key != null && key.isNotEmpty && !item.isCustom) {
        overrideByKey[key] = item;
      } else {
        customOnly.add(item);
      }
    }
    final List<SparePartItem> merged = <SparePartItem>[
      for (final SparePartItem base in defaults)
        overrideByKey.remove(base.catalogKey) ?? base,
      ...overrideByKey.values,
      ...customOnly,
    ];
    return WorkspaceOrdering.sortParts(merged);
  }

  final bool isLoading;
  final bool isSyncing;
  final bool isRestoring;
  final bool hasLoadedSnapshot;
  final AppUser? currentUser;
  final GarageSnapshot snapshot;
  final OdometerRateResult odometerRate;
  final List<EvaluatedPlanItem> evaluatedPlan;
  final MilestoneRadar? milestoneRadar;
  final CitvScheduleInfo? citvSchedule;
  final CostAnalyticsSummary analytics;
  final FuelAnalyticsSummary fuelAnalytics;
  final TcoAnalyticsSummary tcoAnalytics;
  final VehicleHealthSummary vehicleHealth;
  final List<SparePartItem> mergedPartsCatalog;
  final List<MaintenancePlanItem> missingTemplatePlanItems;
  final List<CheckItem> openCheckItems;
  final int? selectedCostYear;
  final List<int> availableRecordYears;
  final bool notificationsSupported;
  final String? errorMessage;
  final String? statusMessage;
  final FirestoreErrorInfo? lastFirestoreError;

  bool get isAuthenticated => currentUser != null;

  bool get isPreviewMode => currentUser == null;

  String get activeUid => currentUser?.uid ?? AppConstants.previewUserUid;

  UserPreferences get preferences => snapshot.preferences;

  Vehicle? get vehicle => snapshot.vehicle;

  List<MaintenancePlanItem> get planItems => snapshot.planItems;

  List<MaintenanceRecord> get records => snapshot.records;

  List<OdometerLog> get odometerLogs => snapshot.odometerLogs;

  List<FuelLog> get fuelLogs => snapshot.fuelLogs;

  List<SparePartItem> get customParts => snapshot.customParts;

  List<CheckItem> get checkItems => snapshot.checkItems;

  List<Workshop> get workshops => snapshot.workshops;

  bool get needsOnboarding =>
      currentUser != null &&
      !isLoading &&
      !isRestoring &&
      hasLoadedSnapshot &&
      snapshot.vehicle == null;

  bool get hasError => errorMessage != null && errorMessage!.isNotEmpty;

  bool get hasStatusMessage =>
      statusMessage != null && statusMessage!.isNotEmpty;

  double get effectiveAvgKmPerDay => odometerRate.kmPerDay;

  ThemeMode get flutterThemeMode => switch (preferences.themeMode) {
    AppThemePreference.light => ThemeMode.light,
    AppThemePreference.dark => ThemeMode.dark,
    AppThemePreference.system => ThemeMode.system,
  };

  List<EvaluatedPlanItem> get overdueItems => List<EvaluatedPlanItem>.unmodifiable(
    evaluatedPlan.where(
      (EvaluatedPlanItem item) => item.status == MaintenanceStatus.overdue,
    ),
  );

  List<EvaluatedPlanItem> get dueSoonItems => List<EvaluatedPlanItem>.unmodifiable(
    evaluatedPlan.where(
      (EvaluatedPlanItem item) => item.status == MaintenanceStatus.dueSoon,
    ),
  );

  List<EvaluatedPlanItem> get uninitializedItems =>
      List<EvaluatedPlanItem>.unmodifiable(
        evaluatedPlan.where(
          (EvaluatedPlanItem item) =>
              item.status == MaintenanceStatus.uninitialized,
        ),
      );

  List<EvaluatedPlanItem> get okItems => List<EvaluatedPlanItem>.unmodifiable(
    evaluatedPlan.where(
      (EvaluatedPlanItem item) => item.status == MaintenanceStatus.ok,
    ),
  );

  List<EvaluatedPlanItem> get inactiveItems =>
      List<EvaluatedPlanItem>.unmodifiable(
        evaluatedPlan.where(
          (EvaluatedPlanItem item) => item.status == MaintenanceStatus.inactive,
        ),
      );

  /// All overdue and due-soon items in canonical priority order.
  List<EvaluatedPlanItem> get urgentAlerts => List<EvaluatedPlanItem>.unmodifiable(
    evaluatedPlan.where(
      (EvaluatedPlanItem item) =>
          item.status == MaintenanceStatus.overdue ||
          item.status == MaintenanceStatus.dueSoon,
    ),
  );

  EvaluatedPlanItem? evaluatedItemByTemplateKey(String templateKey) {
    for (final EvaluatedPlanItem item in evaluatedPlan) {
      if (item.item.templateKey == templateKey) {
        return item;
      }
    }
    return null;
  }

  EvaluatedPlanItem? evaluatedItemById(String id) {
    for (final EvaluatedPlanItem item in evaluatedPlan) {
      if (item.item.id == id) {
        return item;
      }
    }
    return null;
  }

  GarageState copyWith({
    bool? isLoading,
    bool? isSyncing,
    bool? isRestoring,
    bool? hasLoadedSnapshot,
    AppUser? currentUser,
    bool clearCurrentUser = false,
    GarageSnapshot? snapshot,
    OdometerRateResult? odometerRate,
    List<EvaluatedPlanItem>? evaluatedPlan,
    MilestoneRadar? milestoneRadar,
    bool clearMilestoneRadar = false,
    CitvScheduleInfo? citvSchedule,
    bool clearCitvSchedule = false,
    CostAnalyticsSummary? analytics,
    FuelAnalyticsSummary? fuelAnalytics,
    TcoAnalyticsSummary? tcoAnalytics,
    VehicleHealthSummary? vehicleHealth,
    List<SparePartItem>? mergedPartsCatalog,
    List<MaintenancePlanItem>? missingTemplatePlanItems,
    List<CheckItem>? openCheckItems,
    int? selectedCostYear,
    bool clearSelectedCostYear = false,
    List<int>? availableRecordYears,
    bool? notificationsSupported,
    String? errorMessage,
    bool clearError = false,
    String? statusMessage,
    bool clearStatusMessage = false,
    FirestoreErrorInfo? lastFirestoreError,
    bool clearFirestoreError = false,
  }) {
    return GarageState(
      isLoading: isLoading ?? this.isLoading,
      isSyncing: isSyncing ?? this.isSyncing,
      isRestoring: isRestoring ?? this.isRestoring,
      hasLoadedSnapshot: hasLoadedSnapshot ?? this.hasLoadedSnapshot,
      currentUser: clearCurrentUser ? null : (currentUser ?? this.currentUser),
      snapshot: snapshot ?? this.snapshot,
      odometerRate: odometerRate ?? this.odometerRate,
      evaluatedPlan: evaluatedPlan ?? this.evaluatedPlan,
      milestoneRadar: clearMilestoneRadar
          ? null
          : (milestoneRadar ?? this.milestoneRadar),
      citvSchedule: clearCitvSchedule
          ? null
          : (citvSchedule ?? this.citvSchedule),
      analytics: analytics ?? this.analytics,
      fuelAnalytics: fuelAnalytics ?? this.fuelAnalytics,
      tcoAnalytics: tcoAnalytics ?? this.tcoAnalytics,
      vehicleHealth: vehicleHealth ?? this.vehicleHealth,
      mergedPartsCatalog: mergedPartsCatalog ?? this.mergedPartsCatalog,
      missingTemplatePlanItems:
          missingTemplatePlanItems ?? this.missingTemplatePlanItems,
      openCheckItems: openCheckItems ?? this.openCheckItems,
      selectedCostYear: clearSelectedCostYear
          ? null
          : (selectedCostYear ?? this.selectedCostYear),
      availableRecordYears: availableRecordYears ?? this.availableRecordYears,
      notificationsSupported:
          notificationsSupported ?? this.notificationsSupported,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      statusMessage: clearStatusMessage
          ? null
          : (statusMessage ?? this.statusMessage),
      lastFirestoreError: clearFirestoreError
          ? null
          : (lastFirestoreError ?? this.lastFirestoreError),
    );
  }
}
