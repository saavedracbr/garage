import 'package:material_ui/material_ui.dart';

import '../../domain/domain.dart';
import '../../state/app_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/record_form_sheet.dart';

/// Dedicated "Por revisar" checklist screen for tracking vehicle symptoms,
/// noises, and observations, with 1-tap conversion into a maintenance record.
class CheckItemsScreen extends StatefulWidget {
  const CheckItemsScreen({super.key, required this.controller});

  final AppController controller;

  @override
  State<CheckItemsScreen> createState() => _CheckItemsScreenState();
}

class _CheckItemsScreenState extends State<CheckItemsScreen> {
  bool _showResolved = false;

  void _convertToMaintenance(CheckItem item) {
    final Vehicle? vehicle = widget.controller.state.vehicle;
    if (vehicle == null) return;
    final MaintenanceRecord draft = prefillRecordFromCheckItem(
      item,
      vehicle,
      widget.controller.now,
    );
    showRecordFormSheet(
      context,
      controller: widget.controller,
      initialDraft: draft,
      sourceCheckItemId: item.id,
    );
  }

  Future<void> _openEditor({CheckItem? existing}) async {
    final Vehicle? vehicle = widget.controller.state.vehicle;
    if (vehicle == null) return;
    final TextEditingController titleCtrl = TextEditingController(
      text: existing?.title ?? '',
    );
    final TextEditingController notesCtrl = TextEditingController(
      text: existing?.notes ?? '',
    );
    MaintenanceCategory category =
        existing?.category ?? MaintenanceCategory.other;
    Criticality priority = existing?.priority ?? Criticality.medium;
    String? err;

    final CheckItem? saved = await showDialog<CheckItem>(
      context: context,
      builder: (BuildContext dialogContext) {
        return StatefulBuilder(
          builder: (BuildContext ctx, void Function(void Function()) setSt) {
            return AlertDialog(
              title: Text(
                existing == null ? 'Nuevo punto por revisar' : 'Editar punto',
              ),
              content: SizedBox(
                width: 400,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      TextField(
                        key: const Key('check_input_title'),
                        controller: titleCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Síntoma o pendiente *',
                          hintText: 'Ej. Vibración al frenar a 80 km/h',
                        ),
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<MaintenanceCategory>(
                        initialValue: category,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Categoría',
                        ),
                        items: MaintenanceCategory.values
                            .map(
                              (MaintenanceCategory c) =>
                                  DropdownMenuItem<MaintenanceCategory>(
                                    value: c,
                                    child: Text(c.labelEs),
                                  ),
                            )
                            .toList(),
                        onChanged: (MaintenanceCategory? v) {
                          if (v != null) setSt(() => category = v);
                        },
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<Criticality>(
                        initialValue: priority,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Prioridad',
                        ),
                        items: Criticality.values
                            .map(
                              (Criticality p) => DropdownMenuItem<Criticality>(
                                value: p,
                                child: Text(p.labelEs),
                              ),
                            )
                            .toList(),
                        onChanged: (Criticality? v) {
                          if (v != null) setSt(() => priority = v);
                        },
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: notesCtrl,
                        maxLines: 3,
                        decoration: const InputDecoration(
                          labelText: 'Observaciones (opcional)',
                        ),
                      ),
                      if (err != null) ...<Widget>[
                        const SizedBox(height: 8),
                        Text(
                          err!,
                          style: TextStyle(
                            color: Theme.of(ctx).colorScheme.error,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('Cancelar'),
                ),
                FilledButton(
                  key: const Key('check_btn_save'),
                  onPressed: () {
                    final String title = titleCtrl.text.trim();
                    if (title.isEmpty) {
                      setSt(() => err = 'Describe el punto por revisar.');
                      return;
                    }
                    final DateTime utcNow = widget.controller.now.toUtc();
                    Navigator.of(dialogContext).pop(
                      CheckItem(
                        id: existing?.id ?? '',
                        title: title,
                        category: category,
                        priority: priority,
                        status: existing?.status ?? CheckItemStatus.open,
                        reportedDate:
                            existing?.reportedDate ??
                            normalizeCalendarDate(utcNow, utc: true),
                        reportedOdometerKm:
                            existing?.reportedOdometerKm ??
                            vehicle.currentOdometerKm,
                        notes: notesCtrl.text.trim(),
                        resolvedRecordId: existing?.resolvedRecordId,
                        resolvedAt: existing?.resolvedAt,
                        createdAt: existing?.createdAt ?? utcNow,
                        updatedAt: utcNow,
                      ),
                    );
                  },
                  child: const Text('Guardar'),
                ),
              ],
            );
          },
        );
      },
    );
    titleCtrl.dispose();
    notesCtrl.dispose();
    if (saved != null) {
      await widget.controller.saveCheckItem(saved, isNew: existing == null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;

    return AnimatedBuilder(
      animation: widget.controller,
      builder: (BuildContext context, _) {
        final List<CheckItem> all = widget.controller.state.checkItems;
        final List<CheckItem> filtered = all
            .where(
              (CheckItem c) => _showResolved ? c.isResolved : c.isOpen,
            )
            .toList();
        final int openCount = all.where((CheckItem c) => c.isOpen).length;
        final int resolvedCount = all
            .where((CheckItem c) => c.isResolved)
            .length;

        return Scaffold(
          appBar: AppBar(title: const Text('Por revisar')),
          floatingActionButton: FloatingActionButton.extended(
            key: const Key('fab_add_check_item'),
            onPressed: () => _openEditor(),
            icon: const Icon(Icons.add),
            label: const Text('Anotar síntoma'),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
            children: <Widget>[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  ChoiceChip(
                    label: Text('Pendientes ($openCount)'),
                    selected: !_showResolved,
                    onSelected: (_) => setState(() => _showResolved = false),
                  ),
                  ChoiceChip(
                    label: Text('Resueltos ($resolvedCount)'),
                    selected: _showResolved,
                    onSelected: (_) => setState(() => _showResolved = true),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (filtered.isEmpty)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      _showResolved
                          ? 'Aún no hay puntos resueltos.'
                          : 'No tienes ruidos ni pendientes por revisar.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              else
                for (final CheckItem item in filtered)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Card(
                      key: Key('check_card_${item.id}'),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: <Widget>[
                                Text(
                                  item.priority.labelEs,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: scheme.primary,
                                  ),
                                ),
                                Text(
                                  '• ${item.category.labelEs} • ${formatDatePe(item.reportedDate)}',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              item.title,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Reportado a ${formatKm(item.reportedOdometerKm)}',
                              style: AppTypography.tabular(
                                theme.textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                            if (item.notes.isNotEmpty) ...<Widget>[
                              const SizedBox(height: 4),
                              Text(
                                item.notes,
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: <Widget>[
                                if (item.isOpen)
                                  FilledButton.tonalIcon(
                                    onPressed: () =>
                                        _convertToMaintenance(item),
                                    icon: const Icon(
                                      Icons.build_outlined,
                                      size: 18,
                                    ),
                                    label: const Text(
                                      'Convertir a mantenimiento',
                                    ),
                                  ),
                                OutlinedButton.icon(
                                  onPressed: () => widget.controller
                                      .toggleCheckItemResolved(
                                        item,
                                        item.isOpen,
                                      ),
                                  icon: Icon(
                                    item.isOpen
                                        ? Icons.check_circle_outline
                                        : Icons.replay_outlined,
                                    size: 18,
                                  ),
                                  label: Text(
                                    item.isOpen ? 'Marcar listo' : 'Reabrir',
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Editar',
                                  onPressed: () => _openEditor(existing: item),
                                  icon: const Icon(Icons.edit_outlined),
                                ),
                                IconButton(
                                  tooltip: 'Eliminar',
                                  onPressed: () => widget.controller
                                      .deleteCheckItem(item.id),
                                  icon: Icon(
                                    Icons.delete_outline,
                                    color: scheme.error,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
            ],
          ),
        );
      },
    );
  }
}
