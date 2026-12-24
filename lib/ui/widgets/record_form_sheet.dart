import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/app_constants.dart';
import '../../domain/domain.dart';
import '../../state/app_controller.dart';
import '../theme/app_theme.dart';
import 'attachment_gallery.dart';

/// Opens the create/edit maintenance record modal bottom sheet.
Future<bool?> showRecordFormSheet(
  BuildContext context, {
  required AppController controller,
  MaintenanceRecord? existingRecord,
  MaintenanceRecord? initialDraft,
  String? sourceCheckItemId,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (BuildContext sheetContext) {
      return RecordFormSheet(
        controller: controller,
        existingRecord: existingRecord,
        initialDraft: initialDraft,
        sourceCheckItemId: sourceCheckItemId,
      );
    },
  );
}

class _PartDraftRow {
  _PartDraftRow({
    String name = '',
    String brand = '',
    String partNumber = '',
    String quantity = '1',
    String unitCost = '0',
  }) : nameController = TextEditingController(text: name),
       brandController = TextEditingController(text: brand),
       partNumberController = TextEditingController(text: partNumber),
       quantityController = TextEditingController(text: quantity),
       unitCostController = TextEditingController(text: unitCost);

  final TextEditingController nameController;
  final TextEditingController brandController;
  final TextEditingController partNumberController;
  final TextEditingController quantityController;
  final TextEditingController unitCostController;

  double get parsedQuantity =>
      double.tryParse(quantityController.text.trim().replaceAll(',', '.')) ??
      0.0;

  double get parsedUnitCost =>
      double.tryParse(unitCostController.text.trim().replaceAll(',', '.')) ??
      0.0;

  double get subtotal => calculatePartSubtotal(parsedQuantity, parsedUnitCost);

  void dispose() {
    nameController.dispose();
    brandController.dispose();
    partNumberController.dispose();
    quantityController.dispose();
    unitCostController.dispose();
  }
}

/// Create/edit sheet for maintenance records with itemized fractional parts,
/// automatic `S/` cost computation, quick combos, catalog picker, attachments,
/// and linked lifecycle plan synchronization.
class RecordFormSheet extends StatefulWidget {
  const RecordFormSheet({
    super.key = const Key('record_form_sheet'),
    required this.controller,
    this.existingRecord,
    this.initialDraft,
    this.sourceCheckItemId,
  });

  final AppController controller;
  final MaintenanceRecord? existingRecord;
  final MaintenanceRecord? initialDraft;
  final String? sourceCheckItemId;

  @override
  State<RecordFormSheet> createState() => _RecordFormSheetState();
}

class _RecordFormSheetState extends State<RecordFormSheet> {
  late final TextEditingController _titleController;
  late final TextEditingController _odometerController;
  late final TextEditingController _workshopController;
  late final FocusNode _workshopFocusNode;
  late final TextEditingController _laborController;
  late final TextEditingController _notesController;

  late DateTime _selectedDate;
  late MaintenanceRecordType _type;
  late MaintenanceCategory _category;
  late Set<String> _linkedPlanItemIds;
  late List<_PartDraftRow> _parts;
  late List<AttachmentRef> _attachments;

  bool _isSaving = false;
  String? _validationError;

  bool get _isEditing => widget.existingRecord != null;

