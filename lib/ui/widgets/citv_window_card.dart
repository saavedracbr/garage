import 'package:material_ui/material_ui.dart';

import '../../domain/domain.dart';
import '../theme/app_theme.dart';
import 'status_chip.dart';

/// Legal compliance card combining SOAT status, CITV status, and Peru's
/// official MTC inspection window derived from the optional plate last digit.
class CitvWindowCard extends StatelessWidget {
  const CitvWindowCard({
    super.key = const Key('citv_window_card'),
    required this.citvSchedule,
    this.soatItem,
    this.citvItem,
    this.onOpenVehicleProfile,
    this.onMarkDone,
  });

  final CitvScheduleInfo? citvSchedule;
  final EvaluatedPlanItem? soatItem;
  final EvaluatedPlanItem? citvItem;
  final VoidCallback? onOpenVehicleProfile;
  final ValueChanged<EvaluatedPlanItem>? onMarkDone;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final CitvScheduleInfo? schedule = citvSchedule;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(Icons.verified_user_outlined, color: scheme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'SOAT y Revisión Técnica (CITV — MTC)',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (soatItem != null)
              _LegalItemTile(
                label: 'SOAT',
                evaluated: soatItem!,
                onMarkDone: onMarkDone,
              ),
            if (citvItem != null) ...<Widget>[
              const SizedBox(height: 8),
              _LegalItemTile(
                label: 'Revisión Técnica CITV',
                evaluated: citvItem!,
                onMarkDone: onMarkDone,
              ),
            ],
            const Divider(height: 24),
            if (schedule != null) ...<Widget>[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  Text(
                    'Ventana MTC (placa terminada en ${schedule.lastDigit}): '
                    '${schedule.monthRangeLabel}',
                    style: AppTypography.tabular(
                      theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (schedule.isCurrentMonthInWindow)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.primary.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        'Ventana activa este mes',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: scheme.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                schedule.glpAdvisory,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ] else ...<Widget>[
              Text(
                'Registra tu placa opcional en el perfil privado del vehículo '
                'para calcular automáticamente tu mes oficial de Revisión '
                'Técnica según el cronograma MTC.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              if (onOpenVehicleProfile != null) ...<Widget>[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: onOpenVehicleProfile,
                  icon: const Icon(Icons.badge_outlined),
                  label: const Text('Configurar placa en perfil'),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _LegalItemTile extends StatelessWidget {
  const _LegalItemTile({
    required this.label,
    required this.evaluated,
    this.onMarkDone,
  });

  final String label;
  final EvaluatedPlanItem evaluated;
  final ValueChanged<EvaluatedPlanItem>? onMarkDone;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final DateTime? dueDate = evaluated.effectiveDueDate;
    final String subtitle = dueDate != null
        ? 'Vence: ${formatDatePe(dueDate)}'
        : 'Sin fecha de vencimiento registrada';

    return Row(
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                label,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                subtitle,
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
            tooltip: 'Registrar renovación',
            onPressed: () => onMarkDone!(evaluated),
            icon: const Icon(Icons.edit_calendar_outlined),
          ),
        ],
      ],
    );
  }
}
