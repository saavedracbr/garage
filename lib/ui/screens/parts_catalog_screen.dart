import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/app_constants.dart';
import '../../domain/domain.dart';
import '../../state/app_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/record_form_sheet.dart';

/// Dedicated Spare Parts & Fluids Catalog screen featuring the verified
/// 26-item Kia Rio UB 2012 (G4FA / 4AT / STAG R02) catalog, 120,000 km
/// shopping list budget, price/brand overrides, custom CRUD, and 1-tap add to
/// maintenance.
class PartsCatalogScreen extends StatefulWidget {
  const PartsCatalogScreen({
    super.key,
    required this.controller,
    this.initialOnly120k = false,
  });

  final AppController controller;
  final bool initialOnly120k;

  @override
  State<PartsCatalogScreen> createState() => _PartsCatalogScreenState();
}

class _PartsCatalogScreenState extends State<PartsCatalogScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  MaintenanceCategory? _categoryFilter;
  late bool _only120k;

  @override
  void initState() {
    super.initState();
    _only120k = widget.initialOnly120k;
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<SparePartItem> _filter(List<SparePartItem> items) {
    final String q = _query.trim().toLowerCase();
    return items.where((SparePartItem p) {
      if (_only120k && !p.includeIn120kList) return false;
      if (_categoryFilter != null && p.category != _categoryFilter) {
        return false;
      }
      if (q.isEmpty) return true;
      return p.name.toLowerCase().contains(q) ||
          p.oemCode.toLowerCase().contains(q) ||
          p.aftermarketEquivalents.toLowerCase().contains(q) ||
          p.preferredBrand.toLowerCase().contains(q) ||
          p.specDetail.toLowerCase().contains(q);
    }).toList();
  }

  void _useInMaintenance(SparePartItem part) {
    final Vehicle? vehicle = widget.controller.state.vehicle;
    if (vehicle == null) return;
    final DateTime now = widget.controller.now;
    final List<String> linkedIds = <String>[
      if (part.linkedPlanTemplateKey != null)
        for (final MaintenancePlanItem p in widget.controller.state.planItems)
          if (p.templateKey == part.linkedPlanTemplateKey) p.id,
    ];
    final MaintenanceRecord draft = MaintenanceRecord.create(
      id: '',
      date: normalizeCalendarDate(now),
      odometerKm: vehicle.currentOdometerKm,
      type: MaintenanceRecordType.preventive,
      category: part.category,
      title: part.name,
      parts: <MaintenancePart>[part.toMaintenancePart()],
      linkedPlanItemIds: linkedIds,
      createdAt: now.toUtc(),
      updatedAt: now.toUtc(),
    );
    showRecordFormSheet(
      context,
      controller: widget.controller,
      initialDraft: draft,
    );
  }

  Future<void> _openPartEditor({SparePartItem? existing}) async {
    final bool isNewCustom = existing == null;
    final TextEditingController nameCtrl = TextEditingController(
      text: existing?.name ?? '',
    );
    final TextEditingController oemCtrl = TextEditingController(
      text: existing?.oemCode ?? '',
    );
    final TextEditingController eqCtrl = TextEditingController(
      text: existing?.aftermarketEquivalents ?? '',
    );
    final TextEditingController specCtrl = TextEditingController(
      text: existing?.specDetail ?? '',
    );
    final TextEditingController qtyCtrl = TextEditingController(
      text: formatQuantity(existing?.defaultQuantity ?? 1.0),
    );
    final TextEditingController unitCtrl = TextEditingController(
      text: existing?.unitLabel ?? 'ud',
    );
    final TextEditingController priceCtrl = TextEditingController(
      text: (existing?.effectiveUnitPricePen ?? 0.0).toStringAsFixed(2),
    );
    final TextEditingController brandCtrl = TextEditingController(
      text: existing?.preferredBrand ?? '',
    );
    final TextEditingController tipCtrl = TextEditingController(
      text: existing?.buyingTip ?? '',
    );
    MaintenanceCategory category =
        existing?.category ?? MaintenanceCategory.engine;
    bool include120k = existing?.includeIn120kList ?? false;
    String? err;

    final SparePartItem? saved = await showDialog<SparePartItem>(
      context: context,
      builder: (BuildContext dialogContext) {
        return StatefulBuilder(
          builder: (BuildContext ctx, void Function(void Function()) setSt) {
            return AlertDialog(
              title: Text(
                isNewCustom ? 'Nuevo repuesto' : 'Editar repuesto / precio',
              ),
              content: SizedBox(
                width: 420,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      TextField(
                        controller: nameCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Nombre *',
                        ),
                      ),
                      const SizedBox(height: 8),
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
                      const SizedBox(height: 8),
                      TextField(
                        controller: oemCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Código OEM',
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: eqCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Equivalentes (Perú)',
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: brandCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Marca preferida',
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: TextField(
                              controller: qtyCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              decoration: const InputDecoration(
                                labelText: 'Cantidad',
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: unitCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Unidad',
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: priceCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Precio unit. ref. (S/)',
                          prefixText: 'S/ ',
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: specCtrl,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          labelText: 'Especificación',
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: tipCtrl,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          labelText: 'Consejo de compra',
                        ),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Incluir en lista 120,000 km'),
                        value: include120k,
                        onChanged: (bool v) => setSt(() => include120k = v),
                      ),
                      if (err != null) ...<Widget>[
                        const SizedBox(height: 6),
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
                  onPressed: () {
                    final String name = nameCtrl.text.trim();
                    final double qty =
                        double.tryParse(
                          qtyCtrl.text.trim().replaceAll(',', '.'),
                        ) ??
                        0.0;
                    final double price =
                        double.tryParse(
                          priceCtrl.text.trim().replaceAll(',', '.'),
                        ) ??
                        -1.0;
                    if (name.isEmpty) {
                      setSt(() => err = 'Ingresa el nombre del repuesto.');
                      return;
                    }
                    if (qty < AppConstants.minPartQuantity) {
                      setSt(() => err = 'Cantidad inválida.');
                      return;
                    }
                    if (price < 0) {
                      setSt(() => err = 'Precio inválido.');
                      return;
                    }
                    final DateTime utcNow = widget.controller.now.toUtc();
                    Navigator.of(dialogContext).pop(
                      SparePartItem(
                        id: isNewCustom
                            ? ''
                            : (existing.catalogKey != null && !existing.isCustom
                                  ? 'ovr_${existing.catalogKey}'
                                  : existing.id),
                        catalogKey: isNewCustom ? null : existing.catalogKey,
                        name: name,
                        category: category,
                        oemCode: oemCtrl.text.trim(),
                        aftermarketEquivalents: eqCtrl.text.trim(),
                        specDetail: specCtrl.text.trim(),
                        defaultQuantity: qty,
                        unitLabel: unitCtrl.text.trim().isEmpty
                            ? 'ud'
                            : unitCtrl.text.trim(),
                        referencePricePen: round2(price),
                        lastPaidPricePen: existing?.lastPaidPricePen,
                        preferredBrand: brandCtrl.text.trim(),
                        buyingTip: tipCtrl.text.trim(),
                        linkedPlanTemplateKey: existing?.linkedPlanTemplateKey,
                        includeIn120kList: include120k,
                        isCustom: isNewCustom ? true : existing.isCustom,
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

    nameCtrl.dispose();
    oemCtrl.dispose();
    eqCtrl.dispose();
    specCtrl.dispose();
    qtyCtrl.dispose();
    unitCtrl.dispose();
    priceCtrl.dispose();
    brandCtrl.dispose();
    tipCtrl.dispose();

    if (saved != null) {
      await widget.controller.saveCustomPart(saved, isNew: isNewCustom);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;

    return AnimatedBuilder(
      animation: widget.controller,
      builder: (BuildContext context, _) {
        final List<SparePartItem> all =
            widget.controller.state.mergedPartsCatalog;
        final List<SparePartItem> filtered = _filter(all);
        final String currency = widget.controller.state.preferences.currency;
        final double budget120k = all
            .where((SparePartItem p) => p.includeIn120kList)
            .fold<double>(
              0.0,
              (double sum, SparePartItem p) =>
                  round2(sum + p.estimatedServiceTotalPen),
            );
        final int count120k = all
            .where((SparePartItem p) => p.includeIn120kList)
            .length;
        final Set<String> savedOverrideIds = widget.controller.state.customParts
            .map((SparePartItem p) => p.id)
            .toSet();

        return Scaffold(
          appBar: AppBar(title: const Text('Catálogo de repuestos')),
          floatingActionButton: FloatingActionButton.extended(
            key: const Key('fab_add_custom_part'),
            onPressed: () => _openPartEditor(),
            icon: const Icon(Icons.add),
            label: const Text('Agregar repuesto'),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
            children: <Widget>[
              Card(
                color: scheme.primaryContainer.withValues(alpha: 0.55),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            'Presupuesto lista 120,000 km ($count120k ítems)',
                            style: theme.textTheme.labelMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            formatPen(budget120k, currency: currency),
                            style: AppTypography.tabular(
                              theme.textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: scheme.primary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      FilterChip(
                        key: const Key('parts_filter_120k'),
                        label: const Text('Lista 120,000 km'),
                        selected: _only120k,
                        onSelected: (bool v) => setState(() => _only120k = v),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('parts_search_field'),
                controller: _searchController,
                onChanged: (String v) => setState(() => _query = v),
                decoration: InputDecoration(
                  labelText: 'Buscar por nombre, código OEM o equivalente',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _query.isNotEmpty
                      ? IconButton(
                          tooltip: 'Limpiar',
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _query = '');
                          },
                          icon: const Icon(Icons.close),
                        )
                      : null,
                ),
              ),
              const SizedBox(height: 10),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: const Text('Todas'),
                        selected: _categoryFilter == null,
                        onSelected: (_) =>
                            setState(() => _categoryFilter = null),
                      ),
                    ),
                    for (final MaintenanceCategory cat
                        in MaintenanceCategory.values)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(cat.labelEs),
                          selected: _categoryFilter == cat,
                          onSelected: (_) =>
                              setState(() => _categoryFilter = cat),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (filtered.isEmpty)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(20),
                    child: Text(
                      'No se encontraron repuestos con ese filtro.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              else
                for (final SparePartItem part in filtered)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Card(
                      key: Key('part_card_${part.id}'),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Text(
                                        part.name,
                                        style: theme.textTheme.titleSmall
                                            ?.copyWith(
                                              fontWeight: FontWeight.w700,
                                            ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${part.category.labelEs}'
                                        '${part.preferredBrand.isNotEmpty ? ' • ${part.preferredBrand}' : ''}'
                                        '${part.includeIn120kList ? ' • 120k km' : ''}',
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(
                                              color: scheme.onSurfaceVariant,
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: <Widget>[
                                    Text(
                                      formatPen(
                                        part.estimatedServiceTotalPen,
                                        currency: currency,
                                      ),
                                      style: AppTypography.tabular(
                                        theme.textTheme.titleSmall?.copyWith(
                                          fontWeight: FontWeight.w800,
                                          color: scheme.primary,
                                        ),
                                      ),
                                    ),
                                    Text(
                                      '${formatQuantity(part.defaultQuantity)} ${part.unitLabel}',
                                      style: theme.textTheme.labelSmall,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            if (part.oemCode.isNotEmpty ||
                                part.aftermarketEquivalents.isNotEmpty) ...<
                              Widget
                            >[
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: <Widget>[
                                  if (part.oemCode.isNotEmpty)
                                    ActionChip(
                                      visualDensity: VisualDensity.compact,
                                      avatar: const Icon(Icons.copy, size: 14),
                                      label: Text('OEM: ${part.oemCode}'),
                                      onPressed: () {
                                        Clipboard.setData(
                                          ClipboardData(text: part.oemCode),
                                        );
                                        ScaffoldMessenger.of(
                                          context,
                                        ).showSnackBar(
                                          const SnackBar(
                                            content: Text('Código OEM copiado'),
                                          ),
                                        );
                                      },
                                    ),
                                  if (part.aftermarketEquivalents.isNotEmpty)
                                    Text(
                                      'Alt: ${part.aftermarketEquivalents}',
                                      style: theme.textTheme.bodySmall,
                                    ),
                                ],
                              ),
                            ],
                            if (part.specDetail.isNotEmpty) ...<Widget>[
                              const SizedBox(height: 4),
                              Text(
                                part.specDetail,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                            if (part.buyingTip.isNotEmpty) ...<Widget>[
                              const SizedBox(height: 4),
                              Text(
                                'Tip: ${part.buyingTip}',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontStyle: FontStyle.italic,
                                ),
                              ),
                            ],
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: <Widget>[
                                FilledButton.tonalIcon(
                                  onPressed: () => _useInMaintenance(part),
                                  icon: const Icon(
                                    Icons.add_circle_outline,
                                    size: 18,
                                  ),
                                  label: const Text('Usar en mantenimiento'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: () =>
                                      _openPartEditor(existing: part),
                                  icon: const Icon(
                                    Icons.edit_outlined,
                                    size: 18,
                                  ),
                                  label: const Text('Editar'),
                                ),
                                if (savedOverrideIds.contains(part.id))
                                  TextButton.icon(
                                    onPressed: () => widget.controller
                                        .deleteCustomPart(part.id),
                                    icon: Icon(
                                      Icons.delete_outline,
                                      size: 18,
                                      color: scheme.error,
                                    ),
                                    label: Text(
                                      part.isCustom ? 'Eliminar' : 'Restaurar',
                                      style: TextStyle(color: scheme.error),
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
