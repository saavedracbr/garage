import 'dart:typed_data';

import 'package:garage/domain/models/attachment_ref.dart';
import 'package:garage/domain/repositories/attachment_repository.dart';
import 'package:garage/services/attachment_processor.dart';

/// Deterministic in-memory [AttachmentRepository] used in Preview Mode & tests.
class InMemoryAttachmentRepository implements AttachmentRepository {
  InMemoryAttachmentRepository({DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  final Map<String, Uint8List> _store = <String, Uint8List>{};

  int get objectCount => _store.length;

  @override
  Future<AttachmentRef> uploadAttachment({
    required String uid,
    required String vehicleId,
    required String attachmentId,
    required AttachmentUploadPayload payload,
    void Function(double progress)? onProgress,
  }) async {
    final String safeName = AttachmentProcessor.sanitizeFilename(payload.filename);
    final String objectName = AttachmentProcessor.buildStorageObjectName(
      attachmentId,
      payload.filename,
    );
    final String storagePath =
        'users/$uid/vehicles/$vehicleId/attachments/$objectName';
    onProgress?.call(0.5);
    _store[storagePath] = Uint8List.fromList(payload.bytes);
    onProgress?.call(1.0);
    return AttachmentRef(
      id: attachmentId,
      name: safeName,
      storagePath: storagePath,
      mimeType: payload.mimeType,
      sizeBytes: payload.bytes.length,
      label: payload.label.trim(),
      uploadedAt: DateTime.fromMillisecondsSinceEpoch(
        _clock().toUtc().millisecondsSinceEpoch,
        isUtc: true,
      ),
    );
  }

  @override
  Future<Uint8List> downloadBytes(AttachmentRef ref) async {
    final Uint8List? bytes = _store[ref.storagePath];
    if (bytes == null) {
      throw StateError('Adjunto no encontrado en memoria: ${ref.name}');
    }
    return Uint8List.fromList(bytes);
  }

  @override
  Future<String?> getDownloadUrl(AttachmentRef ref) async => null;

  @override
  Future<void> deleteAttachment(AttachmentRef ref) async {
    _store.remove(ref.storagePath);
  }
}
