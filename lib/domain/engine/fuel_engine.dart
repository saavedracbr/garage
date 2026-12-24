import 'dart:math' as math;

import 'package:garage/config/app_constants.dart';
import 'package:garage/domain/engine/engine_models.dart';
import 'package:garage/domain/engine/maintenance_engine.dart';
import 'package:garage/domain/models/check_item.dart';
import 'package:garage/domain/models/enums.dart';
import 'package:garage/domain/models/fuel_log.dart';
import 'package:garage/domain/models/maintenance_part.dart';
import 'package:garage/domain/models/maintenance_record.dart';
import 'package:garage/domain/models/odometer_log.dart';

/// Warning emitted when a GLP fill-up exceeds the tank's 80% usable capacity.
class FuelOverfillWarning {
  final FuelLog log;
  final double usableLimitLiters;
  final double usableLimitGallons;
  final double excessLiters;

  const FuelOverfillWarning({
    required this.log,
    required this.usableLimitLiters,
    required this.usableLimitGallons,
    required this.excessLiters,
  });

  String get messageEs =>
      'Carga de ${log.volumeLiters.toStringAsFixed(1)} L '
      '(${log.volumeGallons.toStringAsFixed(2)} gal) supera el límite útil '
      'del 80% (${usableLimitLiters.toStringAsFixed(1)} L / '
      '${usableLimitGallons.toStringAsFixed(2)} gal) por '
      '${excessLiters.toStringAsFixed(1)} L. Posible descalibración del surtidor '
      'o válvula de corte.';
}

/// Efficiency metrics computed for one complete full-tank-to-full-tank GLP cycle.
class FuelCycleMetric {
  final DateTime startDate;
  final DateTime endDate;
  final int startOdometerKm;
  final int endOdometerKm;
  final int distanceKm;
  final double gallonsConsumed;
  final double totalCostPen;
  final int fillCount;

  const FuelCycleMetric({
    required this.startDate,
    required this.endDate,
    required this.startOdometerKm,
    required this.endOdometerKm,
    required this.distanceKm,
    required this.gallonsConsumed,
    required this.totalCostPen,
    required this.fillCount,
  });

  double get kmPerGallon =>
      gallonsConsumed > 0 ? distanceKm / gallonsConsumed : 0.0;

  double get costPerKm => distanceKm > 0 ? totalCostPen / distanceKm : 0.0;
}

/// Aggregated GLP & Gasoline fuel analytics.
class FuelAnalyticsSummary {
  final int? yearFilter;
  final double totalFuelCost;
  final double totalGlpCost;
  final double totalGasolineCost;
  final double totalGlpGallons;
  final double totalGasolineGallons;
  final double? avgGlpKmPerGallon;
  final double? lastGlpKmPerGallon;
  final double? bestGlpKmPerGallon;
  final double? worstGlpKmPerGallon;
  final double? avgGlpPricePerGallon;
  final double? avgGasolinePricePerGallon;
  final int trackedKm;
  final double? combinedCostPerKm;
  final int glpCount;
  final int gasolineCount;
  final List<FuelCycleMetric> glpCycles;
  final List<FuelOverfillWarning> overfillWarnings;
  final Map<String, double> monthlyFuelTotals;

  const FuelAnalyticsSummary({
    required this.yearFilter,
    required this.totalFuelCost,
    required this.totalGlpCost,
    required this.totalGasolineCost,
    required this.totalGlpGallons,
    required this.totalGasolineGallons,
    required this.avgGlpKmPerGallon,
    required this.lastGlpKmPerGallon,
    required this.bestGlpKmPerGallon,
    required this.worstGlpKmPerGallon,
    required this.avgGlpPricePerGallon,
    required this.avgGasolinePricePerGallon,
    required this.trackedKm,
    required this.combinedCostPerKm,
    required this.glpCount,
    required this.gasolineCount,
    required this.glpCycles,
    required this.overfillWarnings,
    required this.monthlyFuelTotals,
  });

  int get totalCount => glpCount + gasolineCount;

  double get glpShare => totalFuelCost > 0 ? totalGlpCost / totalFuelCost : 0.0;

  double get gasolineShare =>
      totalFuelCost > 0 ? totalGasolineCost / totalFuelCost : 0.0;
}

/// Monthly stacked spend entry for unified Total Cost of Ownership (TCO).
class TcoMonthBreakdown {
  final String monthKey; // YYYY-MM
  final double maintenanceCost;
  final double legalCost;
  final double glpCost;
  final double gasolineCost;

  const TcoMonthBreakdown({
    required this.monthKey,
    required this.maintenanceCost,
    required this.legalCost,
    required this.glpCost,
    required this.gasolineCost,
  });

  double get totalCost =>
      round2(maintenanceCost + legalCost + glpCost + gasolineCost);
}

