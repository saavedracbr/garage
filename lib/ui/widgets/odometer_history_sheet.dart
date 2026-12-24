import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/app_constants.dart';
import '../../domain/domain.dart';
import '../../state/app_controller.dart';
import '../theme/app_theme.dart';

/// Opens the odometer history editor modal bottom sheet.
Future<void> showOdometerHistorySheet(
  BuildContext context, {
  required AppController controller,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => OdometerHistorySheet(controller: controller),
  );
}

/// Lists odometer readings with source badges, inline edit dialog (date + km),
/// and delete confirmation that recalculates vehicle odometer & `km/día`.
class OdometerHistorySheet extends StatelessWidget {
  const OdometerHistorySheet({
    super.key = const Key('odometer_history_sheet'),
    required this.controller,
  });

  final AppController controller;

  String _sourceLabel(OdometerLogSource source) => switch (source) {
    OdometerLogSource.manual => 'Manual',
    OdometerLogSource.maintenance => 'Mantenimiento',
    OdometerLogSource.fuel => 'Tanqueada',
    OdometerLogSource.onboarding => 'Inicial',
    OdometerLogSource.import => 'Respaldo',
  };

  Future<void> _editLog(BuildContext context, OdometerLog log) async {
    final TextEditingController kmController = TextEditingController(
      text: '${log.odometerKm}',
    );
    DateTime pickedDate = normalizeCalendarDate(log.date, utc: false);
    String? err;

    final ({DateTime date, int km})? result =
        await showDialog<({DateTime date, int km})>(
          context: context,
          builder: (BuildContext dialogContext) {
            return StatefulBuilder(
              builder:
                  (
                    BuildContext ctx,
                    void Function(void Function()) setDialogState,
                  ) {
                    return AlertDialog(
                      title: const Text('Editar lectura de odómetro'),
                      content: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              'Origen: ${_sourceLabel(log.source)}',
                              style: Theme.of(ctx).textTheme.bodySmall,
                            ),
                            const SizedBox(height: 12),
                            OutlinedButton.icon(
                              onPressed: () async {
                                final DateTime maxDate = addCalendarDays(
                                  normalizeCalendarDate(
                                    controller.now,
                                    utc: false,
                                  ),
                                  1,
                                );
                                final DateTime? chosen = await showDatePicker(
                                  context: ctx,
                                  initialDate: pickedDate.isAfter(maxDate)
                                      ? maxDate
                                      : pickedDate,
                                  firstDate: DateTime(2005),
                                  lastDate: maxDate,
                                  locale: const Locale('es', 'PE'),
                                );
                                if (chosen != null) {
                                  setDialogState(
                                    () => pickedDate = normalizeCalendarDate(
                                      chosen,
                                      utc: false,
                                    ),
                                  );
                                }
                              },
                              icon: const Icon(Icons.calendar_today_outlined),
                              label: Text('Fecha: ${formatDatePe(pickedDate)}'),
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              controller: kmController,
                              keyboardType: TextInputType.number,
                              inputFormatters: <TextInputFormatter>[
                                FilteringTextInputFormatter.digitsOnly,
                              ],
                              style: AppTypography.tabular(
                                Theme.of(ctx).textTheme.bodyLarge,
                              ),
                              decoration: const InputDecoration(
                                labelText: 'Kilometraje *',
                                suffixText: 'km',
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
                      actions: <Widget>[
                        TextButton(
                          onPressed: () => Navigator.of(dialogContext).pop(),
                          child: const Text('Cancelar'),
                        ),
                        FilledButton(
                          onPressed: () {
                            final int? km = int.tryParse(
                              kmController.text.trim(),
                            );
                            if (km == null ||
                                km < AppConstants.minOdometerKm ||
                                km > AppConstants.maxOdometerKm) {
                              setDialogState(
                                () => err = 'Ingresa un kilometraje válido.',
                              );
                              return;
                            }
                            Navigator.of(
                              dialogContext,
                            ).pop((date: pickedDate, km: km));
                          },
                          child: const Text('Guardar'),
                        ),
                      ],
                    );
                  },
            );
          },
        );
    kmController.dispose();
    if (result != null) {
      await controller.editOdometerLog(
        existingLog: log,
        date: result.date,
        odometerKm: result.km,
      );
    }
  }

  Future<void> _confirmDelete(BuildContext context, OdometerLog log) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: const Text('Eliminar lectura'),
          content: Text(
            '¿Deseas eliminar la lectura de ${formatKm(log.odometerKm)} '
            '(${formatDatePe(log.date)})? Se recalculará el odómetro actual.',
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
      await controller.deleteOdometerLog(log);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final String unit = controller.state.preferences.distanceUnit;
    final List<OdometerLog> logs = controller.state.odometerLogs;

    return AnimatedBuilder(
      animation: controller,
      builder: (BuildContext context, _) {
        final List<OdometerLog> liveLogs = controller.state.odometerLogs;
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.78,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Historial de odómetro (${liveLogs.length})',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Corrige errores de digitación; el odómetro actual y tu ritmo km/día se recalculan solos.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                if (liveLogs.isEmpty && logs.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'No hay lecturas registradas todavía.',
                      textAlign: TextAlign.center,
                    ),
                  )
                else
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                      itemCount: liveLogs.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (BuildContext context, int index) {
                        final OdometerLog log = liveLogs[index];
                        return Card(
                          key: Key('odo_log_card_${log.id}'),
                          child: ListTile(
                            leading: Icon(
                              Icons.speed_outlined,
                              color: scheme.primary,
                            ),
                            title: Text(
                              formatKm(log.odometerKm, unit: unit),
                              style: AppTypography.tabular(
                                theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            subtitle: Text(
                              '${formatDatePe(log.date)} • ${_sourceLabel(log.source)}',
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                IconButton(
                                  tooltip: 'Editar lectura',
                                  onPressed: () => _editLog(context, log),
                                  icon: const Icon(Icons.edit_outlined),
                                ),
                                IconButton(
                                  tooltip: 'Eliminar lectura',
                                  onPressed: () => _confirmDelete(context, log),
                                  icon: Icon(
                                    Icons.delete_outline,
                                    color: scheme.error,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
