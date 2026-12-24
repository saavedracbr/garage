import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/domain.dart';
import '../../state/app_controller.dart';
import '../theme/app_theme.dart';

/// Opens the Vehicle Profile editing bottom sheet.
Future<bool?> showVehicleProfileSheet(
  BuildContext context, {
  required AppController controller,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (BuildContext sheetContext) {
      return VehicleProfileSheet(controller: controller);
    },
  );
}

/// Sheet for editing vehicle specifications and optional private identifiers
/// (plate, VIN, engine serial) with live Peru MTC CITV window preview.
class VehicleProfileSheet extends StatefulWidget {
  const VehicleProfileSheet({
    super.key = const Key('vehicle_profile_sheet'),
    required this.controller,
  });

  final AppController controller;

  @override
  State<VehicleProfileSheet> createState() => _VehicleProfileSheetState();
}

class _VehicleProfileSheetState extends State<VehicleProfileSheet> {
  late final TextEditingController _makeController;
  late final TextEditingController _modelController;
  late final TextEditingController _trimController;
  late final TextEditingController _yearFabController;
  late final TextEditingController _yearModelController;
  late final TextEditingController _colorController;
  late final TextEditingController _fuelController;
  late final TextEditingController _engineCodeController;
  late final TextEditingController _transmissionController;
  late final TextEditingController _plateController;
  late final TextEditingController _vinController;
  late final TextEditingController _engineSerialController;

  bool _isSaving = false;
  String? _validationError;

  @override
  void initState() {
    super.initState();
    final Vehicle? v = widget.controller.state.vehicle;
    _makeController = TextEditingController(text: v?.make ?? '');
    _modelController = TextEditingController(text: v?.model ?? '');
    _trimController = TextEditingController(text: v?.trim ?? '');
    _yearFabController = TextEditingController(
      text: v != null ? '${v.yearFabrication}' : '2011',
    );
    _yearModelController = TextEditingController(
      text: v != null ? '${v.yearModel}' : '2012',
    );
    _colorController = TextEditingController(text: v?.color ?? '');
    _fuelController = TextEditingController(text: v?.fuelType ?? '');
    _engineCodeController = TextEditingController(text: v?.engineCode ?? '');
    _transmissionController = TextEditingController(
      text: v?.transmission ?? '',
    );
    _plateController = TextEditingController(text: v?.plate ?? '');
    _vinController = TextEditingController(text: v?.vin ?? '');
    _engineSerialController = TextEditingController(
      text: v?.engineSerial ?? '',
    );

    _plateController.addListener(_onPlateChanged);
  }

  @override
  void dispose() {
    _plateController.removeListener(_onPlateChanged);
    _makeController.dispose();
    _modelController.dispose();
    _trimController.dispose();
    _yearFabController.dispose();
    _yearModelController.dispose();
    _colorController.dispose();
    _fuelController.dispose();
    _engineCodeController.dispose();
    _transmissionController.dispose();
    _plateController.dispose();
    _vinController.dispose();
    _engineSerialController.dispose();
    super.dispose();
  }

  void _onPlateChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _save() async {
    final Vehicle? existing = widget.controller.state.vehicle;
    if (existing == null) {
      return;
    }
    final int? yearFab = int.tryParse(_yearFabController.text.trim());
    final int? yearModel = int.tryParse(_yearModelController.text.trim());
    if (yearFab == null || yearModel == null) {
      setState(() {
        _validationError = 'Ingresa años de fabricación y modelo válidos.';
      });
      return;
    }

    final Vehicle draft = existing.copyWith(
      make: _makeController.text.trim(),
      model: _modelController.text.trim(),
      trim: _trimController.text.trim(),
      yearFabrication: yearFab,
      yearModel: yearModel,
      color: _colorController.text.trim(),
      fuelType: _fuelController.text.trim(),
      engineCode: _engineCodeController.text.trim(),
      transmission: _transmissionController.text.trim(),
      plate: _plateController.text.trim().toUpperCase(),
      vin: _vinController.text.trim().toUpperCase(),
      engineSerial: _engineSerialController.text.trim().toUpperCase(),
      updatedAt: widget.controller.now.toUtc(),
    );

    final ValidationResult validation = DomainValidators.validateVehicle(draft);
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
    final bool ok = await widget.controller.saveVehicleProfile(draft);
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
            'No se pudo guardar el perfil del vehículo.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final CitvScheduleInfo? citvPreview = citvScheduleForPlate(
      _plateController.text,
      widget.controller.now,
    );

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
              'Perfil del vehículo',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: <Widget>[
                Expanded(
                  child: TextField(
                    controller: _makeController,
                    decoration: const InputDecoration(labelText: 'Marca *'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _modelController,
                    decoration: const InputDecoration(labelText: 'Modelo *'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _trimController,
              decoration: const InputDecoration(labelText: 'Versión / Trim'),
            ),
            const SizedBox(height: 10),
            Row(
              children: <Widget>[
                Expanded(
                  child: TextField(
                    controller: _yearFabController,
                    keyboardType: TextInputType.number,
                    inputFormatters: <TextInputFormatter>[
                      FilteringTextInputFormatter.digitsOnly,
                    ],
                    style: AppTypography.tabular(theme.textTheme.bodyLarge),
                    decoration: const InputDecoration(
                      labelText: 'Año fabricación *',
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _yearModelController,
                    keyboardType: TextInputType.number,
                    inputFormatters: <TextInputFormatter>[
                      FilteringTextInputFormatter.digitsOnly,
                    ],
                    style: AppTypography.tabular(theme.textTheme.bodyLarge),
                    decoration: const InputDecoration(
                      labelText: 'Año modelo *',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: <Widget>[
                Expanded(
                  child: TextField(
                    controller: _colorController,
                    decoration: const InputDecoration(labelText: 'Color'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _fuelController,
                    decoration: const InputDecoration(
                      labelText: 'Combustible *',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _engineCodeController,
              decoration: const InputDecoration(labelText: 'Motor'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _transmissionController,
              decoration: const InputDecoration(labelText: 'Transmisión'),
            ),
            const SizedBox(height: 18),
            Text(
              'Identificación privada (opcional)',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Estos datos son opcionales y se almacenan únicamente en tu '
              'cuenta personal.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('profile_input_plate'),
              controller: _plateController,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                labelText: 'Placa (opcional)',
                hintText: 'Opcional — solo en tu cuenta privada',
              ),
            ),
            if (citvPreview != null) ...<Widget>[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: scheme.primary.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  'Ventana MTC estimada (dígito ${citvPreview.lastDigit}): '
                  '${citvPreview.monthRangeLabel}',
                  style: AppTypography.tabular(
                    theme.textTheme.bodySmall?.copyWith(
                      color: scheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 10),
            TextField(
              key: const Key('profile_input_vin'),
              controller: _vinController,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                labelText: 'VIN / Chasis (opcional)',
                hintText: 'Opcional — 17 caracteres alfanuméricos',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('profile_input_engine_serial'),
              controller: _engineSerialController,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                labelText: 'N° de serie de motor (opcional)',
                hintText: 'Opcional — serie de motor del vehículo',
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
                    key: const Key('profile_btn_save'),
                    onPressed: _isSaving ? null : _save,
                    child: _isSaving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Guardar perfil'),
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
