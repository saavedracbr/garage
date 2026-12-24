import 'package:garage/domain/models/enums.dart';
import 'package:garage/domain/models/maintenance_plan_item.dart';
import 'package:garage/domain/models/odometer_log.dart';
import 'package:garage/domain/models/vehicle.dart';

/// Result of estimating daily vehicle usage (`km/día`) from odometer logs.
class OdometerRateResult {
  /// Estimated daily usage rate (`1.0..500.0` km/day), or sanitized fallback.
  final double kmPerDay;

  /// `true` when computed from valid odometer log deltas, `false` on fallback.
  final bool isFromLogs;

  /// Calendar days spanned by the sample used (`0` when fallback).
  final int sampleDays;

  /// Kilometers spanned by the sample used (`0` when fallback).
  final int sampleKm;

  /// Creates an immutable [OdometerRateResult].
  const OdometerRateResult({
    required this.kmPerDay,
    required this.isFromLogs,
    required this.sampleDays,
    required this.sampleKm,
  });

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is OdometerRateResult &&
        other.kmPerDay == kmPerDay &&
        other.isFromLogs == isFromLogs &&
        other.sampleDays == sampleDays &&
        other.sampleKm == sampleKm;
  }

  @override
  int get hashCode => Object.hash(kmPerDay, isFromLogs, sampleDays, sampleKm);

  @override
  String toString() =>
      'OdometerRateResult(kmPerDay: $kmPerDay, isFromLogs: $isFromLogs, '
      'sampleDays: $sampleDays, sampleKm: $sampleKm)';
}

/// Evaluation snapshot of a single [MaintenancePlanItem] at a specific
/// odometer reading and reference date.
class EvaluatedPlanItem {
  /// Source maintenance plan rule.
  final MaintenancePlanItem item;

  /// Effective combined urgency status ("lo que ocurra primero").
  final MaintenanceStatus status;

  /// Which trigger (`km`, `time`, `both`, or `none`) determined [status].
  final DominantTrigger dominantTrigger;

  /// `true` when a dual-trigger rule has only one of `lastDoneKm` or
  /// `lastDoneDate` initialized.
  final bool isPartialBaseline;

  /// Urgency status from the kilometer trigger alone, or `null` if unavailable.
  final MaintenanceStatus? kmStatus;

  /// Urgency status from the calendar-time trigger alone, or `null` if unavailable.
  final MaintenanceStatus? timeStatus;

  /// Target odometer reading for the next service (`lastDoneKm + intervalKm`).
  final int? nextDueKm;

  /// Distance driven since [MaintenancePlanItem.lastDoneKm].
  final int? kmElapsed;

  /// Remaining distance until [nextDueKm] (`<= 0` means overdue).
  final int? remainingKm;

  /// Unclamped km progress ratio (`kmElapsed / intervalKm`, can exceed `1.0` or be `< 0.0`).
  final double? kmProgressRaw;

  /// Projected days until [nextDueKm] at the current `km/día` rate (clamped to `±3650`).
  final int? projectedDaysByKm;

  /// Projected calendar date of [nextDueKm].
  final DateTime? projectedDueDateByKm;

  /// Next due calendar date from the time interval (`addMonths(lastDoneDate, intervalMonths)`).
  final DateTime? nextDueDateByTime;

  /// Calendar days remaining until [nextDueDateByTime] (`<= 0` means overdue).
  final int? remainingDaysByTime;

  /// Unclamped time progress ratio (`elapsedDays / intervalDays`).
  final double? timeProgressRaw;

  /// Effective due date corresponding to [dominantTrigger].
  final DateTime? effectiveDueDate;

  /// Effective remaining days corresponding to [dominantTrigger].
  final int? effectiveRemainingDays;

  /// Creates an immutable [EvaluatedPlanItem].
  const EvaluatedPlanItem({
    required this.item,
    required this.status,
    required this.dominantTrigger,
    required this.isPartialBaseline,
    this.kmStatus,
    this.timeStatus,
    this.nextDueKm,
    this.kmElapsed,
    this.remainingKm,
    this.kmProgressRaw,
    this.projectedDaysByKm,
    this.projectedDueDateByKm,
    this.nextDueDateByTime,
    this.remainingDaysByTime,
    this.timeProgressRaw,
    this.effectiveDueDate,
    this.effectiveRemainingDays,
  });

