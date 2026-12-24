import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:garage/config/app_constants.dart';
import 'package:garage/domain/domain.dart';

void main() {
  final DateTime fixedNow = DateTime.utc(2026, 5, 30, 14, 0);

  group('KiaRio2012GlpTemplate — Exact 20-Item Plan Specification', () {
    test('contains exact 20 unique items with sortOrders 1..20 and valid schema', () {
      final List<MaintenancePlanItem> items =
          KiaRio2012GlpTemplate.defaultPlanItems(now: fixedNow);

      expect(items.length, KiaRio2012GlpTemplate.itemCount);
      expect(items.length, 20);
      expect(
        items.map((e) => e.id).toList(),
        KiaRio2012GlpTemplate.templateKeys,
      );
      expect(
        items.map((e) => e.templateKey).toList(),
        KiaRio2012GlpTemplate.templateKeys,
      );
      expect(
        items.map((e) => e.sortOrder).toList(),
        List<int>.generate(20, (int i) => i + 1),
      );

      for (final MaintenancePlanItem item in items) {
        expect(item.active, isTrue);
        expect(item.lastDoneKm, isNull);
        expect(item.lastDoneDate, isNull);
        expect(item.specNote.trim(), isNotEmpty);
        expect(
          DomainValidators.validatePlanItem(item).isValid,
          isTrue,
          reason: 'Template item ${item.id} must pass DomainValidators',
        );
      }

      // Criticality counts: 12 high, 7 medium, 1 low
      expect(
        items.where((e) => e.criticality == Criticality.high).length,
        12,
      );
      expect(
        items.where((e) => e.criticality == Criticality.medium).length,
        7,
      );
      expect(
        items.where((e) => e.criticality == Criticality.low).length,
        1,
      );
      // 16 dual-trigger + 4 time-only
      expect(items.where((e) => e.intervalKm != null).length, 16);
      expect(items.where((e) => e.intervalKm == null).length, 4);
    });

    test('matches exact intervals, categories, actionTypes, and criticalities for all 20 items', () {
      final Map<String, MaintenancePlanItem> byKey =
          <String, MaintenancePlanItem>{
            for (final MaintenancePlanItem item
                in KiaRio2012GlpTemplate.defaultPlanItems(now: fixedNow))
              item.id: item,
          };

      void assertSpec(
        String key, {
        required int? km,
        required int months,
        required MaintenanceCategory category,
        required MaintenanceActionType action,
        required Criticality criticality,
      }) {
        final MaintenancePlanItem? item = byKey[key];
        expect(item, isNotNull, reason: 'Missing $key');
        expect(item!.intervalKm, km, reason: '$key intervalKm');
        expect(item.intervalMonths, months, reason: '$key intervalMonths');
        expect(item.category, category, reason: '$key category');
        expect(item.actionType, action, reason: '$key actionType');
        expect(item.criticality, criticality, reason: '$key criticality');
      }

      assertSpec(
        'engine_oil',
        km: 7000,
        months: 6,
        category: MaintenanceCategory.engine,
        action: MaintenanceActionType.replace,
        criticality: Criticality.high,
      );
      assertSpec(
        'lpg_filters',
        km: 12000,
        months: 12,
        category: MaintenanceCategory.lpg,
        action: MaintenanceActionType.replace,
        criticality: Criticality.high,
      );
      assertSpec(
        'lpg_calibration',
        km: 20000,
        months: 12,
        category: MaintenanceCategory.lpg,
        action: MaintenanceActionType.service,
        criticality: Criticality.high,
      );
      assertSpec(
        'valve_clearance',
        km: 40000,
        months: 36,
        category: MaintenanceCategory.engine,
        action: MaintenanceActionType.inspect,
        criticality: Criticality.high,
      );
      assertSpec(
        'spark_plugs_coils',
        km: 25000,
        months: 24,
        category: MaintenanceCategory.engine,
        action: MaintenanceActionType.replace,
        criticality: Criticality.high,
      );
      assertSpec(
        'atf_sp3',
        km: 50000,
        months: 48,
        category: MaintenanceCategory.transmission,
        action: MaintenanceActionType.replace,
        criticality: Criticality.high,
      );
      assertSpec(
        'brake_pads_rotors',
        km: 10000,
        months: 6,
        category: MaintenanceCategory.brakes,
        action: MaintenanceActionType.inspect,
        criticality: Criticality.high,
      );
      assertSpec(
        'brake_fluid',
        km: 40000,
        months: 24,
        category: MaintenanceCategory.brakes,
        action: MaintenanceActionType.replace,
        criticality: Criticality.high,
      );
      assertSpec(
        'coolant_glp_hoses',
        km: 45000,
        months: 24,
        category: MaintenanceCategory.cooling,
        action: MaintenanceActionType.replace,
        criticality: Criticality.high,
      );
      assertSpec(
        'engine_air_filter',
        km: 15000,
        months: 12,
        category: MaintenanceCategory.engine,
        action: MaintenanceActionType.replace,
        criticality: Criticality.medium,
      );
      assertSpec(
        'cabin_ac_filter',
        km: 15000,
        months: 12,
        category: MaintenanceCategory.cabinAc,
        action: MaintenanceActionType.replace,
        criticality: Criticality.low,
      );
      assertSpec(
        'fuel_filter_tank',
        km: 60000,
        months: 48,
        category: MaintenanceCategory.engine,
        action: MaintenanceActionType.replace,
        criticality: Criticality.medium,
      );
      assertSpec(
        'serpentine_belt',
        km: 60000,
        months: 48,
        category: MaintenanceCategory.engine,
        action: MaintenanceActionType.replace,
        criticality: Criticality.medium,
      );
      assertSpec(
        'throttle_body',
        km: 40000,
        months: 24,
        category: MaintenanceCategory.engine,
        action: MaintenanceActionType.service,
        criticality: Criticality.medium,
      );
      assertSpec(
        'tires_alignment',
        km: 10000,
        months: 6,
        category: MaintenanceCategory.tiresSuspension,
        action: MaintenanceActionType.service,
        criticality: Criticality.medium,
      );
      assertSpec(
        'battery_lifecycle',
        km: null,
        months: 24,
        category: MaintenanceCategory.electrical,
        action: MaintenanceActionType.inspect,
        criticality: Criticality.medium,
      );
      assertSpec(
        'soat',
        km: null,
        months: 12,
        category: MaintenanceCategory.legal,
        action: MaintenanceActionType.legal,
        criticality: Criticality.high,
      );
      assertSpec(
        'citv',
        km: null,
        months: 12,
        category: MaintenanceCategory.legal,
        action: MaintenanceActionType.legal,
        criticality: Criticality.high,
      );
      assertSpec(
        'stag_r02_diaphragms',
        km: 60000,
        months: 48,
        category: MaintenanceCategory.lpg,
        action: MaintenanceActionType.service,
        criticality: Criticality.medium,
      );
      assertSpec(
        'glp_tank_retest',
        km: null,
        months: 60,
        category: MaintenanceCategory.lpg,
        action: MaintenanceActionType.legal,
        criticality: Criticality.high,
      );
    });

    test('missingTemplatePlanItems detects Phase 1 18-item upgrade cleanly', () {
      final List<MaintenancePlanItem> full =
          KiaRio2012GlpTemplate.defaultPlanItems(now: fixedNow);
      expect(
        KiaRio2012GlpTemplate.missingTemplatePlanItems(full, now: fixedNow),
        isEmpty,
      );

      final List<MaintenancePlanItem> phase1 = full
          .where(
            (MaintenancePlanItem p) =>
                p.templateKey != 'stag_r02_diaphragms' &&
                p.templateKey != 'glp_tank_retest',
          )
          .toList();
      final List<MaintenancePlanItem> missing =
          KiaRio2012GlpTemplate.missingTemplatePlanItems(phase1, now: fixedNow);
      expect(
        missing.map((MaintenancePlanItem p) => p.templateKey).toList(),
        <String>['stag_r02_diaphragms', 'glp_tank_retest'],
      );
    });
  });

  group('KiaRio2012GlpTemplate — Zero-PII & Preview Mode Seed', () {
    test('defaultVehicle has Kia Rio UB 2012 GLP specs and strictly empty PII fields', () {
      final Vehicle vehicle = KiaRio2012GlpTemplate.defaultVehicle(
        now: fixedNow,
      );
      expect(vehicle.id, AppConstants.defaultVehicleDocId);
      expect(vehicle.make, 'Kia');
      expect(vehicle.model, 'Rio Hatchback');
      expect(vehicle.yearFabrication, 2011);
      expect(vehicle.yearModel, 2012);
      expect(vehicle.color, 'Rojo Señal');
      expect(vehicle.fuelType, 'Bi-combustible GLP');
      expect(vehicle.engineCode, contains('G4FA'));
      expect(vehicle.transmission, contains('A4CF1'));
      expect(vehicle.currentOdometerKm, 116000);
      expect(vehicle.plate, '');
      expect(vehicle.vin, '');
      expect(vehicle.engineSerial, '');
      expect(DomainValidators.validateVehicle(vehicle).isValid, isTrue);
    });

    test('createPreviewSeed is valid, zero-PII, and produces expected engine KPIs across calendar dates', () {
      final List<DateTime> testDates = <DateTime>[
        DateTime.utc(2026, 3, 1),
        DateTime.utc(2026, 5, 30),
        DateTime.utc(2024, 2, 29),
        DateTime.utc(2026, 12, 31),
      ];

      for (final DateTime date in testDates) {
        final GarageSnapshot seed = KiaRio2012GlpTemplate.createPreviewSeed(
          now: date,
        );
        expect(seed.hasVehicle, isTrue);
        final Vehicle vehicle = seed.vehicle!;
        expect(vehicle.plate, '');
        expect(vehicle.vin, '');
        expect(vehicle.engineSerial, '');
        expect(vehicle.currentOdometerKm, 116000);

        final BackupBundle bundle = BackupBundle.create(
          exportedAt: date,
          preferences: seed.preferences,
          vehicle: vehicle,
          maintenancePlan: seed.planItems,
          maintenanceRecords: seed.records,
          odometerLogs: seed.odometerLogs,
        );
        expect(
          DomainValidators.validateBackupBundle(bundle).isValid,
          isTrue,
          reason: 'Preview seed on $date must pass DomainValidators',
        );

        final OdometerRateResult rate = estimateAvgKmPerDay(seed.odometerLogs);
        expect(rate.isFromLogs, isTrue);
        expect(rate.kmPerDay, 40.0);

        final List<EvaluatedPlanItem> evals = evaluateAndSortPlan(
          seed.planItems,
          currentOdometerKm: vehicle.currentOdometerKm,
          now: date,
          avgKmPerDay: rate.kmPerDay,
        );
        expect(
          evals.where((e) => e.status == MaintenanceStatus.overdue).length,
          2,
        );
        expect(
          evals.where((e) => e.status == MaintenanceStatus.dueSoon).length,
          3,
        );
        expect(
          evals.where((e) => e.status == MaintenanceStatus.ok).length,
          7,
        );
        expect(
          evals
              .where((e) => e.status == MaintenanceStatus.uninitialized)
              .length,
          8,
        );

        final MilestoneRadar radar = evaluateMilestoneRadar(
          currentOdometerKm: vehicle.currentOdometerKm,
          now: date,
          avgKmPerDay: rate.kmPerDay,
          evaluatedItems: evals,
        );
        expect(radar.targetKm, 120000);
        expect(radar.kmToMilestone, 4000);
        expect(radar.progress, closeTo(0.80, 0.0001));
        expect(
          radar.dueForMilestone.map((e) => e.item.id),
          containsAll(<String>['lpg_calibration', 'atf_sp3']),
        );
        expect(
          radar.unverifiedCritical.map((e) => e.item.id),
          containsAll(<String>[
            'valve_clearance',
            'brake_fluid',
            'fuel_filter_tank',
            'serpentine_belt',
            'throttle_body',
          ]),
        );

        final CostAnalyticsSummary analytics = computeCostAnalytics(
          records: seed.records,
          odometerLogs: seed.odometerLogs,
        );
        expect(analytics.totalSpent, 492.0);
        expect(analytics.totalPartsCost, 337.0);
        expect(analytics.totalLaborCost, 155.0);
        expect(analytics.preventiveCost, 382.0);
        expect(analytics.correctiveCost, 110.0);

        // Zero-PII content scan on serialized preview seed JSON
        final String serialized = jsonEncode(bundle.toJson());
        expect(serialized, isNot(contains('@gmail.com')));
        expect(
          RegExp(r'\b(?:KN|KM|3KP)[A-HJ-NPR-Z0-9]{14,15}\b').hasMatch(serialized),
          isFalse,
        );
        expect(
          RegExp(r'\bG4FA[A-Z0-9]{6,}\b').hasMatch(serialized),
          isFalse,
        );
        expect(
          RegExp(r'\b[A-Z0-9]{3}-\d{3}\b').hasMatch(serialized),
          isFalse,
        );
      }
    });

    test('createPreviewSeed keeps vehicle.lastOdometerDate aligned with odometerLogs.last.date on local evening DateTimes', () {
      for (final DateTime localEvening in <DateTime>[
        DateTime(2026, 5, 30, 20, 0),
        DateTime(2026, 5, 30, 22, 0),
        DateTime(2026, 5, 30, 23, 59),
        DateTime(2024, 2, 29, 23, 30),
      ]) {
        final GarageSnapshot seed = KiaRio2012GlpTemplate.createPreviewSeed(
          now: localEvening,
        );
        final DateTime expectedCalendarDay = DateTime.utc(
          localEvening.year,
          localEvening.month,
          localEvening.day,
        );
        final Vehicle vehicle = seed.vehicle!;
        expect(vehicle.lastOdometerDate, expectedCalendarDay);
        expect(seed.odometerLogs.last.date, expectedCalendarDay);
        expect(vehicle.lastOdometerDate, seed.odometerLogs.last.date);
        expect(vehicle.createdAt, localEvening.toUtc());
        expect(vehicle.updatedAt, localEvening.toUtc());
        expect(seed.preferences.createdAt, localEvening.toUtc());
        expect(seed.odometerLogs.last.createdAt, localEvening.toUtc());
      }
    });
  });
}
