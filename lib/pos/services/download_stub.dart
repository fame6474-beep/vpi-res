import 'dart:typed_data';

void downloadBytes(Uint8List bytes, String filename,
    {String mimeType = 'application/pdf'}) {
  // Stub for non-web platforms (handled by printing / file system)
}

void printReceiptHtml(String htmlContent) {
  // Stub for non-web platforms (handled by Printing.layoutPdf)
}

void openExternalUrl(String url) {
  // Handled on web via dart:html
}

void playKdsChime() {
  // Handled on web via synthesized WAV
}
