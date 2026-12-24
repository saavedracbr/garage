import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/app_constants.dart';
import '../../domain/domain.dart';
import '../../state/app_controller.dart';
import '../theme/app_theme.dart';

/// Opens the create/edit lifecycle plan rule modal bottom sheet.
Future<bool?> showPlanItemFormSheet(
  BuildContext context, {
  required AppController controller,
  MaintenancePlanItem? existingItem,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (BuildContext sheetContext) {
      return PlanItemFormSheet(
        controller: controller,
        existingItem: existingItem,
      );
    },
  );
}

/// Create/edit sheet for a lifecycle [MaintenancePlanItem] rule, including
/// dual-trigger validation and a direct SOAT/CITV expiry-date helper.
class PlanItemFormSheet extends StatefulWidget {
  const PlanItemFormSheet({
    super.key = const Key('plan_form_sheet'),
    required this.controller,
    this.existingItem,
  });

  final AppController controller;
  final MaintenancePlanItem? existingItem;

  @override
  State<PlanItemFormSheet> createState() => _PlanItemFormSheetState();
}

class _PlanItemFormSheetState extends State<PlanItemFormSheet> {
  late final TextEditingController _nameController;
  late final TextEditingController _intervalKmController;
  late final TextEditingController _intervalMonthsController;
  late final TextEditingController _specNoteController;
  late final TextEditingController _lastDoneKmController;

  late MaintenanceCategory _category;
  late MaintenanceActionType _actionType;
  late Criticality _criticality;
  late bool _active;
  DateTime? _lastDoneDate;

  bool _isSaving = false;
  String? _validationError;

  bool get _isEditing => widget.existingItem != null;

  @override
  void initState() {
    super.initState();
    final MaintenancePlanItem? existing = widget.existingItem;
    _nameController = TextEditingController(text: existing?.name ?? '');
    _intervalKmController = TextEditingController(
      text: existing?.intervalKm != null ? '${existing!.intervalKm}' : '',
    );
    _intervalMonthsController = TextEditingController(
      text: existing?.intervalMonths != null
          ? '${existing!.intervalMonths}'
          : '',
    );
    _specNoteController = TextEditingController(text: existing?.specNote ?? '');
    _lastDoneKmController = TextEditingController(
      text: existing?.lastDoneKm != null ? '${existing!.lastDoneKm}' : '',
    );

    _category = existing?.category ?? MaintenanceCategory.engine;
    _actionType = existing?.actionType ?? MaintenanceActionType.replace;
    _criticality = existing?.criticality ?? Criticality.medium;
    _active = existing?.active ?? true;
    _lastDoneDate = existing?.lastDoneDate != null
        ? normalizeCalendarDate(existing!.lastDoneDate!, utc: false)
        : null;

    _intervalMonthsController.addListener(_onIntervalMonthsChanged);
  }

  @override
  void dispose() {
    _intervalMonthsController.removeListener(_onIntervalMonthsChanged);
    _nameController.dispose();
    _intervalKmController.dispose();
    _intervalMonthsController.dispose();
    _specNoteController.dispose();
    _lastDoneKmController.dispose();
    super.dispose();
  }

  void _onIntervalMonthsChanged() {
    if (mounted) {
      setState(() {});
    }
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

  int? _parseOptionalInt(TextEditingController controller) {
    final String raw = controller.text.trim();
    if (raw.isEmpty) {
      return null;
    }
    return int.tryParse(raw);
  }

  Future<void> _pickLastDoneDate() async {
    final DateTime now = widget.controller.now;
    final DateTime firstDate = DateTime(2005);
    final DateTime lastDate = DateTime(now.year + 1, now.month, now.day);
    final DateTime rawInitial =
        _lastDoneDate ?? normalizeCalendarDate(now, utc: false);
    final DateTime initial = _clampDate(rawInitial, firstDate, lastDate);
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: firstDate,
      lastDate: lastDate,
      locale: const Locale('es', 'PE'),
    );
    if (picked != null && mounted) {
      setState(() {
        _lastDoneDate = normalizeCalendarDate(picked, utc: false);
      });
    }
  }

  bool _isValidIntervalMonths(int? months) =>
      months != null &&
      months >= AppConstants.minIntervalMonths &&
      months <= AppConstants.maxIntervalMonths;

