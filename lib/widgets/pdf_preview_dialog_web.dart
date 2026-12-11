// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;
import 'dart:typed_data';
import 'dart:ui_web' as ui_web;
import 'package:flutter/material.dart';

Widget buildPdfPreviewPane({
  required Uint8List bytes,
  required String fileName,
}) {
  return _WebPdfIframeViewer(bytes: bytes, fileName: fileName);
}

class _WebPdfIframeViewer extends StatefulWidget {
  final Uint8List bytes;
  final String fileName;

  const _WebPdfIframeViewer({
    required this.bytes,
    required this.fileName,
  });

  @override
  State<_WebPdfIframeViewer> createState() => _WebPdfIframeViewerState();
}

class _WebPdfIframeViewerState extends State<_WebPdfIframeViewer> {
  static int _viewCounter = 0;
  late final String _viewType;
  late final String _blobUrl;

  @override
  void initState() {
    super.initState();
    _viewCounter++;
    _viewType = 'vp-pdf-preview-$_viewCounter';
    final blob = html.Blob([widget.bytes], 'application/pdf');
    _blobUrl = html.Url.createObjectUrlFromBlob(blob);

    ui_web.platformViewRegistry.registerViewFactory(_viewType, (int viewId) {
      final iframe = html.IFrameElement()
        ..src = '$_blobUrl#view=FitH'
        ..title = widget.fileName
        ..style.width = '100%'
        ..style.height = '100%'
        ..style.border = 'none'
        ..style.borderRadius = '8px'
        ..style.backgroundColor = '#F1F5F9';
      return iframe;
    });
  }

  @override
  void dispose() {
    html.Url.revokeObjectUrl(_blobUrl);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: HtmlElementView(viewType: _viewType),
    );
  }
}
