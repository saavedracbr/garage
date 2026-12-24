import 'package:flutter_test/flutter_test.dart';
import 'package:garage/domain/domain.dart';

void main() {
  final DateTime fixedNow = DateTime.utc(2026, 5, 30, 15, 0);

  OdometerLog makeLog(String id, DateTime date, int km) => OdometerLog(
    id: id,
    date: date,
    odometerKm: km,
    source: OdometerLogSource.manual,
    createdAt: date,
  );

  MaintenancePlanItem makePlanItem({
    required String id,
    String? templateKey,
    String name = 'Servicio',
    MaintenanceCategory category = MaintenanceCategory.engine,
    MaintenanceActionType actionType = MaintenanceActionType.replace,
    int? intervalKm = 7000,
    int? intervalMonths = 6,
    Criticality criticality = Criticality.high,
    int? lastDoneKm,
    DateTime? lastDoneDate,
    bool active = true,
    int sortOrder = 1,
  }) => MaintenancePlanItem(
    id: id,
    templateKey: templateKey,
    name: name,
    category: category,
    actionType: actionType,
    intervalKm: intervalKm,
    intervalMonths: intervalMonths,
    criticality: criticality,
    lastDoneKm: lastDoneKm,
    lastDoneDate: lastDoneDate,
    active: active,
    sortOrder: sortOrder,
    createdAt: fixedNow,
    updatedAt: fixedNow,
  );

  MaintenanceRecord makeRecord({
    required String id,
    required DateTime date,
    required int km,
    MaintenanceRecordType type = MaintenanceRecordType.preventive,
    MaintenanceCategory category = MaintenanceCategory.engine,
    double laborCost = 0.0,
    List<MaintenancePart> parts = const <MaintenancePart>[],
    List<String> linked = const <String>[],
    DateTime? createdAt,
  }) => MaintenanceRecord.create(
    id: id,
    date: date,
    odometerKm: km,
    type: type,
    category: category,
    title: 'Registro $id',
    laborCost: laborCost,
    parts: parts,
    linkedPlanItemIds: linked,
    createdAt: createdAt ?? date,
  );

  group('A. estimateAvgKmPerDay', () {
    test('0 logs and 1 log return defaultKmPerDay fallback', () {
      final OdometerRateResult zero = estimateAvgKmPerDay(const <OdometerLog>[]);
      expect(zero.isFromLogs, isFalse);
      expect(zero.kmPerDay, 35.0);
      expect(zero.sampleDays, 0);
      expect(zero.sampleKm, 0);

      final OdometerRateResult one = estimateAvgKmPerDay(<OdometerLog>[
        makeLog('1', DateTime.utc(2026, 5, 1), 116000),
      ], defaultKmPerDay: 42.0);
      expect(one.isFromLogs, isFalse);
      expect(one.kmPerDay, 42.0);
    });

    test('same-day multiple logs deduplicate keeping max; single distinct day falls back', () {
      final OdometerRateResult singleDay = estimateAvgKmPerDay(<OdometerLog>[
        makeLog('1', DateTime.utc(2026, 5, 1, 8, 0), 116000),
        makeLog('2', DateTime.utc(2026, 5, 1, 18, 0), 116120),
      ]);
      expect(singleDay.isFromLogs, isFalse);

      final OdometerRateResult multiDay = estimateAvgKmPerDay(<OdometerLog>[
        makeLog('1', DateTime.utc(2026, 5, 1, 8, 0), 116000),
        makeLog('2', DateTime.utc(2026, 5, 1, 18, 0), 116100),
        makeLog('3', DateTime.utc(2026, 5, 11, 9, 0), 116500),
      ]);
      expect(multiDay.isFromLogs, isTrue);
      // Max on day 1 is 116100, day 11 is 116500 -> 400 km / 10 days = 40.0
      expect(multiDay.kmPerDay, 40.0);
      expect(multiDay.sampleKm, 400);
      expect(multiDay.sampleDays, 10);
    });

    test('computes exact 90-day 40.0 km/day rate', () {
      final OdometerRateResult res = estimateAvgKmPerDay(<OdometerLog>[
        makeLog('1', DateTime.utc(2026, 3, 1), 116000),
        makeLog('2', DateTime.utc(2026, 3, 31), 117200),
        makeLog('3', DateTime.utc(2026, 4, 30), 118400),
        makeLog('4', DateTime.utc(2026, 5, 30), 119600),
      ]);
      expect(res.isFromLogs, isTrue);
      expect(res.kmPerDay, 40.0);
      expect(res.sampleDays, 90);
      expect(res.sampleKm, 3600);
    });

    test('180-day rolling window prefers recent rate and falls back to full span if < 2 points', () {
      final OdometerRateResult recentPreferred = estimateAvgKmPerDay(
        <OdometerLog>[
          makeLog('old', DateTime.utc(2025, 1, 1), 100000),
          makeLog('r1', DateTime.utc(2026, 4, 1), 115000),
          makeLog('r2', DateTime.utc(2026, 5, 1), 116500), // 1500 km / 30d = 50.0
        ],
      );
      expect(recentPreferred.isFromLogs, isTrue);
      expect(recentPreferred.kmPerDay, 50.0);
      expect(recentPreferred.sampleDays, 30);

      final OdometerRateResult fallbackFull = estimateAvgKmPerDay(<OdometerLog>[
        makeLog('old', DateTime.utc(2025, 1, 1), 100000),
        makeLog('latest', DateTime.utc(2026, 1, 1), 110950), // 10950 / 365 = 30.0
      ]);
      expect(fallbackFull.isFromLogs, isTrue);
      expect(fallbackFull.kmPerDay, 30.0);
      expect(fallbackFull.sampleDays, 365);
    });

    test('decreasing typo recovers positive consecutive pairs; all-flat/decreasing falls back', () {
      final OdometerRateResult recovered = estimateAvgKmPerDay(<OdometerLog>[
        makeLog('1', DateTime.utc(2026, 5, 1), 120000), // typo high start
        makeLog('2', DateTime.utc(2026, 5, 10), 116000),
        makeLog('3', DateTime.utc(2026, 5, 20), 116400), // +400 / 10d = 40.0
      ]);
      expect(recovered.isFromLogs, isTrue);
      expect(recovered.kmPerDay, 40.0);

      final OdometerRateResult allFlat = estimateAvgKmPerDay(<OdometerLog>[
        makeLog('1', DateTime.utc(2026, 5, 1), 116000),
        makeLog('2', DateTime.utc(2026, 5, 20), 116000),
      ]);
      expect(allFlat.isFromLogs, isFalse);
      expect(allFlat.kmPerDay, 35.0);
    });

    test('clamps rate to [1.0, 500.0] and sanitizes invalid defaultKmPerDay', () {
      final OdometerRateResult lowClamp = estimateAvgKmPerDay(<OdometerLog>[
        makeLog('1', DateTime.utc(2026, 1, 1), 116000),
        makeLog('2', DateTime.utc(2026, 4, 11), 116010), // 0.1 km/day -> 1.0
      ]);
      expect(lowClamp.kmPerDay, 1.0);

      final OdometerRateResult highClamp = estimateAvgKmPerDay(<OdometerLog>[
        makeLog('1', DateTime.utc(2026, 5, 1), 116000),
        makeLog('2', DateTime.utc(2026, 5, 2), 117500), // 1500 km/day -> 500.0
      ]);
      expect(highClamp.kmPerDay, 500.0);

      expect(
        estimateAvgKmPerDay(
          const <OdometerLog>[],
          defaultKmPerDay: double.nan,
        ).kmPerDay,
        35.0,
      );
      expect(
        estimateAvgKmPerDay(
          const <OdometerLog>[],
          defaultKmPerDay: -10,
        ).kmPerDay,
        35.0,
      );
      expect(
        estimateAvgKmPerDay(
          const <OdometerLog>[],
          defaultKmPerDay: 0.001,
        ).kmPerDay,
        35.0,
      );
      expect(
        estimateAvgKmPerDay(
          const <OdometerLog>[],
          defaultKmPerDay: 0.5,
        ).kmPerDay,
        35.0,
      );
      expect(
        estimateAvgKmPerDay(
          const <OdometerLog>[],
          defaultKmPerDay: 999,
        ).kmPerDay,
        35.0,
      );
      expect(
        estimateAvgKmPerDay(
          const <OdometerLog>[],
          defaultKmPerDay: 99999,
        ).kmPerDay,
        35.0,
      );
      expect(
        estimateAvgKmPerDay(
          const <OdometerLog>[],
          defaultKmPerDay: 1.0,
        ).kmPerDay,
        1.0,
      );
      expect(
        estimateAvgKmPerDay(
          const <OdometerLog>[],
          defaultKmPerDay: 500.0,
        ).kmPerDay,
        500.0,
      );
    });
  });

  group('B. addMonths, subtractMonths & DST-Immune Calendar Helpers', () {
    test('handles normal, year wrap, month-end clamping, leap years, negative, and 0m', () {
      expect(addMonths(DateTime.utc(2026, 1, 15), 6), DateTime.utc(2026, 7, 15));
      expect(addMonths(DateTime.utc(2026, 6, 15), 12), DateTime.utc(2027, 6, 15));
      expect(addMonths(DateTime.utc(2026, 1, 31), 1), DateTime.utc(2026, 2, 28));
      expect(addMonths(DateTime.utc(2024, 1, 31), 1), DateTime.utc(2024, 2, 29));
      expect(addMonths(DateTime.utc(2024, 2, 29), 12), DateTime.utc(2025, 2, 28));
      expect(
        subtractMonths(DateTime.utc(2026, 3, 31), 1),
        DateTime.utc(2026, 2, 28),
      );
      expect(
        subtractMonths(DateTime.utc(2024, 3, 31), 1),
        DateTime.utc(2024, 2, 29),
      );
      expect(
        subtractMonths(DateTime.utc(2026, 1, 15), 15),
        DateTime.utc(2024, 10, 15),
      );
      expect(addMonths(DateTime.utc(2026, 6, 15), 0), DateTime.utc(2026, 6, 15));
    });

    test('preserves isUtc and stays DST-immune across US spring-forward boundary', () {
      final DateTime localBeforeDst = DateTime(2026, 3, 8);
      final DateTime localAfterDst = DateTime(2026, 3, 9);

      expect(calendarDaysBetween(localBeforeDst, localAfterDst), 1);
      expect(
        calendarDaysBetween(DateTime.utc(2026, 3, 8), localAfterDst),
        1,
      );

      final DateTime shiftedLocal = addCalendarDays(localBeforeDst, 1);
      expect(shiftedLocal.isUtc, isFalse);
      expect(shiftedLocal, DateTime(2026, 3, 9));
      expect(shiftedLocal.hour, 0);

      final DateTime shiftedUtc = addCalendarDays(DateTime.utc(2026, 3, 8), 1);
      expect(shiftedUtc.isUtc, isTrue);
      expect(shiftedUtc, DateTime.utc(2026, 3, 9));

      expect(addMonths(DateTime(2026, 1, 31), 1).isUtc, isFalse);
      expect(addMonths(DateTime.utc(2026, 1, 31), 1).isUtc, isTrue);
    });
  });

  group('C. evaluatePlanItem & sortEvaluations', () {
    test('handles inactive, uninitialized, and partial baselines', () {
      final EvaluatedPlanItem inactive = evaluatePlanItem(
        makePlanItem(id: 'i1', active: false, lastDoneKm: 100000),
        currentOdometerKm: 116000,
        now: fixedNow,
        avgKmPerDay: 40.0,
      );
      expect(inactive.status, MaintenanceStatus.inactive);
      expect(inactive.dominantTrigger, DominantTrigger.none);

      final EvaluatedPlanItem uninit = evaluatePlanItem(
        makePlanItem(id: 'u1'),
        currentOdometerKm: 116000,
        now: fixedNow,
        avgKmPerDay: 40.0,
      );
      expect(uninit.status, MaintenanceStatus.uninitialized);
      expect(uninit.dominantTrigger, DominantTrigger.none);
      expect(uninit.isPartialBaseline, isFalse);

      // KM-only rule missing lastDoneKm
      final EvaluatedPlanItem kmRuleUninit = evaluatePlanItem(
        makePlanItem(
          id: 'km_only',
          intervalKm: 10000,
          intervalMonths: null,
          lastDoneDate: DateTime.utc(2026, 1, 1),
        ),
        currentOdometerKm: 116000,
        now: fixedNow,
        avgKmPerDay: 40.0,
      );
      expect(kmRuleUninit.status, MaintenanceStatus.uninitialized);

      // Time-only rule missing lastDoneDate
      final EvaluatedPlanItem timeRuleUninit = evaluatePlanItem(
        makePlanItem(
          id: 'time_only',
          intervalKm: null,
          intervalMonths: 12,
          lastDoneKm: 110000,
        ),
        currentOdometerKm: 116000,
        now: fixedNow,
        avgKmPerDay: 40.0,
      );
      expect(timeRuleUninit.status, MaintenanceStatus.uninitialized);

      // Partial baseline: dual-trigger with only km set
      final EvaluatedPlanItem partialKm = evaluatePlanItem(
        makePlanItem(id: 'p_km', lastDoneKm: 110000, lastDoneDate: null),
        currentOdometerKm: 116000,
        now: fixedNow,
        avgKmPerDay: 40.0,
      );
      expect(partialKm.isPartialBaseline, isTrue);
      expect(partialKm.status, MaintenanceStatus.dueSoon);
      expect(partialKm.dominantTrigger, DominantTrigger.km);

      // Partial baseline: dual-trigger with only date set
      final EvaluatedPlanItem partialDate = evaluatePlanItem(
        makePlanItem(
          id: 'p_date',
          lastDoneKm: null,
          lastDoneDate: DateTime.utc(2026, 5, 1),
        ),
        currentOdometerKm: 116000,
        now: fixedNow,
        avgKmPerDay: 40.0,
      );
      expect(partialDate.isPartialBaseline, isTrue);
      expect(partialDate.status, MaintenanceStatus.ok);
      expect(partialDate.dominantTrigger, DominantTrigger.time);
    });

    test('km-only exact boundaries: -1, 0, 1, 1000, 1001 remaining km', () {
      MaintenanceStatus evalForRemaining(int rem) {
        final MaintenancePlanItem item = makePlanItem(
          id: 'km_$rem',
          intervalKm: 10000,
          intervalMonths: null,
          lastDoneKm: 100000, // nextDue = 110000
        );
        return evaluatePlanItem(
          item,
          currentOdometerKm: 110000 - rem,
          now: fixedNow,
          avgKmPerDay: 40.0,
          kmThreshold: 1000,
        ).status;
      }

      expect(evalForRemaining(-1), MaintenanceStatus.overdue);
      expect(evalForRemaining(0), MaintenanceStatus.overdue);
      expect(evalForRemaining(1), MaintenanceStatus.dueSoon);
      expect(evalForRemaining(1000), MaintenanceStatus.dueSoon);
      expect(evalForRemaining(1001), MaintenanceStatus.ok);
    });

    test('time-only exact boundaries: -1, 0, 1, 30, 31 remaining days', () {
      MaintenanceStatus evalForDays(int remainingDays) {
        final DateTime targetDue = DateTime.utc(2026, 6, 30);
        final DateTime lastDone = subtractMonths(targetDue, 12);
        final DateTime refNow = addCalendarDays(targetDue, -remainingDays);
        final MaintenancePlanItem item = makePlanItem(
          id: 'time_$remainingDays',
          intervalKm: null,
          intervalMonths: 12,
          lastDoneDate: lastDone,
        );
        return evaluatePlanItem(
          item,
          currentOdometerKm: 116000,
          now: refNow,
          avgKmPerDay: 40.0,
          daysThreshold: 30,
        ).status;
      }

      expect(evalForDays(-1), MaintenanceStatus.overdue);
      expect(evalForDays(0), MaintenanceStatus.overdue);
      expect(evalForDays(1), MaintenanceStatus.dueSoon);
      expect(evalForDays(30), MaintenanceStatus.dueSoon);
      expect(evalForDays(31), MaintenanceStatus.ok);
    });

    test('dual-trigger precedence: severity winner, earlier date tie-breaker, exact day tie -> both', () {
      // KM overdue while time OK -> KM wins
      final EvaluatedPlanItem kmWins = evaluatePlanItem(
        makePlanItem(
          id: 'd1',
          intervalKm: 7000,
          intervalMonths: 6,
          lastDoneKm: 108000, // due 115000 (-1000 km -> overdue)
          lastDoneDate: DateTime.utc(2026, 4, 1), // due Oct 1 (ok)
        ),
        currentOdometerKm: 116000,
        now: fixedNow,
        avgKmPerDay: 40.0,
      );
      expect(kmWins.status, MaintenanceStatus.overdue);
      expect(kmWins.dominantTrigger, DominantTrigger.km);

      // Time overdue while KM OK -> Time wins
      final EvaluatedPlanItem timeWins = evaluatePlanItem(
        makePlanItem(
          id: 'd2',
          intervalKm: 7000,
          intervalMonths: 6,
          lastDoneKm: 114000, // due 121000 (+5000 -> ok)
          lastDoneDate: DateTime.utc(2025, 11, 1), // due May 1 (overdue)
        ),
        currentOdometerKm: 116000,
        now: fixedNow,
        avgKmPerDay: 40.0,
      );
      expect(timeWins.status, MaintenanceStatus.overdue);
      expect(timeWins.dominantTrigger, DominantTrigger.time);

      // Equal severity (both dueSoon), earlier remaining days wins
      final EvaluatedPlanItem earlierTime = evaluatePlanItem(
        makePlanItem(
          id: 'd3',
          intervalKm: 7000,
          intervalMonths: 6,
          lastDoneKm: 109800, // remaining 800 km / 40 = 20 days
          lastDoneDate: DateTime.utc(2025, 12, 10), // due Jun 10 = 11 days
        ),
        currentOdometerKm: 116000,
        now: fixedNow,
        avgKmPerDay: 40.0,
      );
      expect(earlierTime.status, MaintenanceStatus.dueSoon);
      expect(earlierTime.dominantTrigger, DominantTrigger.time);
      expect(earlierTime.effectiveRemainingDays, 11);

      // Exact same calendar day tie -> DominantTrigger.both
      final EvaluatedPlanItem exactTie = evaluatePlanItem(
        makePlanItem(
          id: 'd4',
          intervalKm: 7000,
          intervalMonths: 6,
          lastDoneKm: 109800, // remaining 800 km / 40 = 20 days -> Jun 19
          lastDoneDate: DateTime.utc(2025, 12, 19), // +6m = Jun 19 -> 20 days
        ),
        currentOdometerKm: 116000,
        now: fixedNow,
        avgKmPerDay: 40.0,
      );
      expect(exactTie.status, MaintenanceStatus.dueSoon);
      expect(exactTie.dominantTrigger, DominantTrigger.both);
      expect(exactTie.effectiveRemainingDays, 20);

      // Progress clamping (>1.0 and <0.0) & invalid avgKmPerDay fallback
      final EvaluatedPlanItem negElapsed = evaluatePlanItem(
        makePlanItem(
          id: 'd5',
          intervalKm: 7000,
          intervalMonths: null,
          lastDoneKm: 117000, // future baseline > current 116000
        ),
        currentOdometerKm: 116000,
        now: fixedNow,
        avgKmPerDay: double.nan,
      );
      expect(negElapsed.kmProgressRaw, lessThan(0.0));
      expect(negElapsed.kmProgressClamped, 0.0);
      expect(negElapsed.projectedDaysByKm, isNotNull);
    });

    test('sortEvaluations orders all 5 statuses & tie-breakers deterministically without mutating input', () {
      final List<MaintenancePlanItem> items = <MaintenancePlanItem>[
        makePlanItem(id: 'inactive', active: false, criticality: Criticality.high),
        makePlanItem(
          id: 'ok_later',
          intervalKm: 10000,
          intervalMonths: null,
          lastDoneKm: 115000,
          criticality: Criticality.high,
        ),
        makePlanItem(
          id: 'ok_sooner',
          intervalKm: 10000,
          intervalMonths: null,
          lastDoneKm: 110000,
          criticality: Criticality.low,
        ),
        makePlanItem(id: 'uninit_med', criticality: Criticality.medium),
        makePlanItem(id: 'uninit_high', criticality: Criticality.high),
        makePlanItem(
          id: 'due_high',
          intervalKm: 10000,
          intervalMonths: null,
          lastDoneKm: 106500,
          criticality: Criticality.high,
        ),
        makePlanItem(
          id: 'over_med',
          intervalKm: 10000,
          intervalMonths: null,
          lastDoneKm: 105000,
          criticality: Criticality.medium,
        ),
        makePlanItem(
          id: 'over_high',
          intervalKm: 10000,
          intervalMonths: null,
          lastDoneKm: 105500,
          criticality: Criticality.high,
        ),
      ];

      final List<EvaluatedPlanItem> unsorted = items
          .map(
            (e) => evaluatePlanItem(
              e,
              currentOdometerKm: 116000,
              now: fixedNow,
              avgKmPerDay: 40.0,
            ),
          )
          .toList();
      final String originalFirstId = unsorted.first.item.id;

      final List<EvaluatedPlanItem> sorted = sortEvaluations(unsorted);
      expect(unsorted.first.item.id, originalFirstId); // unmutated
      expect(sorted.map((e) => e.item.id).toList(), <String>[
        'over_high',
        'over_med',
        'due_high',
        'uninit_high',
        'uninit_med',
        'ok_sooner',
        'ok_later',
        'inactive',
      ]);
    });
  });

  group('D. evaluateMilestoneRadar', () {
    test('covers 95k, 116k, 119.6k -> +10d, 120k, 125k, 125001 -> 140k, 140k -> 160k, and item lists', () {
      final List<EvaluatedPlanItem> evals = evaluateAndSortPlan(
        <MaintenancePlanItem>[
          makePlanItem(
            id: 'atf_sp3',
            templateKey: 'atf_sp3',
            intervalKm: 50000,
            intervalMonths: 48,
            lastDoneKm: 70000, // due 120000 -> dueForMilestone
          ),
          makePlanItem(
            id: 'valve_clearance',
            templateKey: 'valve_clearance',
            intervalKm: 40000,
            intervalMonths: 36,
            lastDoneKm: null, // unverifiedCritical
          ),
          makePlanItem(
            id: 'inactive_crit',
            templateKey: 'brake_fluid',
            intervalKm: 40000,
            intervalMonths: 24,
            active: false, // must be excluded
          ),
        ],
        currentOdometerKm: 119600,
        now: DateTime.utc(2026, 5, 30),
        avgKmPerDay: 40.0,
      );

      final MilestoneRadar radar1196 = evaluateMilestoneRadar(
        currentOdometerKm: 119600,
        now: DateTime.utc(2026, 5, 30),
        avgKmPerDay: 40.0,
        evaluatedItems: evals,
      );
      expect(radar1196.targetKm, 120000);
      expect(radar1196.kmToMilestone, 400);
      expect(radar1196.isReached, isFalse);
      expect(radar1196.progress, closeTo(0.98, 0.0001));
      expect(radar1196.projectedArrivalDate, DateTime.utc(2026, 6, 9));
      expect(radar1196.dueForMilestone.map((e) => e.item.id), <String>['atf_sp3']);
      expect(
        radar1196.unverifiedCritical.map((e) => e.item.id),
        <String>['valve_clearance'],
      );
      expect(radar1196.totalAttentionCount, 2);

      // 95k clamps progress to 0.0
      final MilestoneRadar radar95 = evaluateMilestoneRadar(
        currentOdometerKm: 95000,
        now: fixedNow,
        avgKmPerDay: 40.0,
        evaluatedItems: const <EvaluatedPlanItem>[],
      );
      expect(radar95.targetKm, 120000);
      expect(radar95.progress, 0.0);

      // 120k reached
      final MilestoneRadar radar120 = evaluateMilestoneRadar(
        currentOdometerKm: 120000,
        now: fixedNow,
        avgKmPerDay: 40.0,
        evaluatedItems: const <EvaluatedPlanItem>[],
      );
      expect(radar120.isReached, isTrue);
      expect(radar120.kmToMilestone, 0);
      expect(radar120.progress, 1.0);
      expect(radar120.projectedArrivalDate, normalizeCalendarDate(fixedNow));

      // 125k stays at 120k; 125001 advances to 140k; 140000 advances to 160k
      expect(
        evaluateMilestoneRadar(
          currentOdometerKm: 125000,
          now: fixedNow,
          avgKmPerDay: 40.0,
          evaluatedItems: const <EvaluatedPlanItem>[],
        ).targetKm,
        120000,
      );
      final MilestoneRadar radar125001 = evaluateMilestoneRadar(
        currentOdometerKm: 125001,
        now: fixedNow,
        avgKmPerDay: 40.0,
        evaluatedItems: const <EvaluatedPlanItem>[],
      );
      expect(radar125001.targetKm, 140000);
      expect(radar125001.baseStartKm, 120000);
      expect(radar125001.isReached, isFalse);

      final MilestoneRadar radar140k = evaluateMilestoneRadar(
        currentOdometerKm: 140000,
        now: fixedNow,
        avgKmPerDay: 40.0,
        evaluatedItems: const <EvaluatedPlanItem>[],
      );
      expect(radar140k.targetKm, 160000);
      expect(radar140k.progress, 0.0);
    });
  });

  group('E. citvScheduleForPlate (Peru MTC Official 0..9 Table)', () {
    test('maps all 10 digits 0..9 accurately using synthetic plates', () {
      const Map<int, ({List<int> months, String label})> expected =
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

      for (int d = 0; d <= 9; d++) {
        final CitvScheduleInfo? info = citvScheduleForPlate(
          'TST-00$d',
          DateTime.utc(2026, 1, 15),
        );
        expect(info, isNotNull);
        expect(info!.lastDigit, d);
        expect(info.months, expected[d]!.months);
        expect(info.monthRangeLabel, expected[d]!.label);
        expect(info.glpAdvisory, contains('GLP'));
      }
    });

    test('handles whitespace, single digit, invalid/blank plates, inWindow, rollover, and leap Feb 29', () {
      expect(citvScheduleForPlate(null, fixedNow), isNull);
      expect(citvScheduleForPlate('', fixedNow), isNull);
      expect(citvScheduleForPlate('   ', fixedNow), isNull);
      expect(citvScheduleForPlate('ABC-12X', fixedNow), isNull);
      expect(citvScheduleForPlate('TST-007-', fixedNow), isNull);

      final CitvScheduleInfo? trimmed = citvScheduleForPlate(
        ' abc-127 ',
        DateTime.utc(2026, 10, 5),
      );
      expect(trimmed, isNotNull);
      expect(trimmed!.lastDigit, 7);
      expect(trimmed.monthRangeLabel, 'Octubre');
      expect(trimmed.isCurrentMonthInWindow, isTrue);
      expect(trimmed.windowStartDate, DateTime.utc(2026, 10, 1));
      expect(trimmed.windowEndDate, DateTime.utc(2026, 10, 31));

      // Single digit '0' in leap year 2024 vs rollover to leap year 2028
      final CitvScheduleInfo? leap2024 = citvScheduleForPlate(
        '0',
        DateTime.utc(2024, 2, 10),
      );
      expect(leap2024!.isCurrentMonthInWindow, isTrue);
      expect(leap2024.windowEndDate, DateTime.utc(2024, 2, 29));

      final CitvScheduleInfo? rolloverTo2028 = citvScheduleForPlate(
        'ABC-120',
        DateTime.utc(2027, 3, 1),
      );
      expect(rolloverTo2028!.isCurrentMonthInWindow, isFalse);
      expect(rolloverTo2028.windowStartDate, DateTime.utc(2028, 1, 1));
      expect(rolloverTo2028.windowEndDate, DateTime.utc(2028, 2, 29));
    });
  });

  group('F. Prefill & Record-to-Plan / Odometer Sync', () {
    final Vehicle vehicle = KiaRio2012GlpTemplate.defaultVehicle(
      now: fixedNow,
      currentOdometerKm: 116000,
    );

    test('prefillRecordFromPlanItem maps all 4 action types accurately', () {
      expect(
        prefillRecordFromPlanItem(
          makePlanItem(id: 'soat', actionType: MaintenanceActionType.legal),
          vehicle,
          fixedNow,
        ).type,
        MaintenanceRecordType.legal,
      );
      expect(
        prefillRecordFromPlanItem(
          makePlanItem(id: 'val', actionType: MaintenanceActionType.inspect),
          vehicle,
          fixedNow,
        ).type,
        MaintenanceRecordType.inspection,
      );
      expect(
        prefillRecordFromPlanItem(
          makePlanItem(id: 'oil', actionType: MaintenanceActionType.replace),
          vehicle,
          fixedNow,
        ).type,
        MaintenanceRecordType.preventive,
      );
      expect(
        prefillRecordFromPlanItem(
          makePlanItem(id: 'cal', actionType: MaintenanceActionType.service),
          vehicle,
          fixedNow,
        ).type,
        MaintenanceRecordType.preventive,
      );
    });

    test('syncOnRecordCreate advances plan & odometer, ignores backdated/unknown, respects same-day km', () {
      final MaintenancePlanItem oil = makePlanItem(
        id: 'engine_oil',
        lastDoneKm: 110000,
        lastDoneDate: DateTime.utc(2026, 2, 1),
      );
      final List<OdometerLog> logs = <OdometerLog>[
        makeLog('l1', DateTime.utc(2026, 5, 1), 116000),
      ];

      // Forward create advancing odometer from 116000 -> 117000
      final RecordSyncResult forward = syncOnRecordCreate(
        newRecord: makeRecord(
          id: 'r1',
          date: DateTime.utc(2026, 5, 26),
          km: 117000,
          linked: const <String>['engine_oil', 'nonexistent_id'],
        ),
        vehicle: vehicle,
        planItems: <MaintenancePlanItem>[oil],
        existingOdometerLogs: logs,
        now: fixedNow,
        newOdometerLogId: 'l2',
      );
      expect(forward.updatedPlanItems.length, 1);
      expect(forward.updatedPlanItems.first.lastDoneKm, 117000);
      expect(forward.updatedPlanItems.first.lastDoneDate, DateTime.utc(2026, 5, 26));
      expect(forward.updatedVehicle, isNotNull);
      expect(forward.updatedVehicle!.currentOdometerKm, 117000);
      expect(forward.updatedVehicle!.avgKmPerDay, 40.0); // 1000 / 25d
      expect(forward.newOdometerLog!.id, 'l2');
      expect(forward.newOdometerLog!.source, OdometerLogSource.maintenance);

      // Backdated create NEVER overwrites newer baseline and NEVER regresses odometer
      final RecordSyncResult backdated = syncOnRecordCreate(
        newRecord: makeRecord(
          id: 'r_old',
          date: DateTime.utc(2025, 12, 1),
          km: 104000,
          linked: const <String>['engine_oil'],
        ),
        vehicle: vehicle,
        planItems: <MaintenancePlanItem>[oil],
        existingOdometerLogs: logs,
        now: fixedNow,
        newOdometerLogId: 'l3',
      );
      expect(backdated.updatedPlanItems, isEmpty);
      expect(backdated.updatedVehicle, isNull);
      expect(backdated.newOdometerLog, isNull);

      // Same-day lower km does NOT regress; same-day higher km updates
      final RecordSyncResult sameDayLower = syncOnRecordCreate(
        newRecord: makeRecord(
          id: 'r_same_low',
          date: DateTime.utc(2026, 2, 1),
          km: 109500,
          linked: const <String>['engine_oil'],
        ),
        vehicle: vehicle,
        planItems: <MaintenancePlanItem>[oil],
        existingOdometerLogs: logs,
        now: fixedNow,
        newOdometerLogId: 'l4',
      );
      expect(sameDayLower.updatedPlanItems, isEmpty);

      final RecordSyncResult sameDayHigher = syncOnRecordCreate(
        newRecord: makeRecord(
          id: 'r_same_high',
          date: DateTime.utc(2026, 2, 1),
          km: 110500,
          linked: const <String>['engine_oil'],
        ),
        vehicle: vehicle,
        planItems: <MaintenancePlanItem>[oil],
        existingOdometerLogs: logs,
        now: fixedNow,
        newOdometerLogId: 'l5',
      );
      expect(sameDayHigher.updatedPlanItems.single.lastDoneKm, 110500);
    });

    test('syncOnRecordUpdate and syncOnRecordDelete revert accurately and never regress odometer', () {
      final MaintenanceRecord oldRec = makeRecord(
        id: 'r1',
        date: DateTime.utc(2026, 1, 10),
        km: 109000,
        linked: const <String>['engine_oil'],
      );
      final MaintenanceRecord latestRec = makeRecord(
        id: 'r2',
        date: DateTime.utc(2026, 5, 20),
        km: 116000,
        linked: const <String>['engine_oil'],
      );
      final MaintenancePlanItem oil = makePlanItem(
        id: 'engine_oil',
        lastDoneKm: 116000,
        lastDoneDate: DateTime.utc(2026, 5, 20),
      );

      // Unlinking latest reverts to previous linked record r1
      final RecordSyncResult unlinkedLatest = syncOnRecordUpdate(
        oldRecord: latestRec,
        newRecord: latestRec.copyWith(linkedPlanItemIds: const <String>[]),
        vehicle: vehicle,
        planItems: <MaintenancePlanItem>[oil],
        existingRecords: <MaintenanceRecord>[oldRec, latestRec],
        existingOdometerLogs: const <OdometerLog>[],
        now: fixedNow,
        newOdometerLogId: 'l_upd',
      );
      expect(unlinkedLatest.updatedPlanItems.single.lastDoneKm, 109000);
      expect(
        unlinkedLatest.updatedPlanItems.single.lastDoneDate,
        DateTime.utc(2026, 1, 10),
      );
      expect(unlinkedLatest.updatedVehicle, isNull);

      // Editing latest record date backward below r1 promotes r1 as latest
      final RecordSyncResult movedEarlier = syncOnRecordUpdate(
        oldRecord: latestRec,
        newRecord: latestRec.copyWith(
          date: DateTime.utc(2025, 11, 1),
          odometerKm: 105000,
        ),
        vehicle: vehicle,
        planItems: <MaintenancePlanItem>[oil],
        existingRecords: <MaintenanceRecord>[oldRec, latestRec],
        existingOdometerLogs: const <OdometerLog>[],
        now: fixedNow,
        newOdometerLogId: 'l_upd2',
      );
      expect(movedEarlier.updatedPlanItems.single.lastDoneKm, 109000);

      // Unlinking older non-latest record leaves plan untouched
      final RecordSyncResult unlinkOlder = syncOnRecordUpdate(
        oldRecord: oldRec,
        newRecord: oldRec.copyWith(linkedPlanItemIds: const <String>[]),
        vehicle: vehicle,
        planItems: <MaintenancePlanItem>[oil],
        existingRecords: <MaintenanceRecord>[oldRec, latestRec],
        existingOdometerLogs: const <OdometerLog>[],
        now: fixedNow,
        newOdometerLogId: 'l_upd3',
      );
      expect(unlinkOlder.updatedPlanItems, isEmpty);

      // Delete latest reverts to r1
      final RecordSyncResult delLatest = syncOnRecordDelete(
        deletedRecord: latestRec,
        planItems: <MaintenancePlanItem>[oil],
        remainingRecords: <MaintenanceRecord>[oldRec],
        now: fixedNow,
      );
      expect(delLatest.updatedPlanItems.single.lastDoneKm, 109000);
      expect(delLatest.updatedVehicle, isNull);

      // Delete sole linked record clears lastDoneKm & lastDoneDate to null
      final RecordSyncResult delOnly = syncOnRecordDelete(
        deletedRecord: latestRec,
        planItems: <MaintenancePlanItem>[oil],
        remainingRecords: const <MaintenanceRecord>[],
        now: fixedNow,
      );
      expect(delOnly.updatedPlanItems.single.lastDoneKm, isNull);
      expect(delOnly.updatedPlanItems.single.lastDoneDate, isNull);

      // Delete older non-latest leaves plan untouched
      final RecordSyncResult delOlder = syncOnRecordDelete(
        deletedRecord: oldRec,
        planItems: <MaintenancePlanItem>[oil],
        remainingRecords: <MaintenanceRecord>[latestRec],
        now: fixedNow,
      );
      expect(delOlder.updatedPlanItems, isEmpty);

      // Regression: editing a previously-unlinked record that shares coincident (date, km)
      // with a plan item's newer baseline must NOT regress that plan item backward
      final MaintenancePlanItem brakes = makePlanItem(
        id: 'brake_pads_rotors',
        lastDoneKm: 116000,
        lastDoneDate: DateTime.utc(2026, 5, 30),
      );
      final MaintenanceRecord unlinkedCoincident = makeRecord(
        id: 'r_unlinked',
        date: DateTime.utc(2026, 5, 30),
        km: 116000,
        linked: const <String>[],
      );
      final RecordSyncResult editUnlinked = syncOnRecordUpdate(
        oldRecord: unlinkedCoincident,
        newRecord: unlinkedCoincident.copyWith(
          date: DateTime.utc(2026, 1, 15),
          odometerKm: 108000,
          linkedPlanItemIds: const <String>['brake_pads_rotors'],
        ),
        vehicle: vehicle,
        planItems: <MaintenancePlanItem>[brakes],
        existingRecords: <MaintenanceRecord>[unlinkedCoincident],
        existingOdometerLogs: const <OdometerLog>[],
        now: fixedNow,
        newOdometerLogId: 'l_upd4',
      );
      expect(editUnlinked.updatedPlanItems, isEmpty);

      // Also verify when oldRecord was linked to a DIFFERENT plan item
      final MaintenanceRecord linkedOtherCoincident = makeRecord(
        id: 'r_other',
        date: DateTime.utc(2026, 5, 30),
        km: 116000,
        linked: const <String>['engine_oil'],
      );
      final MaintenancePlanItem oilMay30 = makePlanItem(
        id: 'engine_oil',
        lastDoneKm: 116000,
        lastDoneDate: DateTime.utc(2026, 5, 30),
      );
      final RecordSyncResult editLinkedOther = syncOnRecordUpdate(
        oldRecord: linkedOtherCoincident,
        newRecord: linkedOtherCoincident.copyWith(
          date: DateTime.utc(2026, 4, 30),
          odometerKm: 114800,
          linkedPlanItemIds: const <String>['engine_oil', 'brake_pads_rotors'],
        ),
        vehicle: vehicle,
        planItems: <MaintenancePlanItem>[oilMay30, brakes],
        existingRecords: <MaintenanceRecord>[linkedOtherCoincident],
        existingOdometerLogs: const <OdometerLog>[],
        now: fixedNow,
        newOdometerLogId: 'l_upd5',
      );
      // engine_oil WAS linked -> moves to 114800; brake_pads_rotors was NOT linked -> untouched!
      expect(editLinkedOther.updatedPlanItems.length, 1);
      expect(editLinkedOther.updatedPlanItems.single.id, 'engine_oil');
      expect(editLinkedOther.updatedPlanItems.single.lastDoneKm, 114800);

      // O-01: deleting one of two linked records sharing exact (date, odometerKm)
      // skips emitting a redundant unchanged plan item update
      final MaintenanceRecord dupSameDayA = makeRecord(
        id: 'r_dup_a',
        date: DateTime.utc(2026, 5, 20),
        km: 116000,
        linked: const <String>['engine_oil'],
      );
      final MaintenanceRecord dupSameDayB = makeRecord(
        id: 'r_dup_b',
        date: DateTime.utc(2026, 5, 20),
        km: 116000,
        linked: const <String>['engine_oil'],
      );
      final RecordSyncResult delDuplicate = syncOnRecordDelete(
        deletedRecord: dupSameDayA,
        planItems: <MaintenancePlanItem>[oil],
        remainingRecords: <MaintenanceRecord>[dupSameDayB],
        now: fixedNow,
      );
      expect(delDuplicate.updatedPlanItems, isEmpty);
    });
  });

  group('G. computeCostAnalytics', () {
    test('handles empty inputs, single point, zero spend, W1 (0.22/km), W4 (0.13/km), and yearFilter', () {
      final CostAnalyticsSummary empty = computeCostAnalytics(
        records: const <MaintenanceRecord>[],
        odometerLogs: const <OdometerLog>[],
      );
      expect(empty.totalSpent, 0.0);
      expect(empty.partsShare, 0.0);
      expect(empty.laborShare, 0.0);
      expect(empty.trackedKm, 0);
      expect(empty.costPerKm, isNull);
      expect(empty.averageRecordCost, 0.0);

      // Single odometer log + 0 spend -> null costPerKm
      final CostAnalyticsSummary zeroSpend = computeCostAnalytics(
        records: const <MaintenanceRecord>[],
        odometerLogs: <OdometerLog>[
          makeLog('1', DateTime.utc(2026, 1, 1), 116000),
          makeLog('2', DateTime.utc(2026, 5, 1), 120000),
        ],
      );
      expect(zeroSpend.trackedKm, 4000);
      expect(zeroSpend.costPerKm, isNull);

      // W1: S/ 880 / 4,000 km = S/ 0.22/km
      final CostAnalyticsSummary w1 = computeCostAnalytics(
        records: <MaintenanceRecord>[
          makeRecord(
            id: 'w1',
            date: DateTime.utc(2026, 6, 9),
            km: 120000,
            laborCost: 300.0,
            parts: <MaintenancePart>[
              MaintenancePart.create(name: 'Kit 120k', quantity: 1, unitCost: 580.0),
            ],
          ),
        ],
        odometerLogs: <OdometerLog>[
          makeLog('l1', DateTime.utc(2026, 3, 1), 116000),
          makeLog('l2', DateTime.utc(2026, 6, 9), 120000),
        ],
      );
      expect(w1.totalSpent, 880.0);
      expect(w1.trackedKm, 4000);
      expect(w1.costPerKm, 0.22);
      expect(w1.partsShare + w1.laborShare, closeTo(1.0, 0.0001));

      // W4 multi-year: S/ 1,300 / 10,000 km = S/ 0.13/km
      final List<MaintenanceRecord> w4Records = <MaintenanceRecord>[
        makeRecord(
          id: 'y25_a',
          date: DateTime.utc(2025, 3, 10),
          km: 108000,
          type: MaintenanceRecordType.preventive,
          category: MaintenanceCategory.engine,
          laborCost: 200.0,
          parts: <MaintenancePart>[
            MaintenancePart.create(name: 'Aceite', quantity: 1, unitCost: 300.0),
          ],
        ),
        makeRecord(
          id: 'y25_b',
          date: DateTime.utc(2025, 11, 20),
          km: 112000,
          type: MaintenanceRecordType.corrective,
          category: MaintenanceCategory.brakes,
          laborCost: 100.0,
          parts: <MaintenancePart>[
            MaintenancePart.create(name: 'Pastillas', quantity: 1, unitCost: 150.0),
          ],
        ),
        makeRecord(
          id: 'y26_a',
          date: DateTime.utc(2026, 2, 15),
          km: 115000,
          type: MaintenanceRecordType.inspection,
          category: MaintenanceCategory.lpg,
          laborCost: 130.0,
          parts: <MaintenancePart>[
            MaintenancePart.create(name: 'Filtros GLP', quantity: 1, unitCost: 270.0),
          ],
        ),
        makeRecord(
          id: 'y26_b',
          date: DateTime.utc(2026, 5, 10),
          km: 118000,
          type: MaintenanceRecordType.legal,
          category: MaintenanceCategory.legal,
          laborCost: 150.0,
        ),
      ];
      final CostAnalyticsSummary w4All = computeCostAnalytics(
        records: w4Records,
        odometerLogs: const <OdometerLog>[],
      );
      expect(w4All.totalSpent, 1300.0);
      expect(w4All.totalPartsCost, 720.0);
      expect(w4All.totalLaborCost, 580.0);
      expect(w4All.preventiveCost, 500.0);
      expect(w4All.correctiveCost, 250.0);
      expect(w4All.inspectionCost, 400.0);
      expect(w4All.legalCost, 150.0);
      expect(w4All.trackedKm, 10000);
      expect(w4All.costPerKm, 0.13);
      expect(w4All.annualTotals.keys.toList(), <int>[2026, 2025]);
      expect(w4All.monthlyTotals.keys.toList(), <String>[
        '2025-03',
        '2025-11',
        '2026-02',
        '2026-05',
      ]);

      final CostAnalyticsSummary w4Year2026 = computeCostAnalytics(
        records: w4Records,
        odometerLogs: const <OdometerLog>[],
        yearFilter: 2026,
      );
      expect(w4Year2026.totalSpent, 550.0);
      expect(w4Year2026.trackedKm, 3000); // 118000 - 115000
      expect(w4Year2026.recordCount, 2);
    });

    test('computeCostAnalytics sanitizes NaN and Infinity so all outputs remain finite and shares <= 1.0', () {
      final MaintenanceRecord validRec = makeRecord(
        id: 'ok',
        date: DateTime.utc(2026, 5, 1),
        km: 110000,
        laborCost: 100.0,
      );
      final MaintenanceRecord nanAllRec = MaintenanceRecord(
        id: 'nan_all',
        date: DateTime.utc(2026, 5, 10),
        odometerKm: 115000,
        type: MaintenanceRecordType.preventive,
        category: MaintenanceCategory.engine,
        title: 'Corrupt NaN',
        laborCost: double.nan,
        partsCost: double.nan,
        totalCost: double.nan,
        createdAt: fixedNow,
        updatedAt: fixedNow,
      );
      final CostAnalyticsSummary mixedNan = computeCostAnalytics(
        records: <MaintenanceRecord>[validRec, nanAllRec],
        odometerLogs: const <OdometerLog>[],
      );
      expect(mixedNan.totalSpent, 100.0);
      expect(mixedNan.totalLaborCost, 100.0);
      expect(mixedNan.totalPartsCost, 0.0);
      expect(mixedNan.averageRecordCost, 50.0);
      expect(mixedNan.partsShare, 0.0);
      expect(mixedNan.laborShare, 1.0);
      expect(mixedNan.partsShare + mixedNan.laborShare, lessThanOrEqualTo(1.0));
      expect(mixedNan.costPerKm, 0.02);

      final MaintenanceRecord nanPartsOnly = MaintenanceRecord(
        id: 'nan_parts',
        date: DateTime.utc(2026, 5, 15),
        odometerKm: 116000,
        type: MaintenanceRecordType.corrective,
        category: MaintenanceCategory.brakes,
        title: 'NaN parts',
        laborCost: 100.0,
        partsCost: double.nan,
        totalCost: 100.0,
        createdAt: fixedNow,
        updatedAt: fixedNow,
      );
      final CostAnalyticsSummary partialNan = computeCostAnalytics(
        records: <MaintenanceRecord>[nanPartsOnly],
        odometerLogs: const <OdometerLog>[],
      );
      expect(partialNan.totalPartsCost, 0.0);
      expect(partialNan.partsShare, 0.0);
      expect(partialNan.laborShare, 1.0);
      expect(partialNan.partsShare + partialNan.laborShare, lessThanOrEqualTo(1.0));

      final MaintenanceRecord infRec = MaintenanceRecord(
        id: 'inf_rec',
        date: DateTime.utc(2026, 5, 20),
        odometerKm: 120000,
        type: MaintenanceRecordType.preventive,
        category: MaintenanceCategory.engine,
        title: 'Infinity record',
        laborCost: double.infinity,
        partsCost: double.infinity,
        totalCost: double.infinity,
        createdAt: fixedNow,
        updatedAt: fixedNow,
      );
      final CostAnalyticsSummary infSummary = computeCostAnalytics(
        records: <MaintenanceRecord>[infRec],
        odometerLogs: <OdometerLog>[
          makeLog('l1', DateTime.utc(2026, 1, 1), 110000),
          makeLog('l2', DateTime.utc(2026, 5, 20), 120000),
        ],
      );
      expect(infSummary.totalSpent, 0.0);
      expect(infSummary.totalPartsCost, 0.0);
      expect(infSummary.totalLaborCost, 0.0);
      expect(infSummary.averageRecordCost, 0.0);
      expect(infSummary.partsShare, 0.0);
      expect(infSummary.laborShare, 0.0);
      expect(infSummary.costPerKm, isNull);

      // Strict partsShare + laborShare <= 1.0 on 1-ULP rounding pair (0.01 + 0.14 = 0.15)
      final MaintenanceRecord ulpPair = MaintenanceRecord.create(
        id: 'ulp_pair',
        date: DateTime.utc(2026, 5, 21),
        odometerKm: 116000,
        title: 'Ulp check',
        laborCost: 0.14,
        parts: <MaintenancePart>[
          MaintenancePart.create(name: 'Arandela', quantity: 1.0, unitCost: 0.01),
        ],
        createdAt: fixedNow,
      );
      final CostAnalyticsSummary ulpSummary = computeCostAnalytics(
        records: <MaintenanceRecord>[ulpPair],
        odometerLogs: const <OdometerLog>[],
      );
      expect(ulpSummary.partsShare, greaterThanOrEqualTo(0.0));
      expect(ulpSummary.laborShare, greaterThanOrEqualTo(0.0));
      expect(ulpSummary.partsShare + ulpSummary.laborShare, lessThanOrEqualTo(1.0));
      expect(ulpSummary.partsShare + ulpSummary.laborShare, closeTo(1.0, 1e-12));

      // Exhaustive sweep over cent pairs verifying IEEE-754 strict partsShare + laborShare <= 1.0
      for (int pCents = 1; pCents <= 40; pCents++) {
        for (int lCents = 1; lCents <= 40; lCents++) {
          final double p = pCents / 100.0;
          final double l = lCents / 100.0;
          final MaintenanceRecord rec = MaintenanceRecord.create(
            id: 'c_${pCents}_$lCents',
            date: DateTime.utc(2026, 5, 21),
            odometerKm: 116000,
            title: 'Sweep',
            laborCost: l,
            parts: <MaintenancePart>[
              MaintenancePart.create(name: 'P', quantity: 1.0, unitCost: p),
            ],
            createdAt: fixedNow,
          );
          final CostAnalyticsSummary sum = computeCostAnalytics(
            records: <MaintenanceRecord>[rec],
            odometerLogs: const <OdometerLog>[],
          );
          expect(sum.partsShare, greaterThanOrEqualTo(0.0));
          expect(sum.laborShare, greaterThanOrEqualTo(0.0));
          expect(sum.partsShare + sum.laborShare, lessThanOrEqualTo(1.0));
        }
      }

      // Mixed valid + corrupt record with totalCost: NaN (finite partsCost must NOT leak)
      final MaintenanceRecord nanTotalRec = MaintenanceRecord(
        id: 'nan_total',
        date: DateTime.utc(2026, 5, 22),
        odometerKm: 116000,
        type: MaintenanceRecordType.preventive,
        category: MaintenanceCategory.engine,
        title: 'Corrupt total NaN',
        laborCost: 0.0,
        partsCost: 100.0,
        totalCost: double.nan,
        createdAt: fixedNow,
        updatedAt: fixedNow,
      );
      final CostAnalyticsSummary mixedNanTotal = computeCostAnalytics(
        records: <MaintenanceRecord>[validRec, nanTotalRec],
        odometerLogs: const <OdometerLog>[],
      );
      expect(mixedNanTotal.totalSpent, 100.0);
      expect(mixedNanTotal.totalPartsCost, 0.0);
      expect(mixedNanTotal.totalLaborCost, 100.0);
      expect(mixedNanTotal.partsShare, 0.0);
      expect(mixedNanTotal.laborShare, 1.0);
      expect(
        mixedNanTotal.partsShare + mixedNanTotal.laborShare,
        lessThanOrEqualTo(1.0),
      );

      // Inconsistent finite record (parts=80, labor=80, total=100) normalizes to 0.5 + 0.5 == 1.0
      final MaintenanceRecord inconsistentRec = MaintenanceRecord(
        id: 'inconsistent',
        date: DateTime.utc(2026, 5, 23),
        odometerKm: 116000,
        type: MaintenanceRecordType.corrective,
        category: MaintenanceCategory.brakes,
        title: 'Inconsistent costs',
        laborCost: 80.0,
        partsCost: 80.0,
        totalCost: 100.0,
        createdAt: fixedNow,
        updatedAt: fixedNow,
      );
      final CostAnalyticsSummary inconsistentSum = computeCostAnalytics(
        records: <MaintenanceRecord>[inconsistentRec],
        odometerLogs: const <OdometerLog>[],
      );
      expect(inconsistentSum.partsShare, 0.5);
      expect(inconsistentSum.laborShare, 0.5);
      expect(inconsistentSum.partsShare + inconsistentSum.laborShare, 1.0);

      // Huge double overflow (parts=1e308, labor=1e308, total=1e308) rescales cleanly to 0.5 + 0.5 == 1.0
      final MaintenanceRecord hugeRec = MaintenanceRecord(
        id: 'huge_1e308',
        date: DateTime.utc(2026, 5, 24),
        odometerKm: 116000,
        type: MaintenanceRecordType.preventive,
        category: MaintenanceCategory.engine,
        title: 'Huge double',
        laborCost: 1e308,
        partsCost: 1e308,
        totalCost: 1e308,
        createdAt: fixedNow,
        updatedAt: fixedNow,
      );
      final CostAnalyticsSummary hugeSum = computeCostAnalytics(
        records: <MaintenanceRecord>[hugeRec],
        odometerLogs: const <OdometerLog>[],
      );
      expect(hugeSum.totalSpent.isFinite, isTrue);
      expect(hugeSum.partsShare, 0.5);
      expect(hugeSum.laborShare, 0.5);
      expect(hugeSum.partsShare + hugeSum.laborShare, 1.0);
    });
  });

  group('H. Pure-Dart Peru Formatters & Part Helpers', () {
    test('round2, calculate*, formatPen, formatKm, formatCostPerKm, dates, and quantity', () {
      expect(round2(0.1 + 0.2), 0.3);
      expect(round2(-0.0).isNegative, isFalse);
      expect(round2(-0.001).isNegative, isFalse);
      expect(round2(double.nan).isNaN, isTrue);
      expect(round2(double.infinity), double.infinity);

      expect(calculatePartSubtotal(3.6, 45.0), 162.0);
      expect(
        calculatePartsCost(<MaintenancePart>[
          MaintenancePart.create(name: 'A', quantity: 3.6, unitCost: 45.0),
          MaintenancePart.create(name: 'B', quantity: 1.0, unitCost: 35.0),
        ]),
        197.0,
      );
      expect(calculateTotalCost(50.0, 197.0), 247.0);

      expect(formatPen(0.0), 'S/ 0.00');
      expect(formatPen(-0.001), 'S/ 0.00');
      expect(formatPen(1300.0), 'S/ 1,300.00');
      expect(formatPen(-45.5), '-S/ 45.50');
      expect(formatPen(45.0, currency: 'USD'), r'$ 45.00');
      expect(formatPen(1300.0, includeSymbol: false), '1,300.00');
      expect(formatPen(double.nan), 'S/ 0.00');
      expect(formatPen(double.infinity), 'S/ 0.00');
      expect(formatPen(double.negativeInfinity), 'S/ 0.00');
      expect(formatPen(1e25), 'S/ 1e+25');
      expect(formatPen(-1e25), '-S/ 1e+25');
      expect(formatPen(1e308), 'S/ 1e+308');
      expect(formatPen(-1e308), '-S/ 1e+308');
      expect(formatPen(1e25, includeSymbol: false), '1e+25');
      expect(formatPen(-1e25, includeSymbol: false), '-1e+25');

      expect(formatKm(116000), '116,000 km');
      expect(formatKm(0), '0 km');
      expect(formatKm(-500), '-500 km');
      expect(formatKm(116000, includeUnit: false), '116,000');

      expect(formatCostPerKm(0.22), 'S/ 0.22/km');
      expect(formatCostPerKm(null), 'N/D');
      expect(formatCostPerKm(double.nan, emptyPlaceholder: '-'), '-');

      expect(formatDatePe(DateTime.utc(2026, 6, 9)), '09/06/2026');
      expect(formatDatePe(DateTime(2024, 2, 29)), '29/02/2024');

      // 2026-05-30 02:15 UTC -> 2026-05-29 21:15 America/Lima (UTC-5 rollback across midnight)
      expect(
        formatDateTimeLima(DateTime.utc(2026, 5, 30, 2, 15)),
        '29/05/2026 21:15',
      );

      expect(formatQuantity(4.0), '4');
      expect(formatQuantity(3.6), '3.6');
      expect(formatQuantity(3.75), '3.75');
      expect(formatQuantity(0.01), '0.01');
      expect(formatQuantity(double.nan), '0');
      expect(formatQuantity(double.infinity), '0');
      expect(formatQuantity(1e19), isNot('9223372036854775807'));
      expect(formatQuantity(1e30), isNot('9223372036854775807'));
    });
  });
}
