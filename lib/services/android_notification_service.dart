import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_10y.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../config/app_constants.dart';
import '../domain/domain.dart';
import 'notification_service.dart';

/// Native Android offline local notification service built on
/// `flutter_local_notifications` v22 and `timezone` (`America/Lima`).
class AndroidNotificationService implements NotificationScheduler {
  AndroidNotificationService({FlutterLocalNotificationsPlugin? plugin})
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;
  bool _initialized = false;
  tz.Location? _limaLocation;
  int _scheduleEpoch = 0;

  static const String _urgentChannelName = 'Alertas urgentes de mantenimiento';
  static const String _urgentChannelDescription =
      'Vencimientos legales (SOAT, CITV) y mantenimientos críticos.';
  static const String _reminderChannelName = 'Recordatorios de mantenimiento';
  static const String _reminderChannelDescription =
      'Proyecciones de kilometraje y actualización periódica de odómetro.';

  @override
  bool get isSupportedOnPlatform =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  Future<void> initialize() async {
    if (!isSupportedOnPlatform || _initialized) {
      return;
    }

    tz_data.initializeTimeZones();
    final tz.Location lima = tz.getLocation(AppConstants.timezoneId);
    tz.setLocalLocation(lima);
    _limaLocation = lima;

    const AndroidInitializationSettings androidSettings =
        AndroidInitializationSettings('@mipmap/ic_launcher');
    const InitializationSettings initSettings = InitializationSettings(
      android: androidSettings,
    );
    await _plugin.initialize(settings: initSettings);

    final AndroidFlutterLocalNotificationsPlugin? androidImpl = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();

    await androidImpl?.createNotificationChannel(
      const AndroidNotificationChannel(
        AppConstants.urgentNotificationChannelId,
        _urgentChannelName,
        description: _urgentChannelDescription,
        importance: Importance.high,
      ),
    );
    await androidImpl?.createNotificationChannel(
      const AndroidNotificationChannel(
        AppConstants.reminderNotificationChannelId,
        _reminderChannelName,
        description: _reminderChannelDescription,
        importance: Importance.defaultImportance,
      ),
    );

    _initialized = true;
  }

  @override
  Future<bool> requestPermission() async {
    if (!isSupportedOnPlatform) {
      return false;
    }
    await initialize();
    final AndroidFlutterLocalNotificationsPlugin? androidImpl = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    final bool? granted = await androidImpl?.requestNotificationsPermission();
    return granted ?? false;
  }

  @override
  Future<void> rescheduleAll({
    required Vehicle vehicle,
    required UserPreferences preferences,
    required List<EvaluatedPlanItem> evaluatedItems,
    required DateTime now,
  }) async {
    if (!isSupportedOnPlatform) {
      return;
    }
    final int epoch = ++_scheduleEpoch;
    await initialize();
    if (epoch != _scheduleEpoch) {
      return;
    }
    await _plugin.cancelAll();
    if (epoch != _scheduleEpoch) {
      return;
    }

    if (!preferences.notificationsEnabled) {
      return;
    }

    final tz.Location lima =
        _limaLocation ?? tz.getLocation(AppConstants.timezoneId);
    final List<ScheduledReminder> reminders = NotificationPlanner.buildSchedule(
      vehicle: vehicle,
      preferences: preferences,
      evaluatedItems: evaluatedItems,
      now: now,
    );

    for (final ScheduledReminder reminder in reminders) {
      if (epoch != _scheduleEpoch) {
        return;
      }
      final tz.TZDateTime scheduledTz = tz.TZDateTime(
        lima,
        reminder.scheduledLima.year,
        reminder.scheduledLima.month,
        reminder.scheduledLima.day,
        reminder.scheduledLima.hour,
        reminder.scheduledLima.minute,
      );
      if (!scheduledTz.isAfter(tz.TZDateTime.now(lima))) {
        continue;
      }

      final NotificationDetails details = NotificationDetails(
        android: AndroidNotificationDetails(
          reminder.channelId,
          reminder.isUrgent ? _urgentChannelName : _reminderChannelName,
          channelDescription: reminder.isUrgent
              ? _urgentChannelDescription
              : _reminderChannelDescription,
          importance: reminder.isUrgent
              ? Importance.high
              : Importance.defaultImportance,
          priority: reminder.isUrgent ? Priority.high : Priority.defaultPriority,
        ),
      );

      try {
        await _plugin.zonedSchedule(
          id: reminder.id,
          title: reminder.title,
          body: reminder.body,
          scheduledDate: scheduledTz,
          notificationDetails: details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          payload: reminder.payload,
        );
      } catch (_) {
        // Isolate individual scheduling failures (e.g. boundary ArgumentError
        // if wall clock crosses a reminder timestamp) so remaining reminders
        // are still scheduled.
      }
      if (epoch != _scheduleEpoch) {
        return;
      }
    }
  }

  @override
  Future<void> cancelAll() async {
    if (!isSupportedOnPlatform) {
      return;
    }
    final int epoch = ++_scheduleEpoch;
    await initialize();
    if (epoch != _scheduleEpoch) {
      return;
    }
    await _plugin.cancelAll();
  }
}
