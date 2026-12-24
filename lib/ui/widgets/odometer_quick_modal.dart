import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/app_constants.dart';
import '../../domain/domain.dart';
import '../../state/app_controller.dart';
import '../theme/app_theme.dart';

/// Opens the 1-tap quick odometer update bottom sheet.
Future<bool?> showOdometerQuickModal(
  BuildContext context, {
  required AppController controller,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (BuildContext sheetContext) {
      return OdometerQuickModal(controller: controller);
    },
  );
}

/// 1-tap quick odometer entry modal with delta chips (`+50`, `+100`, `+250`,
/// `+500`), decreasing-km confirmation guard, and live `km/día` rate preview.
class OdometerQuickModal extends StatefulWidget {
  const OdometerQuickModal({
    super.key = const Key('odometer_modal'),
    required this.controller,
  });

  final AppController controller;

  @override
  State<OdometerQuickModal> createState() => _OdometerQuickModalState();
}

class _OdometerQuickModalState extends State<OdometerQuickModal> {
  late final TextEditingController _kmController;
  late DateTime _selectedDate;
  bool _confirmDecrease = false;
  bool _isSaving = false;
  String? _validationError;

  @override
  void initState() {
    super.initState();
    final Vehicle? vehicle = widget.controller.state.vehicle;
    _kmController = TextEditingController(
      text: '${vehicle?.currentOdometerKm ?? AppConstants.defaultBaselineOdometerKm}',
    );
    _selectedDate = normalizeCalendarDate(widget.controller.now, utc: false);
    _kmController.addListener(_onInputChanged);
  }

  @override
  void dispose() {
    _kmController.removeListener(_onInputChanged);
    _kmController.dispose();
    super.dispose();
  }

  void _onInputChanged() {
    if (!mounted) {
      return;
    }
    setState(() {
      _validationError = null;
      final int? parsed = _parsedKm;
      final int currentKm =
          widget.controller.state.vehicle?.currentOdometerKm ?? 0;
      if (parsed == null || parsed >= currentKm) {
        _confirmDecrease = false;
      }
    });
  }

  int? get _parsedKm => int.tryParse(_kmController.text.trim());

