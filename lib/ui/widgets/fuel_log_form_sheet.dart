import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/app_constants.dart';
import '../../domain/domain.dart';
import '../../state/app_controller.dart';
import '../theme/app_theme.dart';

/// Opens the create/edit GLP & Gasoline fill-up bottom sheet.
Future<bool?> showFuelLogFormSheet(
  BuildContext context, {
  required AppController controller,
  FuelLog? existingLog,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) =>
        FuelLogFormSheet(controller: controller, existingLog: existingLog),
  );
}

/// Agile GLP/Gasolina fill-up logger with unit toggle (`Gal`/`L`), live
/// `S//gal` calculation, 42 L 80% overfill warning, and station autocomplete.
class FuelLogFormSheet extends StatefulWidget {
  const FuelLogFormSheet({
    super.key = const Key('fuel_form_sheet'),
    required this.controller,
    this.existingLog,
  });

  final AppController controller;
  final FuelLog? existingLog;

  @override
  State<FuelLogFormSheet> createState() => _FuelLogFormSheetState();
}

class _FuelLogFormSheetState extends State<FuelLogFormSheet> {
  static const List<String> _gasolineOctanes = <String>[
    'Regular',
    'Premium',
    '95',
    '97',
  ];

  late final TextEditingController _odometerController;
  late final TextEditingController _costController;
  late final TextEditingController _volumeController;
  late final TextEditingController _stationController;
  late final FocusNode _stationFocusNode;
  late final TextEditingController _notesController;

  late FuelKind _fuelKind;
  late FuelVolumeUnit _inputUnit;
  late String _octane;
  late DateTime _selectedDate;
  late bool _fullTank;

  bool _isSaving = false;
  String? _validationError;

  bool get _isEditing => widget.existingLog != null;

  @override
  void initState() {
    super.initState();
    final FuelLog? existing = widget.existingLog;
    final Vehicle? vehicle = widget.controller.state.vehicle;

    _fuelKind = existing?.fuelKind ?? FuelKind.glp;
    _inputUnit = existing?.inputUnit ?? FuelVolumeUnit.gallons;
    _octane = existing?.octane.isNotEmpty == true ? existing!.octane : 'Regular';
    _selectedDate = normalizeCalendarDate(
      existing?.date ?? widget.controller.now,
      utc: false,
    );
    _fullTank = existing?.fullTank ?? (_fuelKind == FuelKind.glp);

    _odometerController = TextEditingController(
      text:
          '${existing?.odometerKm ?? vehicle?.currentOdometerKm ?? AppConstants.defaultBaselineOdometerKm}',
    );
    _costController = TextEditingController(
      text: existing != null ? existing.totalCost.toStringAsFixed(2) : '',
    );
    final double initialVolume = existing == null
        ? 0.0
        : (_inputUnit == FuelVolumeUnit.liters
              ? existing.volumeLiters
              : existing.volumeGallons);
    _volumeController = TextEditingController(
      text: existing != null ? initialVolume.toStringAsFixed(2) : '',
    );
    _stationController = TextEditingController(text: existing?.station ?? '');
    _stationFocusNode = FocusNode();
    _notesController = TextEditingController(text: existing?.notes ?? '');

    _costController.addListener(_onChanged);
    _volumeController.addListener(_onChanged);
  }

  @override
  void dispose() {
    _costController.removeListener(_onChanged);
    _volumeController.removeListener(_onChanged);
    _odometerController.dispose();
    _costController.dispose();
    _volumeController.dispose();
    _stationController.dispose();
    _stationFocusNode.dispose();
    _notesController.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  double get _parsedCost =>
      double.tryParse(_costController.text.trim().replaceAll(',', '.')) ?? 0.0;

  double get _parsedVolumeInput =>
      double.tryParse(_volumeController.text.trim().replaceAll(',', '.')) ??
      0.0;

  double get _volumeGallons => _inputUnit == FuelVolumeUnit.liters
      ? _parsedVolumeInput / AppConstants.litersPerUsGallon
      : _parsedVolumeInput;

  double get _pricePerGallon =>
      (_volumeGallons > 0 && _parsedCost > 0)
      ? round2(_parsedCost / _volumeGallons)
      : 0.0;

  FuelOverfillWarning? get _liveOverfillWarning {
    if (_fuelKind != FuelKind.glp || _volumeGallons <= 0) return null;
    final double tankCap =
        widget.controller.state.vehicle?.glpTankCapacityLiters ??
        AppConstants.defaultGlpTankCapacityLiters;
    final DateTime utcNow = widget.controller.now.toUtc();
    final FuelLog temp = FuelLog.create(
      id: 'preview',
      date: normalizeCalendarDate(_selectedDate, utc: true),
      odometerKm: int.tryParse(_odometerController.text.trim()) ?? 0,
      fuelKind: _fuelKind,
      volumeGallons: _volumeGallons,
      inputUnit: _inputUnit,
      totalCost: _parsedCost > 0 ? _parsedCost : 0.0,
      fullTank: _fullTank,
      createdAt: utcNow,
      updatedAt: utcNow,
    );
    return checkGlpOverfillWarning(temp, tankCapacityLiters: tankCap);
  }

  List<String> get _stationSuggestions {
    final Set<String> seen = <String>{};
    for (final FuelLog log in widget.controller.state.fuelLogs) {
      final String s = log.station.trim();
      if (s.isNotEmpty) seen.add(s);
    }
    final List<String> list = seen.toList()..sort();
    return list;
  }

  Future<void> _pickDate() async {
    final DateTime maxDate = addCalendarDays(
      normalizeCalendarDate(widget.controller.now, utc: false),
      1,
    );
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate.isAfter(maxDate) ? maxDate : _selectedDate,
      firstDate: DateTime(2005),
      lastDate: maxDate,
      locale: const Locale('es', 'PE'),
    );
    if (picked != null && mounted) {
      setState(() => _selectedDate = normalizeCalendarDate(picked, utc: false));
    }
  }

