import 'package:material_ui/material_ui.dart';

import '../../config/app_constants.dart';
import '../../domain/domain.dart';
import '../../state/app_controller.dart';
import '../../state/garage_state.dart';
import '../theme/app_theme.dart';
import '../widgets/fuel_log_form_sheet.dart';

/// Screen 2 (`Tanqueo`): Bi-combustible GLP & Gasolina analytics, full-tank
/// `km/gal` cycles, 42 L 80% overfill warning banner, proportion bar, filters,
/// and fill-up CRUD.
class FuelScreen extends StatefulWidget {
  const FuelScreen({
    super.key,
    required this.controller,
    required this.state,
  });

  final AppController controller;
  final GarageState state;

  @override
  State<FuelScreen> createState() => _FuelScreenState();
}

class _FuelScreenState extends State<FuelScreen> {
  FuelKind? _kindFilter;

  Future<void> _confirmDelete(FuelLog log) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: const Text('Eliminar tanqueada'),
          content: Text(
            '¿Eliminar carga de ${log.fuelKind.labelEs} del '
            '${formatDatePe(log.date)}?',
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
      await widget.controller.deleteFuelLog(log);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final FuelAnalyticsSummary fuel = widget.state.fuelAnalytics;
    final String currency = widget.state.preferences.currency;
    final String unit = widget.state.preferences.distanceUnit;
    final List<FuelLog> filtered = widget.state.fuelLogs
        .where((FuelLog f) => _kindFilter == null || f.fuelKind == _kindFilter)
        .toList();

    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('fab_add_fuel'),
        onPressed: () =>
            showFuelLogFormSheet(context, controller: widget.controller),
        icon: const Icon(Icons.local_gas_station_outlined),
        label: const Text('Registrar tanqueada'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
        children: <Widget>[
          Text(
            'Combustible GLP / Gasolina',
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: <Widget>[
              _FuelKpiCard(
                label: 'Rend. GLP prom.',
                value: fuel.avgGlpKmPerGallon != null
                    ? '${fuel.avgGlpKmPerGallon!.toStringAsFixed(1)} km/gal'
                    : 'N/D',
                icon: Icons.eco_outlined,
                accent: scheme.primary,
              ),
              _FuelKpiCard(
                label: 'Último ciclo GLP',
                value: fuel.lastGlpKmPerGallon != null
                    ? '${fuel.lastGlpKmPerGallon!.toStringAsFixed(1)} km/gal'
                    : 'N/D',
                icon: Icons.timeline_outlined,
              ),
              _FuelKpiCard(
                label: 'Costo comb. / $unit',
                value: formatCostPerKm(
                  fuel.combinedCostPerKm,
                  currency: currency,
                  distanceUnit: unit,
                ),
                icon: Icons.speed_outlined,
              ),
              _FuelKpiCard(
                label: 'Gasto combustible',
                value: formatPen(fuel.totalFuelCost, currency: currency),
                icon: Icons.payments_outlined,
              ),
              _FuelKpiCard(
                label: 'Precio GLP prom.',
                value: fuel.avgGlpPricePerGallon != null
                    ? '${formatPen(fuel.avgGlpPricePerGallon!, currency: currency)}/gal'
                    : 'N/D',
                icon: Icons.local_gas_station_outlined,
              ),
            ],
          ),
          if (fuel.overfillWarnings.isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            Card(
              key: const Key('fuel_overfill_alert_card'),
              color: scheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Icon(
                          Icons.warning_amber_rounded,
                          color: scheme.onErrorContainer,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Alerta de sobrellenado GLP (${fuel.overfillWarnings.length})',
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: scheme.onErrorContainer,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      fuel.overfillWarnings.last.messageEs,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onErrorContainer,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (fuel.totalFuelCost > 0) ...<Widget>[
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Proporción GLP vs Gasolina',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: Row(
                        children: <Widget>[
                          if (fuel.glpShare > 0)
                            Expanded(
                              flex: (fuel.glpShare * 1000).round().clamp(1, 1000),
                              child: Container(
                                height: 10,
                                color: scheme.primary,
                              ),
                            ),
                          if (fuel.gasolineShare > 0)
                            Expanded(
                              flex: (fuel.gasolineShare * 1000).round().clamp(
                                1,
                                1000,
                              ),
                              child: Container(
                                height: 10,
                                color: scheme.tertiary,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 14,
                      runSpacing: 4,
                      children: <Widget>[
                        Text(
                          'GLP: ${formatPen(fuel.totalGlpCost, currency: currency)} '
                          '(${(fuel.glpShare * 100).round()}%)',
                          style: AppTypography.tabular(
                            theme.textTheme.bodySmall,
                          ),
                        ),
                        Text(
                          'Gasolina: ${formatPen(fuel.totalGasolineCost, currency: currency)} '
                          '(${(fuel.gasolineShare * 100).round()}%)',
                          style: AppTypography.tabular(
                            theme.textTheme.bodySmall,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              ChoiceChip(
                label: Text('Todos (${widget.state.fuelLogs.length})'),
                selected: _kindFilter == null,
                onSelected: (_) => setState(() => _kindFilter = null),
              ),
              ChoiceChip(
                label: const Text('GLP'),
                selected: _kindFilter == FuelKind.glp,
                onSelected: (_) => setState(() => _kindFilter = FuelKind.glp),
              ),
              ChoiceChip(
                label: const Text('Gasolina'),
                selected: _kindFilter == FuelKind.gasoline,
                onSelected: (_) =>
                    setState(() => _kindFilter = FuelKind.gasoline),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (filtered.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: <Widget>[
                    Icon(
                      Icons.local_gas_station_outlined,
                      size: 40,
                      color: scheme.onSurfaceVariant,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Aún no registras tanqueadas. Registra tu primera carga GLP o Gasolina para medir tu rendimiento km/gal.',
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            )
          else
            for (final FuelLog log in filtered)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _FuelLogCard(
                  log: log,
                  currency: currency,
                  unit: unit,
                  tankCapacityLiters:
                      widget.state.vehicle?.glpTankCapacityLiters ??
                      AppConstants.defaultGlpTankCapacityLiters,
                  onEdit: () => showFuelLogFormSheet(
                    context,
                    controller: widget.controller,
                    existingLog: log,
                  ),
                  onDelete: () => _confirmDelete(log),
                ),
              ),
        ],
      ),
    );
  }
}

class _FuelKpiCard extends StatelessWidget {
  const _FuelKpiCard({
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
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 148),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: 18, color: accent ?? theme.colorScheme.primary),
              const SizedBox(height: 6),
              Text(
                value,
                style: AppTypography.tabular(
                  theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: accent ?? theme.colorScheme.onSurface,
                  ),
                ),
              ),
              Text(
                label,
                style: theme.textTheme.labelSmall?.copyWith(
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

class _FuelLogCard extends StatelessWidget {
  const _FuelLogCard({
    required this.log,
    required this.currency,
    required this.unit,
    required this.tankCapacityLiters,
    required this.onEdit,
    required this.onDelete,
  });

  final FuelLog log;
  final String currency;
  final String unit;
  final double tankCapacityLiters;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final FuelOverfillWarning? overfill = checkGlpOverfillWarning(
      log,
      tankCapacityLiters: tankCapacityLiters,
    );
    final String volLabel = log.inputUnit == FuelVolumeUnit.liters
        ? '${log.volumeLiters.toStringAsFixed(1)} L (${log.volumeGallons.toStringAsFixed(2)} gal)'
        : '${log.volumeGallons.toStringAsFixed(2)} gal';

    return Card(
      key: Key('fuel_card_${log.id}'),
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
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: <Widget>[
                          Text(
                            log.fuelKind == FuelKind.gasoline &&
                                    log.octane.isNotEmpty
                                ? 'Gasolina ${log.octane}'
                                : log.fuelKind.labelEs,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (log.fullTank)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.primaryContainer,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                'Lleno',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: scheme.onPrimaryContainer,
                                ),
                              ),
                            ),
                          if (overfill != null)
                            Icon(
                              Icons.warning_amber_rounded,
                              size: 16,
                              color: scheme.error,
                            ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${formatDatePe(log.date)} • ${formatKm(log.odometerKm, unit: unit)}'
                        '${log.station.isNotEmpty ? ' • ${log.station}' : ''}',
                        style: AppTypography.tabular(
                          theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  formatPen(log.totalCost, currency: currency),
                  style: AppTypography.tabular(
                    theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: scheme.primary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '$volLabel • ${formatPen(log.pricePerGallon, currency: currency)}/gal',
              style: AppTypography.tabular(theme.textTheme.bodySmall),
            ),
            if (log.notes.isNotEmpty) ...<Widget>[
              const SizedBox(height: 4),
              Text(
                log.notes,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: <Widget>[
                OutlinedButton.icon(
                  onPressed: onEdit,
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('Editar'),
                ),
                TextButton.icon(
                  onPressed: onDelete,
                  icon: Icon(
                    Icons.delete_outline,
                    size: 18,
                    color: scheme.error,
                  ),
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
