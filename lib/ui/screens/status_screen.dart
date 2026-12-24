import 'package:material_ui/material_ui.dart';

import '../../domain/domain.dart';
import '../../state/app_controller.dart';
import '../../state/garage_state.dart';
import '../theme/app_theme.dart';
import '../widgets/citv_window_card.dart';
import '../widgets/milestone_120k_card.dart';
import '../widgets/odometer_quick_modal.dart';
import '../widgets/record_form_sheet.dart';
import '../widgets/status_chip.dart';
import '../widgets/vehicle_profile_sheet.dart';

/// Screen 1 (`Estado`): Vehicle card, 1-tap odometer button, status KPIs,
/// prioritized alerts with inline `"Marcar realizado"` & `.ics` actions,
/// 120,000 km milestone radar, and SOAT/CITV MTC window card.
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

    if (vehicle == null) {
      return const Center(child: Text('Sin vehículo configurado.'));
    }

    final List<EvaluatedPlanItem> urgentAlerts = state.urgentAlerts;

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
          onEditProfile: () =>
              showVehicleProfileSheet(context, controller: controller),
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
    required this.onEditProfile,
  });

  final Vehicle vehicle;
  final GarageState state;
  final String unit;
  final VoidCallback onUpdateOdometer;
  final VoidCallback onEditProfile;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;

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
                FilledButton.icon(
                  key: const Key('btn_update_odometer'),
                  onPressed: onUpdateOdometer,
                  icon: const Icon(Icons.speed_outlined),
                  label: const Text('Actualizar Km'),
                ),
              ],
            ),
          ],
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