  Future<void> _pickExpiryDate() async {
    final DateTime now = widget.controller.now;
    final int? parsed = _parseOptionalInt(_intervalMonthsController);
    final int months = _isValidIntervalMonths(parsed) ? parsed! : 12;
    final DateTime firstDate = DateTime(now.year - 2);
    final DateTime lastDate = DateTime(now.year + 10);
    final DateTime rawInitial = _lastDoneDate != null
        ? addMonths(_lastDoneDate!, months)
        : addMonths(normalizeCalendarDate(now, utc: false), 6);
    final DateTime initial = _clampDate(rawInitial, firstDate, lastDate);
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: firstDate,
      lastDate: lastDate,
      locale: const Locale('es', 'PE'),
    );
    if (picked != null && mounted) {
      setState(() {
        _lastDoneDate = normalizeCalendarDate(
          subtractMonths(picked, months),
          utc: false,
        );
      });
    }
  }

  Future<void> _save() async {
    final String name = _nameController.text.trim();
    final String kmRaw = _intervalKmController.text.trim();
    final String monthsRaw = _intervalMonthsController.text.trim();
    final String lastKmRaw = _lastDoneKmController.text.trim();

    final int? intervalKm = kmRaw.isEmpty ? null : int.tryParse(kmRaw);
    final int? intervalMonths = monthsRaw.isEmpty
        ? null
        : int.tryParse(monthsRaw);
    final int? lastDoneKm = lastKmRaw.isEmpty ? null : int.tryParse(lastKmRaw);

    if (kmRaw.isNotEmpty && intervalKm == null) {
      setState(() => _validationError = 'Intervalo en km inválido.');
      return;
    }
    if (monthsRaw.isNotEmpty && intervalMonths == null) {
      setState(() => _validationError = 'Intervalo en meses inválido.');
      return;
    }
    if (lastKmRaw.isNotEmpty && lastDoneKm == null) {
      setState(() => _validationError = 'Último kilometraje inválido.');
      return;
    }

    final DateTime utcNow = widget.controller.now.toUtc();
    final MaintenancePlanItem? existing = widget.existingItem;
    final DateTime? normalizedLastDate = _lastDoneDate != null
        ? normalizeCalendarDate(_lastDoneDate!, utc: true)
        : null;

    final MaintenancePlanItem draft = existing != null
        ? existing.copyWith(
            name: name,
            category: _category,
            actionType: _actionType,
            intervalKm: intervalKm,
            clearIntervalKm: intervalKm == null,
            intervalMonths: intervalMonths,
            clearIntervalMonths: intervalMonths == null,
            specNote: _specNoteController.text.trim(),
            criticality: _criticality,
            lastDoneKm: lastDoneKm,
            clearLastDoneKm: lastDoneKm == null,
            lastDoneDate: normalizedLastDate,
            clearLastDoneDate: normalizedLastDate == null,
            active: _active,
            updatedAt: utcNow,
          )
        : MaintenancePlanItem(
            id: 'draft_plan',
            name: name,
            category: _category,
            actionType: _actionType,
            intervalKm: intervalKm,
            intervalMonths: intervalMonths,
            specNote: _specNoteController.text.trim(),
            criticality: _criticality,
            lastDoneKm: lastDoneKm,
            lastDoneDate: normalizedLastDate,
            active: _active,
            createdAt: utcNow,
            updatedAt: utcNow,
          );

    final ValidationResult validation = DomainValidators.validatePlanItem(
      draft,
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
    final bool ok = await widget.controller.upsertPlanItem(
      draft,
      isNew: !_isEditing,
    );
    if (!mounted) {
      return;
    }
    setState(() => _isSaving = false);
    if (ok) {
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _validationError =
            widget.controller.state.errorMessage ??
            'No se pudo guardar la regla.';
      });
    }
  }

  Future<void> _confirmAndDelete() async {
    final MaintenancePlanItem? existing = widget.existingItem;
    if (existing == null) {
      return;
    }
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: const Text('Eliminar regla'),
          content: Text(
            '¿Deseas eliminar "${existing.name}" del plan de mantenimiento?',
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
    setState(() => _isSaving = true);
    final bool ok = await widget.controller.deletePlanItem(existing.id);
    if (!mounted) {
      return;
    }
    setState(() => _isSaving = false);
    if (ok) {
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final String unit = widget.controller.state.preferences.distanceUnit;
    final bool isLegal =
        _category == MaintenanceCategory.legal ||
        _actionType == MaintenanceActionType.legal;
    final int? intervalMonths = _parseOptionalInt(_intervalMonthsController);
    final DateTime? derivedExpiry =
        (_lastDoneDate != null && _isValidIntervalMonths(intervalMonths))
        ? addMonths(_lastDoneDate!, intervalMonths!)
        : null;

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
              _isEditing ? 'Editar regla del plan' : 'Nueva regla del plan',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              key: const Key('plan_input_name'),
              controller: _nameController,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Nombre del mantenimiento *',
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<MaintenanceCategory>(
              initialValue: _category,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Categoría'),
              items: MaintenanceCategory.values
                  .map(
                    (MaintenanceCategory value) =>
                        DropdownMenuItem<MaintenanceCategory>(
                          value: value,
                          child: Text(
                            value.labelEs,
                            overflow: TextOverflow.ellipsis,
                          ),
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
            Row(
              children: <Widget>[
                Expanded(
                  child: DropdownButtonFormField<MaintenanceActionType>(
                    initialValue: _actionType,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Acción'),
                    items: MaintenanceActionType.values
                        .map(
                          (MaintenanceActionType value) =>
                              DropdownMenuItem<MaintenanceActionType>(
                                value: value,
                                child: Text(
                                  value.labelEs,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                        )
                        .toList(),
                    onChanged: (MaintenanceActionType? value) {
                      if (value != null) {
                        setState(() => _actionType = value);
                      }
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: DropdownButtonFormField<Criticality>(
                    initialValue: _criticality,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Criticidad'),
                    items: Criticality.values
                        .map(
                          (Criticality value) => DropdownMenuItem<Criticality>(
                            value: value,
                            child: Text(
                              value.labelEs,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (Criticality? value) {
                      if (value != null) {
                        setState(() => _criticality = value);
                      }
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                Expanded(
                  child: TextField(
                    key: const Key('plan_input_interval_km'),
                    controller: _intervalKmController,
                    keyboardType: TextInputType.number,
                    inputFormatters: <TextInputFormatter>[
                      FilteringTextInputFormatter.digitsOnly,
                    ],
                    style: AppTypography.tabular(theme.textTheme.bodyLarge),
                    decoration: InputDecoration(
                      labelText: 'Cada ($unit)',
                      hintText:
                          '${AppConstants.minIntervalKm}..${AppConstants.maxIntervalKm}',
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    key: const Key('plan_input_interval_months'),
                    controller: _intervalMonthsController,
                    keyboardType: TextInputType.number,
                    inputFormatters: <TextInputFormatter>[
                      FilteringTextInputFormatter.digitsOnly,
                    ],
                    style: AppTypography.tabular(theme.textTheme.bodyLarge),
                    decoration: const InputDecoration(
                      labelText: 'Cada (meses)',
                      hintText: '1..240',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Define al menos un intervalo (kilometraje, meses o ambos).',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('plan_input_spec_note'),
              controller: _specNoteController,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Especificación técnica / nota',
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Línea base (último servicio realizado)',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _lastDoneKmController,
              keyboardType: TextInputType.number,
              inputFormatters: <TextInputFormatter>[
                FilteringTextInputFormatter.digitsOnly,
              ],
              style: AppTypography.tabular(theme.textTheme.bodyLarge),
              decoration: InputDecoration(
                labelText: 'Último kilometraje (opcional)',
                suffixText: unit,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                OutlinedButton.icon(
                  key: const Key('plan_btn_last_done_date'),
                  onPressed: _pickLastDoneDate,
                  icon: const Icon(Icons.event_outlined),
                  label: Text(
                    _lastDoneDate != null
                        ? 'Última fecha: ${formatDatePe(_lastDoneDate!)}'
                        : 'Elegir última fecha',
                  ),
                ),
                if (isLegal)
                  FilledButton.tonalIcon(
                    key: const Key('plan_btn_expiry_date'),
                    onPressed: _pickExpiryDate,
                    icon: const Icon(Icons.event_available_outlined),
                    label: Text(
                      derivedExpiry != null
                          ? 'Vence: ${formatDatePe(derivedExpiry)}'
                          : 'Ingresar fecha de vencimiento',
                    ),
                  ),
                if (_lastDoneDate != null)
                  TextButton(
                    onPressed: () => setState(() => _lastDoneDate = null),
                    child: const Text('Limpiar fecha'),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              activeThumbColor: scheme.primary,
              title: const Text('Regla activa en el seguimiento'),
              value: _active,
              onChanged: (bool value) => setState(() => _active = value),
            ),
            if (_validationError != null) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                _validationError!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.error,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 16),
            Wrap(
              spacing: 12,
              runSpacing: 10,
              children: <Widget>[
                FilledButton.icon(
                  key: const Key('plan_btn_save'),
                  onPressed: _isSaving ? null : _save,
                  icon: _isSaving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.save_outlined),
                  label: Text(_isEditing ? 'Guardar cambios' : 'Crear regla'),
                ),
                OutlinedButton(
                  onPressed: _isSaving
                      ? null
                      : () => Navigator.of(context).pop(false),
                  child: const Text('Cancelar'),
                ),
                if (_isEditing)
                  TextButton.icon(
                    key: const Key('plan_btn_delete'),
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
}
