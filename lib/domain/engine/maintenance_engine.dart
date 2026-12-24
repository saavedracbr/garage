import 'dart:math' as math;

import 'package:garage/config/app_constants.dart';
import 'package:garage/domain/engine/engine_models.dart';
import 'package:garage/domain/models/attachment_ref.dart';
import 'package:garage/domain/models/check_item.dart';
import 'package:garage/domain/models/enums.dart';
import 'package:garage/domain/models/maintenance_part.dart';
import 'package:garage/domain/models/maintenance_plan_item.dart';
import 'package:garage/domain/models/maintenance_record.dart';
import 'package:garage/domain/models/odometer_log.dart';
import 'package:garage/domain/models/spare_part_item.dart';
import 'package:garage/domain/models/vehicle.dart';
import 'package:garage/domain/models/workshop.dart';
import 'package:garage/domain/templates/kia_rio_2012_glp_template.dart';

// ---------------------------------------------------------------------------
// 1. DST-Immune Calendar Date Helpers
// ---------------------------------------------------------------------------

/// Strips time-of-day components to midnight, preserving `date.isUtc` unless
/// [utc] is explicitly specified.
DateTime normalizeCalendarDate(DateTime date, {bool? utc}) {
  final bool useUtc = utc ?? date.isUtc;
  return useUtc
      ? DateTime.utc(date.year, date.month, date.day)
      : DateTime(date.year, date.month, date.day);
}

/// Exact signed number of calendar days from [from] to [to], immune to local
/// DST transitions (23h/25h days) and mixed UTC/local inputs.
int calendarDaysBetween(DateTime from, DateTime to) {
  final DateTime fromUtc = DateTime.utc(from.year, from.month, from.day);
  final DateTime toUtc = DateTime.utc(to.year, to.month, to.day);
  return toUtc.difference(fromUtc).inDays;
}

/// Adds [days] calendar days to [date] at exact midnight, immune to local DST
/// shifts while preserving `date.isUtc`.
DateTime addCalendarDays(DateTime date, int days) {
  final DateTime shiftedUtc = DateTime.utc(
    date.year,
    date.month,
    date.day,
  ).add(Duration(days: days));
  return date.isUtc
      ? shiftedUtc
      : DateTime(shiftedUtc.year, shiftedUtc.month, shiftedUtc.day);
}

/// Returns `true` when both [a] and [b] are non-null and share the same
/// `(year, month, day)`.
bool isSameCalendarDay(DateTime? a, DateTime? b) {
  return a != null &&
      b != null &&
      a.year == b.year &&
      a.month == b.month &&
      a.day == b.day;
}

/// Compares two dates strictly by calendar `(year, month, day)`.
int compareCalendarDates(DateTime a, DateTime b) {
  return DateTime.utc(
    a.year,
    a.month,
    a.day,
  ).compareTo(DateTime.utc(b.year, b.month, b.day));
}

/// Adds [months] (positive, zero, or negative) to [date], clamping the day of
/// month to the target month's exact length (including leap years) and
/// preserving `date.isUtc`.
DateTime addMonths(DateTime date, int months) {
  final int totalMonths = (date.year * 12 + (date.month - 1)) + months;
  final int targetYear = totalMonths >= 0
      ? totalMonths ~/ 12
      : ((totalMonths + 1) ~/ 12) - 1;
  final int targetMonth = (totalMonths - targetYear * 12) + 1;
  final int maxDay = DateTime.utc(targetYear, targetMonth + 1, 0).day;
  final int clampedDay = date.day.clamp(1, maxDay);
  return date.isUtc
      ? DateTime.utc(targetYear, targetMonth, clampedDay)
      : DateTime(targetYear, targetMonth, clampedDay);
}

/// Subtracts [months] calendar months from [date].
DateTime subtractMonths(DateTime date, int months) => addMonths(date, -months);

// ---------------------------------------------------------------------------
// 2. Odometer Rate Estimator (`km/día`)
// ---------------------------------------------------------------------------

/// Estimates the vehicle's daily usage rate (`km/día`) from [logs].
///
/// Deduplicates same-day entries by keeping the maximum reading, prefers a
/// [rollingWindowDays] rolling window (default 180d) when at least 2 distinct
/// days fall within it, guards against non-monotonic/decreasing odometer typos,
/// and clamps the result to `[1.0, 500.0]` rounded to 1 decimal place.
OdometerRateResult estimateAvgKmPerDay(
  List<OdometerLog> logs, {
  double defaultKmPerDay = AppConstants.defaultKmPerDay,
  int rollingWindowDays = AppConstants.defaultRollingWindowDays,
}) {
  final double safeDefault =
      (defaultKmPerDay.isFinite &&
          defaultKmPerDay >= AppConstants.minAvgKmPerDay &&
          defaultKmPerDay <= AppConstants.maxAvgKmPerDay)
      ? defaultKmPerDay
      : AppConstants.defaultKmPerDay;
  final int safeWindow = rollingWindowDays < 1
      ? AppConstants.defaultRollingWindowDays
      : rollingWindowDays;

  if (logs.length < 2) {
    return OdometerRateResult(
      kmPerDay: safeDefault,
      isFromLogs: false,
      sampleDays: 0,
      sampleKm: 0,
    );
  }

  // Deduplicate same calendar day keeping maximum odometer reading.
  final Map<DateTime, int> maxKmByDay = <DateTime, int>{};
  for (final OdometerLog log in logs) {
    final DateTime day = DateTime.utc(
      log.date.year,
      log.date.month,
      log.date.day,
    );
    final int? existing = maxKmByDay[day];
    if (existing == null || log.odometerKm > existing) {
      maxKmByDay[day] = log.odometerKm;
    }
  }

  if (maxKmByDay.length < 2) {
    return OdometerRateResult(
      kmPerDay: safeDefault,
      isFromLogs: false,
      sampleDays: 0,
      sampleKm: 0,
    );
  }

  final List<({DateTime day, int km})> daily =
      maxKmByDay.entries
          .map((MapEntry<DateTime, int> e) => (day: e.key, km: e.value))
          .toList()
        ..sort((a, b) => a.day.compareTo(b.day));

  final DateTime latestDay = daily.last.day;
  final List<({DateTime day, int km})> recentWindow = daily
      .where((p) => latestDay.difference(p.day).inDays <= safeWindow)
      .toList();
  final List<({DateTime day, int km})> sample = recentWindow.length >= 2
      ? recentWindow
      : daily;

  int totalKm = 0;
  int totalDays = 0;

  if (sample.last.km > sample.first.km) {
    totalKm = sample.last.km - sample.first.km;
    totalDays = sample.last.day.difference(sample.first.day).inDays;
  } else {
    // Non-monotonic / decreasing endpoints: recover strictly increasing pairs.
    for (int i = 1; i < sample.length; i++) {
      final int deltaKm = sample[i].km - sample[i - 1].km;
      final int deltaDays = sample[i].day
          .difference(sample[i - 1].day)
          .inDays;
      if (deltaKm > 0 && deltaDays > 0) {
        totalKm += deltaKm;
        totalDays += deltaDays;
      }
    }
  }

  if (totalKm <= 0 || totalDays <= 0) {
    return OdometerRateResult(
      kmPerDay: safeDefault,
      isFromLogs: false,
      sampleDays: 0,
      sampleKm: 0,
    );
  }

  final double raw = totalKm / totalDays;
  final double clamped = raw
      .clamp(AppConstants.minAvgKmPerDay, AppConstants.maxAvgKmPerDay)
      .toDouble();
  final double rounded = (clamped * 10.0).roundToDouble() / 10.0;

  return OdometerRateResult(
    kmPerDay: rounded,
    isFromLogs: true,
    sampleDays: totalDays,
    sampleKm: totalKm,
  );
}

