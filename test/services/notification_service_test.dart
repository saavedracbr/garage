import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:garage/config/app_constants.dart';
import 'package:garage/domain/domain.dart';
import 'package:garage/services/android_notification_service.dart';
import 'package:garage/services/notification_service.dart';
import 'package:garage/services/web_noop_notification_service.dart';
import 'package:timezone/timezone.dart' as tz;

class _FakeLocalNotificationsPlugin extends Fake
    implements FlutterLocalNotificationsPlugin {
  final List<String> log = <String>[];
  final List<tz.TZDateTime> scheduledDates = <tz.TZDateTime>[];
  Duration? zonedScheduleDelay;
  int? throwArgumentErrorOnCallIndex;
  int _zonedScheduleAttempts = 0;

  @override
  Future<bool?> initialize({
    required InitializationSettings settings,
    DidReceiveNotificationResponseCallback? onDidReceiveNotificationResponse,
    DidReceiveBackgroundNotificationResponseCallback?
    onDidReceiveBackgroundNotificationResponse,
  }) async {
    log.add('initialize');
    return true;
  }

  @override
  T? resolvePlatformSpecificImplementation<
    T extends FlutterLocalNotificationsPlatform
  >() {
    return null;
  }

  @override
  Future<void> cancelAll() async {
    log.add('cancelAll');
  }

  @override
  Future<void> zonedSchedule({
    required int id,
    required tz.TZDateTime scheduledDate,
    required NotificationDetails notificationDetails,
    required AndroidScheduleMode androidScheduleMode,
    String? title,
    String? body,
    String? payload,
    DateTimeComponents? matchDateTimeComponents,
  }) async {
    final int attemptIndex = _zonedScheduleAttempts++;
    if (throwArgumentErrorOnCallIndex == attemptIndex) {
      throw ArgumentError('Must be a date in the future');
    }
    scheduledDates.add(scheduledDate);
    log.add('zonedSchedule:$id');
    if (zonedScheduleDelay != null) {
      await Future<void>.delayed(zonedScheduleDelay!);
    }
  }
}