  /// KM progress clamped to `[0.0, 1.0]` for progress bar rendering.
  double? get kmProgressClamped => kmProgressRaw?.clamp(0.0, 1.0).toDouble();

  /// Time progress clamped to `[0.0, 1.0]` for progress bar rendering.
  double? get timeProgressClamped =>
      timeProgressRaw?.clamp(0.0, 1.0).toDouble();

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is EvaluatedPlanItem &&
        other.item == item &&
        other.status == status &&
        other.dominantTrigger == dominantTrigger &&
        other.isPartialBaseline == isPartialBaseline &&
        other.kmStatus == kmStatus &&
        other.timeStatus == timeStatus &&
        other.nextDueKm == nextDueKm &&
        other.kmElapsed == kmElapsed &&
        other.remainingKm == remainingKm &&
        other.kmProgressRaw == kmProgressRaw &&
        other.projectedDaysByKm == projectedDaysByKm &&
        other.projectedDueDateByKm == projectedDueDateByKm &&
        other.nextDueDateByTime == nextDueDateByTime &&
        other.remainingDaysByTime == remainingDaysByTime &&
        other.timeProgressRaw == timeProgressRaw &&
        other.effectiveDueDate == effectiveDueDate &&
        other.effectiveRemainingDays == effectiveRemainingDays;
  }

  @override
  int get hashCode => Object.hash(
    item,
    status,
    dominantTrigger,
    isPartialBaseline,
    kmStatus,
    timeStatus,
    nextDueKm,
    kmElapsed,
    remainingKm,
    kmProgressRaw,
    projectedDaysByKm,
    projectedDueDateByKm,
    nextDueDateByTime,
    remainingDaysByTime,
    timeProgressRaw,
    effectiveDueDate,
    effectiveRemainingDays,
  );

  @override
  String toString() =>
      'EvaluatedPlanItem(id: ${item.id}, status: ${status.wireValue}, '
      'trigger: ${dominantTrigger.wireValue}, remainingKm: $remainingKm, '
      'effectiveRemainingDays: $effectiveRemainingDays)';
}

/// Radar summary for the 120,000 km milestone (auto-advancing by 20,000 km
/// steps after 125,000 km).
class MilestoneRadar {
  /// Target milestone odometer reading (e.g., `120000`, then `140000`, `160000`).
  final int targetKm;

  /// Starting odometer anchor for the progress segment (e.g., `100000`).
  final int baseStartKm;

  /// Current vehicle odometer reading.
  final int currentOdometerKm;

  /// Remaining kilometers until [targetKm] (`0` once reached).
  final int kmToMilestone;

  /// Whether [currentOdometerKm] has reached or passed [targetKm].
  final bool isReached;

  /// Progress within `[baseStartKm, targetKm]`, clamped to `[0.0, 1.0]`.
  final double progress;

  /// Projected arrival calendar date at [targetKm] (today when reached).
  final DateTime projectedArrivalDate;

  /// Active plan items converging on or before `targetKm + kmThreshold`.
  final List<EvaluatedPlanItem> dueForMilestone;

  /// Active critical km-based items lacking a recorded `lastDoneKm` baseline.
  final List<EvaluatedPlanItem> unverifiedCritical;

  /// Creates an immutable [MilestoneRadar].
  const MilestoneRadar({
    required this.targetKm,
    required this.baseStartKm,
    required this.currentOdometerKm,
    required this.kmToMilestone,
    required this.isReached,
    required this.progress,
    required this.projectedArrivalDate,
    required this.dueForMilestone,
    required this.unverifiedCritical,
  });

  /// Total items requiring attention before the milestone.
  int get totalAttentionCount =>
      dueForMilestone.length + unverifiedCritical.length;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is MilestoneRadar &&
        other.targetKm == targetKm &&
        other.baseStartKm == baseStartKm &&
        other.currentOdometerKm == currentOdometerKm &&
        other.kmToMilestone == kmToMilestone &&
        other.isReached == isReached &&
        other.progress == progress &&
        other.projectedArrivalDate == projectedArrivalDate &&
        _listEquals(other.dueForMilestone, dueForMilestone) &&
        _listEquals(other.unverifiedCritical, unverifiedCritical);
  }

  @override
  int get hashCode => Object.hash(
    targetKm,
    baseStartKm,
    currentOdometerKm,
    kmToMilestone,
    isReached,
    progress,
    projectedArrivalDate,
    Object.hashAll(dueForMilestone),
    Object.hashAll(unverifiedCritical),
  );

  @override
  String toString() =>
      'MilestoneRadar(targetKm: $targetKm, kmToMilestone: $kmToMilestone, '
      'isReached: $isReached, progress: $progress, '
      'due: ${dueForMilestone.length}, unverified: ${unverifiedCritical.length})';
}