// ---------------------------------------------------------------------------
// 3. Dual-Trigger Urgency Evaluation & Priority Sorting
// ---------------------------------------------------------------------------

/// Evaluates a single [MaintenancePlanItem] using dual triggers (`km` and/or
/// `months`, whichever occurs first) with explicit [now] clock injection.
EvaluatedPlanItem evaluatePlanItem(
  MaintenancePlanItem item, {
  required int currentOdometerKm,
  required DateTime now,
  required double avgKmPerDay,
  int kmThreshold = AppConstants.defaultKmThreshold,
  int daysThreshold = AppConstants.defaultDaysThreshold,
}) {
  if (!item.active) {
    return EvaluatedPlanItem(
      item: item,
      status: MaintenanceStatus.inactive,
      dominantTrigger: DominantTrigger.none,
      isPartialBaseline: false,
    );
  }

  final DateTime nowDate = normalizeCalendarDate(now);
  final double safeRate = _sanitizeRate(avgKmPerDay);
  final int safeKmThreshold = kmThreshold < 0 ? 0 : kmThreshold;
  final int safeDaysThreshold = daysThreshold < 0 ? 0 : daysThreshold;

  final bool hasKmRule = item.intervalKm != null && item.intervalKm! > 0;
  final bool hasTimeRule =
      item.intervalMonths != null && item.intervalMonths! > 0;

  MaintenanceStatus? kmStatus;
  int? nextDueKm;
  int? kmElapsed;
  int? remainingKm;
  double? kmProgressRaw;
  int? projectedDaysByKm;
  DateTime? projectedDueDateByKm;

  if (hasKmRule && item.lastDoneKm != null) {
    nextDueKm = item.lastDoneKm! + item.intervalKm!;
    kmElapsed = currentOdometerKm - item.lastDoneKm!;
    remainingKm = nextDueKm - currentOdometerKm;
    kmProgressRaw = kmElapsed / item.intervalKm!;
    projectedDaysByKm = (remainingKm / safeRate).round().clamp(
      -AppConstants.maxProjectedDaysClamp,
      AppConstants.maxProjectedDaysClamp,
    );
    projectedDueDateByKm = addCalendarDays(nowDate, projectedDaysByKm);
    if (remainingKm <= 0) {
      kmStatus = MaintenanceStatus.overdue;
    } else if (remainingKm <= safeKmThreshold) {
      kmStatus = MaintenanceStatus.dueSoon;
    } else {
      kmStatus = MaintenanceStatus.ok;
    }
  }

  MaintenanceStatus? timeStatus;
  DateTime? nextDueDateByTime;
  int? remainingDaysByTime;
  double? timeProgressRaw;

  if (hasTimeRule && item.lastDoneDate != null) {
    final DateTime lastDoneNorm = normalizeCalendarDate(
      item.lastDoneDate!,
      utc: now.isUtc,
    );
    nextDueDateByTime = addMonths(lastDoneNorm, item.intervalMonths!);
    remainingDaysByTime = calendarDaysBetween(nowDate, nextDueDateByTime);
    final int intervalDays = calendarDaysBetween(
      lastDoneNorm,
      nextDueDateByTime,
    );
    final int elapsedDays = calendarDaysBetween(lastDoneNorm, nowDate);
    timeProgressRaw = intervalDays > 0 ? elapsedDays / intervalDays : 0.0;
    if (remainingDaysByTime <= 0) {
      timeStatus = MaintenanceStatus.overdue;
    } else if (remainingDaysByTime <= safeDaysThreshold) {
      timeStatus = MaintenanceStatus.dueSoon;
    } else {
      timeStatus = MaintenanceStatus.ok;
    }
  }

  if (kmStatus == null && timeStatus == null) {
    return EvaluatedPlanItem(
      item: item,
      status: MaintenanceStatus.uninitialized,
      dominantTrigger: DominantTrigger.none,
      isPartialBaseline: false,
    );
  }

  final bool isPartialBaseline =
      hasKmRule && hasTimeRule && ((kmStatus == null) != (timeStatus == null));

  late final MaintenanceStatus combinedStatus;
  late final DominantTrigger dominantTrigger;
  late final DateTime? effectiveDueDate;
  late final int? effectiveRemainingDays;

  if (kmStatus != null && timeStatus == null) {
    combinedStatus = kmStatus;
    dominantTrigger = DominantTrigger.km;
    effectiveDueDate = projectedDueDateByKm;
    effectiveRemainingDays = projectedDaysByKm;
  } else if (kmStatus == null && timeStatus != null) {
    combinedStatus = timeStatus;
    dominantTrigger = DominantTrigger.time;
    effectiveDueDate = nextDueDateByTime;
    effectiveRemainingDays = remainingDaysByTime;
  } else {
    final MaintenanceStatus kmSt = kmStatus!;
    final MaintenanceStatus timeSt = timeStatus!;
    if (kmSt.severityRank > timeSt.severityRank) {
      combinedStatus = kmSt;
      dominantTrigger = DominantTrigger.km;
      effectiveDueDate = projectedDueDateByKm;
      effectiveRemainingDays = projectedDaysByKm;
    } else if (timeSt.severityRank > kmSt.severityRank) {
      combinedStatus = timeSt;
      dominantTrigger = DominantTrigger.time;
      effectiveDueDate = nextDueDateByTime;
      effectiveRemainingDays = remainingDaysByTime;
    } else {
      combinedStatus = kmSt;
      final int kmDays = projectedDaysByKm!;
      final int timeDays = remainingDaysByTime!;
      if (kmDays < timeDays) {
        dominantTrigger = DominantTrigger.km;
        effectiveDueDate = projectedDueDateByKm;
        effectiveRemainingDays = kmDays;
      } else if (timeDays < kmDays) {
        dominantTrigger = DominantTrigger.time;
        effectiveDueDate = nextDueDateByTime;
        effectiveRemainingDays = timeDays;
      } else {
        dominantTrigger = DominantTrigger.both;
        effectiveDueDate = nextDueDateByTime;
        effectiveRemainingDays = timeDays;
      }
    }
  }

  return EvaluatedPlanItem(
    item: item,
    status: combinedStatus,
    dominantTrigger: dominantTrigger,
    isPartialBaseline: isPartialBaseline,
    kmStatus: kmStatus,
    timeStatus: timeStatus,
    nextDueKm: nextDueKm,
    kmElapsed: kmElapsed,
    remainingKm: remainingKm,
    kmProgressRaw: kmProgressRaw,
    projectedDaysByKm: projectedDaysByKm,
    projectedDueDateByKm: projectedDueDateByKm,
    nextDueDateByTime: nextDueDateByTime,
    remainingDaysByTime: remainingDaysByTime,
    timeProgressRaw: timeProgressRaw,
    effectiveDueDate: effectiveDueDate,
    effectiveRemainingDays: effectiveRemainingDays,
  );
}