  void _applyDelta(int delta) {
    final int current =
        _parsedKm ??
        widget.controller.state.vehicle?.currentOdometerKm ??
        AppConstants.defaultBaselineOdometerKm;
    final int next = (current + delta).clamp(
      AppConstants.minOdometerKm,
      AppConstants.maxOdometerKm,
    );
    _kmController.text = '$next';
    _kmController.selection = TextSelection.collapsed(
      offset: _kmController.text.length,
    );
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
    final DateTime firstDate = DateTime(2010);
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

  OdometerRateResult? _previewRate(int? parsedKm) {
    if (parsedKm == null ||
        parsedKm < AppConstants.minOdometerKm ||
        parsedKm > AppConstants.maxOdometerKm) {
      return null;
    }
    final OdometerLog draftLog = OdometerLog(
      id: 'preview_draft',
      date: normalizeCalendarDate(_selectedDate, utc: true),
      odometerKm: parsedKm,
      source: OdometerLogSource.manual,
      createdAt: widget.controller.now.toUtc(),
    );
    return estimateAvgKmPerDay(
      <OdometerLog>[...widget.controller.state.odometerLogs, draftLog],
      defaultKmPerDay: widget.controller.state.preferences.defaultKmPerDay,
    );
  }

  Future<void> _save() async {
    final Vehicle? vehicle = widget.controller.state.vehicle;
    if (vehicle == null) {
      return;
    }
    final int? parsed = _parsedKm;
    if (parsed == null) {
      setState(() {
        _validationError = 'Ingresa un kilometraje numérico válido.';
      });
      return;
    }
    if (parsed < AppConstants.minOdometerKm ||
        parsed > AppConstants.maxOdometerKm) {
      setState(() {
        _validationError =
            'El kilometraje debe estar entre '
            '${AppConstants.minOdometerKm} y ${AppConstants.maxOdometerKm}.';
      });
      return;
    }
    if (parsed < vehicle.currentOdometerKm && !_confirmDecrease) {
      setState(() {
        _validationError =
            'Confirma la reducción de kilometraje antes de guardar.';
      });
      return;
    }

    setState(() {
      _isSaving = true;
      _validationError = null;
    });
    final bool ok = await widget.controller.updateOdometer(
      odometerKm: parsed,
      date: _selectedDate,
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
            'No se pudo actualizar el odómetro.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final Vehicle? vehicle = widget.controller.state.vehicle;
    final String unit = widget.controller.state.preferences.distanceUnit;
    final int currentKm = vehicle?.currentOdometerKm ?? 0;
    final int? parsed = _parsedKm;
    final bool isDecreasing = parsed != null && parsed < currentKm;
    final OdometerRateResult? previewRate = _previewRate(parsed);
    final bool canSave =
        !_isSaving &&
        parsed != null &&
        parsed >= AppConstants.minOdometerKm &&
        parsed <= AppConstants.maxOdometerKm &&
        (!isDecreasing || _confirmDecrease);

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          4,
          20,
          MediaQuery.viewInsetsOf(context).bottom + 20,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              'Actualizar kilometraje',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Actual registrado: ${formatKm(currentKm, unit: unit)}',
              style: AppTypography.tabular(
                theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              key: const Key('odometer_input_km'),
              controller: _kmController,
              keyboardType: TextInputType.number,
              inputFormatters: <TextInputFormatter>[
                FilteringTextInputFormatter.digitsOnly,
              ],
              style: AppTypography.tabular(theme.textTheme.headlineSmall),
              decoration: InputDecoration(
                labelText: 'Nuevo kilometraje ($unit)',
                suffixText: unit,
                prefixIcon: const Icon(Icons.speed_outlined),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                ActionChip(
                  key: const Key('odometer_chip_plus_50'),
                  label: const Text('+50 km'),
                  onPressed: () => _applyDelta(50),
                ),
                ActionChip(
                  key: const Key('odometer_chip_plus_100'),
                  label: const Text('+100 km'),
                  onPressed: () => _applyDelta(100),
                ),
                ActionChip(
                  key: const Key('odometer_chip_plus_250'),
                  label: const Text('+250 km'),
                  onPressed: () => _applyDelta(250),
                ),
                ActionChip(
                  key: const Key('odometer_chip_plus_500'),
                  label: const Text('+500 km'),
                  onPressed: () => _applyDelta(500),
                ),
              ],
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _pickDate,
              icon: const Icon(Icons.calendar_today_outlined),
              label: Text('Fecha de lectura: ${formatDatePe(_selectedDate)}'),
            ),
            if (previewRate != null) ...<Widget>[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: <Widget>[
                    Icon(Icons.trending_up, color: scheme.primary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Ritmo proyectado: '
                        '${previewRate.kmPerDay.toStringAsFixed(1)} $unit/día'
                        '${previewRate.isFromLogs ? ' (según tu historial)' : ' (valor base)'}',
                        style: AppTypography.tabular(
                          theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (isDecreasing) ...<Widget>[
              const SizedBox(height: 12),
              Material(
                color: AppTheme.statusContainerColor(
                  MaintenanceStatus.dueSoon,
                  theme.brightness,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(
                    color: AppTheme.statusColor(
                      MaintenanceStatus.dueSoon,
                      theme.brightness,
                    ),
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'El valor ingresado (${formatKm(parsed, unit: unit)}) es '
                        'menor al último kilometraje registrado '
                        '(${formatKm(currentKm, unit: unit)}).',
                        style: AppTypography.tabular(
                          theme.textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      CheckboxListTile(
                        key: const Key('odometer_confirm_decrease_checkbox'),
                        value: _confirmDecrease,
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        title: const Text(
                          'Confirmo esta corrección de kilometraje',
                        ),
                        onChanged: (bool? checked) {
                          setState(() {
                            _confirmDecrease = checked ?? false;
                          });
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ],
            if (_validationError != null) ...<Widget>[
              const SizedBox(height: 10),
              Text(
                _validationError!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.error,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 16),
            Row(
              children: <Widget>[
                Expanded(
                  child: OutlinedButton(
                    onPressed: _isSaving
                        ? null
                        : () => Navigator.of(context).pop(false),
                    child: const Text('Cancelar'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    key: const Key('odometer_btn_save'),
                    onPressed: canSave ? _save : null,
                    child: _isSaving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Guardar'),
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