void main() {
  final DateTime baseNow = DateTime.utc(2026, 6, 1, 13, 0); // 08:00 America/Lima

  Vehicle buildVehicle({
    int odometerKm = 116000,
    String plate = '',
    String vin = '',
    String engineSerial = '',
  }) {
    return KiaRio2012GlpTemplate.defaultVehicle(
      now: baseNow,
      currentOdometerKm: odometerKm,
      baselineCompleted: true,
    ).copyWith(plate: plate, vin: vin, engineSerial: engineSerial);
  }

  UserPreferences buildPrefs({
    bool notificationsEnabled = true,
    int odometerReminderDays = 14,
  }) {
    return UserPreferences.defaults(
      uid: 'test-user',
      now: baseNow,
      onboardingCompleted: true,
    ).copyWith(
      notificationsEnabled: notificationsEnabled,
      odometerReminderDays: odometerReminderDays,
    );
  }

  group('NotificationPlanner timezone conversion invariants', () {
    test('maps UTC instants to America/Lima wall clock and back exactly', () {
      // 2026-06-02 02:30 UTC == 2026-06-01 21:30 America/Lima (previous calendar day!)
      final DateTime lateUtc = DateTime.utc(2026, 6, 2, 2, 30);
      final DateTime lima = NotificationPlanner.toLimaWallClock(lateUtc);

      expect(lima.year, 2026);
      expect(lima.month, 6);
      expect(lima.day, 1);
      expect(lima.hour, 21);
      expect(lima.minute, 30);

      final ScheduledReminder morningReminder = ScheduledReminder(
        id: 1000,
        channelId: AppConstants.urgentNotificationChannelId,
        title: 'Test',
        body: 'Body',
        scheduledLima: NotificationPlanner.limaDateTime(2026, 6, 15, 9, 0),
        payload: 'test',
        isUrgent: true,
      );
      expect(morningReminder.scheduledUtc, DateTime.utc(2026, 6, 15, 14, 0));

      final ScheduledReminder eveningReminder = ScheduledReminder(
        id: 9001,
        channelId: AppConstants.reminderNotificationChannelId,
        title: 'Odómetro',
        body: 'Body',
        scheduledLima: NotificationPlanner.limaDateTime(2026, 6, 15, 19, 0),
        payload: 'odometer_checkin',
        isUrgent: false,
      );
      expect(eveningReminder.scheduledUtc, DateTime.utc(2026, 6, 16, 0, 0));
    });
  });

  group('NotificationPlanner.buildSchedule rules', () {
    test('returns empty list when notificationsEnabled is false', () {
      final Vehicle vehicle = buildVehicle();
      final UserPreferences prefs = buildPrefs(notificationsEnabled: false);
      final List<EvaluatedPlanItem> evaluated = evaluateAndSortPlan(
        KiaRio2012GlpTemplate.createPreviewSeed(now: baseNow).planItems,
        currentOdometerKm: vehicle.currentOdometerKm,
        now: baseNow,
        avgKmPerDay: 40.0,
      );

      final List<ScheduledReminder> plan = NotificationPlanner.buildSchedule(
        vehicle: vehicle,
        preferences: prefs,
        evaluatedItems: evaluated,
        now: baseNow,
      );

      expect(plan, isEmpty);
    });

    test(
      'schedules -30d, -7d, 0d at 09:00 Lima for legal items on urgent channel',
      () {
        final Vehicle vehicle = buildVehicle();
        final UserPreferences prefs = buildPrefs(odometerReminderDays: 0);
        // Due 2026-08-01 (61 days ahead of 2026-06-01)
        final MaintenancePlanItem soat = MaintenancePlanItem(
          id: 'soat',
          templateKey: 'soat',
          name: 'SOAT',
          category: MaintenanceCategory.legal,
          actionType: MaintenanceActionType.legal,
          intervalMonths: 12,
          criticality: Criticality.high,
          lastDoneDate: DateTime.utc(2025, 8, 1),
          sortOrder: 1,
          createdAt: baseNow,
          updatedAt: baseNow,
        );
        final List<EvaluatedPlanItem> evaluated = evaluateAndSortPlan(
          <MaintenancePlanItem>[soat],
          currentOdometerKm: vehicle.currentOdometerKm,
          now: baseNow,
          avgKmPerDay: 40.0,
        );

        final List<ScheduledReminder> plan = NotificationPlanner.buildSchedule(
          vehicle: vehicle,
          preferences: prefs,
          evaluatedItems: evaluated,
          now: baseNow,
        );

        expect(plan, hasLength(3));
        expect(plan.map((ScheduledReminder r) => r.id).toList(), <int>[
          1000,
          1001,
          1002,
        ]);
        expect(
          plan.map((ScheduledReminder r) => r.scheduledLima).toList(),
          <DateTime>[
            DateTime.utc(2026, 7, 2, 9, 0),
            DateTime.utc(2026, 7, 25, 9, 0),
            DateTime.utc(2026, 8, 1, 9, 0),
          ],
        );
        for (final ScheduledReminder r in plan) {
          expect(r.channelId, AppConstants.urgentNotificationChannelId);
          expect(r.isUrgent, isTrue);
          expect(r.scheduledUtc.hour, 14);
        }
      },
    );

    test(
      'mechanical items schedule only -7d and 0d (no -30d) and route channel by criticality',
      () {
        final Vehicle vehicle = buildVehicle();
        final UserPreferences prefs = buildPrefs(odometerReminderDays: 0);
        final MaintenancePlanItem lowBattery = MaintenancePlanItem(
          id: 'battery_lifecycle',
          name: 'Revisión de batería',
          category: MaintenanceCategory.electrical,
          actionType: MaintenanceActionType.inspect,
          intervalMonths: 24,
          criticality: Criticality.medium,
          lastDoneDate: DateTime.utc(2024, 8, 1),
          sortOrder: 1,
          createdAt: baseNow,
          updatedAt: baseNow,
        );
        final MaintenancePlanItem highOil = MaintenancePlanItem(
          id: 'engine_oil',
          name: 'Aceite de motor',
          category: MaintenanceCategory.engine,
          actionType: MaintenanceActionType.replace,
          intervalMonths: 6,
          criticality: Criticality.high,
          lastDoneDate: DateTime.utc(2026, 2, 1),
          sortOrder: 2,
          createdAt: baseNow,
          updatedAt: baseNow,
        );

        final List<EvaluatedPlanItem> evaluated = evaluateAndSortPlan(
          <MaintenancePlanItem>[lowBattery, highOil],
          currentOdometerKm: vehicle.currentOdometerKm,
          now: baseNow,
          avgKmPerDay: 40.0,
        );

        final List<ScheduledReminder> plan = NotificationPlanner.buildSchedule(
          vehicle: vehicle,
          preferences: prefs,
          evaluatedItems: evaluated,
          now: baseNow,
        );

        // 2 reminders per mechanical item = 4 total
        expect(plan, hasLength(4));
        final List<ScheduledReminder> batteryReminders = plan
            .where((ScheduledReminder r) => r.payload.contains('battery'))
            .toList();
        final List<ScheduledReminder> oilReminders = plan
            .where((ScheduledReminder r) => r.payload.contains('engine_oil'))
            .toList();

        expect(batteryReminders, hasLength(2));
        expect(
          batteryReminders.every(
            (ScheduledReminder r) =>
                r.channelId == AppConstants.reminderNotificationChannelId &&
                !r.isUrgent,
          ),
          isTrue,
        );
        expect(oilReminders, hasLength(2));
        expect(
          oilReminders.every(
            (ScheduledReminder r) =>
                r.channelId == AppConstants.urgentNotificationChannelId &&
                r.isUrgent,
          ),
          isTrue,
        );
      },
    );

    test('excludes timestamps <= nowLima and includes 1 minute ahead', () {
      final Vehicle vehicle = buildVehicle();
      final UserPreferences prefs = buildPrefs(odometerReminderDays: 0);
      final MaintenancePlanItem dueToday = MaintenancePlanItem(
        id: 'due_today',
        name: 'Servicio hoy',
        category: MaintenanceCategory.engine,
        actionType: MaintenanceActionType.service,
        intervalMonths: 6,
        criticality: Criticality.medium,
        lastDoneDate: DateTime.utc(2025, 12, 1),
        sortOrder: 1,
        createdAt: baseNow,
        updatedAt: baseNow,
      );
      final List<EvaluatedPlanItem> evaluated = evaluateAndSortPlan(
        <MaintenancePlanItem>[dueToday],
        currentOdometerKm: vehicle.currentOdometerKm,
        now: DateTime.utc(2026, 6, 1, 14, 0),
        avgKmPerDay: 40.0,
      );

      // Exact boundary: 09:00 Lima == 14:00 UTC -> excluded!
      final List<ScheduledReminder> atExactBoundary =
          NotificationPlanner.buildSchedule(
            vehicle: vehicle,
            preferences: prefs,
            evaluatedItems: evaluated,
            now: DateTime.utc(2026, 6, 1, 14, 0),
          );
      expect(atExactBoundary, isEmpty);

      // 1 minute before: 08:59 Lima == 13:59 UTC -> included!
      final List<ScheduledReminder> oneMinuteBefore =
          NotificationPlanner.buildSchedule(
            vehicle: vehicle,
            preferences: prefs,
            evaluatedItems: evaluated,
            now: DateTime.utc(2026, 6, 1, 13, 59),
          );
      expect(oneMinuteBefore, hasLength(1));
      expect(oneMinuteBefore.first.scheduledLima, DateTime.utc(2026, 6, 1, 9));
    });

    test(
      'suppresses projected-km alerts within <= 3 days of a scheduled fixed-date alert and allows >= 4 days',
      () {
        final Vehicle vehicle = buildVehicle(odometerKm: 116000);
        final UserPreferences prefs = buildPrefs(odometerReminderDays: 0);

        // avgKmPerDay = 40 -> 800 km = 20 days -> projected 2026-06-21
        // Fixed date due 2026-06-24 (3 days diff) -> BOTH -7d and 0d within <=3d -> suppressed!
        final MaintenancePlanItem suppressedItem = MaintenancePlanItem(
          id: 'item_suppressed',
          name: 'Servicio dual cercano',
          category: MaintenanceCategory.engine,
          actionType: MaintenanceActionType.replace,
          intervalKm: 7000,
          intervalMonths: 6,
          criticality: Criticality.high,
          lastDoneKm: 109800, // nextDueKm 116800 -> +800km -> 20d -> 2026-06-21
          lastDoneDate: DateTime.utc(2025, 12, 24), // due 2026-06-24 (diff=3d)
          sortOrder: 1,
          createdAt: baseNow,
          updatedAt: baseNow,
        );

        // Fixed date due 2026-07-02 (-7d = 2026-06-25, diff=4d from 2026-06-21)
        // -> neither projected-km alert (2026-06-14, 2026-06-21) is suppressed!
        final MaintenancePlanItem distinctItem = MaintenancePlanItem(
          id: 'item_distinct',
          name: 'Servicio dual separado',
          category: MaintenanceCategory.engine,
          actionType: MaintenanceActionType.replace,
          intervalKm: 7000,
          intervalMonths: 6,
          criticality: Criticality.high,
          lastDoneKm: 109800, // projected 2026-06-21
          lastDoneDate: DateTime.utc(2026, 1, 2), // due 2026-07-02 (-7d=2026-06-25, diff=4d)
          sortOrder: 2,
          createdAt: baseNow,
          updatedAt: baseNow,
        );

        final List<EvaluatedPlanItem> evaluated = evaluateAndSortPlan(
          <MaintenancePlanItem>[suppressedItem, distinctItem],
          currentOdometerKm: 116000,
          now: baseNow,
          avgKmPerDay: 40.0,
        );

        final List<ScheduledReminder> plan = NotificationPlanner.buildSchedule(
          vehicle: vehicle,
          preferences: prefs,
          evaluatedItems: evaluated,
          now: baseNow,
        );

        final List<ScheduledReminder> suppressedKm = plan
            .where((ScheduledReminder r) => r.payload.startsWith('plan:item_suppressed:km:'))
            .toList();
        final List<ScheduledReminder> distinctKm = plan
            .where((ScheduledReminder r) => r.payload.startsWith('plan:item_distinct:km:'))
            .toList();

        expect(suppressedKm, isEmpty);
        expect(distinctKm, hasLength(2));
        expect(distinctKm.every((ScheduledReminder r) => r.id >= 2000 && r.id < 3000), isTrue);
      },
    );

    test(
      'schedules biweekly odometer check-in 9001 at 19:00 Lima and omits when 0',
      () {
        final Vehicle vehicle = buildVehicle(
          plate: 'TST-007',
          vin: 'TESTVIN0000000001',
          engineSerial: 'TESTENG0000001',
        );

        final List<ScheduledReminder> enabled =
            NotificationPlanner.buildSchedule(
              vehicle: vehicle,
              preferences: buildPrefs(odometerReminderDays: 14),
              evaluatedItems: const <EvaluatedPlanItem>[],
              now: baseNow,
            );
        expect(enabled, hasLength(1));
        expect(enabled.first.id, 9001);
        expect(enabled.first.scheduledLima, DateTime.utc(2026, 6, 15, 19, 0));
        expect(enabled.first.scheduledUtc, DateTime.utc(2026, 6, 16, 0, 0));
        expect(enabled.first.channelId, AppConstants.reminderNotificationChannelId);
        // Zero PII leaked into notification text:
        expect(enabled.first.body.contains('TST-007'), isFalse);
        expect(enabled.first.body.contains('TESTVIN0000000001'), isFalse);
        expect(enabled.first.body.contains('TESTENG0000001'), isFalse);

        final List<ScheduledReminder> disabled =
            NotificationPlanner.buildSchedule(
              vehicle: vehicle,
              preferences: buildPrefs(odometerReminderDays: 0),
              evaluatedItems: const <EvaluatedPlanItem>[],
              now: baseNow,
            );
        expect(disabled, isEmpty);
      },
    );

    test('collision-proof ID caps stay strictly inside disjoint ranges for 400 items', () {
      final Vehicle vehicle = buildVehicle(odometerKm: 116000);
      final UserPreferences prefs = buildPrefs(odometerReminderDays: 14);

      final List<MaintenancePlanItem> items = List<MaintenancePlanItem>.generate(
        400,
        (int i) => MaintenancePlanItem(
          id: 'item_$i',
          name: 'Regla #$i',
          category: MaintenanceCategory.engine,
          actionType: MaintenanceActionType.service,
          intervalKm: 10000,
          intervalMonths: 12,
          criticality: Criticality.medium,
          lastDoneKm: 112000, // +6000 km -> 150d -> 2026-10-29
          lastDoneDate: DateTime.utc(2025, 9, 1), // due 2026-09-01 (>3d apart)
          sortOrder: i,
          createdAt: baseNow,
          updatedAt: baseNow,
        ),
      );
      final List<EvaluatedPlanItem> evaluated = evaluateAndSortPlan(
        items,
        currentOdometerKm: 116000,
        now: baseNow,
        avgKmPerDay: 40.0,
      );

      final List<ScheduledReminder> plan = NotificationPlanner.buildSchedule(
        vehicle: vehicle,
        preferences: prefs,
        evaluatedItems: evaluated,
        now: baseNow,
      );

      final Set<int> uniqueIds = plan.map((ScheduledReminder r) => r.id).toSet();
      expect(uniqueIds.length, plan.length);

      for (final ScheduledReminder r in plan) {
        if (r.payload.contains(':time:')) {
          expect(r.id, inInclusiveRange(1000, 1999));
        } else if (r.payload.contains(':km:')) {
          expect(r.id, inInclusiveRange(2000, 2999));
        } else {
          expect(r.id, 9001);
        }
      }
    });
  });

  group('WebNoopNotificationService', () {
    test('reports unsupported and executes all calls safely as no-ops', () async {
      const WebNoopNotificationService service = WebNoopNotificationService();
      expect(service.isSupportedOnPlatform, isFalse);
      await service.initialize();
      expect(await service.requestPermission(), isFalse);
      await service.rescheduleAll(
        vehicle: buildVehicle(),
        preferences: buildPrefs(),
        evaluatedItems: const <EvaluatedPlanItem>[],
        now: baseNow,
      );
      await service.cancelAll();
    });
  });

  group('AndroidNotificationService resilience & epoch cancellation', () {
    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
    });

    List<EvaluatedPlanItem> buildFutureSoatPlan(DateTime anchorNow) {
      // Due 60 days ahead of real wall clock -> generates 3 legal alerts (-30d, -7d, 0d)
      // plus odometer reminder 9001 = 4 future reminders total.
      final DateTime dueCal = addCalendarDays(
        normalizeCalendarDate(anchorNow, utc: true),
        60,
      );
      final MaintenancePlanItem soat = MaintenancePlanItem(
        id: 'soat',
        templateKey: 'soat',
        name: 'SOAT',
        category: MaintenanceCategory.legal,
        actionType: MaintenanceActionType.legal,
        intervalMonths: 12,
        criticality: Criticality.high,
        lastDoneDate: subtractMonths(dueCal, 12),
        sortOrder: 1,
        createdAt: anchorNow,
        updatedAt: anchorNow,
      );
      return evaluateAndSortPlan(
        <MaintenancePlanItem>[soat],
        currentOdometerKm: 116000,
        now: anchorNow,
        avgKmPerDay: 40.0,
      );
    }

    test(
      'isolates a single boundary ArgumentError so all remaining reminders still schedule',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        final _FakeLocalNotificationsPlugin fakePlugin =
            _FakeLocalNotificationsPlugin()..throwArgumentErrorOnCallIndex = 0;
        final AndroidNotificationService service = AndroidNotificationService(
          plugin: fakePlugin,
        );

        final DateTime liveNow = DateTime.now().toUtc();
        final List<EvaluatedPlanItem> evaluated = buildFutureSoatPlan(liveNow);

        await service.rescheduleAll(
          vehicle: buildVehicle(),
          preferences: buildPrefs(odometerReminderDays: 14),
          evaluatedItems: evaluated,
          now: liveNow,
        );

        final List<String> scheduled = fakePlugin.log
            .where((String entry) => entry.startsWith('zonedSchedule:'))
            .toList();
        // 4 reminders planned; attempt #0 threw ArgumentError -> remaining 3 scheduled!
        expect(scheduled, hasLength(3));
        expect(
          fakePlugin.scheduledDates.every(
            (tz.TZDateTime dt) => dt.location.name == AppConstants.timezoneId,
          ),
          isTrue,
        );
      },
    );

    test(
      'cancels an in-flight rescheduleAll() loop when cancelAll() runs concurrently',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        final _FakeLocalNotificationsPlugin fakePlugin =
            _FakeLocalNotificationsPlugin()
              ..zonedScheduleDelay = const Duration(milliseconds: 15);
        final AndroidNotificationService service = AndroidNotificationService(
          plugin: fakePlugin,
        );

        final DateTime liveNow = DateTime.now().toUtc();
        final List<EvaluatedPlanItem> evaluated = buildFutureSoatPlan(liveNow);

        final Future<void> slowReschedule = service.rescheduleAll(
          vehicle: buildVehicle(),
          preferences: buildPrefs(odometerReminderDays: 14),
          evaluatedItems: evaluated,
          now: liveNow,
        );
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await service.cancelAll();
        await slowReschedule;

        final int lastCancelIndex = fakePlugin.log.lastIndexOf('cancelAll');
        expect(lastCancelIndex, greaterThan(0));
        // No subsequent reminders (1000..1002) may be scheduled after cancelAll()!
        final List<String> scheduledAfterCancel = fakePlugin.log
            .sublist(lastCancelIndex + 1)
            .where((String entry) => entry.startsWith('zonedSchedule:'))
            .toList();
        expect(scheduledAfterCancel, isEmpty);
        final int totalScheduled = fakePlugin.log
            .where((String entry) => entry.startsWith('zonedSchedule:'))
            .length;
        expect(totalScheduled, lessThan(4));
      },
    );

    test(
      'pre-filters reminders whose wall-clock timestamp is not after TZDateTime.now(lima)',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        final _FakeLocalNotificationsPlugin fakePlugin =
            _FakeLocalNotificationsPlugin();
        final AndroidNotificationService service = AndroidNotificationService(
          plugin: fakePlugin,
        );

        // Anchor far in the past (2020) so all planned dates are <= real wall clock.
        final DateTime pastNow = DateTime.utc(2020, 1, 1, 13, 0);
        final List<EvaluatedPlanItem> evaluated = buildFutureSoatPlan(pastNow);

        await service.rescheduleAll(
          vehicle: buildVehicle(),
          preferences: buildPrefs(odometerReminderDays: 14),
          evaluatedItems: evaluated,
          now: pastNow,
        );

        final List<String> scheduled = fakePlugin.log
            .where((String entry) => entry.startsWith('zonedSchedule:'))
            .toList();
        expect(scheduled, isEmpty);
      },
    );
  });
}
