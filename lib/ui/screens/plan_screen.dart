import 'package:material_ui/material_ui.dart';

import '../../domain/domain.dart';
import '../../state/app_controller.dart';
import '../../state/garage_state.dart';
import '../theme/app_theme.dart';
import '../widgets/plan_item_form_sheet.dart';
import '../widgets/record_form_sheet.dart';
import '../widgets/status_chip.dart';

/// Screen 3 (`Ciclo de Vida / Plan`): Editable lifecycle maintenance schedule
/// with dual km/months progress bars, expandable technical notes, rule CRUD,
/// active toggles, and 1-tap `"Marcar como realizado"` record prefill.
class PlanScreen extends StatefulWidget {
  const PlanScreen({
    super.key,
    required this.controller,
    required this.state,
    this.onOpenHistoryForPlanItem,
  });

  final AppController controller;
  final GarageState state;
  final ValueChanged<String>? onOpenHistoryForPlanItem;

  @override
  State<PlanScreen> createState() => _PlanScreenState();
}

class _PlanScreenState extends State<PlanScreen> {
  MaintenanceStatus? _statusFilter;
  MaintenanceCategory? _categoryFilter;

  List<EvaluatedPlanItem> _filteredItems() {
    return widget.state.evaluatedPlan.where((EvaluatedPlanItem evaluated) {
      if (_statusFilter != null && evaluated.status != _statusFilter) {
        return false;
      }
      if (_categoryFilter != null &&
          evaluated.item.category != _categoryFilter) {
        return false;
      }
      return true;
    }).toList();
  }

  void _openMarkAsDone(EvaluatedPlanItem evaluated) {
    final Vehicle? vehicle = widget.state.vehicle;
    if (vehicle == null) {
      return;
    }
    final MaintenanceRecord draft = prefillRecordFromPlanItem(
      evaluated.item,
      vehicle,
      widget.controller.now,
    );
    showRecordFormSheet(
      context,
      controller: widget.controller,
      initialDraft: draft,
    );
  }

