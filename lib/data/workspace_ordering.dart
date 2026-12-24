import 'package:garage/config/app_constants.dart';
import 'package:garage/domain/models/check_item.dart';
import 'package:garage/domain/models/fuel_log.dart';
import 'package:garage/domain/models/maintenance_plan_item.dart';
import 'package:garage/domain/models/maintenance_record.dart';
import 'package:garage/domain/models/odometer_log.dart';
import 'package:garage/domain/models/spare_part_item.dart';
import 'package:garage/domain/models/vehicle.dart';
import 'package:garage/domain/models/workshop.dart';

/// Shared deterministic workspace ordering and active vehicle resolution used
/// identically by `InMemoryGarageRepository` and `FirestoreGarageRepository`.
abstract final class WorkspaceOrdering {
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

  static List<FuelLog> sortFuelLogs(Iterable<FuelLog> logs) {
    final List<FuelLog> sorted = List<FuelLog>.of(logs)
      ..sort((FuelLog a, FuelLog b) {
        final int dateCmp = b.date.toUtc().compareTo(a.date.toUtc());
        if (dateCmp != 0) return dateCmp;
        final int kmCmp = b.odometerKm.compareTo(a.odometerKm);
        if (kmCmp != 0) return kmCmp;
        return a.id.compareTo(b.id);
      });
    return List<FuelLog>.unmodifiable(sorted);
  }

  static List<SparePartItem> sortParts(Iterable<SparePartItem> items) {
    final List<SparePartItem> sorted = List<SparePartItem>.of(items)
      ..sort((SparePartItem a, SparePartItem b) {
        final int catCmp = a.category.labelEs.compareTo(b.category.labelEs);
        if (catCmp != 0) return catCmp;
        final int nameCmp = a.name.toLowerCase().compareTo(b.name.toLowerCase());
        if (nameCmp != 0) return nameCmp;
        return a.id.compareTo(b.id);
      });
    return List<SparePartItem>.unmodifiable(sorted);
  }

  static List<CheckItem> sortCheckItems(Iterable<CheckItem> items) {
    final List<CheckItem> sorted = List<CheckItem>.of(items)
      ..sort((CheckItem a, CheckItem b) {
        if (a.isOpen != b.isOpen) return a.isOpen ? -1 : 1;
        final int prioCmp = a.priority.sortRank.compareTo(b.priority.sortRank);
        if (prioCmp != 0) return prioCmp;
        final int dateCmp = b.reportedDate.toUtc().compareTo(a.reportedDate.toUtc());
        if (dateCmp != 0) return dateCmp;
        return a.id.compareTo(b.id);
      });
    return List<CheckItem>.unmodifiable(sorted);
  }

  static List<Workshop> sortWorkshops(Iterable<Workshop> items) {
    final List<Workshop> sorted = List<Workshop>.of(items)
      ..sort((Workshop a, Workshop b) {
        if (a.isFavorite != b.isFavorite) return a.isFavorite ? -1 : 1;
        final int nameCmp = a.name.toLowerCase().compareTo(b.name.toLowerCase());
        if (nameCmp != 0) return nameCmp;
        return a.id.compareTo(b.id);
      });
    return List<Workshop>.unmodifiable(sorted);
  }
}
