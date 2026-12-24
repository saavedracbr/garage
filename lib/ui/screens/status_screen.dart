import 'package:material_ui/material_ui.dart';

import '../../domain/domain.dart';
import '../../state/app_controller.dart';
import '../../state/garage_state.dart';
import '../theme/app_theme.dart';
import '../widgets/citv_window_card.dart';
import '../widgets/fuel_log_form_sheet.dart';
import '../widgets/milestone_120k_card.dart';
import '../widgets/odometer_history_sheet.dart';
import '../widgets/odometer_quick_modal.dart';
import '../widgets/record_form_sheet.dart';
import '../widgets/status_chip.dart';
import '../widgets/vehicle_profile_sheet.dart';
import 'check_items_screen.dart';
import 'parts_catalog_screen.dart';
import 'vehicle_vault_screen.dart';
import 'workshops_screen.dart';

/// Screen 1 (`Estado`): Vehicle card with health score, 1-tap odometer &
/// history editor, 2×2 quick tools grid, GLP efficiency strip, status KPIs,
/// prioritized alerts, 120,000 km milestone radar, and SOAT/CITV MTC card.
class StatusScreen extends StatelessWidget {
  const StatusScreen({
    super.key,
    required this.controller,
    required this.state,
  });

  final AppController controller;
  final GarageState state;

