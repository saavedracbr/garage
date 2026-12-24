import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/app_constants.dart';
import '../../domain/domain.dart';
import '../../state/app_controller.dart';
import '../../state/garage_state.dart';
import '../theme/app_theme.dart';

class _BaselineItemDraft {
  _BaselineItemDraft({required this.item})
    : kmController = TextEditingController();

  final MaintenancePlanItem item;
  final TextEditingController kmController;
  bool unknown = true;
  DateTime? lastDoneDate;

  void dispose() {
    kmController.dispose();
  }
}

/// 4-step Baseline Onboarding Wizard tailored for Kia Rio UB 2012 GLP
/// (116,000 km Lima baseline) shown automatically for authenticated users who
/// do not yet have a saved vehicle in the cloud.
class OnboardingWizardScreen extends StatefulWidget {
  const OnboardingWizardScreen({
    super.key = const Key('onboarding_wizard'),
    required this.controller,
  });

  final AppController controller;

  @override
  State<OnboardingWizardScreen> createState() => _OnboardingWizardScreenState();
}

class _OnboardingWizardScreenState extends State<OnboardingWizardScreen> {
  static const List<String> _criticalBaselineKeys = <String>[
    'engine_oil',
    'lpg_filters',
    'lpg_calibration',
    'valve_clearance',
    'spark_plugs_coils',
    'atf_sp3',
    'brake_pads_rotors',
    'coolant_glp_hoses',
  ];

  int _step = 0;
  bool _isSubmitting = false;
  String? _validationError;

  late final TextEditingController _makeController;
  late final TextEditingController _modelController;
  late final TextEditingController _trimController;
  late final TextEditingController _odometerController;
  late final TextEditingController _plateController;
  late final TextEditingController _vinController;
  late final TextEditingController _engineSerialController;

  late final List<MaintenancePlanItem> _templateItems;
  late final Map<String, _BaselineItemDraft> _baselineDrafts;

  DateTime? _soatExpiryDate;
  DateTime? _citvExpiryDate;

  @override
  void initState() {
    super.initState();
    final DateTime now = widget.controller.now;
    final Vehicle defaults = KiaRio2012GlpTemplate.defaultVehicle(now: now);
    _makeController = TextEditingController(text: defaults.make);
    _modelController = TextEditingController(text: defaults.model);
    _trimController = TextEditingController(text: defaults.trim);
    _odometerController = TextEditingController(
      text: '${defaults.currentOdometerKm}',
    );
    _plateController = TextEditingController();
    _vinController = TextEditingController();
    _engineSerialController = TextEditingController();

    _plateController.addListener(_onPlateChanged);

    _templateItems = KiaRio2012GlpTemplate.defaultPlanItems(now: now);
    _baselineDrafts = <String, _BaselineItemDraft>{};
    for (final String key in _criticalBaselineKeys) {
      for (final MaintenancePlanItem item in _templateItems) {
        if (item.templateKey == key) {
          _baselineDrafts[key] = _BaselineItemDraft(item: item);
          break;
        }
      }
    }
  }

  @override
  void dispose() {
    _plateController.removeListener(_onPlateChanged);
    _makeController.dispose();
    _modelController.dispose();
    _trimController.dispose();
    _odometerController.dispose();
    _plateController.dispose();
    _vinController.dispose();
    _engineSerialController.dispose();
    for (final _BaselineItemDraft draft in _baselineDrafts.values) {
      draft.dispose();
    }
    super.dispose();
  }

  void _onPlateChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  bool _validateCurrentStep() {
    widget.controller.clearError();
    setState(() => _validationError = null);
    if (_step == 0) {
      if (_makeController.text.trim().isEmpty ||
          _modelController.text.trim().isEmpty) {
        setState(() {
          _validationError = 'Confirma la marca y el modelo de tu vehículo.';
        });
        return false;
      }
      final int? km = int.tryParse(_odometerController.text.trim());
      if (km == null ||
          km < AppConstants.minOdometerKm ||
          km > AppConstants.maxOdometerKm) {
        setState(() {
          _validationError = 'Ingresa un kilometraje actual válido.';
        });
        return false;
      }
    } else if (_step == 1) {
      for (final _BaselineItemDraft draft in _baselineDrafts.values) {
        if (!draft.unknown && draft.kmController.text.trim().isNotEmpty) {
          final int? km = int.tryParse(draft.kmController.text.trim());
          if (km == null ||
              km < AppConstants.minOdometerKm ||
              km > AppConstants.maxOdometerKm) {
            setState(() {
              _validationError =
                  'Kilometraje inválido en "${draft.item.name}".';
            });
            return false;
          }
        }
      }
    }
    return true;
  }

