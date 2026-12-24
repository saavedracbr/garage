import 'package:flutter_test/flutter_test.dart';
import 'package:garage/config/app_constants.dart';
import 'package:garage/domain/domain.dart';

void main() {
  final DateTime t0 = DateTime.utc(2026, 6, 1, 12, 0);

  group('Fuel engine — GLP full-tank cycles, S//km & 42 L 80% overfill alert', () {
    test('checkGlpOverfillWarning triggers strictly above 80% usable capacity (33.6 L)', () {
      final FuelLog safeFill = FuelLog.create(
        id: 'f_safe',
        date: t0,
        odometerKm: 116000,
        fuelKind: FuelKind.glp,
        volumeGallons: 8.5, // ~32.17 L <= 33.6 L
        inputUnit: FuelVolumeUnit.gallons,
        totalCost: 59.5,
        fullTank: true,
        createdAt: t0,
      );
      expect(
        checkGlpOverfillWarning(safeFill, tankCapacityLiters: 42.0),
        isNull,
      );

      final FuelLog overFill = FuelLog.create(
        id: 'f_over',
        date: t0,
        odometerKm: 116000,
        fuelKind: FuelKind.glp,
        volumeGallons: 9.2, // ~34.83 L > 33.6 L
        inputUnit: FuelVolumeUnit.gallons,
        totalCost: 64.4,
        fullTank: true,
        createdAt: t0,
      );
      final FuelOverfillWarning? warning = checkGlpOverfillWarning(
        overFill,
        tankCapacityLiters: 42.0,
      );
      expect(warning, isNotNull);
      expect(warning!.usableLimitLiters, closeTo(33.6, 0.01));
      expect(warning.excessLiters, greaterThan(1.0));
      expect(warning.messageEs, contains('80%'));

      // Gasoline ignores the GLP tank capacity warning.
      final FuelLog gasFill = FuelLog.create(
        id: 'f_gas',
        date: t0,
        odometerKm: 116000,
        fuelKind: FuelKind.gasoline,
        octane: '95',
        volumeGallons: 10.5,
        inputUnit: FuelVolumeUnit.gallons,
        totalCost: 170.0,
        fullTank: true,
        createdAt: t0,
      );
      expect(
        checkGlpOverfillWarning(gasFill, tankCapacityLiters: 42.0),
        isNull,
      );
    });

    test('computeFuelAnalytics accumulates intermediate partial GLP fills across full-tank cycles and computes combined S//km', () {
      final List<FuelLog> logs = <FuelLog>[
        // Initial full tank anchor at 116,000 km
        FuelLog.create(
          id: 'glp_1',
          date: DateTime.utc(2026, 6, 1),
          odometerKm: 116000,
          fuelKind: FuelKind.glp,
          volumeGallons: 8.0,
          inputUnit: FuelVolumeUnit.gallons,
          totalCost: 56.0,
          fullTank: true,
          createdAt: t0,
        ),
        // Partial fill in between (3.0 gal)
        FuelLog.create(
          id: 'glp_2',
          date: DateTime.utc(2026, 6, 5),
          odometerKm: 116120,
          fuelKind: FuelKind.glp,
          volumeGallons: 3.0,
          inputUnit: FuelVolumeUnit.gallons,
          totalCost: 21.0,
          fullTank: false,
          createdAt: t0,
        ),
        // Next full tank closes cycle: 116,320 - 116,000 = 320 km, 3.0 + 5.0 = 8.0 gal => 40 km/gal
        FuelLog.create(
          id: 'glp_3',
          date: DateTime.utc(2026, 6, 10),
          odometerKm: 116320,
          fuelKind: FuelKind.glp,
          volumeGallons: 5.0,
          inputUnit: FuelVolumeUnit.gallons,
          totalCost: 35.0,
          fullTank: true,
          createdAt: t0,
        ),
        // Startup gasoline fill-up
        FuelLog.create(
          id: 'gas_1',
          date: DateTime.utc(2026, 6, 12),
          odometerKm: 116400,
          fuelKind: FuelKind.gasoline,
          octane: 'Regular',
          volumeGallons: 2.0,
          inputUnit: FuelVolumeUnit.gallons,
          totalCost: 32.0,
          fullTank: false,
          createdAt: t0,
        ),
        // Second full GLP cycle: 116,600 - 116,320 = 280 km, 7.0 gal => 40 km/gal
        FuelLog.create(
          id: 'glp_4',
          date: DateTime.utc(2026, 6, 18),
          odometerKm: 116600,
          fuelKind: FuelKind.glp,
          volumeGallons: 7.0,
          inputUnit: FuelVolumeUnit.gallons,
          totalCost: 49.0,
          fullTank: true,
          createdAt: t0,
        ),
      ];

      final FuelAnalyticsSummary summary = computeFuelAnalytics(
        fuelLogs: logs,
        odometerLogs: const <OdometerLog>[],
        tankCapacityLiters: AppConstants.defaultGlpTankCapacityLiters,
      );

      expect(summary.glpCount, 4);
      expect(summary.gasolineCount, 1);
      expect(summary.glpCycles, hasLength(2));
      expect(summary.glpCycles.first.distanceKm, 320);
      expect(summary.glpCycles.first.gallonsConsumed, closeTo(8.0, 0.001));
      expect(summary.glpCycles.first.fillCount, 2);
      expect(summary.glpCycles.first.kmPerGallon, closeTo(40.0, 0.01));
      expect(summary.avgGlpKmPerGallon, closeTo(40.0, 0.01));
      expect(summary.totalGlpCost, closeTo(161.0, 0.01));
      expect(summary.totalGasolineCost, closeTo(32.0, 0.01));
      expect(summary.totalFuelCost, closeTo(193.0, 0.01));
      expect(summary.trackedKm, 600);
      expect(summary.combinedCostPerKm, closeTo(193.0 / 600.0, 0.01));
      expect(summary.overfillWarnings, isEmpty);
    });
  });

  group('TCO analytics, Vehicle Health & record helpers', () {
    test('computeTcoAnalytics separates maintenance, legal, GLP and gasoline totals', () {
      final List<MaintenanceRecord> records = <MaintenanceRecord>[
        MaintenanceRecord.create(
          id: 'r_maint',
          date: DateTime.utc(2026, 5, 1),
          odometerKm: 115000,
          type: MaintenanceRecordType.preventive,
          category: MaintenanceCategory.engine,
          title: 'Cambio aceite 5W-30',
          laborCost: 100.0,
          createdAt: t0,
        ),
        MaintenanceRecord.create(
          id: 'r_legal',
          date: DateTime.utc(2026, 5, 10),
          odometerKm: 115400,
          type: MaintenanceRecordType.legal,
          category: MaintenanceCategory.legal,
          title: 'SOAT anual',
          laborCost: 150.0,
          createdAt: t0,
        ),
      ];
      final List<FuelLog> fuelLogs = <FuelLog>[
        FuelLog.create(
          id: 'f_glp',
          date: DateTime.utc(2026, 5, 15),
          odometerKm: 115800,
          fuelKind: FuelKind.glp,
          volumeGallons: 7.0,
          inputUnit: FuelVolumeUnit.gallons,
          totalCost: 50.0,
          fullTank: true,
          createdAt: t0,
        ),
        FuelLog.create(
          id: 'f_gas',
          date: DateTime.utc(2026, 5, 20),
          odometerKm: 116000,
          fuelKind: FuelKind.gasoline,
          volumeGallons: 2.0,
          inputUnit: FuelVolumeUnit.gallons,
          totalCost: 30.0,
          fullTank: false,
          createdAt: t0,
        ),
      ];

      final TcoAnalyticsSummary tco = computeTcoAnalytics(
        records: records,
        fuelLogs: fuelLogs,
        odometerLogs: const <OdometerLog>[],
      );

      expect(tco.maintenanceCost, 100.0);
      expect(tco.legalCost, 150.0);
      expect(tco.glpCost, 50.0);
      expect(tco.gasolineCost, 30.0);
      expect(tco.totalCost, 330.0);
      expect(tco.trackedKm, 1000);
      expect(tco.costPerKm, closeTo(0.33, 0.001));
      expect(tco.monthlyBreakdown, hasLength(1));
      expect(tco.monthlyBreakdown.first.monthKey, '2026-05');
      expect(tco.monthlyBreakdown.first.totalCost, 330.0);
    });

    test('computeVehicleHealth reflects overdue, dueSoon, and open check items deterministically', () {
      final GarageSnapshot seed = KiaRio2012GlpTemplate.createPreviewSeed(now: t0);
      final List<EvaluatedPlanItem> evals = evaluateAndSortPlan(
        seed.planItems,
        currentOdometerKm: seed.vehicle!.currentOdometerKm,
        now: t0,
        avgKmPerDay: seed.vehicle!.avgKmPerDay,
      );
      final CheckItem openCheck = CheckItem(
        id: 'c1',
        title: 'Chirria freno derecho',
        category: MaintenanceCategory.brakes,
        priority: Criticality.medium,
        status: CheckItemStatus.open,
        reportedDate: t0,
        reportedOdometerKm: 116000,
        createdAt: t0,
        updatedAt: t0,
      );
      final VehicleHealthSummary health = computeVehicleHealth(
        evaluatedPlan: evals,
        checkItems: <CheckItem>[openCheck],
      );

      // 100 - (2 * 18) - (3 * 7) - (1 * 4) = 39
      expect(health.overdueCount, 2);
      expect(health.dueSoonCount, 3);
      expect(health.openCheckCount, 1);
      expect(health.score, 39);
      expect(health.labelEs, 'Crítico');
    });

    test('duplicateRecordDraft, extractWorkshopSuggestions & extractFrequentParts work cleanly', () {
      final Vehicle vehicle = KiaRio2012GlpTemplate.defaultVehicle(
        now: t0,
        currentOdometerKm: 117500,
      );
      final MaintenanceRecord original = MaintenanceRecord.create(
        id: 'rec_orig',
        date: DateTime.utc(2026, 4, 1),
        odometerKm: 112000,
        type: MaintenanceRecordType.preventive,
        category: MaintenanceCategory.engine,
        title: 'Cambio aceite',
        workshop: 'Taller A',
        laborCost: 50.0,
        parts: <MaintenancePart>[
          MaintenancePart.create(
            name: 'Aceite 5W-30',
            quantity: 3.6,
            unitCost: 45.0,
          ),
        ],
        linkedPlanItemIds: const <String>['engine_oil'],
        createdAt: t0,
      );

      final MaintenanceRecord copy = duplicateRecordDraft(original, vehicle, t0);
      expect(copy.id, isEmpty);
      expect(copy.odometerKm, 117500);
      expect(copy.title, original.title);
      expect(copy.workshop, 'Taller A');
      expect(copy.parts, hasLength(1));
      expect(copy.attachments, isEmpty);

      final List<Workshop> shops = <Workshop>[
        Workshop(
          id: 'w1',
          name: 'Taller Fav',
          isFavorite: true,
          createdAt: t0,
          updatedAt: t0,
        ),
        Workshop(
          id: 'w2',
          name: 'Taller A',
          isFavorite: false,
          createdAt: t0,
          updatedAt: t0,
        ),
      ];
      final List<String> suggestions = extractWorkshopSuggestions(
        <MaintenanceRecord>[original],
        shops,
      );
      expect(suggestions.first, 'Taller Fav');
      expect(suggestions, contains('Taller A'));

      final List<MaintenancePart> frequent = extractFrequentParts(
        <MaintenanceRecord>[original],
        KiaRio2012PartsCatalog.defaults(now: t0),
      );
      expect(frequent.first.name, 'Aceite 5W-30');
    });
  });
}
