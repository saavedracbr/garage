import 'dart:async';
import 'dart:typed_data';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:garage/config/app_constants.dart';
import 'package:garage/domain/models/attachment_ref.dart';
import 'package:garage/domain/repositories/attachment_repository.dart';
import 'package:garage/firebase_options.dart';
import 'package:garage/services/attachment_processor.dart';

/// Firebase Cloud Storage implementation of [AttachmentRepository] scoped
/// strictly under `users/{uid}/vehicles/{vehicleId}/attachments/`.
class FirebaseStorageAttachmentRepository implements AttachmentRepository {
  FirebaseStorageAttachmentRepository({
    required this._storage,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  /// Creates an instance bound to the project's configured default bucket.
  factory FirebaseStorageAttachmentRepository.fromFirebase({
    FirebaseApp? app,
    DateTime Function()? clock,
  }) {
    final FirebaseApp resolvedApp = app ?? Firebase.app();
    final String? bucket = DefaultFirebaseOptions.currentPlatform.storageBucket;
    final FirebaseStorage storage = (bucket != null && bucket.isNotEmpty)
        ? FirebaseStorage.instanceFor(app: resolvedApp, bucket: bucket)
        : FirebaseStorage.instanceFor(app: resolvedApp);
    return FirebaseStorageAttachmentRepository(
      storage: storage,
      clock: clock,
    );
  }

  final FirebaseStorage _storage;
  final DateTime Function() _clock;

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
    final Reference ref = _storage.ref(storagePath);

    final UploadTask task = ref.putData(
      payload.bytes,
      SettableMetadata(contentType: payload.mimeType),
    );
    StreamSubscription<TaskSnapshot>? sub;
    if (onProgress != null) {
      sub = task.snapshotEvents.listen((TaskSnapshot snap) {
        if (snap.totalBytes > 0) {
          onProgress(
            (snap.bytesTransferred / snap.totalBytes).clamp(0.0, 1.0),
          );
        }
      });
    }
    try {
      await task;
    } finally {
      await sub?.cancel();
    }

    final DateTime uploadedAt = DateTime.fromMillisecondsSinceEpoch(
      _clock().toUtc().millisecondsSinceEpoch,
      isUtc: true,
    );
    return AttachmentRef(
      id: attachmentId,
      name: safeName,
      storagePath: storagePath,
      mimeType: payload.mimeType,
      sizeBytes: payload.bytes.length,
      label: payload.label.trim(),
      uploadedAt: uploadedAt,
    );
  }

  @override
  Future<Uint8List> downloadBytes(AttachmentRef ref) async {
    final Uint8List? data = await _storage
        .ref(ref.storagePath)
        .getData(AppConstants.maxAttachmentBytes);
    if (data == null) {
      throw StateError('No se encontraron datos para ${ref.name}.');
    }
    return data;
  }

  @override
  Future<String?> getDownloadUrl(AttachmentRef ref) {
    return _storage.ref(ref.storagePath).getDownloadURL();
  }

  @override
  Future<void> deleteAttachment(AttachmentRef ref) async {
    try {
      await _storage.ref(ref.storagePath).delete();
    } on FirebaseException catch (e) {
      if (e.code == 'object-not-found') {
        return;
      }
      rethrow;
    }
  }
}