  @override
  void initState() {
    super.initState();
    final MaintenanceRecord? source =
        widget.existingRecord ?? widget.initialDraft;
    final Vehicle? vehicle = widget.controller.state.vehicle;
    final DateTime now = widget.controller.now;

    _titleController = TextEditingController(text: source?.title ?? '');
    _odometerController = TextEditingController(
      text:
          '${source?.odometerKm ?? vehicle?.currentOdometerKm ?? AppConstants.defaultBaselineOdometerKm}',
    );
    _workshopController = TextEditingController(text: source?.workshop ?? '');
    _workshopFocusNode = FocusNode();
    _laborController = TextEditingController(
      text: source != null && source.laborCost > 0
          ? source.laborCost.toStringAsFixed(2)
          : '',
    );
    _notesController = TextEditingController(text: source?.notes ?? '');

    _selectedDate = normalizeCalendarDate(source?.date ?? now, utc: false);
    _type = source?.type ?? MaintenanceRecordType.preventive;
    _category = source?.category ?? MaintenanceCategory.engine;
    _linkedPlanItemIds = <String>{
      ...?source?.linkedPlanItemIds,
    };
    _attachments = List<AttachmentRef>.of(
      source?.attachments ?? const <AttachmentRef>[],
    );

    _parts = <_PartDraftRow>[
      if (source != null)
        for (final MaintenancePart part in source.parts)
          _PartDraftRow(
            name: part.name,
            brand: part.brand,
            partNumber: part.partNumber,
            quantity: formatQuantity(part.quantity),
            unitCost: part.unitCost.toStringAsFixed(2),
          ),
    ];

    _laborController.addListener(_onCostFieldChanged);
    for (final _PartDraftRow row in _parts) {
      row.quantityController.addListener(_onCostFieldChanged);
      row.unitCostController.addListener(_onCostFieldChanged);
    }
  }

  @override
  void dispose() {
    _laborController.removeListener(_onCostFieldChanged);
    _titleController.dispose();
    _odometerController.dispose();
    _workshopController.dispose();
    _workshopFocusNode.dispose();
    _laborController.dispose();
    _notesController.dispose();
    for (final _PartDraftRow row in _parts) {
      row.quantityController.removeListener(_onCostFieldChanged);
      row.unitCostController.removeListener(_onCostFieldChanged);
      row.dispose();
    }
    super.dispose();
  }

  void _onCostFieldChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  double get _parsedLaborCost {
    final String raw = _laborController.text.trim().replaceAll(',', '.');
    if (raw.isEmpty) {
      return 0.0;
    }
    return double.tryParse(raw) ?? -1.0;
  }

  double get _computedPartsCost {
    double sum = 0.0;
    for (final _PartDraftRow row in _parts) {
      if (row.parsedQuantity > 0 && row.parsedUnitCost >= 0) {
        sum = round2(sum + row.subtotal);
      }
    }
    return sum;
  }

  double get _computedTotalCost {
    final double labor = _parsedLaborCost < 0 ? 0.0 : round2(_parsedLaborCost);
    return calculateTotalCost(labor, _computedPartsCost);
  }

  void _addPartRow() {
    if (_parts.length >= AppConstants.maxPartsPerRecord) {
      setState(() {
        _validationError =
            'Máximo ${AppConstants.maxPartsPerRecord} repuestos por registro.';
      });
      return;
    }
    final _PartDraftRow row = _PartDraftRow();
    row.quantityController.addListener(_onCostFieldChanged);
    row.unitCostController.addListener(_onCostFieldChanged);
    setState(() {
      _parts.add(row);
      _validationError = null;
    });
  }

  void _removePartRow(int index) {
    final _PartDraftRow removed = _parts.removeAt(index);
    removed.quantityController.removeListener(_onCostFieldChanged);
    removed.unitCostController.removeListener(_onCostFieldChanged);
    removed.dispose();
    setState(() {});
  }

  DateTime _clampDate(DateTime date, DateTime min, DateTime max) {
    if (date.isBefore(min)) {
      return min;
    }
    if (date.isAfter(max)) {
      return max;
    }
    return date;
  }

