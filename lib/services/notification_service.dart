import '../config/app_constants.dart';
import '../domain/domain.dart';

/// Deterministic local notification specification scheduled in `America/Lima`
/// (`UTC-05:00`, no DST).
class ScheduledReminder {
  const ScheduledReminder({
    required this.id,
    required this.channelId,
    required this.title,
    required this.body,
    required this.scheduledLima,
    required this.payload,
    required this.isUrgent,
  });

  final int id;
  final String channelId;
  final String title;
  final String body;

  /// Wall-clock date and time in `America/Lima` (`UTC-05:00`), stored in a
  /// DST-immune UTC [DateTime] container so `.year/.month/.day/.hour/.minute`
  /// always match Lima local time regardless of host OS timezone.
  final DateTime scheduledLima;

  final String payload;
  final bool isUrgent;

  /// Exact physical UTC instant corresponding to [scheduledLima] (`Lima + 5h`).
  DateTime get scheduledUtc => DateTime.utc(
    scheduledLima.year,
    scheduledLima.month,
    scheduledLima.day,
    scheduledLima.hour,
    scheduledLima.minute,
    scheduledLima.second,
    scheduledLima.millisecond,
    scheduledLima.microsecond,
  ).subtract(const Duration(hours: AppConstants.timezoneUtcOffsetHours));

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is ScheduledReminder &&
        other.id == id &&
        other.channelId == channelId &&
        other.title == title &&
        other.body == body &&
        other.scheduledLima == scheduledLima &&
        other.payload == payload &&
        other.isUrgent == isUrgent;
  }

  @override
  int get hashCode => Object.hash(
    id,
    channelId,
    title,
    body,
    scheduledLima,
    payload,
    isUrgent,
  );

  @override
  String toString() =>
      'ScheduledReminder(id: $id, channelId: $channelId, '
      'scheduledLima: $scheduledLima, isUrgent: $isUrgent, payload: $payload)';
}

/// Platform abstraction for offline local notifications (Android native vs
/// Web no-op fallback).
abstract interface class NotificationScheduler {
  bool get isSupportedOnPlatform;

  Future<void> initialize();

  Future<bool> requestPermission();

  Future<void> rescheduleAll({
    required Vehicle vehicle,
    required UserPreferences preferences,
    required List<EvaluatedPlanItem> evaluatedItems,
    required DateTime now,
  });

  Future<void> cancelAll();
}

/// Pure-Dart deterministic planner computing all `America/Lima` reminders for
/// fixed-date alerts, projected mileage alerts, and periodic odometer check-ins.
abstract final class NotificationPlanner {
  static const int fixedDateSlotStride = 3;

  /// Keeps fixed-date IDs strictly in `[1000..1998]` (`< 2000`).
  static const int maxFixedDateItems = 333;

  static const int projectedKmSlotStride = 2;

  /// Keeps projected-km IDs strictly in `[2000..2999]` (`< 3000`).
  static const int maxProjectedKmItems = 500;

  /// Suppresses projected-km alerts that fall within `<= 3` calendar days of a
  /// scheduled fixed-date alert for the same plan item.
  static const int duplicateSuppressionWindowDays = 3;

  /// Converts a physical instant [instant] to `America/Lima` (`UTC-05:00`)
  /// wall-clock fields inside a UTC container.
  static DateTime toLimaWallClock(DateTime instant) => instant.toUtc().add(
    const Duration(hours: AppConstants.timezoneUtcOffsetHours),
  );

  /// Constructs a DST-immune UTC container storing `America/Lima` wall-clock
  /// fields directly.
  static DateTime limaDateTime(
    int year,
    int month,
    int day, [
    int hour = 0,
    int minute = 0,
  ]) => DateTime.utc(year, month, day, hour, minute);

