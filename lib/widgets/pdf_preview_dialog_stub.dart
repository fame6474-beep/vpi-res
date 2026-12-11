import 'dart:typed_data';
import 'package:flutter/material.dart';

Widget buildPdfPreviewPane({
  required Uint8List bytes,
  required String fileName,
}) {
  return const Center(
    child: Text('PDF preview is not supported on this platform.'),
  );
}
