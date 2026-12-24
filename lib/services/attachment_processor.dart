import 'dart:typed_data';

import 'package:garage/config/app_constants.dart';
import 'package:image/image.dart' as img;

/// Pure-Dart image compression, MIME detection, and PDF compatibility processor.
abstract final class AttachmentProcessor {
  static const int defaultMaxDimension = 1600;
  static const int defaultJpegQuality = 80;

  /// Resolves a validated MIME type from filename extension (or fallback).
  static String inferMimeType(String filename, {String? fallback}) {
    final String lower = filename.trim().toLowerCase();
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) {
      return 'image/jpeg';
    }
    if (lower.endsWith('.png')) {
      return 'image/png';
    }
    if (lower.endsWith('.webp')) {
      return 'image/webp';
    }
    if (lower.endsWith('.pdf')) {
      return 'application/pdf';
    }
    if (fallback != null &&
        AppConstants.allowedAttachmentMimeTypes.contains(fallback)) {
      return fallback;
    }
    return 'image/jpeg';
  }

  /// Sanitizes a filename into a single safe Storage segment (`<= 120` chars).
  static String sanitizeFilename(String raw) {
    final String base = raw.trim().replaceAll('\\', '/').split('/').last;
    final String cleaned = base
        .replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_')
        .replaceAll(RegExp(r'\.{2,}'), '.')
        .replaceFirst(RegExp(r'^[._]+'), '');
    if (cleaned.isEmpty || cleaned == '.' || cleaned == '..') {
      return 'adjunto.jpg';
    }
    return cleaned.length <= 80 ? cleaned : cleaned.substring(cleaned.length - 80);
  }

  /// Builds a Storage object name (`${attachmentId}_$safeName`) strictly
  /// bounded to `<= 120` chars (preserving file extension) to match
  /// `storage.rules` and `firestore.rules` regex validation.
  static String buildStorageObjectName(String attachmentId, String filename) {
    final String safeId = attachmentId
        .trim()
        .replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '');
    final String idPrefix = safeId.isEmpty ? 'att' : safeId;
    String safeName = sanitizeFilename(filename);
    const int maxObjectLen = 120;
    final int maxNameLen = maxObjectLen - idPrefix.length - 1;
    if (maxNameLen <= 1) {
      final String bounded = idPrefix.length > maxObjectLen
          ? idPrefix.substring(0, maxObjectLen)
          : idPrefix;
      return (bounded == '.' || bounded == '..' || bounded.isEmpty)
          ? 'adjunto'
          : bounded;
    }
    if (safeName.length > maxNameLen) {
      final int dot = safeName.lastIndexOf('.');
      final String ext = (dot > 0 && dot >= safeName.length - 10)
          ? safeName.substring(dot)
          : '';
      if (ext.isNotEmpty && maxNameLen > ext.length) {
        final String stem = safeName.substring(0, maxNameLen - ext.length);
        safeName = '${stem.isEmpty ? 'f' : stem}$ext';
      } else {
        safeName = safeName.substring(0, maxNameLen);
      }
    }
    final String candidate = '${idPrefix}_$safeName';
    if (candidate == '.' || candidate == '..') {
      return 'att_adjunto.jpg';
    }
    return candidate.length <= maxObjectLen
        ? candidate
        : candidate.substring(0, maxObjectLen);
  }

  /// Optionally resizes and JPEG-compresses an image to keep Cloud Storage usage
  /// low and uploads fast on mobile networks in Lima.
  static ({Uint8List bytes, String mimeType, String filename}) processForUpload({
    required Uint8List bytes,
    required String filename,
    required String mimeType,
    bool compressImage = true,
    int maxDimension = defaultMaxDimension,
    int jpegQuality = defaultJpegQuality,
  }) {
    final String safeName = sanitizeFilename(filename);
    if (!compressImage || mimeType == 'application/pdf') {
      return (bytes: bytes, mimeType: mimeType, filename: safeName);
    }
    try {
      final img.Image? decoded = img.decodeImage(bytes);
      if (decoded == null) {
        return (bytes: bytes, mimeType: mimeType, filename: safeName);
      }
      img.Image processed = decoded;
      if (decoded.width > maxDimension || decoded.height > maxDimension) {
        processed = decoded.width >= decoded.height
            ? img.copyResize(decoded, width: maxDimension)
            : img.copyResize(decoded, height: maxDimension);
      }
      final Uint8List jpg = Uint8List.fromList(
        img.encodeJpg(processed, quality: jpegQuality),
      );
      if (jpg.length < bytes.length || mimeType != 'image/jpeg') {
        final int dot = safeName.lastIndexOf('.');
        final String stem = dot > 0 ? safeName.substring(0, dot) : safeName;
        return (
          bytes: jpg,
          mimeType: 'image/jpeg',
          filename: '$stem.jpg',
        );
      }
      return (bytes: bytes, mimeType: mimeType, filename: safeName);
    } catch (_) {
      return (bytes: bytes, mimeType: mimeType, filename: safeName);
    }
  }

  /// Ensures image bytes are JPEG or PNG for `pdf` package `pw.MemoryImage`.
  /// Converts WebP to JPEG if needed. Returns `null` if undecodable.
  static Uint8List? ensurePdfEmbeddableImage(Uint8List bytes, String mimeType) {
    if (mimeType == 'image/jpeg' || mimeType == 'image/png') {
      return bytes;
    }
    if (mimeType != 'image/webp') {
      return null;
    }
    try {
      final img.Image? decoded = img.decodeImage(bytes);
      if (decoded == null) return null;
      return Uint8List.fromList(img.encodeJpg(decoded, quality: 82));
    } catch (_) {
      return null;
    }
  }
}
