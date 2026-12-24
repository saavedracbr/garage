import 'dart:typed_data';

import 'export_delivery_stub.dart'
    if (dart.library.js_interop) 'export_delivery_web.dart'
    if (dart.library.io) 'export_delivery_io.dart'
    as impl;

/// Platform abstraction for delivering exported files (`.ics`, `.csv`, `.json`,
/// `.pdf`) and picking a JSON backup file for restoration.
abstract interface class FileExportPlatform {
  /// Shares (Android/mobile) or downloads (Web) a UTF-8 text document.
  Future<void> shareOrDownloadText({
    required String filename,
    required String content,
    required String mimeType,
  });

  /// Shares (Android/mobile) or downloads (Web) a generated PDF report.
  Future<void> shareOrPrintPdf({
    required String filename,
    required Uint8List pdfBytes,
  });

  /// Shares (Android/mobile) or downloads (Web) arbitrary binary bytes
  /// (e.g. receipt photos or legal vault PDFs).
  Future<void> shareOrDownloadBytes({
    required String filename,
    required Uint8List bytes,
    required String mimeType,
  });

  /// Prompts the user to pick a `.json` backup file and returns its text
  /// content, or `null` if cancelled or unsupported (triggering manual paste).
  Future<String?> pickJsonFileContent();
}

/// Sanitizes an export filename into a safe, single-segment, non-dotfile name
/// (`<= 120` chars) with zero path separators or `..` traversal sequences,
/// preserving any short valid file extension (e.g. `.csv`, `.pdf`, `.ics`,
/// `.json`).
String sanitizeExportFilename(
  String raw, {
  String fallbackBase = 'garage_export',
}) {
  const int maxLength = 120;
  final String normalized = raw.trim().replaceAll('\\', '/');
  final List<String> segments = normalized
      .split('/')
      .where((String s) => s.isNotEmpty)
      .toList();
  String candidate = segments.isEmpty ? '' : segments.last;

  // Replace disallowed characters, collapse consecutive dots (eliminating any
  // `..` traversal artifacts), and strip leading dots/underscores and trailing
  // dots so hidden dotfiles and invalid trailing-dot names cannot form.
  candidate = candidate.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
  candidate = candidate.replaceAll(RegExp(r'\.{2,}'), '.');
  candidate = candidate.replaceFirst(RegExp(r'^[._]+'), '');
  candidate = candidate.replaceFirst(RegExp(r'\.+$'), '');

  if (candidate.isEmpty || candidate == '.' || candidate == '..') {
    final String cleanFallback = fallbackBase
        .replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_')
        .replaceFirst(RegExp(r'^_+'), '');
    candidate = cleanFallback.isEmpty ? 'garage_export' : cleanFallback;
  }

  if (candidate.length > maxLength) {
    final int lastDot = candidate.lastIndexOf('.');
    String base = candidate;
    String ext = '';
    if (lastDot > 0) {
      final String possibleExt = candidate.substring(lastDot);
      if (RegExp(r'^\.[a-zA-Z0-9]{1,10}$').hasMatch(possibleExt)) {
        base = candidate.substring(0, lastDot);
        ext = possibleExt;
      }
    }
    final int maxBaseLen = maxLength - ext.length;
    base = base.substring(0, maxBaseLen).replaceFirst(RegExp(r'\.+$'), '');
    if (base.isEmpty) {
      base = 'garage_export';
    }
    candidate = '$base$ext';
    if (candidate.length > maxLength) {
      candidate = candidate.substring(0, maxLength);
    }
  }

  return candidate;
}

/// Returns the platform-appropriate [FileExportPlatform] implementation.
FileExportPlatform createFileExportPlatform() =>
    impl.createPlatformFileExport();
