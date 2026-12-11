// ignore_for_file: avoid_web_libraries_in_flutter
import 'dart:convert';
import 'dart:html' as html;
import 'dart:typed_data';
import 'dart:ui_web' as ui_web;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'camera_helper.dart';

Future<CameraCaptureResult?> showPlatformCameraDialog(BuildContext context) async {
  return showDialog<CameraCaptureResult?>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => const _WebLiveCameraDialog(),
  );
}

class _WebLiveCameraDialog extends StatefulWidget {
  const _WebLiveCameraDialog();

  @override
  State<_WebLiveCameraDialog> createState() => _WebLiveCameraDialogState();
}

class _WebLiveCameraDialogState extends State<_WebLiveCameraDialog> {
  html.MediaStream? _stream;
  html.VideoElement? _videoElement;
  String? _viewType;
  bool _initializing = true;
  String? _errorMessage;
  Uint8List? _capturedBytes;
  String? _capturedDataUri;

  @override
  void initState() {
    super.initState();
    _startWebcam();
  }

  Future<void> _startWebcam() async {
    setState(() {
      _initializing = true;
      _errorMessage = null;
    });

    try {
      final mediaDevices = html.window.navigator.mediaDevices;
      if (mediaDevices == null) {
        throw Exception('MediaDevices API not supported in this browser environment.');
      }

      final stream = await mediaDevices.getUserMedia({
        'video': {
          'facingMode': 'user',
          'width': {'ideal': 1280},
          'height': {'ideal': 720},
        },
        'audio': false,
      });

      final video = html.VideoElement()
        ..autoplay = true
        ..muted = true
        ..style.width = '100%'
        ..style.height = '100%'
        ..style.objectFit = 'cover'
        ..srcObject = stream;

      final viewId = 'webcam-feed-${DateTime.now().millisecondsSinceEpoch}';
      ui_web.platformViewRegistry.registerViewFactory(viewId, (int id) => video);

      if (!mounted) {
        stream.getTracks().forEach((t) => t.stop());
        return;
      }

      setState(() {
        _stream = stream;
        _videoElement = video;
        _viewType = viewId;
        _initializing = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _initializing = false;
        _errorMessage = 'Could not access webcam ($e).\nPlease grant camera permissions in your browser bar.';
      });
    }
  }