/// Unified Total Cost of Ownership (Maintenance + Legal + GLP + Gasoline).
class TcoAnalyticsSummary {
  final int? yearFilter;
  final double maintenanceCost;
  final double legalCost;
  final double glpCost;
  final double gasolineCost;
  final double totalCost;
  final int trackedKm;
  final double? costPerKm;
  final double? avgMonthlyCost;
  final List<TcoMonthBreakdown> monthlyBreakdown;

  const TcoAnalyticsSummary({
    required this.yearFilter,
    required this.maintenanceCost,
    required this.legalCost,
    required this.glpCost,
    required this.gasolineCost,
    required this.totalCost,
    required this.trackedKm,
    required this.costPerKm,
    required this.avgMonthlyCost,
    required this.monthlyBreakdown,
  });

  double get maintenanceShare => totalCost > 0 ? maintenanceCost / totalCost : 0.0;
  double get legalShare => totalCost > 0 ? legalCost / totalCost : 0.0;
  double get glpShare => totalCost > 0 ? glpCost / totalCost : 0.0;
  double get gasolineShare => totalCost > 0 ? gasolineCost / totalCost : 0.0;
}

/// Vehicle health score computed deterministically from plan status & open checks.
class VehicleHealthSummary {
  final int score; // 0..100
  final String labelEs;
  final String detailEs;
  final int overdueCount;
  final int dueSoonCount;
  final int openCheckCount;

  const VehicleHealthSummary({
    required this.score,
    required this.labelEs,
    required this.detailEs,
    required this.overdueCount,
    required this.dueSoonCount,
    required this.openCheckCount,
  });
}

/// Returns a [FuelOverfillWarning] when a GLP fill exceeds `tankCapacityLiters * 0.80`
/// (with a tiny `0.05 L` floating-point buffer).
FuelOverfillWarning? checkGlpOverfillWarning(
  FuelLog log, {
  double tankCapacityLiters = AppConstants.defaultGlpTankCapacityLiters,
}) {
  if (log.fuelKind != FuelKind.glp) {
    return null;
  }
  final double safeCapacity = tankCapacityLiters.isFinite &&
          tankCapacityLiters >= AppConstants.minGlpTankCapacityLiters
      ? tankCapacityLiters
      : AppConstants.defaultGlpTankCapacityLiters;
  final double usableLiters = safeCapacity * AppConstants.glpUsableFillRatio;
  final double usableGallons = usableLiters / AppConstants.litersPerUsGallon;
  final double filledLiters = log.volumeLiters;
  if (filledLiters <= usableLiters + 0.05) {
    return null;
  }
  return FuelOverfillWarning(
    log: log,
    usableLimitLiters: usableLiters,
    usableLimitGallons: usableGallons,
    excessLiters: filledLiters - usableLiters,
  );
}