  Future<void> _save() async {
    final int? odometerKm = int.tryParse(_odometerController.text.trim());
    if (odometerKm == null ||
        odometerKm < AppConstants.minOdometerKm ||
        odometerKm > AppConstants.maxOdometerKm) {
      setState(() => _validationError = 'Ingresa un kilometraje válido.');
      return;
    }
    if (_volumeGallons <= 0) {
      setState(() => _validationError = 'Ingresa un volumen mayor a 0.');
      return;
    }
    if (_parsedCost < 0) {
      setState(() => _validationError = 'Ingresa un monto total válido.');
      return;
    }

    final DateTime utcNow = widget.controller.now.toUtc();
    final FuelLog draft = FuelLog.create(
      id: widget.existingLog?.id ?? 'draft_fuel',
      date: normalizeCalendarDate(_selectedDate, utc: true),
      odometerKm: odometerKm,
      fuelKind: _fuelKind,
      octane: _fuelKind == FuelKind.gasoline ? _octane : '',
      volumeGallons: _volumeGallons,
      inputUnit: _inputUnit,
      totalCost: round2(_parsedCost),
      fullTank: _fullTank,
      station: _stationController.text.trim(),
      notes: _notesController.text.trim(),
      createdAt: widget.existingLog?.createdAt ?? utcNow,
      updatedAt: utcNow,
    );
    final ValidationResult validation = DomainValidators.validateFuelLog(
      draft,
      now: widget.controller.now,
    );
    if (validation.hasErrors) {
      setState(() => _validationError = validation.messages.first);
      return;
    }

    setState(() {
      _isSaving = true;
      _validationError = null;
    });
    final bool ok = await widget.controller.saveFuelLog(
      draft: draft,
      existingLog: widget.existingLog,
    );
    if (!mounted) return;
    setState(() => _isSaving = false);
    if (ok) {
      Navigator.of(context).pop(true);
    } else {
      setState(
        () => _validationError =
            widget.controller.state.errorMessage ??
            'No se pudo guardar la tanqueada.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final String currency = widget.controller.state.preferences.currency;
    final String unit = widget.controller.state.preferences.distanceUnit;
    final FuelOverfillWarning? overfill = _liveOverfillWarning;
    final List<String> stations = _stationSuggestions;

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          4,
          20,
          MediaQuery.viewInsetsOf(context).bottom + 24,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              _isEditing ? 'Editar tanqueada' : 'Registrar tanqueada',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 14),
            SegmentedButton<FuelKind>(
              key: const Key('fuel_kind_segmented'),
              segments: const <ButtonSegment<FuelKind>>[
                ButtonSegment<FuelKind>(
                  value: FuelKind.glp,
                  icon: Icon(Icons.local_gas_station_outlined),
                  label: Text('GLP'),
                ),
                ButtonSegment<FuelKind>(
                  value: FuelKind.gasoline,
                  icon: Icon(Icons.oil_barrel_outlined),
                  label: Text('Gasolina'),
                ),
              ],
              selected: <FuelKind>{_fuelKind},
              onSelectionChanged: (Set<FuelKind> selection) {
                setState(() {
                  _fuelKind = selection.first;
                  if (!_isEditing) {
                    _fullTank = _fuelKind == FuelKind.glp;
                  }
                });
              },
            ),
            if (_fuelKind == FuelKind.gasoline) ...<Widget>[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: _gasolineOctanes
                    .map(
                      (String label) => ChoiceChip(
                        label: Text(label),
                        selected: _octane == label,
                        onSelected: (_) => setState(() => _octane = label),
                      ),
                    )
                    .toList(),
              ),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: <Widget>[
                SizedBox(
                  width: 180,
                  child: OutlinedButton.icon(
                    onPressed: _pickDate,
                    icon: const Icon(Icons.calendar_today_outlined),
                    label: Text(formatDatePe(_selectedDate)),
                  ),
                ),
                SizedBox(
                  width: 180,
                  child: TextField(
                    key: const Key('fuel_input_odometer'),
                    controller: _odometerController,
                    keyboardType: TextInputType.number,
                    inputFormatters: <TextInputFormatter>[
                      FilteringTextInputFormatter.digitsOnly,
                    ],
                    style: AppTypography.tabular(theme.textTheme.bodyLarge),
                    decoration: InputDecoration(
                      labelText: 'Odómetro *',
                      suffixText: unit,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                Expanded(
                  child: TextField(
                    key: const Key('fuel_input_cost'),
                    controller: _costController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    style: AppTypography.tabular(theme.textTheme.bodyLarge),
                    decoration: const InputDecoration(
                      labelText: 'Monto total (S/) *',
                      prefixText: 'S/ ',
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    key: const Key('fuel_input_volume'),
                    controller: _volumeController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    style: AppTypography.tabular(theme.textTheme.bodyLarge),
                    decoration: InputDecoration(
                      labelText: _inputUnit == FuelVolumeUnit.liters
                          ? 'Litros *'
                          : 'Galones *',
                      suffixText: _inputUnit == FuelVolumeUnit.liters
                          ? 'L'
                          : 'gal',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                SegmentedButton<FuelVolumeUnit>(
                  key: const Key('fuel_unit_segmented'),
                  segments: const <ButtonSegment<FuelVolumeUnit>>[
                    ButtonSegment<FuelVolumeUnit>(
                      value: FuelVolumeUnit.gallons,
                      label: Text('Gal'),
                    ),
                    ButtonSegment<FuelVolumeUnit>(
                      value: FuelVolumeUnit.liters,
                      label: Text('L'),
                    ),
                  ],
                  selected: <FuelVolumeUnit>{_inputUnit},
                  onSelectionChanged: (Set<FuelVolumeUnit> next) {
                    setState(() => _inputUnit = next.first);
                  },
                ),
                Text(
                  _pricePerGallon > 0
                      ? 'Precio: ${formatPen(_pricePerGallon, currency: currency)}/gal'
                      : 'Precio/gal: —',
                  style: AppTypography.tabular(
                    theme.textTheme.labelLarge?.copyWith(
                      color: scheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            if (overfill != null) ...<Widget>[
              const SizedBox(height: 12),
              Container(
                key: const Key('fuel_overfill_warning'),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: scheme.errorContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Icon(
                      Icons.warning_amber_rounded,
                      color: scheme.onErrorContainer,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        overfill.messageEs,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onErrorContainer,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 6),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Tanque lleno'),
              subtitle: const Text(
                'Actívalo para calcular el rendimiento real km/gal entre cargas.',
              ),
              value: _fullTank,
              onChanged: (bool value) => setState(() => _fullTank = value),
            ),
            const SizedBox(height: 8),
            RawAutocomplete<String>(
              textEditingController: _stationController,
              focusNode: _stationFocusNode,
              optionsBuilder: (TextEditingValue value) {
                final String q = value.text.trim().toLowerCase();
                if (q.isEmpty) return stations;
                return stations.where((String s) => s.toLowerCase().contains(q));
              },
              onSelected: (String selection) {
                _stationController.text = selection;
              },
              fieldViewBuilder:
                  (
                    BuildContext ctx,
                    TextEditingController fieldController,
                    FocusNode focusNode,
                    VoidCallback onSubmitted,
                  ) {
                    return TextField(
                      key: const Key('fuel_input_station'),
                      controller: fieldController,
                      focusNode: focusNode,
                      onSubmitted: (_) => onSubmitted(),
                      decoration: const InputDecoration(
                        labelText: 'Grifo / estación (opcional)',
                        hintText: 'Ej. Primax Av. Aviación',
                        prefixIcon: Icon(Icons.storefront_outlined),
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
              key: const Key('fuel_input_notes'),
              controller: _notesController,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Notas (opcional)',
                hintText: 'Calibración, cola, rendimiento percibido...',
              ),
            ),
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
            const SizedBox(height: 18),
            Wrap(
              spacing: 12,
              runSpacing: 10,
              children: <Widget>[
                FilledButton.icon(
                  key: const Key('fuel_btn_save'),
                  onPressed: _isSaving ? null : _save,
                  icon: _isSaving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.save_outlined),
                  label: Text(
                    _isEditing ? 'Guardar cambios' : 'Guardar tanqueada',
                  ),
                ),
                OutlinedButton(
                  onPressed: _isSaving
                      ? null
                      : () => Navigator.of(context).pop(false),
                  child: const Text('Cancelar'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