/// Peru MTC CITV (Revisión Técnica Vehicular) schedule window derived from the
/// last numeric digit of the license plate (`0..9`).
class CitvScheduleInfo {
  /// Last digit of the license plate (`0..9`).
  final int lastDigit;

  /// Calendar month numbers (`1..12`) in the MTC window (1 or 2 months).
  final List<int> months;

  /// Spanish display label for the window (e.g., `'Enero y Febrero'`, `'Octubre'`).
  final String monthRangeLabel;

  /// Whether the reference date's month falls inside [months].
  final bool isCurrentMonthInWindow;

  /// First calendar day of the active or next upcoming MTC window.
  final DateTime windowStartDate;

  /// Last calendar day of the active or next upcoming MTC window.
  final DateTime windowEndDate;

  /// Bi-combustible GLP annual certification advisory for M1 private vehicles.
  final String glpAdvisory;

  /// Creates an immutable [CitvScheduleInfo].
  const CitvScheduleInfo({
    required this.lastDigit,
    required this.months,
    required this.monthRangeLabel,
    required this.isCurrentMonthInWindow,
    required this.windowStartDate,
    required this.windowEndDate,
    required this.glpAdvisory,
  });

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is CitvScheduleInfo &&
        other.lastDigit == lastDigit &&
        _listEquals(other.months, months) &&
        other.monthRangeLabel == monthRangeLabel &&
        other.isCurrentMonthInWindow == isCurrentMonthInWindow &&
        other.windowStartDate == windowStartDate &&
        other.windowEndDate == windowEndDate &&
        other.glpAdvisory == glpAdvisory;
  }

  @override
  int get hashCode => Object.hash(
    lastDigit,
    Object.hashAll(months),
    monthRangeLabel,
    isCurrentMonthInWindow,
    windowStartDate,
    windowEndDate,
    glpAdvisory,
  );

  @override
  String toString() =>
      'CitvScheduleInfo(lastDigit: $lastDigit, label: $monthRangeLabel, '
      'inWindow: $isCurrentMonthInWindow, start: $windowStartDate, end: $windowEndDate)';
}

/// Atomic mutation bundle produced when creating, editing, or deleting a
/// `MaintenanceRecord`.
class RecordSyncResult {
  /// Plan items whose `lastDoneKm` / `lastDoneDate` changed and must be persisted.
  final List<MaintenancePlanItem> updatedPlanItems;

  /// Updated [Vehicle] when odometer advanced, or `null` when unchanged.
  final Vehicle? updatedVehicle;

  /// New maintenance [OdometerLog] when odometer advanced, or `null` when unchanged.
  final OdometerLog? newOdometerLog;

  /// Creates an immutable [RecordSyncResult].
  const RecordSyncResult({
    required this.updatedPlanItems,
    this.updatedVehicle,
    this.newOdometerLog,
  });

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is RecordSyncResult &&
        _listEquals(other.updatedPlanItems, updatedPlanItems) &&
        other.updatedVehicle == updatedVehicle &&
        other.newOdometerLog == newOdometerLog;
  }

  @override
  int get hashCode => Object.hash(
    Object.hashAll(updatedPlanItems),
    updatedVehicle,
    newOdometerLog,
  );

  @override
  String toString() =>
      'RecordSyncResult(updatedPlanItems: ${updatedPlanItems.length}, '
      'updatedVehicle: ${updatedVehicle != null}, '
      'newOdometerLog: ${newOdometerLog != null})';
}

/// Aggregated maintenance cost and lifecycle KPIs for a workspace or single year.
class CostAnalyticsSummary {
  /// Active calendar year filter, or `null` for all-time totals.
  final int? yearFilter;