  void _nextStep() {
    if (!_validateCurrentStep()) {
      return;
    }
    if (_step < 3) {
      setState(() => _step++);
    }
  }

  void _previousStep() {
    if (_step > 0) {
      widget.controller.clearError();
      setState(() {
        _validationError = null;
        _step--;
      });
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

  Future<void> _pickBaselineDate(_BaselineItemDraft draft) async {
    final DateTime now = widget.controller.now;
    final DateTime firstDate = DateTime(2012);
    final DateTime lastDate = DateTime(now.year, now.month, now.day);
    final DateTime rawInitial =
        draft.lastDoneDate ?? normalizeCalendarDate(now, utc: false);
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
        draft.lastDoneDate = normalizeCalendarDate(picked, utc: false);
      });
    }
  }

  Future<void> _pickLegalExpiry({required bool isSoat}) async {
    final DateTime now = widget.controller.now;
    final DateTime firstDate = DateTime(now.year - 1);
    final DateTime lastDate = DateTime(now.year + 5);
    final DateTime rawInitial =
        (isSoat ? _soatExpiryDate : _citvExpiryDate) ??
        addMonths(normalizeCalendarDate(now, utc: false), 6);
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
        final DateTime clean = normalizeCalendarDate(picked, utc: false);
        if (isSoat) {
          _soatExpiryDate = clean;
        } else {
          _citvExpiryDate = clean;
        }
      });
    }
  }

  List<MaintenancePlanItem> _buildConfiguredPlan(DateTime utcNow) {
    final List<MaintenancePlanItem> result = <MaintenancePlanItem>[];
    for (final MaintenancePlanItem template in _templateItems) {
      final String? key = template.templateKey;
      if (key == 'soat' && _soatExpiryDate != null) {
        final DateTime lastDone = normalizeCalendarDate(
          subtractMonths(_soatExpiryDate!, template.intervalMonths ?? 12),
          utc: true,
        );
        result.add(
          template.copyWith(
            lastDoneDate: lastDone,
            createdAt: utcNow,
            updatedAt: utcNow,
          ),
        );
        continue;
      }
      if (key == 'citv' && _citvExpiryDate != null) {
        final DateTime lastDone = normalizeCalendarDate(
          subtractMonths(_citvExpiryDate!, template.intervalMonths ?? 12),
          utc: true,
        );
        result.add(
          template.copyWith(
            lastDoneDate: lastDone,
            createdAt: utcNow,
            updatedAt: utcNow,
          ),
        );
        continue;
      }

      final _BaselineItemDraft? draft = key != null
          ? _baselineDrafts[key]
          : null;
      if (draft != null && !draft.unknown) {
        final int? km = int.tryParse(draft.kmController.text.trim());
        final DateTime? date = draft.lastDoneDate != null
            ? normalizeCalendarDate(draft.lastDoneDate!, utc: true)
            : null;
        result.add(
          template.copyWith(
            lastDoneKm: km,
            clearLastDoneKm: km == null,
            lastDoneDate: date,
            clearLastDoneDate: date == null,
            createdAt: utcNow,
            updatedAt: utcNow,
          ),
        );
        continue;
      }

      result.add(template.copyWith(createdAt: utcNow, updatedAt: utcNow));
    }
    return result;
  }

  Future<void> _finish() async {
    if (!_validateCurrentStep()) {
      return;
    }
    final DateTime now = widget.controller.now;
    final DateTime utcNow = now.toUtc();
    final int currentKm =
        int.tryParse(_odometerController.text.trim()) ??
        AppConstants.defaultBaselineOdometerKm;

    final Vehicle base = KiaRio2012GlpTemplate.defaultVehicle(
      now: now,
      currentOdometerKm: currentKm,
      baselineCompleted: true,
    );
    final Vehicle vehicle = base.copyWith(
      make: _makeController.text.trim(),
      model: _modelController.text.trim(),
      trim: _trimController.text.trim(),
      plate: _plateController.text.trim().toUpperCase(),
      vin: _vinController.text.trim().toUpperCase(),
      engineSerial: _engineSerialController.text.trim().toUpperCase(),
      currentOdometerKm: currentKm,
      baselineCompleted: true,
      createdAt: utcNow,
      updatedAt: utcNow,
    );
    final List<MaintenancePlanItem> plan = _buildConfiguredPlan(utcNow);

    setState(() {
      _isSubmitting = true;
      _validationError = null;
    });
    final bool ok = await widget.controller.completeOnboarding(
      vehicle: vehicle,
      planItems: plan,
    );
    if (!mounted) {
      return;
    }
    setState(() => _isSubmitting = false);
    if (!ok && !widget.controller.state.hasError) {
      setState(() {
        _validationError = 'No se pudo activar tu plan inicial.';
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

    return AnimatedBuilder(
      animation: widget.controller,
      builder: (BuildContext context, Widget? _) {
        final GarageState controllerState = widget.controller.state;
        final bool isBusy = _isSubmitting || controllerState.isSyncing;
        final String? displayedError =
            _validationError ??
            (controllerState.hasError ? controllerState.errorMessage : null);

        return Scaffold(
          appBar: AppBar(
            title: const Text('Configuración inicial'),
            actions: <Widget>[
              IconButton(
                key: const Key('btn_sign_out'),
                tooltip: 'Cerrar sesión',
                onPressed: isBusy
                    ? null
                    : () {
                        if (_validationError != null) {
                          setState(() => _validationError = null);
                        }
                        widget.controller.signOut();
                      },
                icon: const Icon(Icons.logout),
              ),
            ],
          ),
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              'Paso ${_step + 1} de 4 — ${_stepTitle(_step)}',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Text(
                            '${((_step + 1) * 25)}%',
                            style: AppTypography.tabular(
                              theme.textTheme.labelLarge?.copyWith(
                                color: scheme.primary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: LinearProgressIndicator(
                          value: (_step + 1) / 4,
                          minHeight: 8,
                        ),
                      ),
                      const SizedBox(height: 16),
                      if (_step == 0)
                        _buildStepVehicle(theme, scheme, citvPreview),
                      if (_step == 1) _buildStepBaseline(theme, scheme),
                      if (_step == 2)
                        _buildStepLegal(theme, scheme, citvPreview),
                      if (_step == 3)
                        _buildStepSummary(theme, scheme, citvPreview),
                      if (displayedError != null) ...<Widget>[
                        const SizedBox(height: 12),
                        Container(
                          key: const Key('onboarding_error_banner'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.errorContainer,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            children: <Widget>[
                              Icon(
                                Icons.error_outline,
                                color: scheme.onErrorContainer,
                                size: 20,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  displayedError,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: scheme.onErrorContainer,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              if (_validationError == null &&
                                  controllerState.hasError)
                                IconButton(
                                  tooltip: 'Cerrar aviso',
                                  onPressed: widget.controller.clearError,
                                  icon: Icon(
                                    Icons.close,
                                    size: 18,
                                    color: scheme.onErrorContainer,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 20),
                      Row(
                        children: <Widget>[
                          if (_step > 0) ...<Widget>[
                            Expanded(
                              child: OutlinedButton.icon(
                                key: const Key('onboarding_btn_back'),
                                onPressed: isBusy ? null : _previousStep,
                                icon: const Icon(Icons.arrow_back),
                                label: const Text(
                                  'Atrás',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                          ],
                          Expanded(
                            child: _step < 3
                                ? FilledButton.icon(
                                    key: const Key('onboarding_btn_next'),
                                    onPressed: isBusy ? null : _nextStep,
                                    icon: const Icon(Icons.arrow_forward),
                                    label: const Text(
                                      'Siguiente',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  )
                                : FilledButton.icon(
                                    key: const Key('onboarding_btn_finish'),
                                    onPressed: isBusy ? null : _finish,
                                    icon: _isSubmitting
                                        ? const SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : const Icon(
                                            Icons.check_circle_outline,
                                          ),
                                    label: const Text(
                                      'Activar mi plan',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  String _stepTitle(int step) {
    return switch (step) {
      0 => 'Tu vehículo y kilometraje',
      1 => 'Línea base crítica',
      2 => 'SOAT y Revisión Técnica (CITV)',
      _ => 'Confirmar plan de mantenimiento',
    };
  }

  Widget _buildStepVehicle(
    ThemeData theme,
    ColorScheme scheme,
    CitvScheduleInfo? citvPreview,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Confirma tu Kia Rio 2012 GLP y su kilometraje actual',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Preconfiguramos la ficha técnica para Kia Rio UB 2012 1.4 '
              'G4FA AT Bi-combustible GLP en Lima. Los datos de placa, VIN y '
              'motor son opcionales y solo se guardan en tu cuenta privada.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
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
              decoration: const InputDecoration(labelText: 'Versión'),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('onboarding_input_odometer'),
              controller: _odometerController,
              keyboardType: TextInputType.number,
              inputFormatters: <TextInputFormatter>[
                FilteringTextInputFormatter.digitsOnly,
              ],
              style: AppTypography.tabular(theme.textTheme.titleMedium),
              decoration: const InputDecoration(
                labelText: 'Kilometraje actual (km) *',
                suffixText: 'km',
                prefixIcon: Icon(Icons.speed_outlined),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              key: const Key('onboarding_input_plate'),
              controller: _plateController,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                labelText: 'Placa (opcional)',
                hintText: 'Opcional — calcula tu ventana oficial MTC',
              ),
            ),
            if (citvPreview != null) ...<Widget>[
              const SizedBox(height: 8),
              Container(
                key: const Key('onboarding_citv_preview'),
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: scheme.primary.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  'Ventana MTC (dígito ${citvPreview.lastDigit}): '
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
              key: const Key('onboarding_input_vin'),
              controller: _vinController,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                labelText: 'VIN / Chasis (opcional)',
                hintText: 'Opcional — 17 caracteres alfanuméricos',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('onboarding_input_engine_serial'),
              controller: _engineSerialController,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                labelText: 'N° de serie de motor (opcional)',
                hintText: 'Opcional — serie de motor del vehículo',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStepBaseline(ThemeData theme, ColorScheme scheme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          'Indica cuándo realizaste los servicios clave (si lo recuerdas)',
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Si marcas "No recuerdo", el servicio quedará como "Sin registro" '
          'para ayudarte a priorizarlo rumbo al hito de 120,000 km.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 12),
        for (final _BaselineItemDraft draft in _baselineDrafts.values)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      draft.item.name,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _intervalSummary(draft.item),
                      style: AppTypography.tabular(
                        theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    CheckboxListTile(
                      key: Key(
                        'onboarding_item_unknown_${draft.item.templateKey}',
                      ),
                      value: draft.unknown,
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: const Text('No recuerdo / Verificar pronto'),
                      onChanged: (bool? value) {
                        setState(() {
                          draft.unknown = value ?? true;
                        });
                      },
                    ),
                    if (!draft.unknown) ...<Widget>[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: <Widget>[
                          SizedBox(
                            width: 190,
                            child: TextField(
                              key: Key(
                                'onboarding_item_km_${draft.item.templateKey}',
                              ),
                              controller: draft.kmController,
                              keyboardType: TextInputType.number,
                              inputFormatters: <TextInputFormatter>[
                                FilteringTextInputFormatter.digitsOnly,
                              ],
                              style: AppTypography.tabular(
                                theme.textTheme.bodyMedium,
                              ),
                              decoration: const InputDecoration(
                                labelText: 'Último km',
                                suffixText: 'km',
                              ),
                            ),
                          ),
                          OutlinedButton.icon(
                            key: Key(
                              'onboarding_item_date_${draft.item.templateKey}',
                            ),
                            onPressed: () => _pickBaselineDate(draft),
                            icon: const Icon(Icons.calendar_today_outlined),
                            label: Text(
                              draft.lastDoneDate != null
                                  ? formatDatePe(draft.lastDoneDate!)
                                  : 'Elegir fecha',
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildStepLegal(
    ThemeData theme,
    ColorScheme scheme,
    CitvScheduleInfo? citvPreview,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Fechas de vencimiento de SOAT y CITV',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Ingresa directamente cuándo vencen tu SOAT y tu Revisión '
              'Técnica Vehicular (CITV). Calcularemos las alertas con 30 y 7 '
              'días de anticipación.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'SOAT (vigencia anual)',
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                OutlinedButton.icon(
                  key: const Key('onboarding_soat_expiry_btn'),
                  onPressed: () => _pickLegalExpiry(isSoat: true),
                  icon: const Icon(Icons.shield_outlined),
                  label: Text(
                    _soatExpiryDate != null
                        ? 'Vence: ${formatDatePe(_soatExpiryDate!)}'
                        : 'Elegir vencimiento SOAT',
                  ),
                ),
                if (_soatExpiryDate != null)
                  TextButton(
                    onPressed: () => setState(() => _soatExpiryDate = null),
                    child: const Text('Pendiente'),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              'Revisión Técnica Vehicular CITV (incluye GLP)',
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                OutlinedButton.icon(
                  key: const Key('onboarding_citv_expiry_btn'),
                  onPressed: () => _pickLegalExpiry(isSoat: false),
                  icon: const Icon(Icons.verified_user_outlined),
                  label: Text(
                    _citvExpiryDate != null
                        ? 'Vence: ${formatDatePe(_citvExpiryDate!)}'
                        : 'Elegir vencimiento CITV',
                  ),
                ),
                if (_citvExpiryDate != null)
                  TextButton(
                    onPressed: () => setState(() => _citvExpiryDate = null),
                    child: const Text('Pendiente'),
                  ),
              ],
            ),
            if (citvPreview != null) ...<Widget>[
              const SizedBox(height: 16),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Ventana MTC según tu placa (dígito ${citvPreview.lastDigit}): '
                      '${citvPreview.monthRangeLabel}',
                      style: AppTypography.tabular(
                        theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      citvPreview.glpAdvisory,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildStepSummary(
    ThemeData theme,
    ColorScheme scheme,
    CitvScheduleInfo? citvPreview,
  ) {
    final int km =
        int.tryParse(_odometerController.text.trim()) ??
        AppConstants.defaultBaselineOdometerKm;
    final int configuredBaselineCount =
        _baselineDrafts.values
            .where(
              (_BaselineItemDraft d) =>
                  !d.unknown &&
                  (int.tryParse(d.kmController.text.trim()) != null ||
                      d.lastDoneDate != null),
            )
            .length +
        (_soatExpiryDate != null ? 1 : 0) +
        (_citvExpiryDate != null ? 1 : 0);
    final int pendingCount = _templateItems.length - configuredBaselineCount;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Listo para activar tu ciclo de vida',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 12),
            _SummaryRow(
              label: 'Vehículo',
              value:
                  '${_makeController.text.trim()} ${_modelController.text.trim()} '
                  '2012',
            ),
            _SummaryRow(label: 'Kilometraje inicial', value: formatKm(km)),
            if (_plateController.text.trim().isNotEmpty)
              _SummaryRow(
                label: 'Placa (privada)',
                value: _plateController.text.trim().toUpperCase(),
              ),
            if (citvPreview != null)
              _SummaryRow(
                label: 'Ventana MTC CITV',
                value: citvPreview.monthRangeLabel,
              ),
            _SummaryRow(
              label: 'Reglas precargadas',
              value: '${_templateItems.length} reglas Kia Rio UB 2012 GLP',
            ),
            _SummaryRow(
              label: 'Con línea base inicial',
              value: '$configuredBaselineCount servicios',
            ),
            _SummaryRow(
              label: 'Pendientes de verificar',
              value: '$pendingCount servicios',
            ),
            _SummaryRow(
              label: 'SOAT',
              value: _soatExpiryDate != null
                  ? 'Vence ${formatDatePe(_soatExpiryDate!)}'
                  : 'Pendiente',
            ),
            _SummaryRow(
              label: 'CITV',
              value: _citvExpiryDate != null
                  ? 'Vence ${formatDatePe(_citvExpiryDate!)}'
                  : 'Pendiente',
            ),
            const SizedBox(height: 10),
            Text(
              'Podrás editar intervalos, agregar nuevas reglas y registrar '
              'servicios en cualquier momento.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _intervalSummary(MaintenancePlanItem item) {
    final List<String> parts = <String>[
      if (item.intervalKm != null) 'Cada ${formatKm(item.intervalKm!)}',
      if (item.intervalMonths != null) 'Cada ${item.intervalMonths} meses',
    ];
    return parts.join(' o ');
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            flex: 2,
            child: Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 3,
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: AppTypography.tabular(
                theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
