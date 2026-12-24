import 'dart:typed_data';

import 'export_delivery.dart';

/// Fallback no-op [FileExportPlatform] used on unsupported targets.
class StubFileExportPlatform implements FileExportPlatform {
  const StubFileExportPlatform();

  @override
  Future<void> shareOrDownloadText({
    required String filename,
    required String content,
    required String mimeType,
  }) async {}

  @override
  Future<void> shareOrPrintPdf({
    required String filename,
    required Uint8List pdfBytes,
  }) async {}

  @override
  Future<void> shareOrDownloadBytes({
    required String filename,
    required Uint8List bytes,
    required String mimeType,
  }) async {}

  @override
  Future<String?> pickJsonFileContent() async => null;
}

/// Conditional import factory for stub targets.
FileExportPlatform createPlatformFileExport() => const StubFileExportPlatform();