/// Evaluates all [items] and returns a new deterministically sorted list.
List<EvaluatedPlanItem> evaluateAndSortPlan(
  List<MaintenancePlanItem> items, {
  required int currentOdometerKm,
  required DateTime now,
  required double avgKmPerDay,
  int kmThreshold = AppConstants.defaultKmThreshold,
  int daysThreshold = AppConstants.defaultDaysThreshold,
}) {
  final List<EvaluatedPlanItem> evaluated = items
      .map(
        (MaintenancePlanItem item) => evaluatePlanItem(
          item,
          currentOdometerKm: currentOdometerKm,
          now: now,
          avgKmPerDay: avgKmPerDay,
          kmThreshold: kmThreshold,
          daysThreshold: daysThreshold,
        ),
      )
      .toList();
  return sortEvaluations(evaluated);
}

/// Returns a new deterministically sorted copy of [evaluations] without
/// mutating the caller's list.
List<EvaluatedPlanItem> sortEvaluations(List<EvaluatedPlanItem> evaluations) {
  final List<EvaluatedPlanItem> sorted = List<EvaluatedPlanItem>.of(
    evaluations,
  );
  sorted.sort(_compareEvaluations);
  return sorted;
}

int _compareEvaluations(EvaluatedPlanItem a, EvaluatedPlanItem b) {
  final int statusCmp = a.status.sortRank.compareTo(b.status.sortRank);
  if (statusCmp != 0) return statusCmp;

  switch (a.status) {
    case MaintenanceStatus.overdue:
    case MaintenanceStatus.dueSoon:
      return _chainComparisons(<int>[
        a.item.criticality.sortRank.compareTo(b.item.criticality.sortRank),
        _compareNullableIntAsc(
          a.effectiveRemainingDays,
          b.effectiveRemainingDays,
        ),
        _compareNullableIntAsc(a.remainingKm, b.remainingKm),
        a.item.sortOrder.compareTo(b.item.sortOrder),
        a.item.name.toLowerCase().compareTo(b.item.name.toLowerCase()),
        a.item.id.compareTo(b.item.id),
      ]);
    case MaintenanceStatus.ok:
      return _chainComparisons(<int>[
        _compareNullableIntAsc(
          a.effectiveRemainingDays,
          b.effectiveRemainingDays,
        ),
        _compareNullableIntAsc(a.remainingKm, b.remainingKm),
        a.item.criticality.sortRank.compareTo(b.item.criticality.sortRank),
        a.item.sortOrder.compareTo(b.item.sortOrder),
        a.item.name.toLowerCase().compareTo(b.item.name.toLowerCase()),
        a.item.id.compareTo(b.item.id),
      ]);
    case MaintenanceStatus.uninitialized:
    case MaintenanceStatus.inactive:
      return _chainComparisons(<int>[
        a.item.criticality.sortRank.compareTo(b.item.criticality.sortRank),
        a.item.sortOrder.compareTo(b.item.sortOrder),
        a.item.name.toLowerCase().compareTo(b.item.name.toLowerCase()),
        a.item.id.compareTo(b.item.id),
      ]);
  }
}

int _compareNullableIntAsc(int? a, int? b) {
  if (a == null && b == null) return 0;
  if (a == null) return 1;
  if (b == null) return -1;
  return a.compareTo(b);
}

int _chainComparisons(List<int> comparisons) {
  for (final int c in comparisons) {
    if (c != 0) return c;
  }
  return 0;
}

// ---------------------------------------------------------------------------
// 4. 120,000 km Milestone Radar
// ---------------------------------------------------------------------------

/// Evaluates progress toward the 120,000 km milestone (auto-advancing in
/// 20,000 km steps once the vehicle exceeds 125,000 km).
MilestoneRadar evaluateMilestoneRadar({
  required int currentOdometerKm,
  required DateTime now,
  required double avgKmPerDay,
  required List<EvaluatedPlanItem> evaluatedItems,
  int kmThreshold = AppConstants.defaultKmThreshold,
}) {
  final int targetKm;
  final int baseStartKm;
  if (currentOdometerKm <= AppConstants.milestoneAdvanceCutoffKm) {
    targetKm = AppConstants.milestoneTargetKm;
    baseStartKm = AppConstants.milestoneBaseStartKm;
  } else {
    targetKm =
        ((currentOdometerKm ~/ AppConstants.milestoneStepKm) + 1) *
        AppConstants.milestoneStepKm;
    baseStartKm = targetKm - AppConstants.milestoneStepKm;
  }

  final int kmToMilestone = math.max(0, targetKm - currentOdometerKm);
  final bool isReached = currentOdometerKm >= targetKm;
  final double progress =
      ((currentOdometerKm - baseStartKm) / (targetKm - baseStartKm))
          .clamp(0.0, 1.0)
          .toDouble();

  final double safeRate = _sanitizeRate(avgKmPerDay);
  final int safeKmThreshold = kmThreshold < 0 ? 0 : kmThreshold;
  final DateTime nowDate = normalizeCalendarDate(now);
  final DateTime projectedArrivalDate = isReached
      ? nowDate
      : addCalendarDays(
          nowDate,
          (kmToMilestone / safeRate).round().clamp(
            0,
            AppConstants.maxProjectedDaysClamp,
          ),
        );

  final List<EvaluatedPlanItem> activeItems = evaluatedItems
      .where(
        (EvaluatedPlanItem e) =>
            e.item.active && e.status != MaintenanceStatus.inactive,
      )
      .toList();

  final List<EvaluatedPlanItem> dueForMilestone = sortEvaluations(
    activeItems
        .where(
          (EvaluatedPlanItem e) =>
              e.nextDueKm != null && e.nextDueKm! <= targetKm + safeKmThreshold,
        )
        .toList(),
  );

  final List<EvaluatedPlanItem> unverifiedCritical = sortEvaluations(
    activeItems
        .where((EvaluatedPlanItem e) {
          final MaintenancePlanItem item = e.item;
          if (item.lastDoneKm != null) return false;
          if (item.intervalKm == null || item.intervalKm! <= 0) return false;
          return item.criticality == Criticality.high ||
              (item.templateKey != null &&
                  KiaRio2012GlpTemplate.milestone120kCriticalKeys.contains(
                    item.templateKey,
                  ));
        })
        .toList(),
  );

  return MilestoneRadar(
    targetKm: targetKm,
    baseStartKm: baseStartKm,
    currentOdometerKm: currentOdometerKm,
    kmToMilestone: kmToMilestone,
    isReached: isReached,
    progress: progress,
    projectedArrivalDate: projectedArrivalDate,
    dueForMilestone: List<EvaluatedPlanItem>.unmodifiable(dueForMilestone),
    unverifiedCritical: List<EvaluatedPlanItem>.unmodifiable(
      unverifiedCritical,
    ),
  );
}

