import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../domain/domain.dart';
import '../../state/app_controller.dart';
import '../../state/garage_state.dart';
import '../theme/app_theme.dart';
import '../widgets/attachment_gallery.dart';
import '../widgets/record_form_sheet.dart';

/// Screen 3 (`Historial`): Chronological maintenance log with search across
/// title/workshop/notes/parts, type/category/year/workshop/date-range/plan-item
/// filters, attachment viewer badges, duplicate, itemized `S/` costs, and CRUD.
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({
    super.key,
    required this.controller,
    required this.state,
    this.initialPlanItemFilterId,
  });

  final AppController controller;
  final GarageState state;
  final String? initialPlanItemFilterId;

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  MaintenanceRecordType? _typeFilter;
  MaintenanceCategory? _categoryFilter;
  int? _yearFilter;
  String? _workshopFilter;
  DateTimeRange? _dateRangeFilter;
  String? _planItemFilterId;

  @override
  void initState() {
    super.initState();
    _planItemFilterId = widget.initialPlanItemFilterId;
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<MaintenanceRecord> _filterRecords() {
    final String q = _query.trim().toLowerCase();
    return widget.state.records.where((MaintenanceRecord record) {
      if (_typeFilter != null && record.type != _typeFilter) {
        return false;
      }
      if (_categoryFilter != null && record.category != _categoryFilter) {
        return false;
      }
      if (_yearFilter != null && record.date.year != _yearFilter) {
        return false;
      }
      if (_workshopFilter != null &&
          record.workshop.trim() != _workshopFilter) {
        return false;
      }
      if (_planItemFilterId != null &&
          !record.linkedPlanItemIds.contains(_planItemFilterId)) {
        return false;
      }
      if (_dateRangeFilter != null) {
        final DateTime d = normalizeCalendarDate(record.date, utc: false);
        final DateTime start = normalizeCalendarDate(
          _dateRangeFilter!.start,
          utc: false,
        );
        final DateTime end = normalizeCalendarDate(
          _dateRangeFilter!.end,
          utc: false,
        );
        if (d.isBefore(start) || d.isAfter(end)) {
          return false;
        }
      }
      if (q.isEmpty) {
        return true;
      }
      if (record.title.toLowerCase().contains(q) ||
          record.workshop.toLowerCase().contains(q) ||
          record.notes.toLowerCase().contains(q)) {
        return true;
      }
      for (final MaintenancePart part in record.parts) {
        if (part.name.toLowerCase().contains(q) ||
            part.brand.toLowerCase().contains(q) ||
            part.partNumber.toLowerCase().contains(q)) {
          return true;
        }
      }
      return false;
    }).toList();
  }

  void _clearFilters() {
    _searchController.clear();
    setState(() {
      _query = '';
      _typeFilter = null;
      _categoryFilter = null;
      _yearFilter = null;
      _workshopFilter = null;
      _dateRangeFilter = null;
      _planItemFilterId = null;
    });
  }

  Future<void> _pickDateRange() async {
    final DateTime now = widget.controller.now;
    final DateTimeRange? picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2005),
      lastDate: addCalendarDays(normalizeCalendarDate(now, utc: false), 1),
      initialDateRange: _dateRangeFilter,
      locale: const Locale('es', 'PE'),
    );
    if (picked != null && mounted) {
      setState(() => _dateRangeFilter = picked);
    }
  }

  void _duplicateRecord(MaintenanceRecord record) {
    final Vehicle? vehicle = widget.controller.state.vehicle;
    if (vehicle == null) return;
    final MaintenanceRecord draft = duplicateRecordDraft(
      record,
      vehicle,
      widget.controller.now,
    );
    showRecordFormSheet(
      context,
      controller: widget.controller,
      initialDraft: draft,
    );
  }

  Future<void> _confirmDelete(MaintenanceRecord record) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: const Text('Eliminar mantenimiento'),
          content: Text(
            '¿Deseas eliminar "${record.title}"? Las reglas del plan '
            'vinculadas volverán a su registro anterior automáticamente.',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Eliminar'),
            ),
          ],
        );
      },
    );
    if (confirmed == true) {
      await widget.controller.deleteRecord(record);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final String currency = widget.state.preferences.currency;
    final String unit = widget.state.preferences.distanceUnit;
    final List<MaintenanceRecord> filtered = _filterRecords();
    final List<String> workshops = extractWorkshopSuggestions(
      widget.state.records,
      widget.state.workshops,
    );
    final String? planFilterName = _planItemFilterId == null
        ? null
        : widget.state.planItems
              .cast<MaintenancePlanItem?>()
              .firstWhere(
                (MaintenancePlanItem? p) => p?.id == _planItemFilterId,
                orElse: () => null,
              )
              ?.name;
    final bool hasFilters =
        _query.trim().isNotEmpty ||
        _typeFilter != null ||
        _categoryFilter != null ||
        _yearFilter != null ||
        _workshopFilter != null ||
        _dateRangeFilter != null ||
        _planItemFilterId != null;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: <Widget>[
        Wrap(
          spacing: 12,
          runSpacing: 10,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            Text(
              'Historial de mantenimientos',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            FilledButton.icon(
              key: const Key('btn_add_record'),
              onPressed: () =>
                  showRecordFormSheet(context, controller: widget.controller),
              icon: const Icon(Icons.add),
              label: const Text('Registrar mantenimiento'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('history_search_field'),
          controller: _searchController,
          onChanged: (String value) => setState(() => _query = value),
          decoration: InputDecoration(
            labelText: 'Buscar por servicio, taller, notas o repuesto',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: _query.isNotEmpty
                ? IconButton(
                    tooltip: 'Limpiar búsqueda',
                    onPressed: () {
                      _searchController.clear();
                      setState(() => _query = '');
                    },
                    icon: const Icon(Icons.close),
                  )
                : null,
          ),
        ),
        const SizedBox(height: 12),
        if (_planItemFilterId != null) ...<Widget>[
          Align(
            alignment: Alignment.centerLeft,
            child: InputChip(
              key: const Key('history_plan_filter_chip'),
              label: Text('Regla: ${planFilterName ?? _planItemFilterId}'),
              onDeleted: () => setState(() => _planItemFilterId = null),
            ),
          ),
          const SizedBox(height: 8),
        ],
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            ChoiceChip(
              label: const Text('Todos'),
              selected: _typeFilter == null,
              onSelected: (_) => setState(() => _typeFilter = null),
            ),
            for (final MaintenanceRecordType type
                in MaintenanceRecordType.values)
              ChoiceChip(
                label: Text(type.labelEs),
                selected: _typeFilter == type,
                onSelected: (_) => setState(() => _typeFilter = type),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            SizedBox(
              width: 220,
              child: DropdownButtonFormField<MaintenanceCategory?>(
                initialValue: _categoryFilter,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Categoría',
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
            ),
            if (workshops.isNotEmpty)
              SizedBox(
                width: 220,
                child: DropdownButtonFormField<String?>(
                  initialValue:
                      workshops.contains(_workshopFilter) ? _workshopFilter : null,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Taller',
                    isDense: true,
                  ),
                  items: <DropdownMenuItem<String?>>[
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('Todos los talleres'),
                    ),
                    for (final String w in workshops)
                      DropdownMenuItem<String?>(value: w, child: Text(w)),
                  ],
                  onChanged: (String? value) {
                    setState(() => _workshopFilter = value);
                  },
                ),
              ),
            ActionChip(
              avatar: const Icon(Icons.date_range_outlined, size: 16),
              label: Text(
                _dateRangeFilter == null
                    ? 'Rango de fechas'
                    : '${formatDatePe(_dateRangeFilter!.start)} – ${formatDatePe(_dateRangeFilter!.end)}',
              ),
              onPressed: _pickDateRange,
            ),
            if (_dateRangeFilter != null)
              IconButton(
                tooltip: 'Quitar rango',
                onPressed: () => setState(() => _dateRangeFilter = null),
                icon: const Icon(Icons.close, size: 18),
              ),
            if (widget.state.availableRecordYears.isNotEmpty) ...<Widget>[
              ChoiceChip(
                label: const Text('Todos los años'),
                selected: _yearFilter == null,
                onSelected: (_) => setState(() => _yearFilter = null),
              ),
              for (final int year in widget.state.availableRecordYears)
                ChoiceChip(
                  label: Text('$year'),
                  selected: _yearFilter == year,
                  onSelected: (_) => setState(() => _yearFilter = year),
                ),
            ],
          ],
        ),
        const SizedBox(height: 16),
        if (filtered.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: <Widget>[
                  Icon(
                    Icons.history_outlined,
                    size: 40,
                    color: scheme.onSurfaceVariant,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    hasFilters
                        ? 'No hay mantenimientos que coincidan con tus filtros.'
                        : 'Aún no registras mantenimientos.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium,
                  ),
                  if (hasFilters) ...<Widget>[
                    const SizedBox(height: 10),
                    OutlinedButton(
                      onPressed: _clearFilters,
                      child: const Text('Limpiar filtros'),
                    ),
                  ],
                ],
              ),
            ),
          )
        else
          for (final MaintenanceRecord record in filtered)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _RecordCard(
                controller: widget.controller,
                record: record,
                currency: currency,
                unit: unit,
                onDuplicate: () => _duplicateRecord(record),
                onEdit: () => showRecordFormSheet(
                  context,
                  controller: widget.controller,
                  existingRecord: record,
                ),
                onDelete: () => _confirmDelete(record),
              ),
            ),
        const SizedBox(height: 24),
      ],
    );
  }
}