  Future<void> _pickDate() async {
    final DateTime now = widget.controller.now;
    final DateTime firstDate = DateTime(2005);
    final DateTime lastDate = addCalendarDays(
      normalizeCalendarDate(now, utc: false),
      1,
    );
    final DateTime initial = _clampDate(_selectedDate, firstDate, lastDate);
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: firstDate,
      lastDate: lastDate,
      locale: const Locale('es', 'PE'),
    );
    if (picked != null && mounted) {
      setState(() {
        _selectedDate = normalizeCalendarDate(picked, utc: false);
      });
    }
  }

  Future<void> _save() async {
    final String title = _titleController.text.trim();
    if (title.isEmpty) {
      setState(() {
        _validationError = 'Ingresa un título para el mantenimiento.';
      });
      return;
    }
    final int? odometerKm = int.tryParse(_odometerController.text.trim());
    if (odometerKm == null ||
        odometerKm < AppConstants.minOdometerKm ||
        odometerKm > AppConstants.maxOdometerKm) {
      setState(() {
        _validationError = 'Ingresa un kilometraje válido.';
      });
      return;
    }
    final double laborCost = _parsedLaborCost;
    if (laborCost < 0) {
      setState(() {
        _validationError = 'Ingresa un costo de mano de obra válido (>= 0).';
      });
      return;
    }

    final List<MaintenancePart> builtParts = <MaintenancePart>[];
    for (int i = 0; i < _parts.length; i++) {
      final _PartDraftRow row = _parts[i];
      final String name = row.nameController.text.trim();
      final double? qty = double.tryParse(
        row.quantityController.text.trim().replaceAll(',', '.'),
      );
      final double? unitCost = double.tryParse(
        row.unitCostController.text.trim().replaceAll(',', '.'),
      );
      if (name.isEmpty) {
        setState(() {
          _validationError = 'Completa el nombre del repuesto #${i + 1}.';
        });
        return;
      }
      if (qty == null || qty < AppConstants.minPartQuantity) {
        setState(() {
          _validationError = 'Cantidad inválida en repuesto "$name".';
        });
        return;
      }
      if (unitCost == null || unitCost < 0) {
        setState(() {
          _validationError = 'Costo unitario inválido en repuesto "$name".';
        });
        return;
      }
      builtParts.add(
        MaintenancePart.create(
          name: name,
          brand: row.brandController.text.trim(),
          partNumber: row.partNumberController.text.trim(),
          quantity: qty,
          unitCost: unitCost,
        ),
      );
    }

    final DateTime now = widget.controller.now;
    final DateTime utcNow = now.toUtc();
    final MaintenanceRecord draft = MaintenanceRecord.create(
      id: widget.existingRecord?.id ?? 'draft_record',
      date: normalizeCalendarDate(_selectedDate, utc: true),
      odometerKm: odometerKm,
      type: _type,
      category: _category,
      title: title,
      workshop: _workshopController.text.trim(),
      laborCost: laborCost,
      parts: builtParts,
      linkedPlanItemIds: _linkedPlanItemIds.toList(),
      notes: _notesController.text.trim(),
      attachments: List<AttachmentRef>.unmodifiable(_attachments),
      createdAt: widget.existingRecord?.createdAt ?? utcNow,
      updatedAt: utcNow,
    );

    final ValidationResult validation = DomainValidators.validateRecord(
      draft,
      now: now,
    );
    if (validation.hasErrors) {
      setState(() {
        _validationError = validation.messages.first;
      });
      return;
    }

    setState(() {
      _isSaving = true;
      _validationError = null;
    });

    final bool ok = await widget.controller.saveRecord(
      draft: draft,
      existingRecord: widget.existingRecord,
      sourceCheckItemId: widget.sourceCheckItemId,
    );
    if (!mounted) {
      return;
    }
    setState(() {
      _isSaving = false;
    });
    if (ok) {
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _validationError =
            widget.controller.state.errorMessage ??
            'No se pudo guardar el registro.';
      });
    }
  }

  void _applyQuickCombo(MaintenanceQuickCombo combo) {
    final Vehicle? vehicle = widget.controller.state.vehicle;
    if (vehicle == null) return;
    final MaintenanceRecord draft = combo.buildDraft(
      vehicle: vehicle,
      now: widget.controller.now,
      catalog: widget.controller.state.mergedPartsCatalog,
      planItems: widget.controller.state.planItems,
    );
    for (final _PartDraftRow row in _parts) {
      row.quantityController.removeListener(_onCostFieldChanged);
      row.unitCostController.removeListener(_onCostFieldChanged);
      row.dispose();
    }
    final List<_PartDraftRow> nextParts = draft.parts
        .map(
          (MaintenancePart p) => _PartDraftRow(
            name: p.name,
            brand: p.brand,
            partNumber: p.partNumber,
            quantity: formatQuantity(p.quantity),
            unitCost: p.unitCost.toStringAsFixed(2),
          ),
        )
        .toList();
    for (final _PartDraftRow row in nextParts) {
      row.quantityController.addListener(_onCostFieldChanged);
      row.unitCostController.addListener(_onCostFieldChanged);
    }
    setState(() {
      _titleController.text = draft.title;
      _type = draft.type;
      _category = draft.category;
      _parts = nextParts;
      _linkedPlanItemIds = draft.linkedPlanItemIds.toSet();
      _validationError = null;
    });
  }

  void _appendPartFromModel(MaintenancePart part) {
    if (_parts.length >= AppConstants.maxPartsPerRecord) {
      setState(() {
        _validationError =
            'Máximo ${AppConstants.maxPartsPerRecord} repuestos por registro.';
      });
      return;
    }
    final _PartDraftRow row = _PartDraftRow(
      name: part.name,
      brand: part.brand,
      partNumber: part.partNumber,
      quantity: formatQuantity(part.quantity),
      unitCost: part.unitCost.toStringAsFixed(2),
    );
    row.quantityController.addListener(_onCostFieldChanged);
    row.unitCostController.addListener(_onCostFieldChanged);
    setState(() {
      _parts.add(row);
      _validationError = null;
    });
  }

  Future<void> _openCatalogPicker() async {
    final List<SparePartItem> catalog =
        widget.controller.state.mergedPartsCatalog;
    final String currency = widget.controller.state.preferences.currency;
    final SparePartItem? chosen = await showDialog<SparePartItem>(
      context: context,
      builder: (BuildContext dialogContext) {
        String search = '';
        return StatefulBuilder(
          builder: (BuildContext ctx, void Function(void Function()) setSt) {
            final String q = search.trim().toLowerCase();
            final List<SparePartItem> matches = catalog
                .where(
                  (SparePartItem p) =>
                      q.isEmpty ||
                      p.name.toLowerCase().contains(q) ||
                      p.oemCode.toLowerCase().contains(q) ||
                      p.preferredBrand.toLowerCase().contains(q),
                )
                .toList();
            return AlertDialog(
              title: const Text('Elegir del catálogo'),
              content: SizedBox(
                width: 420,
                height: 360,
                child: Column(
                  children: <Widget>[
                    TextField(
                      onChanged: (String v) => setSt(() => search = v),
                      decoration: const InputDecoration(
                        labelText: 'Buscar repuesto o OEM',
                        prefixIcon: Icon(Icons.search),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: ListView.builder(
                        itemCount: matches.length,
                        itemBuilder: (BuildContext context, int i) {
                          final SparePartItem p = matches[i];
                          return ListTile(
                            dense: true,
                            title: Text(p.name),
                            subtitle: Text(
                              '${p.oemCode.isNotEmpty ? '${p.oemCode} • ' : ''}'
                              '${formatPen(p.effectiveUnitPricePen, currency: currency)} / ${p.unitLabel}',
                            ),
                            onTap: () => Navigator.of(dialogContext).pop(p),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('Cerrar'),
                ),
              ],
            );
          },
        );
      },
    );
    if (chosen != null) {
      _appendPartFromModel(chosen.toMaintenancePart());
    }
  }

  Future<void> _confirmAndDelete() async {
    final MaintenanceRecord? existing = widget.existingRecord;
    if (existing == null) {
      return;
    }
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: const Text('Eliminar registro'),
          content: Text(
            '¿Deseas eliminar "${existing.title}"? Las reglas del plan '
            'vinculadas se recalcularán automáticamente.',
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
    if (confirmed != true || !mounted) {
      return;
    }
    setState(() {
      _isSaving = true;
    });
    final bool ok = await widget.controller.deleteRecord(existing);
    if (!mounted) {
      return;
    }
    setState(() {
      _isSaving = false;
    });
    if (ok) {
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final String currency = widget.controller.state.preferences.currency;
    final String currencySymbol = AppConstants.currencySymbolFor(currency);
    final String unit = widget.controller.state.preferences.distanceUnit;
    final List<MaintenancePlanItem> selectablePlanItems = widget
        .controller
        .state
        .planItems
        .where(
          (MaintenancePlanItem item) =>
              item.active || _linkedPlanItemIds.contains(item.id),
        )
        .toList();
    final List<String> workshopSuggestions = extractWorkshopSuggestions(
      widget.controller.state.records,
      widget.controller.state.workshops,
    );
    final List<MaintenancePart> frequentParts = extractFrequentParts(
      widget.controller.state.records,
      widget.controller.state.mergedPartsCatalog,
    ).take(6).toList();

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          4,
          20,
          MediaQuery.viewInsetsOf(context).bottom + 24,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              _isEditing ? 'Editar mantenimiento' : 'Registrar mantenimiento',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            if (!_isEditing) ...<Widget>[
              const SizedBox(height: 10),
              Text(
                'Combos rápidos',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: KiaRio2012PartsCatalog.quickCombos
                    .map(
                      (MaintenanceQuickCombo combo) => ActionChip(
                        key: Key('record_combo_${combo.id}'),
                        avatar: const Icon(Icons.bolt, size: 16),
                        label: Text(combo.label),
                        onPressed: () => _applyQuickCombo(combo),
                      ),
                    )
                    .toList(),
              ),
            ],
            const SizedBox(height: 14),
            TextField(
              key: const Key('record_input_title'),
              controller: _titleController,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Título del servicio *',
                hintText: 'Ej. Cambio de aceite 5W-30 y filtros',
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: <Widget>[
                SizedBox(
                  width: 210,
                  child: OutlinedButton.icon(
                    key: const Key('record_date_btn'),
                    onPressed: _pickDate,
                    icon: const Icon(Icons.calendar_today_outlined),
                    label: Text('Fecha: ${formatDatePe(_selectedDate)}'),
                  ),
                ),
                SizedBox(
                  width: 180,
                  child: TextField(
                    key: const Key('record_input_odometer'),
                    controller: _odometerController,
                    keyboardType: TextInputType.number,
                    inputFormatters: <TextInputFormatter>[
                      FilteringTextInputFormatter.digitsOnly,
                    ],
                    style: AppTypography.tabular(theme.textTheme.bodyLarge),
                    decoration: InputDecoration(
                      labelText: 'Kilometraje *',
                      suffixText: unit,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<MaintenanceRecordType>(
              key: const Key('record_dropdown_type'),
              initialValue: _type,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Tipo de servicio'),
              items: MaintenanceRecordType.values
                  .map(
                    (MaintenanceRecordType value) =>
                        DropdownMenuItem<MaintenanceRecordType>(
                          value: value,
                          child: Text(value.labelEs),
                        ),
                  )
                  .toList(),
              onChanged: (MaintenanceRecordType? value) {
                if (value != null) {
                  setState(() => _type = value);
                }
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<MaintenanceCategory>(
              key: const Key('record_dropdown_category'),
              initialValue: _category,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Categoría'),
              items: MaintenanceCategory.values
                  .map(
                    (MaintenanceCategory value) =>
                        DropdownMenuItem<MaintenanceCategory>(
                          value: value,
                          child: Text(value.labelEs),
                        ),
                  )
                  .toList(),
              onChanged: (MaintenanceCategory? value) {
                if (value != null) {
                  setState(() => _category = value);
                }
              },
            ),
            const SizedBox(height: 12),
            RawAutocomplete<String>(
              textEditingController: _workshopController,
              focusNode: _workshopFocusNode,
              optionsBuilder: (TextEditingValue value) {
                final String q = value.text.trim().toLowerCase();
                if (q.isEmpty) return workshopSuggestions;
                return workshopSuggestions.where(
                  (String s) => s.toLowerCase().contains(q),
                );
              },
              onSelected: (String selection) {
                _workshopController.text = selection;
              },
              fieldViewBuilder:
                  (
                    BuildContext ctx,
                    TextEditingController fieldController,
                    FocusNode focusNode,
                    VoidCallback onSubmitted,
                  ) {
                    return TextField(
                      key: const Key('record_input_workshop'),
                      controller: fieldController,
                      focusNode: focusNode,
                      textCapitalization: TextCapitalization.words,
                      onSubmitted: (_) => onSubmitted(),
                      decoration: const InputDecoration(
                        labelText: 'Taller / Proveedor (opcional)',
                        hintText: 'Nombre del taller o centro autorizado',
                      ),
                    );
                  },
              optionsViewBuilder:
                  (
                    BuildContext ctx,
                    AutocompleteOnSelected<String> onSelected,
                    Iterable<String> options,
                  ) {
                    final List<String> list = options.toList();
                    return Align(
                      alignment: Alignment.topLeft,
                      child: Material(
                        elevation: 4,
                        borderRadius: BorderRadius.circular(12),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            maxHeight: 200,
                            maxWidth: 340,
                          ),
                          child: ListView.builder(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            shrinkWrap: true,
                            itemCount: list.length,
                            itemBuilder: (BuildContext context, int index) {
                              final String option = list[index];
                              return ListTile(
                                dense: true,
                                title: Text(option),
                                onTap: () => onSelected(option),
                              );
                            },
                          ),
                        ),
                      ),
                    );
                  },
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('record_input_labor'),
              controller: _laborController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              style: AppTypography.tabular(theme.textTheme.bodyLarge),
              decoration: InputDecoration(
                labelText: 'Mano de obra ($currencySymbol)',
                prefixText: '$currencySymbol ',
              ),
            ),
            const SizedBox(height: 18),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Text(
                  'Repuestos y consumibles (${_parts.length})',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: <Widget>[
                    OutlinedButton.icon(
                      key: const Key('record_btn_pick_catalog'),
                      onPressed: _openCatalogPicker,
                      icon: const Icon(Icons.inventory_2_outlined, size: 18),
                      label: const Text('Elegir del catálogo'),
                    ),
                    OutlinedButton.icon(
                      key: const Key('record_btn_add_part'),
                      onPressed: _addPartRow,
                      icon: const Icon(Icons.add),
                      label: const Text('Agregar repuesto'),
                    ),
                  ],
                ),
              ],
            ),
            if (frequentParts.isNotEmpty) ...<Widget>[
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: frequentParts
                    .map(
                      (MaintenancePart p) => ActionChip(
                        visualDensity: VisualDensity.compact,
                        label: Text(p.name, maxLines: 1),
                        onPressed: () => _appendPartFromModel(p),
                      ),
                    )
                    .toList(),
              ),
            ],
            const SizedBox(height: 8),
            for (int i = 0; i < _parts.length; i++)
              _buildPartCard(
                context: context,
                index: i,
                row: _parts[i],
                currency: currency,
                currencySymbol: currencySymbol,
              ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                children: <Widget>[
                  _CostLine(
                    label: 'Repuestos',
                    amount: formatPen(_computedPartsCost, currency: currency),
                  ),
                  const SizedBox(height: 4),
                  _CostLine(
                    label: 'Mano de obra',
                    amount: formatPen(
                      _parsedLaborCost < 0 ? 0.0 : round2(_parsedLaborCost),
                      currency: currency,
                    ),
                  ),
                  const Divider(height: 16),
                  _CostLine(
                    label: 'Total del servicio',
                    amount: formatPen(_computedTotalCost, currency: currency),
                    emphasize: true,
                  ),
                ],
              ),
            ),
            if (selectablePlanItems.isNotEmpty) ...<Widget>[
              const SizedBox(height: 18),
              Text(
                'Vincular con reglas del plan',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Las reglas seleccionadas actualizarán automáticamente su '
                'último kilometraje y fecha.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: selectablePlanItems.map((MaintenancePlanItem item) {
                  final bool selected = _linkedPlanItemIds.contains(item.id);
                  return FilterChip(
                    selected: selected,
                    label: Text(
                      item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onSelected: (bool value) {
                      setState(() {
                        if (value) {
                          _linkedPlanItemIds.add(item.id);
                        } else {
                          _linkedPlanItemIds.remove(item.id);
                        }
                      });
                    },
                  );
                }).toList(),
              ),
            ],
            const SizedBox(height: 16),
            AttachmentGallery(
              controller: widget.controller,
              attachments: _attachments,
              maxCount: AppConstants.maxAttachmentsPerRecord,
              title: 'Boletas y facturas',
              onChanged: (List<AttachmentRef> next) {
                setState(() => _attachments = next);
              },
            ),
            const SizedBox(height: 14),
            TextField(
              key: const Key('record_input_notes'),
              controller: _notesController,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Observaciones técnicas (opcional)',
                hintText: 'Notas del mecánico, viscosidad usada o próximos ajustes',
              ),
            ),
            if (_validationError != null) ...<Widget>[
              const SizedBox(height: 12),
              Text(
                _validationError!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.error,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 18),
            Wrap(
              spacing: 12,
              runSpacing: 10,
              children: <Widget>[
                FilledButton.icon(
                  key: const Key('record_btn_save'),
                  onPressed: _isSaving ? null : _save,
                  icon: _isSaving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.save_outlined),
                  label: Text(
                    _isEditing ? 'Guardar cambios' : 'Guardar mantenimiento',
                  ),
                ),
                OutlinedButton(
                  onPressed: _isSaving
                      ? null
                      : () => Navigator.of(context).pop(false),
                  child: const Text('Cancelar'),
                ),
                if (_isEditing)
                  TextButton.icon(
                    key: const Key('record_btn_delete'),
                    onPressed: _isSaving ? null : _confirmAndDelete,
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

  Widget _buildPartCard({
    required BuildContext context,
    required int index,
    required _PartDraftRow row,
    required String currency,
    required String currencySymbol,
  }) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  final double availableForText = constraints.maxWidth.isFinite
                      ? math.max(0.0, constraints.maxWidth - 48.0)
                      : 240.0;
                  final double maxSubtotalWidth = availableForText * 0.50;
                  return Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          'Repuesto #${index + 1}',
                          style: theme.textTheme.labelLarge?.copyWith(
                            fontWeight: FontWeight.w700,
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
                              row.parsedQuantity > 0 && row.parsedUnitCost >= 0
                                  ? row.subtotal
                                  : 0.0,
                              currency: currency,
                            ),
                            style: AppTypography.tabular(
                              theme.textTheme.labelLarge?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: theme.colorScheme.primary,
                              ),
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Quitar repuesto',
                        onPressed: () => _removePartRow(index),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 8),
              TextField(
                key: Key('record_part_name_$index'),
                controller: row.nameController,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Nombre del repuesto *',
                  hintText: 'Ej. Aceite sintético 5W-30',
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      controller: row.brandController,
                      decoration: const InputDecoration(
                        labelText: 'Marca (opc.)',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: row.partNumberController,
                      decoration: const InputDecoration(
                        labelText: 'Código (opc.)',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      key: Key('record_part_qty_$index'),
                      controller: row.quantityController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      style: AppTypography.tabular(theme.textTheme.bodyMedium),
                      decoration: const InputDecoration(
                        labelText: 'Cantidad *',
                        hintText: 'Ej. 3.6',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      key: Key('record_part_unit_cost_$index'),
                      controller: row.unitCostController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      style: AppTypography.tabular(theme.textTheme.bodyMedium),
                      decoration: InputDecoration(
                        labelText: 'Costo unit. ($currencySymbol)',
                        prefixText: '$currencySymbol ',
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CostLine extends StatelessWidget {
  const _CostLine({
    required this.label,
    required this.amount,
    this.emphasize = false,
  });

  final String label;
  final String amount;
  final bool emphasize;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final TextStyle? style = emphasize
        ? theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)
        : theme.textTheme.bodyMedium;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double maxAmountWidth = constraints.maxWidth.isFinite
            ? math.max(0.0, constraints.maxWidth * 0.52)
            : 180.0;
        return Row(
          children: <Widget>[
            Expanded(child: Text(label, style: style)),
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxAmountWidth),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(amount, style: AppTypography.tabular(style)),
              ),
            ),
          ],
        );
      },
    );
  }
}
