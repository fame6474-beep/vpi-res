import 'dart:typed_data';

import 'pdf_exporter_stub.dart'
    if (dart.library.html) 'pdf_exporter_web.dart'
    if (dart.library.io) 'pdf_exporter_io.dart';

class PdfExporter {
  /// Exports and triggers direct download/share of PDF bytes.
  static Future<void> exportPdf({
    required Uint8List bytes,
    required String fileName,
  }) async {
    await downloadPdfFile(bytes: bytes, fileName: fileName);
  }
}