class _RecordCard extends StatelessWidget {
  const _RecordCard({
    required this.controller,
    required this.record,
    required this.currency,
    required this.unit,
    required this.onDuplicate,
    required this.onEdit,
    required this.onDelete,
  });

  final AppController controller;
  final MaintenanceRecord record;
  final String currency;
  final String unit;
  final VoidCallback onDuplicate;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;

    return Card(
      key: Key('history_record_card_${record.id}'),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                final double maxAmountWidth = constraints.maxWidth.isFinite
                    ? math.max(0.0, constraints.maxWidth * 0.45)
                    : 180.0;
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            record.title,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${formatDatePe(record.date)} • '
                            '${formatKm(record.odometerKm, unit: unit)}'
                            '${record.workshop.isNotEmpty ? ' • ${record.workshop}' : ''}',
                            style: AppTypography.tabular(
                              theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: maxAmountWidth),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Text(
                          formatPen(record.totalCost, currency: currency),
                          style: AppTypography.tabular(
                            theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: scheme.primary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: <Widget>[
                _MetaBadge(label: record.type.labelEs),
                _MetaBadge(label: record.category.labelEs),
              ],
            ),
            if (record.parts.isNotEmpty) ...<Widget>[
              const SizedBox(height: 10),
              Text(
                'Repuestos',
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              for (final MaintenancePart part in record.parts)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: LayoutBuilder(
                    builder:
                        (BuildContext context, BoxConstraints constraints) {
                          final double maxSubtotalWidth =
                              constraints.maxWidth.isFinite
                              ? math.max(0.0, constraints.maxWidth * 0.45)
                              : 160.0;
                          return Row(
                            children: <Widget>[
                              Expanded(
                                child: Text(
                                  '${part.name}'
                                  '${part.brand.isNotEmpty ? ' (${part.brand})' : ''}'
                                  ' × ${formatQuantity(part.quantity)}',
                                  style: AppTypography.tabular(
                                    theme.textTheme.bodySmall,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth: maxSubtotalWidth,
                                ),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerRight,
                                  child: Text(
                                    formatPen(
                                      part.subtotal,
                                      currency: currency,
                                    ),
                                    style: AppTypography.tabular(
                                      theme.textTheme.bodySmall?.copyWith(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                  ),
                ),
            ],
            const SizedBox(height: 8),
            Text(
              'Repuestos: ${formatPen(record.partsCost, currency: currency)} • '
              'Mano de obra: ${formatPen(record.laborCost, currency: currency)}',
              style: AppTypography.tabular(
                theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
            if (record.notes.isNotEmpty) ...<Widget>[
              const SizedBox(height: 6),
              Text(
                record.notes,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
            if (record.attachments.isNotEmpty) ...<Widget>[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: record.attachments
                    .map(
                      (AttachmentRef att) => ActionChip(
                        visualDensity: VisualDensity.compact,
                        avatar: Icon(
                          att.isPdf
                              ? Icons.picture_as_pdf_outlined
                              : Icons.image_outlined,
                          size: 16,
                        ),
                        label: Text(
                          att.label.isNotEmpty ? att.label : att.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onPressed: () => showAttachmentViewerDialog(
                          context,
                          controller: controller,
                          attachment: att,
                        ),
                      ),
                    )
                    .toList(),
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                OutlinedButton.icon(
                  onPressed: onEdit,
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Editar'),
                ),
                OutlinedButton.icon(
                  key: Key('history_duplicate_${record.id}'),
                  onPressed: onDuplicate,
                  icon: const Icon(Icons.copy_outlined, size: 18),
                  label: const Text('Duplicar'),
                ),
                TextButton.icon(
                  onPressed: onDelete,
                  icon: Icon(Icons.delete_outline, color: scheme.error),
                  label: Text(
                    'Eliminar',
                    style: TextStyle(color: scheme.error),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MetaBadge extends StatelessWidget {
  const _MetaBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(
          alpha: 0.45,
        ),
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