// ---------------------------------------------------------------------------
// 5. Peru MTC CITV Schedule Helper (Official 0..9 Plate Last Digit Mapping)
// ---------------------------------------------------------------------------

const Map<int, ({List<int> months, String label})> _mtcCitvSchedule =
    <int, ({List<int> months, String label})>{
      0: (months: <int>[1, 2], label: 'Enero y Febrero'),
      1: (months: <int>[3], label: 'Marzo'),
      2: (months: <int>[4], label: 'Abril'),
      3: (months: <int>[5], label: 'Mayo'),
      4: (months: <int>[6], label: 'Junio'),
      5: (months: <int>[7, 8], label: 'Julio y Agosto'),
      6: (months: <int>[9], label: 'Septiembre'),
      7: (months: <int>[10], label: 'Octubre'),
      8: (months: <int>[11], label: 'Noviembre'),
      9: (months: <int>[12], label: 'Diciembre'),
    };

const String _citvGlpAdvisory =
    'Vehículo bi-combustible GLP (M1 particular): requiere Certificación Anual GLP vigente como requisito indispensable para aprobar el CITV.';

/// Resolves the Peru MTC CITV inspection window from the last numeric digit of
/// [plate], or returns `null` if [plate] is blank or does not end in `0..9`.
CitvScheduleInfo? citvScheduleForPlate(String? plate, DateTime now) {
  if (plate == null) return null;
  final String trimmed = plate.trim();
  if (trimmed.isEmpty) return null;

  final int lastCodeUnit = trimmed.codeUnitAt(trimmed.length - 1);
  if (lastCodeUnit < 0x30 || lastCodeUnit > 0x39) return null;

  final int lastDigit = lastCodeUnit - 0x30;
  final ({List<int> months, String label}) entry = _mtcCitvSchedule[lastDigit]!;
  final List<int> months = entry.months;
  final bool inWindow = months.contains(now.month);
  final int targetYear = now.month <= months.last ? now.year : now.year + 1;
  final int lastDayOfEndMonth = DateTime.utc(
    targetYear,
    months.last + 1,
    0,
  ).day;

  final DateTime windowStartDate = now.isUtc
      ? DateTime.utc(targetYear, months.first, 1)
      : DateTime(targetYear, months.first, 1);
  final DateTime windowEndDate = now.isUtc
      ? DateTime.utc(targetYear, months.last, lastDayOfEndMonth)
      : DateTime(targetYear, months.last, lastDayOfEndMonth);

  return CitvScheduleInfo(
    lastDigit: lastDigit,
    months: List<int>.unmodifiable(months),
    monthRangeLabel: entry.label,
    isCurrentMonthInWindow: inWindow,
    windowStartDate: windowStartDate,
    windowEndDate: windowEndDate,
    glpAdvisory: _citvGlpAdvisory,
  );
}

// ---------------------------------------------------------------------------
// 6. Record Prefill & Atomic Plan / Odometer Synchronization
// ---------------------------------------------------------------------------

/// Builds a prefilled draft [MaintenanceRecord] from a [MaintenancePlanItem]
/// and current [Vehicle] odometer for 1-tap "Marcar como realizado".
MaintenanceRecord prefillRecordFromPlanItem(
  MaintenancePlanItem item,
  Vehicle vehicle,
  DateTime now, {
  String id = '',
}) {
  final MaintenanceRecordType recordType = switch (item.actionType) {
    MaintenanceActionType.legal => MaintenanceRecordType.legal,
    MaintenanceActionType.inspect => MaintenanceRecordType.inspection,
    MaintenanceActionType.replace ||
    MaintenanceActionType.service => MaintenanceRecordType.preventive,
  };
  final DateTime utcNow = now.toUtc();
  return MaintenanceRecord.create(
    id: id,
    date: normalizeCalendarDate(now),
    odometerKm: vehicle.currentOdometerKm,
    type: recordType,
    category: item.category,
    title: item.name,
    linkedPlanItemIds: <String>[item.id],
    createdAt: utcNow,
    updatedAt: utcNow,
  );
}

/// Computes plan item updates and optional forward-only vehicle odometer
/// advancement when creating [newRecord].
RecordSyncResult syncOnRecordCreate({
  required MaintenanceRecord newRecord,
  required Vehicle vehicle,
  required List<MaintenancePlanItem> planItems,
  required List<OdometerLog> existingOdometerLogs,
  required DateTime now,
  required String newOdometerLogId,
  double defaultKmPerDay = AppConstants.defaultKmPerDay,
  int rollingWindowDays = AppConstants.defaultRollingWindowDays,
}) {
  final DateTime utcNow = now.toUtc();
  final DateTime recordDateUtc = normalizeCalendarDate(
    newRecord.date,
    utc: true,
  );
  final Map<String, MaintenancePlanItem> planById =
      <String, MaintenancePlanItem>{
        for (final MaintenancePlanItem item in planItems) item.id: item,
      };

  final List<MaintenancePlanItem> updatedPlanItems = <MaintenancePlanItem>[];
  final Set<String> seenIds = <String>{};
  for (final String planId in newRecord.linkedPlanItemIds) {
    if (!seenIds.add(planId)) continue;
    final MaintenancePlanItem? item = planById[planId];
    if (item == null) continue;
    if (_isRecordNewerOrEqual(newRecord, item.lastDoneDate, item.lastDoneKm) &&
        (item.lastDoneKm != newRecord.odometerKm ||
            !isSameCalendarDay(item.lastDoneDate, newRecord.date))) {
      updatedPlanItems.add(
        item.copyWith(
          lastDoneKm: newRecord.odometerKm,
          lastDoneDate: recordDateUtc,
          updatedAt: utcNow,
        ),
      );
    }
  }

  final ({Vehicle? vehicle, OdometerLog? log}) odoUpdate =
      _advanceOdometerIfHigher(
        record: newRecord,
        vehicle: vehicle,
        existingOdometerLogs: existingOdometerLogs,
        now: utcNow,
        newOdometerLogId: newOdometerLogId,
        defaultKmPerDay: defaultKmPerDay,
        rollingWindowDays: rollingWindowDays,
      );

  return RecordSyncResult(
    updatedPlanItems: List<MaintenancePlanItem>.unmodifiable(updatedPlanItems),
    updatedVehicle: odoUpdate.vehicle,
    newOdometerLog: odoUpdate.log,
  );
}

