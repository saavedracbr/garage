import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'export_delivery.dart';

/// Native IO (Android/desktop) [FileExportPlatform] using temporary files and
/// the system share sheet via `share_plus`.
class IoFileExportPlatform implements FileExportPlatform {
  const IoFileExportPlatform();

  @override
  Future<void> shareOrDownloadText({
    required String filename,
    required String content,
    required String mimeType,
  }) async {
    final Uint8List bytes = Uint8List.fromList(utf8.encode(content));
    await _shareBytes(
      bytes: bytes,
      filename: filename,
      mimeType: mimeType,
    );
  }

  @override
  Future<void> shareOrPrintPdf({
    required String filename,
    required Uint8List pdfBytes,
  }) async {
    await _shareBytes(
      bytes: pdfBytes,
      filename: filename,
      mimeType: 'application/pdf',
    );
  }

  @override
  Future<void> shareOrDownloadBytes({
    required String filename,
    required Uint8List bytes,
    required String mimeType,
  }) async {
    await _shareBytes(
      bytes: bytes,
      filename: filename,
      mimeType: mimeType,
    );
  }

  @override
  Future<String?> pickJsonFileContent() async {
    // Returning null signals the UI to present the built-in JSON paste dialog
    // so Android users can restore backups cleanly without extra native pickers.
    return null;
  }

  Future<void> _shareBytes({
    required Uint8List bytes,
    required String filename,
    required String mimeType,
  }) async {
    final Directory tempDir = await getTemporaryDirectory();
    final String safeName = sanitizeExportFilename(filename);
    final File file = File('${tempDir.path}/$safeName');
    await file.writeAsBytes(bytes, flush: true);

    final XFile xFile = XFile(
      file.path,
      mimeType: mimeType,
      name: safeName,
    );
    await SharePlus.instance.share(
      ShareParams(
        files: <XFile>[xFile],
        fileNameOverrides: <String>[safeName],
        subject: safeName,
        title: safeName,
      ),
    );
  }
}

/// Conditional import factory for Dart IO targets.
FileExportPlatform createPlatformFileExport() => const IoFileExportPlatform();
