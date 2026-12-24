import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'export_delivery.dart';

/// Web [FileExportPlatform] implemented strictly via `package:web` and
/// `dart:js_interop` (zero legacy `dart:html`).
class WebFileExportPlatform implements FileExportPlatform {
  const WebFileExportPlatform();

  @override
  Future<void> shareOrDownloadText({
    required String filename,
    required String content,
    required String mimeType,
  }) async {
    final Uint8List bytes = Uint8List.fromList(utf8.encode(content));
    _triggerDownload(bytes: bytes, filename: filename, mimeType: mimeType);
  }

  @override
  Future<void> shareOrPrintPdf({
    required String filename,
    required Uint8List pdfBytes,
  }) async {
    _triggerDownload(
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
    _triggerDownload(
      bytes: bytes,
      filename: filename,
      mimeType: mimeType,
    );
  }

  @override
  Future<String?> pickJsonFileContent() {
    final Completer<String?> completer = Completer<String?>();
    final web.HTMLInputElement input = web.HTMLInputElement()
      ..type = 'file'
      ..accept = '.json,application/json'
      ..style.display = 'none';

    void finish(String? content) {
      try {
        input.remove();
      } catch (_) {}
      if (!completer.isCompleted) {
        completer.complete(content);
      }
    }

    final web.EventListener onChange = ((web.Event _) {
      try {
        final web.FileList? files = input.files;
        if (files == null || files.length == 0) {
          finish(null);
          return;
        }
        final web.File? file = files.item(0);
        if (file == null) {
          finish(null);
          return;
        }
        file.text().toDart.then(
          (JSString jsText) => finish(jsText.toDart),
          onError: (Object _) => finish(null),
        );
      } catch (_) {
        finish(null);
      }
    }).toJS;

    final web.EventListener onCancel = ((web.Event _) {
      finish(null);
    }).toJS;

    try {
      input.addEventListener('change', onChange);
      input.addEventListener('cancel', onCancel);
      web.document.body?.appendChild(input);
      input.click();
    } catch (_) {
      finish(null);
    }

    return completer.future;
  }

  void _triggerDownload({
    required Uint8List bytes,
    required String filename,
    required String mimeType,
  }) {
    final String safeName = sanitizeExportFilename(filename);
    final web.Blob blob = web.Blob(
      <web.BlobPart>[bytes.toJS].toJS,
      web.BlobPropertyBag(type: mimeType),
    );
    final String objectUrl = web.URL.createObjectURL(blob);
    final web.HTMLAnchorElement anchor = web.HTMLAnchorElement()
      ..href = objectUrl
      ..download = safeName
      ..style.display = 'none';

    web.document.body?.appendChild(anchor);
    anchor.click();
    anchor.remove();

    Future<void>.delayed(const Duration(seconds: 5), () {
      web.URL.revokeObjectURL(objectUrl);
    });
  }
}

/// Conditional import factory for Flutter Web targets.
FileExportPlatform createPlatformFileExport() => const WebFileExportPlatform();