/// Computes plan item updates/reversions and forward-only vehicle odometer
/// advancement when editing [oldRecord] into [newRecord].
RecordSyncResult syncOnRecordUpdate({
  required MaintenanceRecord oldRecord,
  required MaintenanceRecord newRecord,
  required Vehicle vehicle,
  required List<MaintenancePlanItem> planItems,
  required List<MaintenanceRecord> existingRecords,
  required List<OdometerLog> existingOdometerLogs,
  required DateTime now,
  required String newOdometerLogId,
  double defaultKmPerDay = AppConstants.defaultKmPerDay,
  int rollingWindowDays = AppConstants.defaultRollingWindowDays,
}) {
  final DateTime utcNow = now.toUtc();
  final DateTime newRecordDateUtc = normalizeCalendarDate(
    newRecord.date,
    utc: true,
  );

  final List<MaintenanceRecord> effectiveRecords = <MaintenanceRecord>[
    ...existingRecords.where(
      (MaintenanceRecord r) => r.id != oldRecord.id && r.id != newRecord.id,
    ),
    newRecord,
  ];

  final Map<String, MaintenancePlanItem> planById =
      <String, MaintenancePlanItem>{
        for (final MaintenancePlanItem item in planItems) item.id: item,
      };
  final Set<String> oldLinkedSet = oldRecord.linkedPlanItemIds.toSet();
  final Set<String> newLinkedSet = newRecord.linkedPlanItemIds.toSet();
  final Set<String> affectedIds = <String>{
    ...oldLinkedSet,
    ...newLinkedSet,
  };

  final List<MaintenancePlanItem> updatedPlanItems = <MaintenancePlanItem>[];
  for (final String planId in affectedIds) {
    final MaintenancePlanItem? item = planById[planId];
    if (item == null) continue;

    final bool oldWasSource =
        oldLinkedSet.contains(planId) && _matchesRecord(item, oldRecord);
    final bool isStillLinked = newLinkedSet.contains(planId);

    if (!isStillLinked) {
      if (!oldWasSource) continue;
      final MaintenanceRecord? latest = _latestRecordForPlan(
        planId,
        effectiveRecords,
      );
      if (latest == null) {
        updatedPlanItems.add(
          item.copyWith(
            clearLastDoneKm: true,
            clearLastDoneDate: true,
            updatedAt: utcNow,
          ),
        );
      } else if (item.lastDoneKm != latest.odometerKm ||
          !isSameCalendarDay(item.lastDoneDate, latest.date)) {
        updatedPlanItems.add(
          item.copyWith(
            lastDoneKm: latest.odometerKm,
            lastDoneDate: normalizeCalendarDate(latest.date, utc: true),
            updatedAt: utcNow,
          ),
        );
      }
    } else if (oldWasSource) {
      final MaintenanceRecord? latest = _latestRecordForPlan(
        planId,
        effectiveRecords,
      );
      if (latest == null) {
        updatedPlanItems.add(
          item.copyWith(
            clearLastDoneKm: true,
            clearLastDoneDate: true,
            updatedAt: utcNow,
          ),
        );
      } else if (item.lastDoneKm != latest.odometerKm ||
          !isSameCalendarDay(item.lastDoneDate, latest.date)) {
        updatedPlanItems.add(
          item.copyWith(
            lastDoneKm: latest.odometerKm,
            lastDoneDate: normalizeCalendarDate(latest.date, utc: true),
            updatedAt: utcNow,
          ),
        );
      }
    } else {
      if (_isRecordNewerOrEqual(newRecord, item.lastDoneDate, item.lastDoneKm) &&
          (item.lastDoneKm != newRecord.odometerKm ||
              !isSameCalendarDay(item.lastDoneDate, newRecord.date))) {
        updatedPlanItems.add(
          item.copyWith(
            lastDoneKm: newRecord.odometerKm,
            lastDoneDate: newRecordDateUtc,
            updatedAt: utcNow,
          ),
        );
      }
    }
  }

  final ({Vehicle? vehicle, OdometerLog? log}) odoUpdate =
      _advanceOdometerIfHigher(
        record: newRecord,
        vehicle: vehicle,
        existingOdometerLogs: existingOdometerLogs,
        now: utcNow,
        newOdometerLogId: newOdometerLogId,
        defaultKmPerDay: defaultKmPerDay,
        rollingWindowDays: rollingWindowDays,
      );

  return RecordSyncResult(
    updatedPlanItems: List<MaintenancePlanItem>.unmodifiable(updatedPlanItems),
    updatedVehicle: odoUpdate.vehicle,
    newOdometerLog: odoUpdate.log,
  );
}

/// Computes plan item reversions when deleting [deletedRecord]. Never regresses
/// the vehicle odometer.
RecordSyncResult syncOnRecordDelete({
  required MaintenanceRecord deletedRecord,
  required List<MaintenancePlanItem> planItems,
  required List<MaintenanceRecord> remainingRecords,
  required DateTime now,
}) {
  final DateTime utcNow = now.toUtc();
  final List<MaintenanceRecord> effectiveRemaining = remainingRecords
      .where((MaintenanceRecord r) => r.id != deletedRecord.id)
      .toList();
  final Map<String, MaintenancePlanItem> planById =
      <String, MaintenancePlanItem>{
        for (final MaintenancePlanItem item in planItems) item.id: item,
      };

  final List<MaintenancePlanItem> revertedPlanItems = <MaintenancePlanItem>[];
  final Set<String> seenIds = <String>{};
  for (final String planId in deletedRecord.linkedPlanItemIds) {
    if (!seenIds.add(planId)) continue;
    final MaintenancePlanItem? item = planById[planId];
    if (item == null) continue;
    if (!_matchesRecord(item, deletedRecord)) continue;

    final MaintenanceRecord? latest = _latestRecordForPlan(
      planId,
      effectiveRemaining,
    );
    if (latest == null) {
      revertedPlanItems.add(
        item.copyWith(
          clearLastDoneKm: true,
          clearLastDoneDate: true,
          updatedAt: utcNow,
        ),
      );
    } else if (item.lastDoneKm != latest.odometerKm ||
        !isSameCalendarDay(item.lastDoneDate, latest.date)) {
      revertedPlanItems.add(
        item.copyWith(
          lastDoneKm: latest.odometerKm,
          lastDoneDate: normalizeCalendarDate(latest.date, utc: true),
          updatedAt: utcNow,
        ),
      );
    }
  }

  return RecordSyncResult(
    updatedPlanItems: List<MaintenancePlanItem>.unmodifiable(revertedPlanItems),
  );
}

bool _isRecordNewerOrEqual(
  MaintenanceRecord record,
  DateTime? currentDate,
  int? currentKm,
) {
  if (currentDate == null) {
    return currentKm == null || record.odometerKm >= currentKm;
  }
  final int dateCmp = compareCalendarDates(record.date, currentDate);
  if (dateCmp > 0) return true;
  if (dateCmp < 0) return false;
  return currentKm == null || record.odometerKm >= currentKm;
}

