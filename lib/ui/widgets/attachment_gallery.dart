import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/domain.dart';
import '../../state/app_controller.dart';

/// Opens a full-screen zoomable attachment viewer modal for an [AttachmentRef].
Future<void> showAttachmentViewerDialog(
  BuildContext context, {
  required AppController controller,
  required AttachmentRef attachment,
}) {
  return showDialog<void>(
    context: context,
    builder: (BuildContext dialogContext) => _AttachmentViewerDialog(
      controller: controller,
      attachment: attachment,
    ),
  );
}

/// Reusable gallery widget supporting photo capture/selection, PDF picking,
/// client-side JPEG compression toggle, upload progress, zoom viewer,
/// download/share, and deletion.
class AttachmentGallery extends StatefulWidget {
  const AttachmentGallery({
    super.key,
    required this.controller,
    required this.attachments,
    required this.maxCount,
    this.title = 'Boletas y adjuntos',
    this.readOnly = false,
    this.onChanged,
  });

  final AppController controller;
  final List<AttachmentRef> attachments;
  final int maxCount;
  final String title;
  final bool readOnly;
  final ValueChanged<List<AttachmentRef>>? onChanged;

  @override
  State<AttachmentGallery> createState() => _AttachmentGalleryState();
}

class _AttachmentGalleryState extends State<AttachmentGallery> {
  final ImagePicker _imagePicker = ImagePicker();
  bool _compressImage = true;
  bool _isUploading = false;
  double _uploadProgress = 0.0;
  String? _localError;

  bool get _canAddMore =>
      !widget.readOnly && widget.attachments.length < widget.maxCount;

  Future<void> _uploadBytes({
    required Uint8List bytes,
    required String filename,
    String? mimeType,
  }) async {
    if (!_canAddMore || _isUploading) return;
    setState(() {
      _isUploading = true;
      _uploadProgress = 0.05;
      _localError = null;
    });
    final AttachmentRef? uploaded = await widget.controller.uploadAttachment(
      rawBytes: bytes,
      filename: filename,
      mimeType: mimeType,
      compressImage: _compressImage,
      onProgress: (double progress) {
        if (mounted) {
          setState(() => _uploadProgress = progress.clamp(0.05, 1.0));
        }
      },
    );
    if (!mounted) return;
    setState(() {
      _isUploading = false;
      _uploadProgress = 0.0;
    });
    if (uploaded != null) {
      final List<AttachmentRef> next = List<AttachmentRef>.unmodifiable(
        <AttachmentRef>[...widget.attachments, uploaded],
      );
      widget.onChanged?.call(next);
    } else {
      setState(() {
        _localError =
            widget.controller.state.errorMessage ??
            'No se pudo subir el archivo. Verifica tu conexión e inténtalo de nuevo.';
      });
    }
  }

  Future<void> _pickImage(ImageSource source) async {
    try {
      final XFile? file = await _imagePicker.pickImage(
        source: source,
        maxWidth: _compressImage ? 1920 : null,
        maxHeight: _compressImage ? 1920 : null,
        imageQuality: _compressImage ? 85 : null,
      );
      if (file == null || !mounted) return;
      final Uint8List bytes = await file.readAsBytes();
      await _uploadBytes(
        bytes: bytes,
        filename: file.name.isEmpty ? 'boleta.jpg' : file.name,
        mimeType: file.mimeType,
      );
    } catch (_) {
      if (mounted) {
        setState(() {
          _localError = 'No se pudo acceder a la cámara o galería.';
        });
      }
    }
  }

