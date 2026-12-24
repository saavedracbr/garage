import '../domain/domain.dart';
import 'notification_service.dart';

/// Safe no-op [NotificationScheduler] used on Flutter Web and non-Android
/// platforms where offline scheduled local notifications are unavailable.
class WebNoopNotificationService implements NotificationScheduler {
  const WebNoopNotificationService();

  @override
  bool get isSupportedOnPlatform => false;

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> requestPermission() async => false;

  @override
  Future<void> rescheduleAll({
    required Vehicle vehicle,
    required UserPreferences preferences,
    required List<EvaluatedPlanItem> evaluatedItems,
    required DateTime now,
  }) async {}

  @override
  Future<void> cancelAll() async {}
}
