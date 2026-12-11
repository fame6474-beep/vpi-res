import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

Widget buildPdfPreviewPane({
  required Uint8List bytes,
  required String fileName,
}) {
  return PdfPreview(
    build: (_) async => bytes,
    useActions: false,
    canChangeOrientation: false,
    canChangePageFormat: false,
    allowPrinting: false,
    allowSharing: false,
  );
}
