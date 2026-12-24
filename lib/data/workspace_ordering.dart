import 'package:garage/config/app_constants.dart';
import 'package:garage/domain/models/maintenance_plan_item.dart';
import 'package:garage/domain/models/maintenance_record.dart';
import 'package:garage/domain/models/odometer_log.dart';
import 'package:garage/domain/models/vehicle.dart';

/// Shared deterministic workspace ordering and active vehicle resolution used
/// identically by `InMemoryGarageRepository` and `FirestoreGarageRepository`.
abstract final class WorkspaceOrdering {
  /// Selects the active primary vehicle deterministically:
  /// prefers `id == AppConstants.defaultVehicleDocId` (`'primary'`), otherwise
  /// selects the earliest vehicle by `createdAt` ascending then `id` ascending.
  static Vehicle? selectPrimaryVehicle(Iterable<Vehicle> vehicles) {
    final List<Vehicle> list = vehicles.toList(growable: false);
    if (list.isEmpty) return null;
    for (final Vehicle vehicle in list) {
      if (vehicle.id == AppConstants.defaultVehicleDocId) {
        return vehicle;
      }
    }
    final List<Vehicle> sorted = List<Vehicle>.of(list)
      ..sort((Vehicle a, Vehicle b) {
        final int createdCmp = a.createdAt.toUtc().compareTo(
          b.createdAt.toUtc(),
        );
        if (createdCmp != 0) return createdCmp;
        return a.id.compareTo(b.id);
      });
    return sorted.first;
  }

  /// Returns an unmodifiable list of [MaintenancePlanItem]s sorted by
  /// `sortOrder` asc, `name` asc, then `id` asc.
  static List<MaintenancePlanItem> sortPlanItems(
    Iterable<MaintenancePlanItem> items,
  ) {
    final List<MaintenancePlanItem> sorted = List<MaintenancePlanItem>.of(items)
      ..sort((MaintenancePlanItem a, MaintenancePlanItem b) {
        final int orderCmp = a.sortOrder.compareTo(b.sortOrder);
        if (orderCmp != 0) return orderCmp;
        final int nameCmp = a.name.compareTo(b.name);
        if (nameCmp != 0) return nameCmp;
        return a.id.compareTo(b.id);
      });
    return List<MaintenancePlanItem>.unmodifiable(sorted);
  }

  /// Returns an unmodifiable list of [MaintenanceRecord]s sorted by
  /// `date` desc, `odometerKm` desc, then `id` asc.
  static List<MaintenanceRecord> sortRecords(
    Iterable<MaintenanceRecord> records,
  ) {
    final List<MaintenanceRecord> sorted = List<MaintenanceRecord>.of(records)
      ..sort((MaintenanceRecord a, MaintenanceRecord b) {
        final int dateCmp = b.date.toUtc().compareTo(a.date.toUtc());
        if (dateCmp != 0) return dateCmp;
        final int kmCmp = b.odometerKm.compareTo(a.odometerKm);
        if (kmCmp != 0) return kmCmp;
        return a.id.compareTo(b.id);
      });
    return List<MaintenanceRecord>.unmodifiable(sorted);
  }

  /// Returns an unmodifiable list of [OdometerLog]s sorted by
  /// `date` desc, `odometerKm` desc, then `id` asc.
  static List<OdometerLog> sortOdometerLogs(Iterable<OdometerLog> logs) {
    final List<OdometerLog> sorted = List<OdometerLog>.of(logs)
      ..sort((OdometerLog a, OdometerLog b) {
        final int dateCmp = b.date.toUtc().compareTo(a.date.toUtc());
        if (dateCmp != 0) return dateCmp;
        final int kmCmp = b.odometerKm.compareTo(a.odometerKm);
        if (kmCmp != 0) return kmCmp;
        return a.id.compareTo(b.id);
      });
    return List<OdometerLog>.unmodifiable(sorted);
  }
}