bool _matchesRecord(MaintenancePlanItem item, MaintenanceRecord record) {
  return isSameCalendarDay(item.lastDoneDate, record.date) &&
      item.lastDoneKm == record.odometerKm;
}

MaintenanceRecord? _latestRecordForPlan(
  String planId,
  List<MaintenanceRecord> records,
) {
  MaintenanceRecord? best;
  for (final MaintenanceRecord record in records) {
    if (!record.linkedPlanItemIds.contains(planId)) continue;
    if (best == null || _compareRecordsChronologically(record, best) > 0) {
      best = record;
    }
  }
  return best;
}

int _compareRecordsChronologically(MaintenanceRecord a, MaintenanceRecord b) {
  final int dateCmp = compareCalendarDates(a.date, b.date);
  if (dateCmp != 0) return dateCmp;
  final int kmCmp = a.odometerKm.compareTo(b.odometerKm);
  if (kmCmp != 0) return kmCmp;
  final int createdCmp = a.createdAt.toUtc().compareTo(b.createdAt.toUtc());
  if (createdCmp != 0) return createdCmp;
  return a.id.compareTo(b.id);
}

({Vehicle? vehicle, OdometerLog? log}) _advanceOdometerIfHigher({
  required MaintenanceRecord record,
  required Vehicle vehicle,
  required List<OdometerLog> existingOdometerLogs,
  required DateTime now,
  required String newOdometerLogId,
  required double defaultKmPerDay,
  required int rollingWindowDays,
}) {
  if (record.odometerKm <= vehicle.currentOdometerKm) {
    return (vehicle: null, log: null);
  }
  final OdometerLog newLog = OdometerLog(
    id: newOdometerLogId,
    date: normalizeCalendarDate(record.date, utc: true),
    odometerKm: record.odometerKm,
    source: OdometerLogSource.maintenance,
    createdAt: now,
  );
  final OdometerRateResult rate = estimateAvgKmPerDay(
    <OdometerLog>[...existingOdometerLogs, newLog],
    defaultKmPerDay: defaultKmPerDay,
    rollingWindowDays: rollingWindowDays,
  );
  final DateTime nextLastOdometerDate =
      compareCalendarDates(record.date, vehicle.lastOdometerDate) >= 0
      ? normalizeCalendarDate(
          record.date,
          utc: vehicle.lastOdometerDate.isUtc,
        )
      : vehicle.lastOdometerDate;
  final Vehicle updatedVehicle = vehicle.copyWith(
    currentOdometerKm: record.odometerKm,
    lastOdometerDate: nextLastOdometerDate,
    avgKmPerDay: rate.kmPerDay,
    updatedAt: now,
  );
  return (vehicle: updatedVehicle, log: newLog);
}

/// Recalculates vehicle `currentOdometerKm`, `lastOdometerDate`, and `avgKmPerDay`
/// after editing or deleting an [OdometerLog].
Vehicle recalculateVehicleFromOdometerLogs({
  required Vehicle vehicle,
  required List<OdometerLog> remainingLogs,
  required double defaultKmPerDay,
  required DateTime now,
  int rollingWindowDays = AppConstants.defaultRollingWindowDays,
}) {
  final OdometerRateResult rate = estimateAvgKmPerDay(
    remainingLogs,
    defaultKmPerDay: defaultKmPerDay,
    rollingWindowDays: rollingWindowDays,
  );
  if (remainingLogs.isEmpty) {
    return vehicle.copyWith(avgKmPerDay: rate.kmPerDay, updatedAt: now.toUtc());
  }
  final List<OdometerLog> sorted = List<OdometerLog>.of(remainingLogs)
    ..sort((OdometerLog a, OdometerLog b) {
      final int d = compareCalendarDates(b.date, a.date);
      if (d != 0) return d;
      final int k = b.odometerKm.compareTo(a.odometerKm);
      if (k != 0) return k;
      return a.id.compareTo(b.id);
    });
  final OdometerLog latest = sorted.first;
  return vehicle.copyWith(
    currentOdometerKm: latest.odometerKm,
    lastOdometerDate: normalizeCalendarDate(
      latest.date,
      utc: vehicle.lastOdometerDate.isUtc,
    ),
    avgKmPerDay: rate.kmPerDay,
    updatedAt: now.toUtc(),
  );
}

/// Builds a prefilled [MaintenanceRecord] draft from a pending [CheckItem].
MaintenanceRecord prefillRecordFromCheckItem(
  CheckItem item,
  Vehicle vehicle,
  DateTime now, {
  String id = '',
}) {
  final DateTime utcNow = now.toUtc();
  return MaintenanceRecord.create(
    id: id,
    date: normalizeCalendarDate(now),
    odometerKm: vehicle.currentOdometerKm,
    type: MaintenanceRecordType.corrective,
    category: item.category,
    title: item.title,
    notes: item.notes,
    createdAt: utcNow,
    updatedAt: utcNow,
  );
}

/// Duplicates an existing [MaintenanceRecord] as a new draft dated today at the
/// current odometer (clearing attachments so receipts aren't copied accidentally).
MaintenanceRecord duplicateRecordDraft(
  MaintenanceRecord source,
  Vehicle vehicle,
  DateTime now,
) {
  final DateTime utcNow = now.toUtc();
  return MaintenanceRecord.create(
    id: '',
    date: normalizeCalendarDate(now),
    odometerKm: vehicle.currentOdometerKm,
    type: source.type,
    category: source.category,
    title: source.title,
    workshop: source.workshop,
    laborCost: source.laborCost,
    parts: source.parts,
    linkedPlanItemIds: source.linkedPlanItemIds,
    notes: source.notes,
    attachments: const <AttachmentRef>[],
    createdAt: utcNow,
    updatedAt: utcNow,
  );
}

