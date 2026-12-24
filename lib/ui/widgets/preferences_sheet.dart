import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/app_constants.dart';
import '../../domain/domain.dart';
import '../../state/app_controller.dart';
import '../theme/app_theme.dart';

/// Opens the Preferences & Alerts configuration bottom sheet.
Future<bool?> showPreferencesSheet(
  BuildContext context, {
  required AppController controller,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (BuildContext sheetContext) {
      return PreferencesSheet(controller: controller);
    },
  );
}

/// Sheet for configuring alert thresholds, odometer check-in interval,
/// fallback daily km rate, theme mode, and offline local notifications.
class PreferencesSheet extends StatefulWidget {
  const PreferencesSheet({
    super.key = const Key('preferences_sheet'),
    required this.controller,
  });

  final AppController controller;

  @override
  State<PreferencesSheet> createState() => _PreferencesSheetState();
}

class _PreferencesSheetState extends State<PreferencesSheet> {
  late final TextEditingController _kmThresholdController;
  late final TextEditingController _daysThresholdController;
  late final TextEditingController _odoReminderDaysController;
  late final TextEditingController _defaultKmPerDayController;

  late AppThemePreference _themeMode;
  late bool _notificationsEnabled;
  bool _isSaving = false;
  String? _validationError;

  @override
  void initState() {
    super.initState();
    final UserPreferences prefs = widget.controller.state.preferences;
    _kmThresholdController = TextEditingController(
      text: '${prefs.kmThreshold}',
    );
    _daysThresholdController = TextEditingController(
      text: '${prefs.daysThreshold}',
    );
    _odoReminderDaysController = TextEditingController(
      text: '${prefs.odometerReminderDays}',
    );
    _defaultKmPerDayController = TextEditingController(
      text: prefs.defaultKmPerDay.toStringAsFixed(1),
    );
    _themeMode = prefs.themeMode;
    _notificationsEnabled = prefs.notificationsEnabled;
  }

