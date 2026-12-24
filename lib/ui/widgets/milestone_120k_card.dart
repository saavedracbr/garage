import 'package:material_ui/material_ui.dart';

import '../../domain/domain.dart';
import '../theme/app_theme.dart';
import 'status_chip.dart';

/// Dedicated milestone radar card highlighting proximity to the 120,000 km
/// major service milestone (and auto-advancing targets after 125,000 km).
class Milestone120kCard extends StatelessWidget {
  const Milestone120kCard({
    super.key = const Key('milestone_120k_card'),
    required this.radar,
    required this.distanceUnit,
    this.onMarkDone,
    this.onOpen120kList,
  });

  final MilestoneRadar radar;
  final String distanceUnit;
  final ValueChanged<EvaluatedPlanItem>? onMarkDone;
  final VoidCallback? onOpen120kList;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final int progressPercent = (radar.progress * 100).round();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Icon(Icons.flag_outlined, color: scheme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Radar de Hito ${formatKm(radar.targetKm, unit: distanceUnit)}',
                        style: AppTypography.tabular(
                          theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        radar.isReached
                            ? 'Hito alcanzado — revisa los servicios mayores pendientes.'
                            : 'Faltan ${formatKm(radar.kmToMilestone, unit: distanceUnit)} '
                                  '• Fecha estimada: ${formatDatePe(radar.projectedArrivalDate)}',
                        style: AppTypography.tabular(
                          theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '$progressPercent%',
                  style: AppTypography.tabular(
                    theme.textTheme.titleSmall?.copyWith(
                      color: scheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: radar.progress,
                minHeight: 8,
              ),
            ),
            if (radar.dueForMilestone.isNotEmpty) ...<Widget>[
              const SizedBox(height: 14),
              Text(
                'Servicios convergentes (${radar.dueForMilestone.length})',
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              for (final EvaluatedPlanItem item in radar.dueForMilestone.take(
                4,
              ))
                _MilestoneRow(
                  evaluated: item,
                  distanceUnit: distanceUnit,
                  onMarkDone: onMarkDone,
                ),
              if (radar.dueForMilestone.length > 4) ...<Widget>[
                const SizedBox(height: 4),
                Text(
                  '+${radar.dueForMilestone.length - 4} más en la pestaña Plan',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
            if (radar.unverifiedCritical.isNotEmpty) ...<Widget>[
              const SizedBox(height: 12),
              Text(
                'Críticos sin línea base (${radar.unverifiedCritical.length})',
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              for (final EvaluatedPlanItem item
                  in radar.unverifiedCritical.take(4))
                _MilestoneRow(
                  evaluated: item,
                  distanceUnit: distanceUnit,
                  onMarkDone: onMarkDone,
                ),
              if (radar.unverifiedCritical.length > 4) ...<Widget>[
                const SizedBox(height: 4),
                Text(
                  '+${radar.unverifiedCritical.length - 4} más en la pestaña Plan',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
            if (radar.totalAttentionCount == 0) ...<Widget>[
              const SizedBox(height: 12),
              Text(
                'Todos los servicios clave rumbo a este hito tienen seguimiento al día.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
            if (onOpen120kList != null) ...<Widget>[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                key: const Key('btn_open_120k_list'),
                onPressed: onOpen120kList,
                icon: const Icon(Icons.shopping_cart_outlined, size: 18),
                label: const Text('Lista de compras 120k'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MilestoneRow extends StatelessWidget {
  const _MilestoneRow({
    required this.evaluated,
    required this.distanceUnit,
    this.onMarkDone,
  });

  final EvaluatedPlanItem evaluated;
  final String distanceUnit;
  final ValueChanged<EvaluatedPlanItem>? onMarkDone;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final String detail;
    if (evaluated.status == MaintenanceStatus.uninitialized) {
      detail = 'Sin registro base — conviene verificar en taller';
    } else if (evaluated.nextDueKm != null) {
      detail =
          'Meta: ${formatKm(evaluated.nextDueKm!, unit: distanceUnit)}';
    } else if (evaluated.effectiveDueDate != null) {
      detail = 'Fecha: ${formatDatePe(evaluated.effectiveDueDate!)}';
    } else {
      detail = evaluated.status.labelEs;
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  evaluated.item.name,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  detail,
                  style: AppTypography.tabular(
                    theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          StatusChip(status: evaluated.status, compact: true),
          if (onMarkDone != null) ...<Widget>[
            const SizedBox(width: 4),
            IconButton(
              tooltip: 'Registrar servicio',
              onPressed: () => onMarkDone!(evaluated),
              icon: const Icon(Icons.check_circle_outline),
            ),
          ],
        ],
      ),
    );
  }
}