  void _capturePhoto() {
    if (_videoElement == null) return;
    try {
      final w = _videoElement!.videoWidth > 0 ? _videoElement!.videoWidth : 800;
      final h = _videoElement!.videoHeight > 0 ? _videoElement!.videoHeight : 600;

      final canvas = html.CanvasElement(width: w, height: h);
      final ctx = canvas.context2D;
      ctx.drawImage(_videoElement!, 0, 0);

      final dataUri = canvas.toDataUrl('image/jpeg', 0.88);
      final commaIdx = dataUri.indexOf(',');
      final base64Part = commaIdx != -1 ? dataUri.substring(commaIdx + 1) : dataUri;
      final clean = base64Part.replaceAll('\n', '').replaceAll('\r', '').trim();
      final bytes = base64Decode(clean);

      setState(() {
        _capturedBytes = bytes;
        _capturedDataUri = dataUri;
      });
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to capture frame: $e'), backgroundColor: Colors.redAccent),
      );
    }
  }

  void _retakePhoto() {
    setState(() {
      _capturedBytes = null;
      _capturedDataUri = null;
    });
  }

  void _confirmPhoto() {
    if (_capturedBytes == null) return;
    final fileName = 'guest_photo_${DateTime.now().millisecondsSinceEpoch}.jpg';
    final result = CameraCaptureResult(
      bytes: _capturedBytes!,
      fileName: fileName,
      dataUri: _capturedDataUri,
    );
    _cleanupStream();
    Navigator.of(context).pop(result);
  }

  Future<void> _fallbackPicker() async {
    try {
      final picker = ImagePicker();
      final xfile = await picker.pickImage(source: ImageSource.camera);
      if (xfile != null) {
        final bytes = await xfile.readAsBytes();
        _cleanupStream();
        if (!mounted) return;
        Navigator.of(context).pop(
          CameraCaptureResult(
            bytes: bytes,
            fileName: xfile.name,
          ),
        );
      }
    } catch (_) {}
  }

  void _cleanupStream() {
    try {
      _stream?.getTracks().forEach((track) {
        try {
          track.stop();
        } catch (_) {}
      });
      _stream = null;
      _videoElement?.srcObject = null;
    } catch (_) {}
  }

  @override
  void dispose() {
    _cleanupStream();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: Container(
        width: 600,
        constraints: const BoxConstraints(maxHeight: 700),
        decoration: BoxDecoration(
          color: const Color(0xFF0F172A),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0xFF334155)),
          boxShadow: const [
            BoxShadow(color: Colors.black54, blurRadius: 28, offset: Offset(0, 10)),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Header
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: Color(0xFF1E293B))),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1E293B),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(Icons.photo_camera, color: Color(0xFF38BDF8), size: 18),
                      ),
                      const SizedBox(width: 12),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Take Client Portrait Photo',
                            style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.white),
                          ),
                          Row(
                            children: [
                              Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  color: _capturedBytes != null ? const Color(0xFFF59E0B) : const Color(0xFF10B981),
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 5),
                              Text(
                                _capturedBytes != null ? 'Photo Frozen • Review Below' : 'Live Camera Viewfinder',
                                style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: Color(0xFF94A3B8), size: 20),
                    onPressed: () {
                      _cleanupStream();
                      Navigator.of(context).pop(null);
                    },
                    tooltip: 'Cancel & Close',
                  ),
                ],
              ),
            ),

            // Camera Viewfinder / Preview Body
            Expanded(
              child: Container(
                color: Colors.black,
                child: Center(
                  child: _buildCameraBody(),
                ),
              ),
            ),

            // Controls Footer
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              decoration: const BoxDecoration(
                color: Color(0xFF0F172A),
                border: Border(top: BorderSide(color: Color(0xFF1E293B))),
                borderRadius: BorderRadius.only(
                  bottomLeft: Radius.circular(20),
                  bottomRight: Radius.circular(20),
                ),
              ),
              child: _buildFooterControls(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCameraBody() {
    if (_initializing) {
      return const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircularProgressIndicator(color: Color(0xFF38BDF8), strokeWidth: 2.5),
          SizedBox(height: 14),
          Text('Starting camera stream...', style: TextStyle(color: Colors.white70, fontSize: 13)),
        ],
      );
    }

    if (_errorMessage != null) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.videocam_off_outlined, color: Color(0xFFF87171), size: 48),
            const SizedBox(height: 12),
            Text(
              _errorMessage!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 12.5, height: 1.4),
            ),
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                ElevatedButton.icon(
                  onPressed: _startWebcam,
                  icon: const Icon(Icons.refresh, size: 14),
                  label: const Text('Retry Camera'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2563EB),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  ),
                ),
                const SizedBox(width: 10),
                OutlinedButton.icon(
                  onPressed: _fallbackPicker,
                  icon: const Icon(Icons.camera_alt, size: 14),
                  label: const Text('Open Device Camera'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Color(0xFF475569)),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    if (_capturedBytes != null) {
      return Stack(
        alignment: Alignment.center,
        children: [
          Image.memory(
            _capturedBytes!,
            fit: BoxFit.contain,
            width: double.infinity,
            height: double.infinity,
          ),
          Positioned(
            top: 14,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: const Color(0xFF10B981)),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.check_circle, color: Color(0xFF10B981), size: 14),
                  SizedBox(width: 6),
                  Text('Captured Snapshot Ready', style: TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.bold)),
                ],
              ),
            ),
          ),
        ],
      );
    }

    if (_viewType != null) {
      return Stack(
        alignment: Alignment.center,
        children: [
          HtmlElementView(viewType: _viewType!),
          // Subtle face alignment guide oval
          Container(
            width: 240,
            height: 310,
            decoration: BoxDecoration(
              shape: BoxShape.rectangle,
              borderRadius: BorderRadius.circular(120),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.35),
                width: 2,
              ),
            ),
          ),
          Positioned(
            bottom: 12,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Text(
                'Position face inside frame',
                style: TextStyle(color: Colors.white70, fontSize: 11),
              ),
            ),
          ),
        ],
      );
    }

    return const SizedBox.shrink();
  }

  Widget _buildFooterControls() {
    if (_capturedBytes != null) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          OutlinedButton.icon(
            onPressed: _retakePhoto,
            icon: const Icon(Icons.refresh, size: 15, color: Colors.white),
            label: const Text('Retake', style: TextStyle(color: Colors.white, fontSize: 12.5)),
            style: OutlinedButton.styleFrom(
              side: const BorderSide(color: Color(0xFF475569)),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
          ),
          ElevatedButton.icon(
            onPressed: _confirmPhoto,
            icon: const Icon(Icons.check, size: 16, color: Colors.white),
            label: const Text('Use This Photo', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF16A34A),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
          ),
        ],
      );
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        TextButton(
          onPressed: () {
            _cleanupStream();
            Navigator.of(context).pop(null);
          },
          child: const Text('Cancel', style: TextStyle(color: Color(0xFF94A3B8))),
        ),
        ElevatedButton.icon(
          onPressed: (_videoElement != null && _errorMessage == null) ? _capturePhoto : null,
          icon: const Icon(Icons.camera, size: 18, color: Colors.white),
          label: const Text('Snap Photo', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF2563EB),
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
      ],
    );
  }
}