  Future<void> _pickPdf() async {
    try {
      final List<PlatformFile> files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const <String>['pdf', 'jpg', 'jpeg', 'png', 'webp'],
      );
      if (files.isEmpty || !mounted) return;
      final PlatformFile file = files.first;
      final Uint8List bytes = await file.readAsBytes();
      await _uploadBytes(bytes: bytes, filename: file.name);
    } catch (_) {
      if (mounted) {
        setState(() {
          _localError = 'No se pudo seleccionar el archivo PDF.';
        });
      }
    }
  }

  Future<void> _confirmRemove(AttachmentRef attachment) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: const Text('Quitar adjunto'),
          content: Text('¿Deseas quitar "${attachment.name}"?'),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Quitar'),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;
    final List<AttachmentRef> next = List<AttachmentRef>.unmodifiable(
      widget.attachments.where(
        (AttachmentRef a) => a.storagePath != attachment.storagePath,
      ),
    );
    widget.onChanged?.call(next);
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Wrap(
          spacing: 8,
          runSpacing: 6,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            Text(
              '${widget.title} (${widget.attachments.length}/${widget.maxCount})',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            if (!widget.readOnly)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Switch(
                    key: const Key('attachment_switch_compress'),
                    value: _compressImage,
                    onChanged: _isUploading
                        ? null
                        : (bool v) => setState(() => _compressImage = v),
                  ),
                  Text('Comprimir foto', style: theme.textTheme.labelSmall),
                ],
              ),
          ],
        ),
        if (!widget.readOnly) ...<Widget>[
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              OutlinedButton.icon(
                key: const Key('attachment_btn_camera'),
                onPressed: (!_canAddMore || _isUploading)
                    ? null
                    : () => _pickImage(ImageSource.camera),
                icon: const Icon(Icons.photo_camera_outlined, size: 18),
                label: const Text('Cámara'),
              ),
              OutlinedButton.icon(
                key: const Key('attachment_btn_gallery'),
                onPressed: (!_canAddMore || _isUploading)
                    ? null
                    : () => _pickImage(ImageSource.gallery),
                icon: const Icon(Icons.photo_library_outlined, size: 18),
                label: const Text('Galería'),
              ),
              OutlinedButton.icon(
                key: const Key('attachment_btn_pdf'),
                onPressed: (!_canAddMore || _isUploading) ? null : _pickPdf,
                icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                label: const Text('PDF'),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Hasta ${widget.maxCount} archivos (máx. 10 MB c/u). Requiere conexión para subir.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
        if (_isUploading) ...<Widget>[
          const SizedBox(height: 8),
          LinearProgressIndicator(value: _uploadProgress),
          const SizedBox(height: 4),
          Text(
            'Subiendo archivo... ${(_uploadProgress * 100).round()}%',
            style: theme.textTheme.labelSmall,
          ),
        ],
        if (_localError != null) ...<Widget>[
          const SizedBox(height: 8),
          Text(
            _localError!,
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.error,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
        if (widget.attachments.isNotEmpty) ...<Widget>[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: widget.attachments.map((AttachmentRef att) {
              return _AttachmentTile(
                controller: widget.controller,
                attachment: att,
                readOnly: widget.readOnly,
                onTap: () => showAttachmentViewerDialog(
                  context,
                  controller: widget.controller,
                  attachment: att,
                ),
                onDelete: () => _confirmRemove(att),
              );
            }).toList(),
          ),
        ],
      ],
    );
  }
}

class _AttachmentTile extends StatelessWidget {
  const _AttachmentTile({
    required this.controller,
    required this.attachment,
    required this.readOnly,
    required this.onTap,
    required this.onDelete,
  });

  final AppController controller;
  final AttachmentRef attachment;
  final bool readOnly;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 240),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              attachment.isPdf
                  ? Icons.picture_as_pdf_outlined
                  : Icons.image_outlined,
              size: 20,
              color: attachment.isPdf ? scheme.error : scheme.primary,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    attachment.label.isNotEmpty
                        ? attachment.label
                        : attachment.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    attachment.formattedSize,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (!readOnly) ...<Widget>[
              const SizedBox(width: 4),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Quitar adjunto',
                onPressed: onDelete,
                icon: const Icon(Icons.close, size: 16),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _AttachmentViewerDialog extends StatefulWidget {
  const _AttachmentViewerDialog({
    required this.controller,
    required this.attachment,
  });

  final AppController controller;
  final AttachmentRef attachment;

  @override
  State<_AttachmentViewerDialog> createState() =>
      _AttachmentViewerDialogState();
}

class _AttachmentViewerDialogState extends State<_AttachmentViewerDialog> {
  Uint8List? _bytes;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!widget.attachment.isImage) {
      setState(() => _loading = false);
      return;
    }
    try {
      final Uint8List data = await widget.controller.downloadAttachmentBytes(
        widget.attachment,
      );
      if (mounted) {
        setState(() {
          _bytes = data;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'No se pudo cargar la imagen. Verifica tu conexión.';
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Dialog.fullscreen(
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            widget.attachment.label.isNotEmpty
                ? widget.attachment.label
                : widget.attachment.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          actions: <Widget>[
            IconButton(
              tooltip: 'Descargar / compartir',
              onPressed: () => widget.controller.shareOrDownloadAttachment(
                widget.attachment,
              ),
              icon: const Icon(Icons.download_outlined),
            ),
          ],
        ),
        body: Center(
          child: _loading
              ? const CircularProgressIndicator()
              : _error != null
              ? Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(_error!, textAlign: TextAlign.center),
                )
              : widget.attachment.isPdf
              ? Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(
                        Icons.picture_as_pdf_outlined,
                        size: 64,
                        color: theme.colorScheme.error,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        widget.attachment.name,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 6),
                      Text(widget.attachment.formattedSize),
                      const SizedBox(height: 18),
                      FilledButton.icon(
                        onPressed: () => widget.controller
                            .shareOrDownloadAttachment(widget.attachment),
                        icon: const Icon(Icons.download_outlined),
                        label: const Text('Descargar o abrir PDF'),
                      ),
                    ],
                  ),
                )
              : _bytes != null
              ? InteractiveViewer(
                  minScale: 0.75,
                  maxScale: 4.0,
                  child: Image.memory(_bytes!, fit: BoxFit.contain),
                )
              : const Text('Sin vista previa disponible.'),
        ),
      ),
    );
  }
}