  /// Computes all upcoming local reminders strictly after [now] in
  /// `America/Lima`, sorted chronologically by `(scheduledLima, id)`.
  static List<ScheduledReminder> buildSchedule({
    required Vehicle vehicle,
    required UserPreferences preferences,
    required List<EvaluatedPlanItem> evaluatedItems,
    required DateTime now,
  }) {
    if (!preferences.notificationsEnabled) {
      return const <ScheduledReminder>[];
    }

    final DateTime nowLima = toLimaWallClock(now);
    final DateTime nowLimaDate = DateTime.utc(
      nowLima.year,
      nowLima.month,
      nowLima.day,
    );

    final List<EvaluatedPlanItem> activeItems =
        evaluatedItems
            .where(
              (EvaluatedPlanItem e) =>
                  e.item.active && e.status != MaintenanceStatus.inactive,
            )
            .toList()
          ..sort((EvaluatedPlanItem a, EvaluatedPlanItem b) {
            final int byOrder = a.item.sortOrder.compareTo(b.item.sortOrder);
            if (byOrder != 0) {
              return byOrder;
            }
            return a.item.id.compareTo(b.item.id);
          });

    final List<ScheduledReminder> reminders = <ScheduledReminder>[];
    final String vehicleLabel = vehicle.displayName;

    for (int idx = 0; idx < activeItems.length; idx++) {
      final EvaluatedPlanItem evaluated = activeItems[idx];
      final MaintenancePlanItem item = evaluated.item;
      final bool isUrgent = item.isLegal || item.criticality == Criticality.high;
      final String channelId = isUrgent
          ? AppConstants.urgentNotificationChannelId
          : AppConstants.reminderNotificationChannelId;

      final List<DateTime> scheduledFixedDays = <DateTime>[];

      // 1. Fixed-date alerts (IDs 1000..1999) at 09:00 America/Lima.
      final DateTime? nextDueByTime = evaluated.nextDueDateByTime;
      if (nextDueByTime != null && idx < maxFixedDateItems) {
        final DateTime dueCal = normalizeCalendarDate(nextDueByTime, utc: true);
        final List<(int, int)> offsets = item.isLegal
            ? const <(int, int)>[(0, 30), (1, 7), (2, 0)]
            : const <(int, int)>[(1, 7), (2, 0)];

        for (final (int slot, int daysBefore) in offsets) {
          final DateTime targetDay = addCalendarDays(dueCal, -daysBefore);
          final DateTime scheduledLima = limaDateTime(
            targetDay.year,
            targetDay.month,
            targetDay.day,
            AppConstants.maintenanceReminderHourLima,
          );
          if (!scheduledLima.isAfter(nowLima)) {
            continue;
          }
          final int id =
              AppConstants.fixedDateNotificationIdBase +
              (idx * fixedDateSlotStride) +
              slot;
          scheduledFixedDays.add(targetDay);
          reminders.add(
            ScheduledReminder(
              id: id,
              channelId: channelId,
              title: _fixedDateTitle(item: item, daysBefore: daysBefore),
              body: _fixedDateBody(
                item: item,
                vehicleLabel: vehicleLabel,
                dueDate: dueCal,
                daysBefore: daysBefore,
              ),
              scheduledLima: scheduledLima,
              payload: 'plan:${item.id}:time:$daysBefore',
              isUrgent: isUrgent,
            ),
          );
        }
      }

      // 2. Projected-km alerts (IDs 2000..2999) at 09:00 America/Lima with
      // 3-day duplicate suppression against scheduled fixed-date alerts.
      final DateTime? projectedByKm = evaluated.projectedDueDateByKm;
      if (projectedByKm != null && idx < maxProjectedKmItems) {
        final DateTime projCal = normalizeCalendarDate(
          projectedByKm,
          utc: true,
        );
        const List<(int, int)> kmOffsets = <(int, int)>[(0, 7), (1, 0)];

        for (final (int slot, int daysBefore) in kmOffsets) {
          final DateTime targetDay = addCalendarDays(projCal, -daysBefore);
          final DateTime scheduledLima = limaDateTime(
            targetDay.year,
            targetDay.month,
            targetDay.day,
            AppConstants.maintenanceReminderHourLima,
          );
          if (!scheduledLima.isAfter(nowLima)) {
            continue;
          }
          final bool suppressed = scheduledFixedDays.any(
            (DateTime fixedDay) =>
                calendarDaysBetween(fixedDay, targetDay).abs() <=
                duplicateSuppressionWindowDays,
          );
          if (suppressed) {
            continue;
          }
          final int id =
              AppConstants.projectedKmNotificationIdBase +
              (idx * projectedKmSlotStride) +
              slot;
          reminders.add(
            ScheduledReminder(
              id: id,
              channelId: channelId,
              title: _projectedKmTitle(item: item, daysBefore: daysBefore),
              body: _projectedKmBody(
                item: item,
                vehicleLabel: vehicleLabel,
                nextDueKm: evaluated.nextDueKm,
                distanceUnit: preferences.distanceUnit,
                daysBefore: daysBefore,
              ),
              scheduledLima: scheduledLima,
              payload: 'plan:${item.id}:km:$daysBefore',
              isUrgent: isUrgent,
            ),
          );
        }
      }
    }

    // 3. Periodic odometer check-in reminder (ID 9001) at 19:00 America/Lima.
    if (preferences.odometerReminderDays > 0) {
      final DateTime targetDay = addCalendarDays(
        nowLimaDate,
        preferences.odometerReminderDays,
      );
      final DateTime scheduledLima = limaDateTime(
        targetDay.year,
        targetDay.month,
        targetDay.day,
        AppConstants.odometerReminderHourLima,
      );
      if (scheduledLima.isAfter(nowLima)) {
        reminders.add(
          ScheduledReminder(
            id: AppConstants.odometerReminderNotificationId,
            channelId: AppConstants.reminderNotificationChannelId,
            title: 'Actualiza el kilometraje',
            body:
                'Registra el odómetro actual de $vehicleLabel '
                '(${formatKm(vehicle.currentOdometerKm, unit: preferences.distanceUnit)} '
                'registrados) para mantener precisas tus alertas.',
            scheduledLima: scheduledLima,
            payload: 'odometer_checkin',
            isUrgent: false,
          ),
        );
      }
    }

    reminders.sort((ScheduledReminder a, ScheduledReminder b) {
      final int byTime = a.scheduledLima.compareTo(b.scheduledLima);
      if (byTime != 0) {
        return byTime;
      }
      return a.id.compareTo(b.id);
    });
    return List<ScheduledReminder>.unmodifiable(reminders);
  }