  @override
  void dispose() {
    _kmThresholdController.dispose();
    _daysThresholdController.dispose();
    _odoReminderDaysController.dispose();
    _defaultKmPerDayController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final int? kmThreshold = int.tryParse(_kmThresholdController.text.trim());
    final int? daysThreshold = int.tryParse(
      _daysThresholdController.text.trim(),
    );
    final int? odoReminderDays = int.tryParse(
      _odoReminderDaysController.text.trim(),
    );
    final double? defaultKmPerDay = double.tryParse(
      _defaultKmPerDayController.text.trim().replaceAll(',', '.'),
    );

    if (kmThreshold == null ||
        daysThreshold == null ||
        odoReminderDays == null ||
        defaultKmPerDay == null) {
      setState(() {
        _validationError = 'Revisa los valores numéricos ingresados.';
      });
      return;
    }

    final UserPreferences current = widget.controller.state.preferences;
    final UserPreferences draft = current.copyWith(
      kmThreshold: kmThreshold,
      daysThreshold: daysThreshold,
      odometerReminderDays: odoReminderDays,
      defaultKmPerDay: defaultKmPerDay,
      themeMode: _themeMode,
      notificationsEnabled: _notificationsEnabled,
      updatedAt: widget.controller.now.toUtc(),
    );

    final ValidationResult validation =
        DomainValidators.validateUserPreferences(
          draft,
          expectedUid: widget.controller.state.activeUid,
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
    final bool ok = await widget.controller.savePreferences(draft);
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
            'No se pudieron guardar las preferencias.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final bool notificationsSupported =
        widget.controller.state.notificationsSupported;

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
              'Preferencias y alertas',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Tema visual',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<AppThemePreference>(
                key: const Key('prefs_theme_segmented'),
                showSelectedIcon: false,
                style: const ButtonStyle(
                  padding: WidgetStatePropertyAll<EdgeInsetsGeometry>(
                    EdgeInsets.symmetric(horizontal: 6),
                  ),
                ),
                segments: const <ButtonSegment<AppThemePreference>>[
                  ButtonSegment<AppThemePreference>(
                    value: AppThemePreference.system,
                    label: Text(
                      'Sistema',
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                    ),
                    icon: Icon(Icons.brightness_auto_outlined),
                  ),
                  ButtonSegment<AppThemePreference>(
                    value: AppThemePreference.light,
                    label: Text(
                      'Claro',
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                    ),
                    icon: Icon(Icons.light_mode_outlined),
                  ),
                  ButtonSegment<AppThemePreference>(
                    value: AppThemePreference.dark,
                    label: Text(
                      'Oscuro',
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                    ),
                    icon: Icon(Icons.dark_mode_outlined),
                  ),
                ],
                selected: <AppThemePreference>{_themeMode},
                onSelectionChanged: (Set<AppThemePreference> selection) {
                  if (selection.isNotEmpty) {
                    setState(() => _themeMode = selection.first);
                  }
                },
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Umbrales de alerta "Próximo"',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: <Widget>[
                Expanded(
                  child: TextField(
                    key: const Key('prefs_input_km_threshold'),
                    controller: _kmThresholdController,
                    keyboardType: TextInputType.number,
                    inputFormatters: <TextInputFormatter>[
                      FilteringTextInputFormatter.digitsOnly,
                    ],
                    style: AppTypography.tabular(theme.textTheme.bodyLarge),
                    decoration: const InputDecoration(
                      labelText: 'Anticipación (km)',
                      helperText:
                          '${AppConstants.minKmThreshold}..${AppConstants.maxKmThreshold}',
                      helperMaxLines: 2,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    key: const Key('prefs_input_days_threshold'),
                    controller: _daysThresholdController,
                    keyboardType: TextInputType.number,
                    inputFormatters: <TextInputFormatter>[
                      FilteringTextInputFormatter.digitsOnly,
                    ],
                    style: AppTypography.tabular(theme.textTheme.bodyLarge),
                    decoration: const InputDecoration(
                      labelText: 'Anticipación (días)',
                      helperText:
                          '${AppConstants.minDaysThreshold}..${AppConstants.maxDaysThreshold}',
                      helperMaxLines: 2,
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
                    key: const Key('prefs_input_odo_reminder_days'),
                    controller: _odoReminderDaysController,
                    keyboardType: TextInputType.number,
                    inputFormatters: <TextInputFormatter>[
                      FilteringTextInputFormatter.digitsOnly,
                    ],
                    style: AppTypography.tabular(theme.textTheme.bodyLarge),
                    decoration: const InputDecoration(
                      labelText: 'Recordar odómetro (días)',
                      helperText: '0 = desactivado (0..90)',
                      helperMaxLines: 2,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    key: const Key('prefs_input_default_km_per_day'),
                    controller: _defaultKmPerDayController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    style: AppTypography.tabular(theme.textTheme.bodyLarge),
                    decoration: const InputDecoration(
                      labelText: 'Ritmo base (km/día)',
                      helperText: '1..500 km/día',
                      helperMaxLines: 2,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SwitchListTile(
              key: const Key('prefs_switch_notifications'),
              contentPadding: EdgeInsets.zero,
              activeThumbColor: scheme.primary,
              title: const Text('Notificaciones locales en Android'),
              subtitle: const Text(
                'Alertas programadas en hora de Lima (SOAT, CITV, kilometraje '
                'y control periódico de odómetro).',
              ),
              value: _notificationsEnabled,
              onChanged: (bool value) {
                setState(() => _notificationsEnabled = value);
              },
            ),
            if (!notificationsSupported) ...<Widget>[
              const SizedBox(height: 8),
              Container(
                key: const Key('prefs_web_notifications_notice'),
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Icon(Icons.info_outline, color: scheme.primary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Las notificaciones locales sin conexión están '
                        'disponibles en la app Android. En la versión Web '
                        'puedes exportar tus alertas a Google Calendar (.ics).',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
            ],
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
                    key: const Key('prefs_btn_save'),
                    onPressed: _isSaving ? null : _save,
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