  void _openPrefilledRecord(
    BuildContext context,
    EvaluatedPlanItem evaluated,
  ) {
    final Vehicle? vehicle = state.vehicle;
    if (vehicle == null) {
      return;
    }
    final MaintenanceRecord draft = prefillRecordFromPlanItem(
      evaluated.item,
      vehicle,
      controller.now,
    );
    showRecordFormSheet(
      context,
      controller: controller,
      initialDraft: draft,
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final Vehicle? vehicle = state.vehicle;
    final String unit = state.preferences.distanceUnit;
    final String currency = state.preferences.currency;

    if (vehicle == null) {
      return const Center(child: Text('Sin vehículo configurado.'));
    }

    final List<EvaluatedPlanItem> urgentAlerts = state.urgentAlerts;
    final FuelAnalyticsSummary fuel = state.fuelAnalytics;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _VehicleHeroCard(
            vehicle: vehicle,
            state: state,
            unit: unit,
            onUpdateOdometer: () =>
                showOdometerQuickModal(context, controller: controller),
            onOpenOdometerHistory: () =>
                showOdometerHistorySheet(context, controller: controller),
            onEditProfile: () =>
                showVehicleProfileSheet(context, controller: controller),
          ),
          const SizedBox(height: 12),
          // 2x2 Quick Tools Grid
          _QuickToolsGrid(
            openCheckCount: state.openCheckItems.length,
            onOpenVault: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => VehicleVaultScreen(controller: controller),
              ),
            ),
            onOpenParts: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => PartsCatalogScreen(controller: controller),
              ),
            ),
            onOpenChecks: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => CheckItemsScreen(controller: controller),
              ),
            ),
            onOpenWorkshops: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => WorkshopsScreen(controller: controller),
              ),
            ),
          ),
          const SizedBox(height: 12),
          // Compact GLP mini-strip
          Card(
            key: const Key('status_fuel_strip'),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Wrap(
                spacing: 12,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(
                        Icons.local_gas_station_outlined,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              fuel.avgGlpKmPerGallon != null
                                  ? 'GLP prom.: ${fuel.avgGlpKmPerGallon!.toStringAsFixed(1)} km/gal'
                                  : 'Consumo GLP',
                              style: AppTypography.tabular(
                                theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Text(
                              fuel.totalFuelCost > 0
                                  ? 'Gasto: ${formatPen(fuel.totalFuelCost, currency: currency)}'
                                        '${fuel.combinedCostPerKm != null ? ' • ${formatCostPerKm(fuel.combinedCostPerKm, currency: currency, distanceUnit: unit)}' : ''}'
                                  : 'Registra tus cargas para medir km/gal',
                              style: AppTypography.tabular(
                                theme.textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  FilledButton.tonalIcon(
                    key: const Key('btn_quick_log_fuel'),
                    onPressed: () =>
                        showFuelLogFormSheet(context, controller: controller),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Tanqueada'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: <Widget>[
              _StatusKpiTile(
                label: 'Vencidos',
                count: state.overdueItems.length,
                status: MaintenanceStatus.overdue,
              ),
              _StatusKpiTile(
                label: 'Próximos',
                count: state.dueSoonItems.length,
                status: MaintenanceStatus.dueSoon,
              ),
              _StatusKpiTile(
                label: 'Al día',
                count: state.okItems.length,
                status: MaintenanceStatus.ok,
              ),
              _StatusKpiTile(
                label: 'Sin registro',
                count: state.uninitializedItems.length,
                status: MaintenanceStatus.uninitialized,
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: <Widget>[
              FilledButton.tonalIcon(
                key: const Key('btn_add_record'),
                onPressed: () =>
                    showRecordFormSheet(context, controller: controller),
                icon: const Icon(Icons.add_circle_outline),
                label: const Text('Registrar mantenimiento'),
              ),
              OutlinedButton.icon(
                key: const Key('btn_export_ics'),
                onPressed: state.isSyncing
                    ? null
                    : () => controller.exportScheduleIcs(),
                icon: const Icon(Icons.calendar_month_outlined),
                label: const Text('Exportar agenda (.ics)'),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Text(
            'Alertas prioritarias (${urgentAlerts.length})',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          if (urgentAlerts.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: <Widget>[
                    Icon(
                      Icons.check_circle_outline,
                      color: AppTheme.statusColor(
                        MaintenanceStatus.ok,
                        theme.brightness,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        state.uninitializedItems.isEmpty
                            ? 'No tienes mantenimientos vencidos ni próximos en este momento.'
                            : 'Sin alertas vencidas ni próximas. Tienes '
                                  '${state.uninitializedItems.length} servicios '
                                  'sin registro base en la pestaña Plan.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            for (final EvaluatedPlanItem evaluated in urgentAlerts)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _AlertItemCard(
                  evaluated: evaluated,
                  unit: unit,
                  onMarkDone: () => _openPrefilledRecord(context, evaluated),
                  onExportIcs: () => controller.exportSingleEventIcs(evaluated),
                ),
              ),
          if (state.milestoneRadar != null) ...<Widget>[
            const SizedBox(height: 8),
            Milestone120kCard(
              radar: state.milestoneRadar!,
              distanceUnit: unit,
              onMarkDone: (EvaluatedPlanItem item) =>
                  _openPrefilledRecord(context, item),
              onOpen120kList: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => PartsCatalogScreen(
                    controller: controller,
                    initialOnly120k: true,
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          CitvWindowCard(
            citvSchedule: state.citvSchedule,
            soatItem: state.evaluatedItemByTemplateKey('soat'),
            citvItem: state.evaluatedItemByTemplateKey('citv'),
            onOpenVehicleProfile: () =>
                showVehicleProfileSheet(context, controller: controller),
            onMarkDone: (EvaluatedPlanItem item) =>
                _openPrefilledRecord(context, item),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

class _VehicleHeroCard extends StatelessWidget {
  const _VehicleHeroCard({
    required this.vehicle,
    required this.state,
    required this.unit,
    required this.onUpdateOdometer,
    required this.onOpenOdometerHistory,
    required this.onEditProfile,
  });

  final Vehicle vehicle;
  final GarageState state;
  final String unit;
  final VoidCallback onUpdateOdometer;
  final VoidCallback onOpenOdometerHistory;
  final VoidCallback onEditProfile;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final VehicleHealthSummary health = state.vehicleHealth;
    final Color healthColor = health.score >= 85
        ? AppTheme.statusColor(MaintenanceStatus.ok, theme.brightness)
        : health.score >= 65
        ? AppTheme.statusColor(MaintenanceStatus.dueSoon, theme.brightness)
        : AppTheme.statusColor(MaintenanceStatus.overdue, theme.brightness);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.directions_car_outlined,
                    color: scheme.primary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        vehicle.displayName,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (vehicle.trim.isNotEmpty ||
                          vehicle.color.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 2),
                        Text(
                          <String>[
                            if (vehicle.trim.isNotEmpty) vehicle.trim,
                            if (vehicle.color.isNotEmpty) vehicle.color,
                          ].join(' • '),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Editar perfil del vehículo',
                  onPressed: onEditProfile,
                  icon: const Icon(Icons.edit_outlined),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: <Widget>[
                _SpecPill(label: vehicle.fuelType),
                if (vehicle.engineCode.isNotEmpty)
                  _SpecPill(label: vehicle.engineCode),
                if (vehicle.transmission.isNotEmpty)
                  _SpecPill(label: vehicle.transmission),
                if (vehicle.hasPlate)
                  _SpecPill(label: 'Placa: ${vehicle.plate}'),
              ],
            ),
            const SizedBox(height: 12),
            // Health score bar
            Row(
              children: <Widget>[
                Icon(Icons.health_and_safety_outlined, size: 18, color: healthColor),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Salud: ${health.score}/100 (${health.labelEs})',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.tabular(
                      theme.textTheme.labelLarge?.copyWith(
                        color: healthColor,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: health.score / 100.0,
                minHeight: 7,
                color: healthColor,
              ),
            ),
            const Divider(height: 24),
            Wrap(
              spacing: 16,
              runSpacing: 12,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Odómetro actual',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      formatKm(vehicle.currentOdometerKm, unit: unit),
                      style: AppTypography.tabular(
                        theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${state.effectiveAvgKmPerDay.toStringAsFixed(1)} $unit/día '
                      '• Lectura: ${formatDatePe(vehicle.lastOdometerDate)}',
                      style: AppTypography.tabular(
                        theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    FilledButton.icon(
                      key: const Key('btn_update_odometer'),
                      onPressed: onUpdateOdometer,
                      icon: const Icon(Icons.speed_outlined),
                      label: const Text('Actualizar Km'),
                    ),
                    OutlinedButton.icon(
                      key: const Key('btn_edit_odometer_history'),
                      onPressed: onOpenOdometerHistory,
                      icon: const Icon(Icons.history_outlined, size: 18),
                      label: const Text('Historial'),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickToolsGrid extends StatelessWidget {
  const _QuickToolsGrid({
    required this.openCheckCount,
    required this.onOpenVault,
    required this.onOpenParts,
    required this.onOpenChecks,
    required this.onOpenWorkshops,
  });

  final int openCheckCount;
  final VoidCallback onOpenVault;
  final VoidCallback onOpenParts;
  final VoidCallback onOpenChecks;
  final VoidCallback onOpenWorkshops;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double itemWidth = constraints.maxWidth >= 560
            ? (constraints.maxWidth - 30) / 4
            : (constraints.maxWidth - 10) / 2;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: <Widget>[
            SizedBox(
              width: itemWidth,
              child: _QuickToolTile(
                key: const Key('btn_tool_vault'),
                icon: Icons.shield_outlined,
                label: 'Bóveda offline',
                onTap: onOpenVault,
              ),
            ),
            SizedBox(
              width: itemWidth,
              child: _QuickToolTile(
                key: const Key('btn_tool_parts'),
                icon: Icons.inventory_2_outlined,
                label: 'Repuestos',
                onTap: onOpenParts,
              ),
            ),
            SizedBox(
              width: itemWidth,
              child: _QuickToolTile(
                key: const Key('btn_tool_checks'),
                icon: Icons.fact_check_outlined,
                label: 'Por revisar',
                badgeCount: openCheckCount,
                onTap: onOpenChecks,
              ),
            ),
            SizedBox(
              width: itemWidth,
              child: _QuickToolTile(
                key: const Key('btn_tool_workshops'),
                icon: Icons.storefront_outlined,
                label: 'Talleres Lima',
                onTap: onOpenWorkshops,
              ),
            ),
          ],
        );
      },
    );
  }
}

class _QuickToolTile extends StatelessWidget {
  const _QuickToolTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.badgeCount = 0,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Row(
            children: <Widget>[
              Icon(icon, size: 20, color: scheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (badgeCount > 0)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.errorContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '$badgeCount',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onErrorContainer,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SpecPill extends StatelessWidget {
  const _SpecPill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _StatusKpiTile extends StatelessWidget {
  const _StatusKpiTile({
    required this.label,
    required this.count,
    required this.status,
  });

  final String label;
  final int count;
  final MaintenanceStatus status;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Color color = AppTheme.statusColor(status, theme.brightness);

    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 148),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(AppTheme.statusIcon(status), color: color, size: 22),
              const SizedBox(width: 10),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '$count',
                      style: AppTypography.tabular(
                        theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: color,
                        ),
                      ),
                    ),
                    Text(
                      label,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AlertItemCard extends StatelessWidget {
  const _AlertItemCard({
    required this.evaluated,
    required this.unit,
    required this.onMarkDone,
    required this.onExportIcs,
  });

  final EvaluatedPlanItem evaluated;
  final String unit;
  final VoidCallback onMarkDone;
  final VoidCallback onExportIcs;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final List<String> details = <String>[];

    final int? remainingKm = evaluated.remainingKm;
    if (remainingKm != null) {
      if (remainingKm < 0) {
        details.add(
          'Vencido por ${formatKm(remainingKm.abs(), unit: unit)}',
        );
      } else {
        details.add('Faltan ${formatKm(remainingKm, unit: unit)}');
      }
    }

    final int? remainingDays = evaluated.effectiveRemainingDays;
    final DateTime? dueDate = evaluated.effectiveDueDate;
    if (remainingDays != null && dueDate != null) {
      if (remainingDays < 0) {
        details.add(
          'Venció hace ${remainingDays.abs()} días (${formatDatePe(dueDate)})',
        );
      } else if (remainingDays == 0) {
        details.add('Vence hoy (${formatDatePe(dueDate)})');
      } else {
        details.add(
          'En $remainingDays días (${formatDatePe(dueDate)})',
        );
      }
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                StatusChip(status: evaluated.status, compact: true),
                CriticalityBadge(criticality: evaluated.item.criticality),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              evaluated.item.name,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            if (details.isNotEmpty) ...<Widget>[
              const SizedBox(height: 4),
              Text(
                details.join(' • '),
                style: AppTypography.tabular(
                  theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                FilledButton.tonalIcon(
                  onPressed: onMarkDone,
                  icon: const Icon(Icons.check_circle_outline),
                  label: const Text('Marcar realizado'),
                ),
                OutlinedButton.icon(
                  onPressed: onExportIcs,
                  icon: const Icon(Icons.event_outlined),
                  label: const Text('Agendar .ics'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