/// Collects unique workshop names sorted with favorites first for autocomplete.
List<String> extractWorkshopSuggestions(
  List<MaintenanceRecord> records,
  List<Workshop> workshops,
) {
  final Set<String> seen = <String>{};
  final List<String> results = <String>[];
  final List<Workshop> orderedShops = List<Workshop>.of(workshops)
    ..sort((Workshop a, Workshop b) {
      if (a.isFavorite != b.isFavorite) return a.isFavorite ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
  for (final Workshop shop in orderedShops) {
    final String name = shop.name.trim();
    if (name.isNotEmpty && seen.add(name.toLowerCase())) {
      results.add(name);
    }
  }
  for (final MaintenanceRecord rec in records) {
    final String name = rec.workshop.trim();
    if (name.isNotEmpty && seen.add(name.toLowerCase())) {
      results.add(name);
    }
  }
  return results;
}

/// Collects unique frequent part suggestions combining recorded history & catalog.
List<MaintenancePart> extractFrequentParts(
  List<MaintenanceRecord> records,
  List<SparePartItem> catalog,
) {
  final Map<String, MaintenancePart> byKey = <String, MaintenancePart>{};
  for (final MaintenanceRecord rec in records) {
    for (final MaintenancePart part in rec.parts) {
      final String key = part.name.trim().toLowerCase();
      if (key.isNotEmpty && !byKey.containsKey(key)) {
        byKey[key] = part;
      }
    }
  }
  for (final SparePartItem item in catalog) {
    final String key = item.name.trim().toLowerCase();
    if (key.isNotEmpty && !byKey.containsKey(key)) {
      byKey[key] = item.toMaintenancePart();
    }
  }
  return byKey.values.toList(growable: false);
}

// ---------------------------------------------------------------------------
// 7. Cost & Lifecycle Analytics
// ---------------------------------------------------------------------------

/// Computes total spending, splits (parts vs labor, record type, category),
/// annual/monthly series, tracked distance, and null-safe `S//km`.
CostAnalyticsSummary computeCostAnalytics({
  required List<MaintenanceRecord> records,
  required List<OdometerLog> odometerLogs,
  int? yearFilter,
}) {
  final List<MaintenanceRecord> scopedRecords = yearFilter == null
      ? records
      : records
            .where((MaintenanceRecord r) => r.date.year == yearFilter)
            .toList();
  final List<OdometerLog> scopedLogs = yearFilter == null
      ? odometerLogs
      : odometerLogs
            .where((OdometerLog l) => l.date.year == yearFilter)
            .toList();

  double partsSum = 0.0;
  double laborSum = 0.0;
  double totalSum = 0.0;
  double preventiveSum = 0.0;
  double correctiveSum = 0.0;
  double inspectionSum = 0.0;
  double legalSum = 0.0;

  final Map<MaintenanceCategory, double> categoryAccum =
      <MaintenanceCategory, double>{};
  final Map<int, double> annualAccum = <int, double>{};
  final Map<String, double> monthlyAccum = <String, double>{};

  double finiteNonNegativeOrZero(double value) =>
      (value.isFinite && value > 0.0) ? value : 0.0;
  double safeRound2(double value) {
    if (!value.isFinite) return 0.0;
    final double r = round2(value);
    return r.isFinite ? r : 0.0;
  }

  for (final MaintenanceRecord r in scopedRecords) {
    final bool hasValidTotal = r.totalCost.isFinite && r.totalCost >= 0.0;
    final double pCost = hasValidTotal
        ? finiteNonNegativeOrZero(r.partsCost)
        : 0.0;
    final double lCost = hasValidTotal
        ? finiteNonNegativeOrZero(r.laborCost)
        : 0.0;
    final double tCost = hasValidTotal
        ? finiteNonNegativeOrZero(r.totalCost)
        : 0.0;

    partsSum += pCost;
    laborSum += lCost;
    totalSum += tCost;

    switch (r.type) {
      case MaintenanceRecordType.preventive:
        preventiveSum += tCost;
      case MaintenanceRecordType.corrective:
        correctiveSum += tCost;
      case MaintenanceRecordType.inspection:
        inspectionSum += tCost;
      case MaintenanceRecordType.legal:
        legalSum += tCost;
    }

    categoryAccum[r.category] = (categoryAccum[r.category] ?? 0.0) + tCost;
    annualAccum[r.date.year] = (annualAccum[r.date.year] ?? 0.0) + tCost;
    final String monthKey =
        '${r.date.year.toString().padLeft(4, '0')}-${r.date.month.toString().padLeft(2, '0')}';
    monthlyAccum[monthKey] = (monthlyAccum[monthKey] ?? 0.0) + tCost;
  }

  final double totalPartsCost = safeRound2(partsSum);
  final double totalLaborCost = safeRound2(laborSum);
  final double totalSpent = safeRound2(totalSum);

  final double partsShare;
  final double laborShare;
  if (totalSpent <= 0.0 ||
      !totalSpent.isFinite ||
      (totalPartsCost <= 0.0 && totalLaborCost <= 0.0)) {
    partsShare = 0.0;
    laborShare = 0.0;
  } else {
    final double combined = totalPartsCost + totalLaborCost;
    final double p;
    final double l;
    final double denom;
    if (!combined.isFinite) {
      p = totalPartsCost * 0.5;
      l = totalLaborCost * 0.5;
      final double t = totalSpent * 0.5;
      denom = math.max(t, p + l);
    } else {
      p = totalPartsCost;
      l = totalLaborCost;
      denom = math.max(totalSpent, combined);
    }
    final double rawParts = (denom > 0.0 && denom.isFinite) ? (p / denom) : 0.0;
    partsShare = rawParts.isFinite ? rawParts.clamp(0.0, 1.0).toDouble() : 0.0;
    final double rawLabor = (denom > 0.0 && denom.isFinite) ? (l / denom) : 0.0;
    final double maxLabor = math.max(0.0, 1.0 - partsShare);
    laborShare =
        rawLabor.isFinite ? rawLabor.clamp(0.0, maxLabor).toDouble() : 0.0;
  }

  final List<MapEntry<MaintenanceCategory, double>> sortedCategories =
      categoryAccum.entries
          .map(
            (MapEntry<MaintenanceCategory, double> e) =>
                MapEntry<MaintenanceCategory, double>(
                  e.key,
                  safeRound2(e.value),
                ),
          )
          .toList()
        ..sort((a, b) {
          final int amtCmp = b.value.compareTo(a.value);
          return amtCmp != 0 ? amtCmp : a.key.index.compareTo(b.key.index);
        });

  final List<MapEntry<int, double>> sortedAnnual =
      annualAccum.entries
          .map(
            (MapEntry<int, double> e) =>
                MapEntry<int, double>(e.key, safeRound2(e.value)),
          )
          .toList()
        ..sort((a, b) => b.key.compareTo(a.key));

  final List<MapEntry<String, double>> sortedMonthly =
      monthlyAccum.entries
          .map(
            (MapEntry<String, double> e) =>
                MapEntry<String, double>(e.key, safeRound2(e.value)),
          )
          .toList()
        ..sort((a, b) => a.key.compareTo(b.key));

  final int recordCount = scopedRecords.length;
  final double averageRecordCost = (recordCount == 0 || !totalSpent.isFinite)
      ? 0.0
      : safeRound2(totalSpent / recordCount);

  final List<int> kmSamples = <int>[
    for (final OdometerLog l in scopedLogs) l.odometerKm,
    for (final MaintenanceRecord r in scopedRecords) r.odometerKm,
  ];
  int trackedKm = 0;
  if (kmSamples.length >= 2) {
    int minKm = kmSamples.first;
    int maxKm = kmSamples.first;
    for (final int km in kmSamples) {
      if (km < minKm) minKm = km;
      if (km > maxKm) maxKm = km;
    }
    trackedKm = math.max(0, maxKm - minKm);
  }

  final double? rawCostPerKm =
      (trackedKm > 0 && totalSpent.isFinite && totalSpent > 0)
      ? round2(totalSpent / trackedKm)
      : null;
  final double? costPerKm = (rawCostPerKm != null && rawCostPerKm.isFinite)
      ? rawCostPerKm
      : null;

  return CostAnalyticsSummary(
    yearFilter: yearFilter,
    totalSpent: totalSpent,
    totalPartsCost: totalPartsCost,
    totalLaborCost: totalLaborCost,
    partsShare: partsShare,
    laborShare: laborShare,
    preventiveCost: safeRound2(preventiveSum),
    correctiveCost: safeRound2(correctiveSum),
    inspectionCost: safeRound2(inspectionSum),
    legalCost: safeRound2(legalSum),
    costByCategory: Map<MaintenanceCategory, double>.unmodifiable(
      Map<MaintenanceCategory, double>.fromEntries(sortedCategories),
    ),
    annualTotals: Map<int, double>.unmodifiable(
      Map<int, double>.fromEntries(sortedAnnual),
    ),
    monthlyTotals: Map<String, double>.unmodifiable(
      Map<String, double>.fromEntries(sortedMonthly),
    ),
    recordCount: recordCount,
    averageRecordCost: averageRecordCost,
    trackedKm: trackedKm,
    costPerKm: costPerKm,
  );
}

// ---------------------------------------------------------------------------
// 8. Pure-Dart Peru Formatters & Part Cost Helpers (Zero `intl`, Zero Flutter)
// ---------------------------------------------------------------------------

/// Computes `round2(quantity * unitCost)` for an itemized part line.
double calculatePartSubtotal(double quantity, double unitCost) =>
    MaintenancePart.computeSubtotal(quantity, unitCost);

/// Computes the sum of all part subtotals rounded to 2 decimal places.
double calculatePartsCost(List<MaintenancePart> parts) =>
    MaintenanceRecord.computePartsCost(parts);

/// Computes `round2(laborCost + partsCost)`.
double calculateTotalCost(double laborCost, double partsCost) =>
    MaintenanceRecord.computeTotalCost(
      laborCost: laborCost,
      partsCost: partsCost,
    );

/// Formats a monetary amount in Peru convention (`S/ 1,300.00`, `-S/ 45.50`,
/// `$ 45.00`). Non-finite inputs safely format as `0.00`. Extreme magnitudes
/// (`>= 1e20`) format cleanly via `toString()` without corrupting scientific
/// notation exponents.
String formatPen(
  double amount, {
  String currency = AppConstants.defaultCurrency,
  bool includeSymbol = true,
}) {
  if (!amount.isFinite) {
    const String zero = '0.00';
    return includeSymbol
        ? '${AppConstants.currencySymbolFor(currency)} $zero'
        : zero;
  }
  final double absRaw = amount.abs();
  final bool isNegative;
  final String formatted;
  if (absRaw >= 1e20) {
    isNegative = amount < 0;
    formatted = absRaw.toString();
  } else {
    final double safe = round2(amount);
    isNegative = safe < 0;
    final double absValue = safe.abs();
    final String fixed = absValue.toStringAsFixed(2);
    final int dotIndex = fixed.indexOf('.');
    final String intPart =
        dotIndex >= 0 ? fixed.substring(0, dotIndex) : fixed;
    final String decPart = dotIndex >= 0 ? fixed.substring(dotIndex + 1) : '00';
    formatted = '${_groupThousands(intPart)}.$decPart';
  }

  if (!includeSymbol) {
    return isNegative ? '-$formatted' : formatted;
  }
  final String symbol = AppConstants.currencySymbolFor(currency);
  return isNegative ? '-$symbol $formatted' : '$symbol $formatted';
}

/// Formats an integer odometer/distance reading in Peru convention (`116,000 km`).
String formatKm(
  int km, {
  bool includeUnit = true,
  String unit = AppConstants.defaultDistanceUnit,
}) {
  final bool isNegative = km < 0;
  final String raw = km.toString();
  final String digits = isNegative ? raw.substring(1) : raw;
  final String grouped = _groupThousands(digits);
  final String signed = isNegative ? '-$grouped' : grouped;
  return includeUnit ? '$signed $unit' : signed;
}

/// Formats cost per distance unit (`S/ 0.22/km`), returning [emptyPlaceholder]
/// (`'N/D'`) when [costPerKm] is `null` or non-finite.
String formatCostPerKm(
  double? costPerKm, {
  String currency = AppConstants.defaultCurrency,
  String distanceUnit = AppConstants.defaultDistanceUnit,
  String emptyPlaceholder = 'N/D',
}) {
  if (costPerKm == null || !costPerKm.isFinite) {
    return emptyPlaceholder;
  }
  return '${formatPen(costPerKm, currency: currency)}/$distanceUnit';
}

/// Formats a calendar date in Peru `dd/MM/yyyy` convention without timezone shift.
String formatDatePe(DateTime date) {
  final String dd = date.day.toString().padLeft(2, '0');
  final String mm = date.month.toString().padLeft(2, '0');
  final String yyyy = date.year.toString().padLeft(4, '0');
  return '$dd/$mm/$yyyy';
}

/// Formats an instant in `America/Lima` (`UTC-05:00`, no DST) as `dd/MM/yyyy HH:mm`.
String formatDateTimeLima(DateTime instant) {
  final DateTime lima = instant.toUtc().add(
    const Duration(hours: AppConstants.timezoneUtcOffsetHours),
  );
  final String dd = lima.day.toString().padLeft(2, '0');
  final String mm = lima.month.toString().padLeft(2, '0');
  final String yyyy = lima.year.toString().padLeft(4, '0');
  final String hh = lima.hour.toString().padLeft(2, '0');
  final String min = lima.minute.toString().padLeft(2, '0');
  return '$dd/$mm/$yyyy $hh:$min';
}

/// Formats a part quantity concisely (`4.0 -> '4'`, `3.6 -> '3.6'`, `3.75 -> '3.75'`).
String formatQuantity(double quantity) {
  if (!quantity.isFinite) return '0';
  final double rounded = round2(quantity);
  if (!rounded.isFinite) return '0';
  if (rounded == rounded.truncateToDouble()) {
    return rounded.abs() < 1e20
        ? rounded.toStringAsFixed(0)
        : rounded.toString();
  }
  final String fixed = rounded.toStringAsFixed(2);
  if (fixed.endsWith('0')) {
    return fixed.substring(0, fixed.length - 1);
  }
  return fixed;
}

double _sanitizeRate(double rate) {
  if (!rate.isFinite || rate <= 0) {
    return AppConstants.defaultKmPerDay;
  }
  return rate
      .clamp(AppConstants.minAvgKmPerDay, AppConstants.maxAvgKmPerDay)
      .toDouble();
}

String _groupThousands(String digits) {
  if (digits.length <= 3) return digits;
  final StringBuffer buffer = StringBuffer();
  final int firstGroupLen = digits.length % 3;
  int index = 0;
  if (firstGroupLen > 0) {
    buffer.write(digits.substring(0, firstGroupLen));
    index = firstGroupLen;
    if (index < digits.length) buffer.write(',');
  }
  while (index < digits.length) {
    buffer.write(digits.substring(index, index + 3));
    index += 3;
    if (index < digits.length) buffer.write(',');
  }
  return buffer.toString();
}
