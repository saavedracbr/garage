import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/app_constants.dart';
import '../../domain/domain.dart';
import '../../state/app_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/attachment_gallery.dart';

/// Quick offline Vehicle Vault containing copyable technical specs, editable
/// private GLP equipment & insurance details, roadside phone (`tel:`), CITV
/// window reference, and legal attachments (up to 10 files).
class VehicleVaultScreen extends StatefulWidget {
  const VehicleVaultScreen({super.key, required this.controller});

  final AppController controller;

  @override
  State<VehicleVaultScreen> createState() => _VehicleVaultScreenState();
}

class _VehicleVaultScreenState extends State<VehicleVaultScreen> {
  late final TextEditingController _glpBrandCtrl;
  late final TextEditingController _tankBrandCtrl;
  late final TextEditingController _tankSerialCtrl;
  late final TextEditingController _tankCapCtrl;
  late final TextEditingController _soatProvCtrl;
  late final TextEditingController _soatPolicyCtrl;
  late final TextEditingController _insProvCtrl;
  late final TextEditingController _insPolicyCtrl;
  late final TextEditingController _roadsideCtrl;
  DateTime? _tankMfgDate;
  late List<AttachmentRef> _vaultAttachments;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final Vehicle? v = widget.controller.state.vehicle;
    _glpBrandCtrl = TextEditingController(text: v?.glpSystemBrand ?? '');
    _tankBrandCtrl = TextEditingController(text: v?.glpTankBrand ?? '');
    _tankSerialCtrl = TextEditingController(text: v?.glpTankSerial ?? '');
    _tankCapCtrl = TextEditingController(
      text: (v?.glpTankCapacityLiters ??
              AppConstants.defaultGlpTankCapacityLiters)
          .toStringAsFixed(1),
    );
    _tankMfgDate = v?.glpTankManufactureDate;
    _soatProvCtrl = TextEditingController(text: v?.soatProvider ?? '');
    _soatPolicyCtrl = TextEditingController(text: v?.soatPolicyNumber ?? '');
    _insProvCtrl = TextEditingController(text: v?.insuranceProvider ?? '');
    _insPolicyCtrl = TextEditingController(
      text: v?.insurancePolicyNumber ?? '',
    );
    _roadsideCtrl = TextEditingController(text: v?.roadsidePhone ?? '');
    _vaultAttachments = List<AttachmentRef>.of(
      v?.vaultAttachments ?? const <AttachmentRef>[],
    );
  }

  @override
  void dispose() {
    _glpBrandCtrl.dispose();
    _tankBrandCtrl.dispose();
    _tankSerialCtrl.dispose();
    _tankCapCtrl.dispose();
    _soatProvCtrl.dispose();
    _soatPolicyCtrl.dispose();
    _insProvCtrl.dispose();
    _insPolicyCtrl.dispose();
    _roadsideCtrl.dispose();
    super.dispose();
  }

  void _copy(String label, String value) {
    Clipboard.setData(ClipboardData(text: value));
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('$label copiado al portapapeles')));
  }

  Future<void> _dialRoadside() async {
    final String phone = _roadsideCtrl.text.trim();
    if (phone.isEmpty) return;
    final Uri uri = Uri(scheme: 'tel', path: phone);
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo abrir el marcador.')),
        );
      }
    }
  }

  Future<void> _save({List<AttachmentRef>? overrideAttachments}) async {
    final Vehicle? existing = widget.controller.state.vehicle;
    if (existing == null) return;
    final double parsedCap =
        double.tryParse(_tankCapCtrl.text.trim().replaceAll(',', '.')) ??
        AppConstants.defaultGlpTankCapacityLiters;
    final double clampedCap = parsedCap
        .clamp(
          AppConstants.minGlpTankCapacityLiters,
          AppConstants.maxGlpTankCapacityLiters,
        )
        .toDouble();

    final List<AttachmentRef> nextAtts =
        overrideAttachments ?? _vaultAttachments;
    final Vehicle updated = existing.copyWith(
      glpSystemBrand: _glpBrandCtrl.text.trim(),
      glpTankBrand: _tankBrandCtrl.text.trim(),
      glpTankSerial: _tankSerialCtrl.text.trim().toUpperCase(),
      glpTankCapacityLiters: clampedCap,
      glpTankManufactureDate: _tankMfgDate,
      clearGlpTankManufactureDate: _tankMfgDate == null,
      soatProvider: _soatProvCtrl.text.trim(),
      soatPolicyNumber: _soatPolicyCtrl.text.trim(),
      insuranceProvider: _insProvCtrl.text.trim(),
      insurancePolicyNumber: _insPolicyCtrl.text.trim(),
      roadsidePhone: _roadsideCtrl.text.trim(),
      vaultAttachments: List<AttachmentRef>.unmodifiable(nextAtts),
    );
    setState(() => _isSaving = true);
    final bool ok = await widget.controller.saveVehicleProfile(updated);
    if (mounted) {
      setState(() {
        _isSaving = false;
        if (ok && overrideAttachments != null) {
          _vaultAttachments = List<AttachmentRef>.of(overrideAttachments);
        }
      });
    }
  }

  Future<void> _pickMfgDate() async {
    final DateTime initial = _tankMfgDate ?? DateTime(2020, 1, 1);
    final DateTime? chosen = await showDatePicker(
      context: context,
      initialDate: initial.isAfter(widget.controller.now)
          ? widget.controller.now
          : initial,
      firstDate: DateTime(2000),
      lastDate: widget.controller.now,
      locale: const Locale('es', 'PE'),
    );
    if (chosen != null && mounted) {
      setState(() => _tankMfgDate = normalizeCalendarDate(chosen, utc: true));
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final Vehicle? v = widget.controller.state.vehicle;
    final CitvScheduleInfo? citv = widget.controller.state.citvSchedule;

    return Scaffold(
      appBar: AppBar(title: const Text('Bóveda rápida offline')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          if (citv != null)
            Card(
              color: citv.isCurrentMonthInWindow
                  ? scheme.errorContainer
                  : scheme.surfaceContainerHighest.withValues(alpha: 0.55),
              child: ListTile(
                leading: const Icon(Icons.verified_outlined),
                title: Text('Ventana CITV MTC: ${citv.monthRangeLabel}'),
                subtitle: Text(citv.glpAdvisory),
              ),
            ),
          const SizedBox(height: 12),
          Text(
            'Ficha rápida de fluidos y códigos',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: <Widget>[
                for (int i = 0;
                    i < KiaRio2012PartsCatalog.quickSpecs.length;
                    i++) ...<Widget>[
                  if (i > 0) const Divider(height: 1),
                  ListTile(
                    title: Text(KiaRio2012PartsCatalog.quickSpecs[i].label),
                    subtitle: Text(
                      '${KiaRio2012PartsCatalog.quickSpecs[i].value}'
                      '${KiaRio2012PartsCatalog.quickSpecs[i].note.isNotEmpty ? '\n${KiaRio2012PartsCatalog.quickSpecs[i].note}' : ''}',
                    ),
                    trailing: IconButton(
                      tooltip: 'Copiar especificación',
                      icon: const Icon(Icons.copy, size: 18),
                      onPressed: () => _copy(
                        KiaRio2012PartsCatalog.quickSpecs[i].label,
                        KiaRio2012PartsCatalog.quickSpecs[i].value,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (v != null &&
              (v.plate.isNotEmpty ||
                  v.vin.isNotEmpty ||
                  v.engineSerial.isNotEmpty)) ...<Widget>[
            const SizedBox(height: 14),
            Text(
              'Identificadores privados',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Card(
              child: Column(
                children: <Widget>[
                  if (v.plate.isNotEmpty)
                    ListTile(
                      title: const Text('Placa'),
                      subtitle: Text(
                        v.plate,
                        style: AppTypography.tabular(
                          theme.textTheme.bodyMedium,
                        ),
                      ),
                      trailing: IconButton(
                        icon: const Icon(Icons.copy, size: 18),
                        onPressed: () => _copy('Placa', v.plate),
                      ),
                    ),
                  if (v.vin.isNotEmpty)
                    ListTile(
                      title: const Text('VIN / Chasis'),
                      subtitle: Text(v.vin),
                      trailing: IconButton(
                        icon: const Icon(Icons.copy, size: 18),
                        onPressed: () => _copy('VIN', v.vin),
                      ),
                    ),
                  if (v.engineSerial.isNotEmpty)
                    ListTile(
                      title: const Text('N° de motor'),
                      subtitle: Text(v.engineSerial),
                      trailing: IconButton(
                        icon: const Icon(Icons.copy, size: 18),
                        onPressed: () => _copy('N° de motor', v.engineSerial),
                      ),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          Text(
            'Equipo GLP y seguros (privado)',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  TextField(
                    controller: _glpBrandCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Sistema / reductor GLP',
                      hintText: 'Ej. STAG 4 / AC R02',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: TextField(
                          controller: _tankBrandCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Marca cilindro GLP',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _tankCapCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Capacidad (L)',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _tankSerialCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Serie cilindro GLP',
                    ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _pickMfgDate,
                    icon: const Icon(Icons.calendar_today_outlined),
                    label: Text(
                      _tankMfgDate == null
                          ? 'Fecha fabricación cilindro (opcional)'
                          : 'Fabricación cilindro: ${formatDatePe(_tankMfgDate!)}',
                    ),
                  ),
                  const Divider(height: 24),
                  TextField(
                    controller: _soatProvCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Aseguradora SOAT',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _soatPolicyCtrl,
                    decoration: const InputDecoration(
                      labelText: 'N° póliza SOAT',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _insProvCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Seguro vehicular (opcional)',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _insPolicyCtrl,
                    decoration: const InputDecoration(
                      labelText: 'N° póliza seguro',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: TextField(
                          controller: _roadsideCtrl,
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(
                            labelText: 'Teléfono auxilio / grúa',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filledTonal(
                        tooltip: 'Llamar auxilio',
                        onPressed: _dialRoadside,
                        icon: const Icon(Icons.call_outlined),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    key: const Key('vault_btn_save'),
                    onPressed: _isSaving ? null : () => _save(),
                    icon: _isSaving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.save_outlined),
                    label: const Text('Guardar datos de bóveda'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: AttachmentGallery(
                controller: widget.controller,
                attachments: _vaultAttachments,
                maxCount: AppConstants.maxVaultAttachments,
                title: 'Documentos legales y certificados',
                onChanged: (List<AttachmentRef> next) async {
                  setState(() => _vaultAttachments = next);
                  await _save(overrideAttachments: next);
                },
              ),
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