/// Computes GLP full-tank cycle efficiency (accumulating intermediate partial
/// fills), combined `S//km`, overfill alerts, and monthly spend.
FuelAnalyticsSummary computeFuelAnalytics({
  required List<FuelLog> fuelLogs,
  required List<OdometerLog> odometerLogs,
  double tankCapacityLiters = AppConstants.defaultGlpTankCapacityLiters,
  int? yearFilter,
}) {
  final List<FuelLog> scoped = fuelLogs
      .where((FuelLog f) => yearFilter == null || f.date.year == yearFilter)
      .toList()
    ..sort((FuelLog a, FuelLog b) {
      final int d = compareCalendarDates(a.date, b.date);
      if (d != 0) return d;
      final int k = a.odometerKm.compareTo(b.odometerKm);
      if (k != 0) return k;
      return a.id.compareTo(b.id);
    });

  double glpCost = 0.0;
  double gasCost = 0.0;
  double glpGal = 0.0;
  double gasGal = 0.0;
  int glpCount = 0;
  int gasCount = 0;
  final List<FuelOverfillWarning> warnings = <FuelOverfillWarning>[];
  final Map<String, double> monthly = <String, double>{};

  for (final FuelLog log in scoped) {
    if (log.fuelKind == FuelKind.glp) {
      glpCost += log.totalCost;
      glpGal += log.volumeGallons;
      glpCount++;
      final FuelOverfillWarning? w = checkGlpOverfillWarning(
        log,
        tankCapacityLiters: tankCapacityLiters,
      );
      if (w != null) warnings.add(w);
    } else {
      gasCost += log.totalCost;
      gasGal += log.volumeGallons;
      gasCount++;
    }
    final String monthKey =
        '${log.date.year.toString().padLeft(4, '0')}-${log.date.month.toString().padLeft(2, '0')}';
    monthly[monthKey] = round2((monthly[monthKey] ?? 0.0) + log.totalCost);
  }

  // Build GLP full-tank cycles accumulating any partial fills between full fills.
  final List<FuelLog> glpAsc = scoped
      .where((FuelLog f) => f.fuelKind == FuelKind.glp)
      .toList();
  final List<FuelCycleMetric> cycles = <FuelCycleMetric>[];
  FuelLog? cycleAnchor;
  double pendingGal = 0.0;
  double pendingCost = 0.0;
  int pendingFills = 0;

  for (final FuelLog fill in glpAsc) {
    if (cycleAnchor == null) {
      if (fill.fullTank) {
        cycleAnchor = fill;
        pendingGal = 0.0;
        pendingCost = 0.0;
        pendingFills = 0;
      }
      continue;
    }
    pendingGal += fill.volumeGallons;
    pendingCost += fill.totalCost;
    pendingFills++;
    if (fill.fullTank) {
      final int deltaKm = fill.odometerKm - cycleAnchor.odometerKm;
      if (deltaKm > 0 && pendingGal > 0) {
        cycles.add(
          FuelCycleMetric(
            startDate: cycleAnchor.date,
            endDate: fill.date,
            startOdometerKm: cycleAnchor.odometerKm,
            endOdometerKm: fill.odometerKm,
            distanceKm: deltaKm,
            gallonsConsumed: pendingGal,
            totalCostPen: round2(pendingCost),
            fillCount: pendingFills,
          ),
        );
      }
      cycleAnchor = fill;
      pendingGal = 0.0;
      pendingCost = 0.0;
      pendingFills = 0;
    }
  }

  double? avgKmGal;
  double? lastKmGal;
  double? bestKmGal;
  double? worstKmGal;
  if (cycles.isNotEmpty) {
    final int sumKm = cycles.fold<int>(0, (int a, FuelCycleMetric c) => a + c.distanceKm);
    final double sumGal = cycles.fold<double>(0.0, (double a, FuelCycleMetric c) => a + c.gallonsConsumed);
    if (sumGal > 0) {
      avgKmGal = round2(sumKm / sumGal);
    }
    lastKmGal = round2(cycles.last.kmPerGallon);
    double best = cycles.first.kmPerGallon;
    double worst = cycles.first.kmPerGallon;
    for (final FuelCycleMetric c in cycles) {
      final double eff = c.kmPerGallon;
      if (eff > best) best = eff;
      if (eff < worst) worst = eff;
    }
    bestKmGal = round2(best);
    worstKmGal = round2(worst);
  }

  final List<int> kmValues = <int>[
    for (final FuelLog f in scoped) f.odometerKm,
    for (final OdometerLog o in odometerLogs)
      if (yearFilter == null || o.date.year == yearFilter) o.odometerKm,
  ];
  final int trackedKm = kmValues.length >= 2
      ? kmValues.reduce(math.max) - kmValues.reduce(math.min)
      : 0;
  final double totalCost = round2(glpCost + gasCost);
  final double? combinedCostPerKm =
      (trackedKm > 0 && totalCost > 0) ? round2(totalCost / trackedKm) : null;

  final List<String> sortedMonths = monthly.keys.toList()..sort();
  final Map<String, double> orderedMonthly = <String, double>{
    for (final String k in sortedMonths) k: monthly[k]!,
  };

  return FuelAnalyticsSummary(
    yearFilter: yearFilter,
    totalFuelCost: totalCost,
    totalGlpCost: round2(glpCost),
    totalGasolineCost: round2(gasCost),
    totalGlpGallons: round2(glpGal),
    totalGasolineGallons: round2(gasGal),
    avgGlpKmPerGallon: avgKmGal,
    lastGlpKmPerGallon: lastKmGal,
    bestGlpKmPerGallon: bestKmGal,
    worstGlpKmPerGallon: worstKmGal,
    avgGlpPricePerGallon: glpGal > 0 ? round2(glpCost / glpGal) : null,
    avgGasolinePricePerGallon: gasGal > 0 ? round2(gasCost / gasGal) : null,
    trackedKm: trackedKm,
    combinedCostPerKm: combinedCostPerKm,
    glpCount: glpCount,
    gasolineCount: gasCount,
    glpCycles: List<FuelCycleMetric>.unmodifiable(cycles),
    overfillWarnings: List<FuelOverfillWarning>.unmodifiable(warnings),
    monthlyFuelTotals: Map<String, double>.unmodifiable(orderedMonthly),
  );
}

