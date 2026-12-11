import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'camera_helper_stub.dart'
    if (dart.library.html) 'camera_helper_web.dart'
    if (dart.library.io) 'camera_helper_stub.dart';

class CameraCaptureResult {
  final Uint8List bytes;
  final String fileName;
  final String? dataUri;

  CameraCaptureResult({
    required this.bytes,
    required this.fileName,
    this.dataUri,
  });
}

class CameraHelper {
  /// Opens direct camera capture: live webcam stream on Web, or native camera on mobile/desktop
  static Future<CameraCaptureResult?> captureWithCamera(BuildContext context) {
    return showPlatformCameraDialog(context);
  }
}
