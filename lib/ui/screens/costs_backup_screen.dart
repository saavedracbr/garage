import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../domain/domain.dart';
import '../../state/app_controller.dart';
import '../../state/garage_state.dart';
import '../theme/app_theme.dart';

/// Screen 5 (`Costos y Respaldo`): Unified TCO (Maintenance + Legal + GLP +
/// Gasolina), lifecycle cost KPIs in `S/`, annual and monthly breakdowns,
/// 5 export formats (PDF w/ optional receipt photos, `.ics`, Maintenance CSV,
/// Fuel CSV, JSON v2), and validated atomic JSON restore.
class CostsBackupScreen extends StatefulWidget {
  const CostsBackupScreen({
    super.key,
    required this.controller,
    required this.state,
  });

  final AppController controller;
  final GarageState state;

  @override
  State<CostsBackupScreen> createState() => _CostsBackupScreenState();
}

class _CostsBackupScreenState extends State<CostsBackupScreen> {
  bool _includeReceiptPhotos = false;

  AppController get controller => widget.controller;
  GarageState get state => widget.state;

  Future<void> _handleRestoreFlow(BuildContext context) async {
    String? rawJson = await controller.pickBackupJsonContent();
    if (!context.mounted) {
      return;
    }

    if (rawJson == null) {
      rawJson = await showDialog<String>(
        context: context,
        builder: (BuildContext dialogContext) => const _JsonPasteDialog(),
      );
      if (!context.mounted || rawJson == null || rawJson.trim().isEmpty) {
        return;
      }
    }

    final BackupParseResult parsed = controller.parseBackupJson(rawJson);
    if (parsed.hasErrors || parsed.bundle == null) {
      final List<String> messages = parsed.errors
          .take(6)
          .map((BackupValidationError error) => '• ${error.message}')
          .toList();
      await showDialog<void>(
        context: context,
        builder: (BuildContext dialogContext) {
          return AlertDialog(
            key: const Key('restore_json_error_dialog'),
            title: const Text('Respaldo JSON inválido'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Text(
                    'No se aplicaron cambios porque el archivo no superó la '
                    'validación:',
                  ),
                  const SizedBox(height: 10),
                  for (final String message in messages)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(message),
                    ),
                ],
              ),
            ),
            actions: <Widget>[
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Entendido'),
              ),
            ],
          );
        },
      );
      return;
    }

    final BackupBundle bundle = parsed.bundle!;
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          key: const Key('restore_json_confirm_dialog'),
          title: const Text('Confirmar restauración'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text(
                  'Esta acción reemplazará el historial y plan actuales por '
                  'el respaldo seleccionado:',
                ),
                const SizedBox(height: 12),
                Text('• Vehículo: ${bundle.vehicle.displayName}'),
                Text(
                  '• Kilometraje: '
                  '${formatKm(bundle.vehicle.currentOdometerKm, unit: bundle.preferences.distanceUnit)}',
                ),
                Text('• Reglas del plan: ${bundle.maintenancePlan.length}'),
                Text('• Registros: ${bundle.maintenanceRecords.length}'),
                Text('• Lecturas odómetro: ${bundle.odometerLogs.length}'),
                Text('• Tanqueadas: ${bundle.fuelLogs.length}'),
                Text('• Repuestos personalizados: ${bundle.partCatalog.length}'),
                Text('• Por revisar: ${bundle.checkItems.length}'),
                Text('• Talleres: ${bundle.workshops.length}'),
                Text(
                  '• Exportado: ${formatDateTimeLima(bundle.exportedAt)} '
                  '(Lima)',
                ),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              key: const Key('restore_json_btn_confirm'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Restaurar respaldo'),
            ),
          ],
        );
      },
    );

    if (confirmed == true) {
      await controller.restoreBackup(bundle);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final CostAnalyticsSummary analytics = state.analytics;
    final TcoAnalyticsSummary tco = state.tcoAnalytics;
    final String currency = state.preferences.currency;
    final String unit = state.preferences.distanceUnit;

    final List<MapEntry<int, double>> annualEntries =
        analytics.annualTotals.entries.toList()
          ..sort(
            (MapEntry<int, double> a, MapEntry<int, double> b) =>
                b.key.compareTo(a.key),
          );
    final double maxAnnual = annualEntries.fold<double>(
      0.0,
      (double prev, MapEntry<int, double> entry) => math.max(prev, entry.value),
    );

    final List<MapEntry<String, double>> monthlyEntries =
        analytics.monthlyTotals.entries.toList()
          ..sort(
            (MapEntry<String, double> a, MapEntry<String, double> b) =>
                b.key.compareTo(a.key),
          );
    final double maxMonthly = monthlyEntries.fold<double>(
      0.0,
      (double prev, MapEntry<String, double> entry) =>
          math.max(prev, entry.value),
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            'Costos y respaldo',
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              ChoiceChip(
                key: const Key('costs_year_filter_all'),
                label: const Text('Todo'),
                selected: state.selectedCostYear == null,
                onSelected: (_) => controller.setCostYearFilter(null),
              ),
              for (final int year in state.availableRecordYears)
                ChoiceChip(
                  key: Key('costs_year_filter_$year'),
                  label: Text('$year'),
                  selected: state.selectedCostYear == year,
                  onSelected: (_) => controller.setCostYearFilter(year),
                ),
            ],
          ),
          const SizedBox(height: 14),
          // Unified TCO Card
          Card(
            key: const Key('costs_tco_card'),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'Costo Total de Propiedad (TCO)',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 14,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      Text(
                        formatPen(tco.totalCost, currency: currency),
                        style: AppTypography.tabular(
                          theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: scheme.primary,
                          ),
                        ),
                      ),
                      Text(
                        '${formatCostPerKm(tco.costPerKm, currency: currency, distanceUnit: unit)} unificado',
                        style: AppTypography.tabular(
                          theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _BreakdownBar(
                    label:
                        'Mantenimiento (${(tco.maintenanceShare * 100).round()}%)',
                    amount: formatPen(tco.maintenanceCost, currency: currency),
                    fraction: tco.maintenanceShare,
                    color: scheme.primary,
                  ),
                  const SizedBox(height: 8),
                  _BreakdownBar(
                    label: 'GLP (${(tco.glpShare * 100).round()}%)',
                    amount: formatPen(tco.glpCost, currency: currency),
                    fraction: tco.glpShare,
                    color: AppTheme.statusColor(
                      MaintenanceStatus.ok,
                      theme.brightness,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _BreakdownBar(
                    label: 'Gasolina (${(tco.gasolineShare * 100).round()}%)',
                    amount: formatPen(tco.gasolineCost, currency: currency),
                    fraction: tco.gasolineShare,
                    color: AppTheme.statusColor(
                      MaintenanceStatus.dueSoon,
                      theme.brightness,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _BreakdownBar(
                    label:
                        'Legales / SOAT / CITV (${(tco.legalShare * 100).round()}%)',
                    amount: formatPen(tco.legalCost, currency: currency),
                    fraction: tco.legalShare,
                    color: scheme.tertiary,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: <Widget>[
              _MetricCard(
                label: 'Total servicios',
                value: formatPen(analytics.totalSpent, currency: currency),
                icon: Icons.payments_outlined,
                accent: scheme.primary,
              ),
              _MetricCard(
                label: 'Costo serv. / $unit',
                value: formatCostPerKm(
                  analytics.costPerKm,
                  currency: currency,
                  distanceUnit: unit,
                ),
                icon: Icons.speed_outlined,
              ),
              _MetricCard(
                label: 'Servicios',
                value: '${analytics.recordCount}',
                icon: Icons.build_outlined,
              ),
              _MetricCard(
                label: 'Promedio / servicio',
                value: formatPen(
                  analytics.averageRecordCost,
                  currency: currency,
                ),
                icon: Icons.analytics_outlined,
              ),
            ],
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'Repuestos vs Mano de obra',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _BreakdownBar(
                    label:
                        'Repuestos (${(analytics.partsShare * 100).round()}%)',
                    amount: formatPen(
                      analytics.totalPartsCost,
                      currency: currency,
                    ),
                    fraction: analytics.partsShare,
                    color: scheme.primary,
                  ),
                  const SizedBox(height: 10),
                  _BreakdownBar(
                    label:
                        'Mano de obra (${(analytics.laborShare * 100).round()}%)',
                    amount: formatPen(
                      analytics.totalLaborCost,
                      currency: currency,
                    ),
                    fraction: analytics.laborShare,
                    color: scheme.secondary,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'Preventivo vs Correctivo y otros',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _BreakdownBar(
                    label: 'Preventivo',
                    amount: formatPen(
                      analytics.preventiveCost,
                      currency: currency,
                    ),
                    fraction: _safeFraction(
                      analytics.preventiveCost,
                      analytics.totalSpent,
                    ),
                    color: AppTheme.statusColor(
                      MaintenanceStatus.ok,
                      theme.brightness,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _BreakdownBar(
                    label: 'Correctivo',
                    amount: formatPen(
                      analytics.correctiveCost,
                      currency: currency,
                    ),
                    fraction: _safeFraction(
                      analytics.correctiveCost,
                      analytics.totalSpent,
                    ),
                    color: AppTheme.statusColor(
                      MaintenanceStatus.overdue,
                      theme.brightness,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _BreakdownBar(
                    label: 'Inspección',
                    amount: formatPen(
                      analytics.inspectionCost,
                      currency: currency,
                    ),
                    fraction: _safeFraction(
                      analytics.inspectionCost,
                      analytics.totalSpent,
                    ),
                    color: AppTheme.statusColor(
                      MaintenanceStatus.dueSoon,
                      theme.brightness,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _BreakdownBar(
                    label: 'Legal / Trámite',
                    amount: formatPen(analytics.legalCost, currency: currency),
                    fraction: _safeFraction(
                      analytics.legalCost,
                      analytics.totalSpent,
                    ),
                    color: scheme.tertiary,
                  ),
                ],
              ),
            ),
          ),
          if (annualEntries.isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Gasto anual en servicios',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 12),
                    for (final MapEntry<int, double> entry in annualEntries)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _BreakdownBar(
                          label: '${entry.key}',
                          amount: formatPen(entry.value, currency: currency),
                          fraction: _safeFraction(entry.value, maxAnnual),
                          color: scheme.primary,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
          if (monthlyEntries.isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Gasto mensual reciente en servicios',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 12),
                    for (final MapEntry<String, double> entry
                        in monthlyEntries.take(6))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _BreakdownBar(
                          label: _formatMonthKey(entry.key),
                          amount: formatPen(entry.value, currency: currency),
                          fraction: _safeFraction(entry.value, maxMonthly),
                          color: scheme.primary.withValues(alpha: 0.85),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Icon(Icons.backup_outlined, color: scheme.primary),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Respaldo y exportación',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Exporta tu historial completo en PDF para mecánico o '
                    'reventa, agenda recordatorios en Google Calendar (.ics), '
                    'descarga hojas CSV o respalda y restaura todo tu vehículo en JSON v2 (ligero, sin imágenes pesadas).',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  SwitchListTile(
                    key: const Key('costs_switch_include_receipt_photos'),
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Incluir fotos de boletas en el informe PDF'),
                    subtitle: const Text(
                      'Requiere conexión para descargar las boletas adjuntas.',
                    ),
                    value: _includeReceiptPhotos,
                    onChanged: (bool value) {
                      setState(() => _includeReceiptPhotos = value);
                    },
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: <Widget>[
                      FilledButton.icon(
                        key: const Key('btn_export_pdf'),
                        onPressed: state.isSyncing
                            ? null
                            : () => controller.exportPdfReport(
                                includeReceiptPhotos: _includeReceiptPhotos,
                              ),
                        icon: const Icon(Icons.picture_as_pdf_outlined),
                        label: const Text('Exportar Reporte PDF'),
                      ),
                      FilledButton.tonalIcon(
                        key: const Key('btn_export_ics'),
                        onPressed: state.isSyncing
                            ? null
                            : () => controller.exportScheduleIcs(),
                        icon: const Icon(Icons.calendar_month_outlined),
                        label: const Text('Exportar Agenda (.ics)'),
                      ),
                      OutlinedButton.icon(
                        key: const Key('btn_export_csv'),
                        onPressed: state.isSyncing
                            ? null
                            : () => controller.exportCsv(),
                        icon: const Icon(Icons.table_chart_outlined),
                        label: const Text('Exportar Historial (CSV)'),
                      ),
                      OutlinedButton.icon(
                        key: const Key('btn_export_fuel_csv'),
                        onPressed: state.isSyncing
                            ? null
                            : () => controller.exportFuelCsv(),
                        icon: const Icon(Icons.local_gas_station_outlined),
                        label: const Text('Exportar tanqueadas (.csv)'),
                      ),
                      OutlinedButton.icon(
                        key: const Key('btn_export_json'),
                        onPressed: state.isSyncing
                            ? null
                            : () => controller.exportBackupJson(),
                        icon: const Icon(Icons.download_outlined),
                        label: const Text('Exportar Respaldo (JSON)'),
                      ),
                      OutlinedButton.icon(
                        key: const Key('btn_restore_json'),
                        onPressed: state.isSyncing
                            ? null
                            : () => _handleRestoreFlow(context),
                        icon: const Icon(Icons.restore_outlined),
                        label: const Text('Restaurar Respaldo (JSON)'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  double _safeFraction(double part, double total) {
    if (total <= 0) {
      return 0.0;
    }
    return (part / total).clamp(0.0, 1.0);
  }

  String _formatMonthKey(String yyyyMm) {
    final List<String> parts = yyyyMm.split('-');
    if (parts.length == 2) {
      return '${parts[1]}/${parts[0]}';
    }
    return yyyyMm;
  }
}

class _JsonPasteDialog extends StatefulWidget {
  const _JsonPasteDialog();

  @override
  State<_JsonPasteDialog> createState() => _JsonPasteDialogState();
}

class _JsonPasteDialogState extends State<_JsonPasteDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      key: const Key('restore_json_paste_dialog'),
      title: const Text('Pegar respaldo JSON'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text(
                'Pega el contenido completo de tu archivo de respaldo '
                'JSON para validarlo antes de restaurar.',
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('restore_json_paste_input'),
                controller: _controller,
                maxLines: 8,
                decoration: const InputDecoration(
                  labelText: 'Contenido JSON',
                  alignLabelWithHint: true,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(null),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: const Text('Validar respaldo'),
        ),
      ],
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.label,
    required this.value,
    required this.icon,
    this.accent,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Color color = accent ?? theme.colorScheme.onSurface;
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 155),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: 20, color: accent ?? theme.colorScheme.primary),
              const SizedBox(height: 8),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  value,
                  style: AppTypography.tabular(
                    theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: color,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BreakdownBar extends StatelessWidget {
  const _BreakdownBar({
    required this.label,
    required this.amount,
    required this.fraction,
    required this.color,
  });

  final String label;
  final String amount;
  final double fraction;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final double maxAmountWidth = constraints.maxWidth.isFinite
                ? math.max(0.0, constraints.maxWidth * 0.50)
                : 180.0;
            return Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    label,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxAmountWidth),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                      amount,
                      style: AppTypography.tabular(
                        theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: fraction,
            minHeight: 8,
            color: color,
          ),
        ),
      ],
    );
  }
}