  static String _fixedDateTitle({
    required MaintenancePlanItem item,
    required int daysBefore,
  }) {
    if (daysBefore == 0) {
      return 'Vence hoy: ${item.name}';
    }
    return 'Faltan $daysBefore días: ${item.name}';
  }

  static String _fixedDateBody({
    required MaintenancePlanItem item,
    required String vehicleLabel,
    required DateTime dueDate,
    required int daysBefore,
  }) {
    final String formattedDate = formatDatePe(dueDate);
    if (daysBefore == 0) {
      return '${item.name} de tu $vehicleLabel vence hoy ($formattedDate).';
    }
    return '${item.name} de tu $vehicleLabel vence el $formattedDate '
        '(en $daysBefore días).';
  }

  static String _projectedKmTitle({
    required MaintenancePlanItem item,
    required int daysBefore,
  }) {
    if (daysBefore == 0) {
      return 'Km estimado hoy: ${item.name}';
    }
    return 'Próximo por kilometraje: ${item.name}';
  }

  static String _projectedKmBody({
    required MaintenancePlanItem item,
    required String vehicleLabel,
    required int? nextDueKm,
    required String distanceUnit,
    required int daysBefore,
  }) {
    final String kmTarget = nextDueKm != null
        ? ' (${formatKm(nextDueKm, unit: distanceUnit)})'
        : '';
    if (daysBefore == 0) {
      return 'Según tu ritmo diario, hoy alcanzas el kilometraje previsto$kmTarget '
          'para ${item.name} en tu $vehicleLabel.';
    }
    return 'Según tu ritmo diario, en ~$daysBefore días alcanzarás el kilometraje '
        'previsto$kmTarget para ${item.name} en tu $vehicleLabel.';
  }
}