/// Computes unified Total Cost of Ownership combining maintenance, legal
/// expenses (SOAT/CITV), GLP, and startup gasoline.
TcoAnalyticsSummary computeTcoAnalytics({
  required List<MaintenanceRecord> records,
  required List<FuelLog> fuelLogs,
  required List<OdometerLog> odometerLogs,
  int? yearFilter,
}) {
  double maint = 0.0;
  double legal = 0.0;
  double glp = 0.0;
  double gas = 0.0;

  final Map<String, ({double m, double l, double g, double gas})> byMonth =
      <String, ({double m, double l, double g, double gas})>{};

  final List<int> kmValues = <int>[];

  String monthKeyOf(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}';

  for (final MaintenanceRecord r in records) {
    if (yearFilter != null && r.date.year != yearFilter) continue;
    kmValues.add(r.odometerKm);
    final String mk = monthKeyOf(r.date);
    final prev = byMonth[mk] ?? (m: 0.0, l: 0.0, g: 0.0, gas: 0.0);
    if (r.type == MaintenanceRecordType.legal ||
        r.category == MaintenanceCategory.legal) {
      legal += r.totalCost;
      byMonth[mk] = (m: prev.m, l: prev.l + r.totalCost, g: prev.g, gas: prev.gas);
    } else {
      maint += r.totalCost;
      byMonth[mk] = (m: prev.m + r.totalCost, l: prev.l, g: prev.g, gas: prev.gas);
    }
  }

  for (final FuelLog f in fuelLogs) {
    if (yearFilter != null && f.date.year != yearFilter) continue;
    kmValues.add(f.odometerKm);
    final String mk = monthKeyOf(f.date);
    final prev = byMonth[mk] ?? (m: 0.0, l: 0.0, g: 0.0, gas: 0.0);
    if (f.fuelKind == FuelKind.glp) {
      glp += f.totalCost;
      byMonth[mk] = (m: prev.m, l: prev.l, g: prev.g + f.totalCost, gas: prev.gas);
    } else {
      gas += f.totalCost;
      byMonth[mk] = (m: prev.m, l: prev.l, g: prev.g, gas: prev.gas + f.totalCost);
    }
  }

  for (final OdometerLog o in odometerLogs) {
    if (yearFilter != null && o.date.year != yearFilter) continue;
    kmValues.add(o.odometerKm);
  }

  final List<String> keys = byMonth.keys.toList()..sort();
  final List<TcoMonthBreakdown> breakdown = <TcoMonthBreakdown>[
    for (final String k in keys)
      TcoMonthBreakdown(
        monthKey: k,
        maintenanceCost: round2(byMonth[k]!.m),
        legalCost: round2(byMonth[k]!.l),
        glpCost: round2(byMonth[k]!.g),
        gasolineCost: round2(byMonth[k]!.gas),
      ),
  ];

  final double total = round2(maint + legal + glp + gas);
  final int trackedKm = kmValues.length >= 2
      ? kmValues.reduce(math.max) - kmValues.reduce(math.min)
      : 0;
  final double? costPerKm =
      (trackedKm > 0 && total > 0) ? round2(total / trackedKm) : null;
  final double? avgMonthly =
      breakdown.isNotEmpty ? round2(total / breakdown.length) : null;

  return TcoAnalyticsSummary(
    yearFilter: yearFilter,
    maintenanceCost: round2(maint),
    legalCost: round2(legal),
    glpCost: round2(glp),
    gasolineCost: round2(gas),
    totalCost: total,
    trackedKm: trackedKm,
    costPerKm: costPerKm,
    avgMonthlyCost: avgMonthly,
    monthlyBreakdown: List<TcoMonthBreakdown>.unmodifiable(breakdown),
  );
}

/// Computes a deterministic `0..100` vehicle health summary.
VehicleHealthSummary computeVehicleHealth({
  required List<EvaluatedPlanItem> evaluatedPlan,
  required List<CheckItem> checkItems,
}) {
  int overdue = 0;
  int dueSoon = 0;
  for (final EvaluatedPlanItem item in evaluatedPlan) {
    if (item.status == MaintenanceStatus.overdue) overdue++;
    if (item.status == MaintenanceStatus.dueSoon) dueSoon++;
  }
  final int openChecks =
      checkItems.where((CheckItem c) => c.isOpen).length;

  final int rawScore = 100 - (overdue * 18) - (dueSoon * 7) - (openChecks * 4);
  final int score = rawScore.clamp(0, 100);

  final String label;
  final String detail;
  if (score >= 85) {
    label = 'Óptimo';
    detail = 'Tu vehículo está al día y listo para circular.';
  } else if (score >= 65) {
    label = 'Atención';
    detail = 'Tienes mantenimientos próximos o puntos por revisar.';
  } else if (score >= 40) {
    label = 'Prioritario';
    detail = 'Programa pronto tus servicios vencidos.';
  } else {
    label = 'Crítico';
    detail = 'Atiende de inmediato los servicios vencidos de alta prioridad.';
  }

  return VehicleHealthSummary(
    score: score,
    labelEs: label,
    detailEs: detail,
    overdueCount: overdue,
    dueSoonCount: dueSoon,
    openCheckCount: openChecks,
  );
}