  /// Sum of `totalCost` across scoped records.
  final double totalSpent;

  /// Sum of `partsCost` across scoped records.
  final double totalPartsCost;

  /// Sum of `laborCost` across scoped records.
  final double totalLaborCost;

  /// Share of total spending spent on parts (`0.0..1.0`).
  final double partsShare;

  /// Share of total spending spent on labor (`0.0..1.0`).
  final double laborShare;

  /// Total spent on preventive records.
  final double preventiveCost;

  /// Total spent on corrective records.
  final double correctiveCost;

  /// Total spent on inspection records.
  final double inspectionCost;

  /// Total spent on legal compliance records (SOAT, CITV).
  final double legalCost;

  /// Total spent per [MaintenanceCategory] (descending by amount).
  final Map<MaintenanceCategory, double> costByCategory;

  /// Total spent per calendar year (descending by year).
  final Map<int, double> annualTotals;

  /// Total spent per `'YYYY-MM'` month key (ascending chronologically).
  final Map<String, double> monthlyTotals;

  /// Number of records in scope.
  final int recordCount;

  /// Average cost per record (`0.0` when [recordCount] is `0`).
  final double averageRecordCost;

  /// Distance spanned (`maxKm - minKm`) across scoped odometer readings & records.
  final int trackedKm;

  /// Cost per kilometer (`round2(totalSpent / trackedKm)`), or `null` when
  /// [trackedKm] `<= 0` or [totalSpent] `<= 0`.
  final double? costPerKm;

  /// Creates an immutable [CostAnalyticsSummary].
  const CostAnalyticsSummary({
    required this.yearFilter,
    required this.totalSpent,
    required this.totalPartsCost,
    required this.totalLaborCost,
    required this.partsShare,
    required this.laborShare,
    required this.preventiveCost,
    required this.correctiveCost,
    required this.inspectionCost,
    required this.legalCost,
    required this.costByCategory,
    required this.annualTotals,
    required this.monthlyTotals,
    required this.recordCount,
    required this.averageRecordCost,
    required this.trackedKm,
    required this.costPerKm,
  });

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is CostAnalyticsSummary &&
        other.yearFilter == yearFilter &&
        other.totalSpent == totalSpent &&
        other.totalPartsCost == totalPartsCost &&
        other.totalLaborCost == totalLaborCost &&
        other.partsShare == partsShare &&
        other.laborShare == laborShare &&
        other.preventiveCost == preventiveCost &&
        other.correctiveCost == correctiveCost &&
        other.inspectionCost == inspectionCost &&
        other.legalCost == legalCost &&
        _mapEquals(other.costByCategory, costByCategory) &&
        _mapEquals(other.annualTotals, annualTotals) &&
        _mapEquals(other.monthlyTotals, monthlyTotals) &&
        other.recordCount == recordCount &&
        other.averageRecordCost == averageRecordCost &&
        other.trackedKm == trackedKm &&
        other.costPerKm == costPerKm;
  }

  @override
  int get hashCode => Object.hash(
    yearFilter,
    totalSpent,
    totalPartsCost,
    totalLaborCost,
    partsShare,
    laborShare,
    preventiveCost,
    correctiveCost,
    inspectionCost,
    legalCost,
    Object.hashAllUnordered(
      costByCategory.entries.map(
        (MapEntry<MaintenanceCategory, double> e) => Object.hash(e.key, e.value),
      ),
    ),
    Object.hashAllUnordered(
      annualTotals.entries.map(
        (MapEntry<int, double> e) => Object.hash(e.key, e.value),
      ),
    ),
    Object.hashAllUnordered(
      monthlyTotals.entries.map(
        (MapEntry<String, double> e) => Object.hash(e.key, e.value),
      ),
    ),
    recordCount,
    averageRecordCost,
    trackedKm,
    costPerKm,
  );

  @override
  String toString() =>
      'CostAnalyticsSummary(yearFilter: $yearFilter, totalSpent: $totalSpent, '
      'recordCount: $recordCount, trackedKm: $trackedKm, costPerKm: $costPerKm)';
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

bool _mapEquals<K, V>(Map<K, V> a, Map<K, V> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (final MapEntry<K, V> entry in a.entries) {
    if (!b.containsKey(entry.key) || b[entry.key] != entry.value) return false;
  }
  return true;
}
