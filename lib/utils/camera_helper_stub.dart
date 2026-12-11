import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'camera_helper.dart';

Future<CameraCaptureResult?> showPlatformCameraDialog(BuildContext context) async {
  try {
    final picker = ImagePicker();
    final file = await picker.pickImage(
      source: ImageSource.camera,
      imageQuality: 88,
      maxWidth: 1200,
      maxHeight: 1200,
    );
    if (file == null) return null;
    final bytes = await file.readAsBytes();
    return CameraCaptureResult(
      bytes: bytes,
      fileName: file.name.isNotEmpty ? file.name : 'camera_${DateTime.now().millisecondsSinceEpoch}.jpg',
    );
  } catch (e) {
    debugPrint('Native camera capture error: $e');
    return null;
  }
}
