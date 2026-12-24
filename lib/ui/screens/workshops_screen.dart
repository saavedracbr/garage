import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../domain/domain.dart';
import '../../state/app_controller.dart';

/// Dedicated Lima Workshops & Spare Parts Stores directory with specialty
/// filters, favorite toggle, CRUD, and 1-tap call (`tel:`) & WhatsApp links.
class WorkshopsScreen extends StatefulWidget {
  const WorkshopsScreen({super.key, required this.controller});

  final AppController controller;

  @override
  State<WorkshopsScreen> createState() => _WorkshopsScreenState();
}

class _WorkshopsScreenState extends State<WorkshopsScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  String? _specialtyFilter;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _launch(Uri uri) async {
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo abrir la aplicación.')),
        );
      }
    }
  }

  Future<void> _openEditor({Workshop? existing}) async {
    final TextEditingController nameCtrl = TextEditingController(
      text: existing?.name ?? '',
    );
    final TextEditingController districtCtrl = TextEditingController(
      text: existing?.district ?? '',
    );
    final TextEditingController addressCtrl = TextEditingController(
      text: existing?.address ?? '',
    );
    final TextEditingController phoneCtrl = TextEditingController(
      text: existing?.phone ?? '',
    );
    final TextEditingController waCtrl = TextEditingController(
      text: existing?.whatsapp ?? '',
    );
    final TextEditingController notesCtrl = TextEditingController(
      text: existing?.notes ?? '',
    );
    final Set<String> selectedSpecs = <String>{...?existing?.specialties};
    bool isFavorite = existing?.isFavorite ?? false;
    String? err;

    final Workshop? saved = await showDialog<Workshop>(
      context: context,
      builder: (BuildContext dialogContext) {
        return StatefulBuilder(
          builder: (BuildContext ctx, void Function(void Function()) setSt) {
            return AlertDialog(
              title: Text(existing == null ? 'Nuevo taller' : 'Editar taller'),
              content: SizedBox(
                width: 420,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      TextField(
                        key: const Key('workshop_input_name'),
                        controller: nameCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Nombre del taller o tienda *',
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: districtCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Distrito (Lima)',
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: addressCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Dirección (opcional)',
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: TextField(
                              controller: phoneCtrl,
                              keyboardType: TextInputType.phone,
                              decoration: const InputDecoration(
                                labelText: 'Teléfono',
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: waCtrl,
                              keyboardType: TextInputType.phone,
                              decoration: const InputDecoration(
                                labelText: 'WhatsApp',
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      const Text('Especialidades'),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: Workshop.defaultSpecialties
                            .map(
                              (String s) => FilterChip(
                                label: Text(s),
                                selected: selectedSpecs.contains(s),
                                onSelected: (bool v) {
                                  setSt(() {
                                    if (v) {
                                      selectedSpecs.add(s);
                                    } else {
                                      selectedSpecs.remove(s);
                                    }
                                  });
                                },
                              ),
                            )
                            .toList(),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: notesCtrl,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          labelText: 'Notas (horario, contacto, etc.)',
                        ),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Marcar como favorito'),
                        value: isFavorite,
                        onChanged: (bool v) => setSt(() => isFavorite = v),
                      ),
                      if (err != null) ...<Widget>[
                        const SizedBox(height: 6),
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
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('Cancelar'),
                ),
                FilledButton(
                  key: const Key('workshop_btn_save'),
                  onPressed: () {
                    final String name = nameCtrl.text.trim();
                    if (name.isEmpty) {
                      setSt(() => err = 'Ingresa el nombre del taller.');
                      return;
                    }
                    final DateTime utcNow = widget.controller.now.toUtc();
                    Navigator.of(dialogContext).pop(
                      Workshop(
                        id: existing?.id ?? '',
                        name: name,
                        district: districtCtrl.text.trim(),
                        address: addressCtrl.text.trim(),
                        phone: phoneCtrl.text.trim(),
                        whatsapp: waCtrl.text.trim(),
                        specialties: List<String>.unmodifiable(selectedSpecs),
                        isFavorite: isFavorite,
                        notes: notesCtrl.text.trim(),
                        createdAt: existing?.createdAt ?? utcNow,
                        updatedAt: utcNow,
                      ),
                    );
                  },
                  child: const Text('Guardar'),
                ),
              ],
            );
          },
        );
      },
    );

    nameCtrl.dispose();
    districtCtrl.dispose();
    addressCtrl.dispose();
    phoneCtrl.dispose();
    waCtrl.dispose();
    notesCtrl.dispose();

    if (saved != null) {
      await widget.controller.saveWorkshop(saved, isNew: existing == null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;

    return AnimatedBuilder(
      animation: widget.controller,
      builder: (BuildContext context, _) {
        final String q = _query.trim().toLowerCase();
        final List<Workshop> filtered = widget.controller.state.workshops.where(
          (Workshop w) {
            if (_specialtyFilter != null &&
                !w.specialties.contains(_specialtyFilter)) {
              return false;
            }
            if (q.isEmpty) return true;
            return w.name.toLowerCase().contains(q) ||
                w.district.toLowerCase().contains(q) ||
                w.notes.toLowerCase().contains(q);
          },
        ).toList();

        return Scaffold(
          appBar: AppBar(title: const Text('Talleres en Lima')),
          floatingActionButton: FloatingActionButton.extended(
            key: const Key('fab_add_workshop'),
            onPressed: () => _openEditor(),
            icon: const Icon(Icons.add),
            label: const Text('Nuevo taller'),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
            children: <Widget>[
              TextField(
                controller: _searchController,
                onChanged: (String v) => setState(() => _query = v),
                decoration: InputDecoration(
                  labelText: 'Buscar taller o distrito',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _query.isNotEmpty
                      ? IconButton(
                          tooltip: 'Limpiar',
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _query = '');
                          },
                          icon: const Icon(Icons.close),
                        )
                      : null,
                ),
              ),
              const SizedBox(height: 10),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: const Text('Todos'),
                        selected: _specialtyFilter == null,
                        onSelected: (_) =>
                            setState(() => _specialtyFilter = null),
                      ),
                    ),
                    for (final String spec in Workshop.defaultSpecialties)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(spec),
                          selected: _specialtyFilter == spec,
                          onSelected: (_) =>
                              setState(() => _specialtyFilter = spec),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (filtered.isEmpty)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(20),
                    child: Text(
                      'No tienes talleres registrados con ese filtro.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              else
                for (final Workshop shop in filtered)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Card(
                      key: Key('workshop_card_${shop.id}'),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                Expanded(
                                  child: Text(
                                    shop.name,
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: shop.isFavorite
                                      ? 'Quitar favorito'
                                      : 'Marcar favorito',
                                  onPressed: () =>
                                      widget.controller.saveWorkshop(
                                        shop.copyWith(
                                          isFavorite: !shop.isFavorite,
                                        ),
                                      ),
                                  icon: Icon(
                                    shop.isFavorite
                                        ? Icons.star
                                        : Icons.star_outline,
                                    color: shop.isFavorite
                                        ? Colors.amber
                                        : scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                            if (shop.district.isNotEmpty ||
                                shop.address.isNotEmpty)
                              Text(
                                <String>[
                                  if (shop.district.isNotEmpty) shop.district,
                                  if (shop.address.isNotEmpty) shop.address,
                                ].join(' • '),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            if (shop.specialties.isNotEmpty) ...<Widget>[
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: shop.specialties
                                    .map(
                                      (String s) => Chip(
                                        visualDensity: VisualDensity.compact,
                                        label: Text(s),
                                      ),
                                    )
                                    .toList(),
                              ),
                            ],
                            if (shop.notes.isNotEmpty) ...<Widget>[
                              const SizedBox(height: 6),
                              Text(
                                shop.notes,
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: <Widget>[
                                if (shop.phone.isNotEmpty)
                                  FilledButton.tonalIcon(
                                    onPressed: () => _launch(
                                      Uri(scheme: 'tel', path: shop.phone),
                                    ),
                                    icon: const Icon(
                                      Icons.call_outlined,
                                      size: 18,
                                    ),
                                    label: const Text('Llamar'),
                                  ),
                                if (shop.normalizedWhatsappDigits.isNotEmpty)
                                  OutlinedButton.icon(
                                    onPressed: () => _launch(
                                      Uri.https(
                                        'wa.me',
                                        '/${shop.normalizedWhatsappDigits}',
                                      ),
                                    ),
                                    icon: const Icon(
                                      Icons.chat_outlined,
                                      size: 18,
                                    ),
                                    label: const Text('WhatsApp'),
                                  ),
                                IconButton(
                                  tooltip: 'Editar',
                                  onPressed: () => _openEditor(existing: shop),
                                  icon: const Icon(Icons.edit_outlined),
                                ),
                                IconButton(
                                  tooltip: 'Eliminar',
                                  onPressed: () => widget.controller
                                      .deleteWorkshop(shop.id),
                                  icon: Icon(
                                    Icons.delete_outline,
                                    color: scheme.error,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
            ],
          ),
        );
      },
    );
  }
}
