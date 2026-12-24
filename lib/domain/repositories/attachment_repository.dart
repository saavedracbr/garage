import 'dart:typed_data';

import 'package:garage/domain/models/attachment_ref.dart';

/// Raw binary upload payload sent to [AttachmentRepository].
class AttachmentUploadPayload {
  final Uint8List bytes;
  final String filename;
  final String mimeType;
  final String label;

  const AttachmentUploadPayload({
    required this.bytes,
    required this.filename,
    required this.mimeType,
    this.label = '',
  });
}

/// Abstract binary attachment storage contract implemented by
/// `FirebaseStorageAttachmentRepository` (Cloud Storage) and
/// `InMemoryAttachmentRepository` (Preview Mode & tests).
abstract interface class AttachmentRepository {
  /// Uploads [payload] under `users/{uid}/vehicles/{vehicleId}/attachments/{id}_{safeName}`
  /// and returns its persisted [AttachmentRef].
  Future<AttachmentRef> uploadAttachment({
    required String uid,
    required String vehicleId,
    required String attachmentId,
    required AttachmentUploadPayload payload,
    void Function(double progress)? onProgress,
  });

  /// Downloads raw bytes for [ref] (used by zoom viewer, share, and PDF embedding).
  Future<Uint8List> downloadBytes(AttachmentRef ref);

  /// Returns a temporary authenticated download URL if supported.
  Future<String?> getDownloadUrl(AttachmentRef ref);

  /// Best-effort deletion of the stored object for [ref].
  Future<void> deleteAttachment(AttachmentRef ref);
}