  void _showMatchingParts(MaintenancePlanItem item) {
    final List<SparePartItem> matches = widget.state.mergedPartsCatalog
        .where(
          (SparePartItem p) =>
              item.templateKey != null &&
              p.linkedPlanTemplateKey == item.templateKey,
        )
        .toList();
    showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) {
        final String currency = widget.state.preferences.currency;
        return AlertDialog(
          title: Text('Repuestos: ${item.name}'),
          content: SingleChildScrollView(
            child: matches.isEmpty
                ? const Text(
                    'No hay repuestos vinculados en el catálogo para esta regla.',
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: matches
                        .map(
                          (SparePartItem p) => Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  p.name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                if (p.oemCode.isNotEmpty)
                                  Text('OEM: ${p.oemCode}'),
                                if (p.aftermarketEquivalents.isNotEmpty)
                                  Text('Alt: ${p.aftermarketEquivalents}'),
                                Text(
                                  'Ref: ${formatPen(p.estimatedServiceTotalPen, currency: currency)} '
                                  '(${formatQuantity(p.defaultQuantity)} ${p.unitLabel})',
                                ),
                              ],
                            ),
                          ),
                        )
                        .toList(),
                  ),
          ),
          actions: <Widget>[
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cerrar'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final String unit = widget.state.preferences.distanceUnit;
    final List<EvaluatedPlanItem> filtered = _filteredItems();
    final List<MaintenancePlanItem> missingRules =
        widget.state.missingTemplatePlanItems;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (missingRules.isNotEmpty) ...<Widget>[
            Card(
              key: const Key('banner_plan_template_upgrade'),
              color: scheme.primaryContainer.withValues(alpha: 0.7),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Actualización recomendada (${missingRules.length} reglas GLP)',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: scheme.onPrimaryContainer,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Agrega controles de diafragmas STAG AC R02 y reprueba de cilindro GLP sin alterar tus registros actuales.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onPrimaryContainer,
                      ),
                    ),
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      key: const Key('btn_add_missing_plan_rules'),
                      onPressed: widget.state.isSyncing
                          ? null
                          : () =>
                                widget.controller.addMissingTemplatePlanItems(),
                      icon: const Icon(Icons.playlist_add, size: 18),
                      label: Text(
                        'Agregar ${missingRules.length} nuevas reglas GLP recomendadas',
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          Wrap(
            spacing: 12,
            runSpacing: 10,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Text(
                'Ciclo de vida y plan',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              FilledButton.icon(
                key: const Key('btn_add_plan_item'),
                onPressed: () => showPlanItemFormSheet(
                  context,
                  controller: widget.controller,
                ),
                icon: const Icon(Icons.add),
                label: const Text('Nueva regla'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              ChoiceChip(
                label: Text('Todos (${widget.state.evaluatedPlan.length})'),
                selected: _statusFilter == null,
                onSelected: (_) => setState(() => _statusFilter = null),
              ),
              for (final MaintenanceStatus status in MaintenanceStatus.values)
                ChoiceChip(
                  label: Text(status.labelEs),
                  selected: _statusFilter == status,
                  onSelected: (_) => setState(() => _statusFilter = status),
                ),
            ],
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<MaintenanceCategory?>(
            initialValue: _categoryFilter,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Filtrar por categoría',
              isDense: true,
            ),
            items: <DropdownMenuItem<MaintenanceCategory?>>[
              const DropdownMenuItem<MaintenanceCategory?>(
                value: null,
                child: Text('Todas las categorías'),
              ),
              for (final MaintenanceCategory category
                  in MaintenanceCategory.values)
                DropdownMenuItem<MaintenanceCategory?>(
                  value: category,
                  child: Text(category.labelEs),
                ),
            ],
            onChanged: (MaintenanceCategory? value) {
              setState(() => _categoryFilter = value);
            },
          ),
          const SizedBox(height: 16),
          if (filtered.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: <Widget>[
                    Icon(
                      Icons.build_circle_outlined,
                      size: 40,
                      color: scheme.onSurfaceVariant,
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'No hay reglas que coincidan con el filtro seleccionado.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton(
                      onPressed: () {
                        setState(() {
                          _statusFilter = null;
                          _categoryFilter = null;
                        });
                      },
                      child: const Text('Ver todas las reglas'),
                    ),
                  ],
                ),
              ),
            )
          else
            for (final EvaluatedPlanItem evaluated in filtered)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _PlanItemCard(
                  evaluated: evaluated,
                  unit: unit,
                  historyCount: widget.state.records
                      .where(
                        (MaintenanceRecord r) =>
                            r.linkedPlanItemIds.contains(evaluated.item.id),
                      )
                      .length,
                  hasCatalogPart:
                      evaluated.item.templateKey != null &&
                      widget.state.mergedPartsCatalog.any(
                        (SparePartItem p) =>
                            p.linkedPlanTemplateKey ==
                            evaluated.item.templateKey,
                      ),
                  onMarkDone: () => _openMarkAsDone(evaluated),
                  onEdit: () => showPlanItemFormSheet(
                    context,
                    controller: widget.controller,
                    existingItem: evaluated.item,
                  ),
                  onShowParts: () => _showMatchingParts(evaluated.item),
                  onOpenHistory: widget.onOpenHistoryForPlanItem == null
                      ? null
                      : () =>
                            widget.onOpenHistoryForPlanItem!(evaluated.item.id),
                  onToggleActive: (bool active) => widget.controller
                      .togglePlanItemActive(evaluated.item, active),
                ),
              ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

class _PlanItemCard extends StatelessWidget {
  const _PlanItemCard({
    required this.evaluated,
    required this.unit,
    required this.historyCount,
    required this.hasCatalogPart,
    required this.onMarkDone,
    required this.onEdit,
    required this.onShowParts,
    required this.onToggleActive,
    this.onOpenHistory,
  });

  final EvaluatedPlanItem evaluated;
  final String unit;
  final int historyCount;
  final bool hasCatalogPart;
  final VoidCallback onMarkDone;
  final VoidCallback onEdit;
  final VoidCallback onShowParts;
  final ValueChanged<bool> onToggleActive;
  final VoidCallback? onOpenHistory;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final MaintenancePlanItem item = evaluated.item;
    final Color statusColor = AppTheme.statusColor(
      evaluated.status,
      theme.brightness,
    );

    final List<String> intervalParts = <String>[
      if (item.intervalKm != null)
        'Cada ${formatKm(item.intervalKm!, unit: unit)}',
      if (item.intervalMonths != null) 'Cada ${item.intervalMonths} meses',
    ];

    final List<String> lastDoneParts = <String>[
      if (item.lastDoneKm != null) formatKm(item.lastDoneKm!, unit: unit),
      if (item.lastDoneDate != null) formatDatePe(item.lastDoneDate!),
    ];

    return Card(
      key: Key('plan_card_${item.id}'),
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
                CriticalityBadge(criticality: item.criticality),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              item.name,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              '${item.category.labelEs} • ${item.actionType.labelEs} • '
              '${intervalParts.join(' / ')}',
              style: AppTypography.tabular(
                theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              lastDoneParts.isEmpty
                  ? 'Último servicio: sin registro base'
                  : 'Último servicio: ${lastDoneParts.join(' • ')}',
              style: AppTypography.tabular(
                theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
            if (item.hasKmTrigger && item.active) ...<Widget>[
              const SizedBox(height: 10),
              _ProgressBarRow(
                label: 'Por kilometraje',
                detail: _kmDetail(),
                progress: evaluated.kmProgressClamped ?? 0.0,
                color: evaluated.kmStatus != null
                    ? AppTheme.statusColor(
                        evaluated.kmStatus!,
                        theme.brightness,
                      )
                    : statusColor,
              ),
            ],
            if (item.hasTimeTrigger && item.active) ...<Widget>[
              const SizedBox(height: 8),
              _ProgressBarRow(
                label: 'Por tiempo',
                detail: _timeDetail(),
                progress: evaluated.timeProgressClamped ?? 0.0,
                color: evaluated.timeStatus != null
                    ? AppTheme.statusColor(
                        evaluated.timeStatus!,
                        theme.brightness,
                      )
                    : statusColor,
              ),
            ],
            if (item.specNote.isNotEmpty) ...<Widget>[
              const SizedBox(height: 6),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(bottom: 8),
                dense: true,
                title: Text(
                  'Nota técnica y especificación',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                children: <Widget>[
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      item.specNote,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                FilledButton.tonalIcon(
                  key: Key('plan_mark_done_${item.id}'),
                  onPressed: onMarkDone,
                  icon: const Icon(Icons.check_circle_outline),
                  label: const Text('Marcar como realizado'),
                ),
                OutlinedButton.icon(
                  key: Key('plan_edit_${item.id}'),
                  onPressed: onEdit,
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Editar'),
                ),
                if (hasCatalogPart)
                  OutlinedButton.icon(
                    key: Key('plan_part_info_${item.id}'),
                    onPressed: onShowParts,
                    icon: const Icon(Icons.inventory_2_outlined, size: 18),
                    label: const Text('Repuesto'),
                  ),
                if (historyCount > 0 && onOpenHistory != null)
                  TextButton.icon(
                    key: Key('plan_history_jump_${item.id}'),
                    onPressed: onOpenHistory,
                    icon: const Icon(Icons.history_outlined, size: 18),
                    label: Text('Historial ($historyCount)'),
                  ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Switch(
                      key: Key('plan_toggle_active_${item.id}'),
                      activeThumbColor: scheme.primary,
                      value: item.active,
                      onChanged: onToggleActive,
                    ),
                    Text(
                      item.active ? 'Activa' : 'Inactiva',
                      style: theme.textTheme.labelMedium,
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

  String _kmDetail() {
    final int? rem = evaluated.remainingKm;
    final int? next = evaluated.nextDueKm;
    if (rem == null || next == null) {
      return 'Sin base km';
    }
    if (rem < 0) {
      return 'Vencido hace ${formatKm(rem.abs(), unit: unit)} '
          '(meta ${formatKm(next, unit: unit)})';
    }
    return 'Faltan ${formatKm(rem, unit: unit)} '
        '(meta ${formatKm(next, unit: unit)})';
  }

  String _timeDetail() {
    final int? rem = evaluated.remainingDaysByTime;
    final DateTime? next = evaluated.nextDueDateByTime;
    if (rem == null || next == null) {
      return 'Sin base fecha';
    }
    if (rem < 0) {
      return 'Vencido hace ${rem.abs()} días (${formatDatePe(next)})';
    }
    if (rem == 0) {
      return 'Vence hoy (${formatDatePe(next)})';
    }
    return 'Faltan $rem días (${formatDatePe(next)})';
  }
}

class _ProgressBarRow extends StatelessWidget {
  const _ProgressBarRow({
    required this.label,
    required this.detail,
    required this.progress,
    required this.color,
  });

  final String label;
  final String detail;
  final double progress;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Text(
              label,
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                detail,
                textAlign: TextAlign.end,
                style: AppTypography.tabular(
                  theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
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
            value: progress,
            minHeight: 7,
            color: color,
          ),
        ),
      ],
    );
  }
}
