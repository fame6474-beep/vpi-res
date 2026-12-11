import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../utils/url_launcher_helper.dart';

class DocumentPreviewDialog extends StatefulWidget {
  final String url;
  final String? backUrl;
  final String? docType;
  final String guestName;
  final bool initialBack;

  const DocumentPreviewDialog({
    super.key,
    required this.url,
    this.backUrl,
    this.docType,
    required this.guestName,
    this.initialBack = false,
  });

  static Future<void> show(
    BuildContext context, {
    required String url,
    String? backUrl,
    String? docType,
    required String guestName,
    bool initialBack = false,
  }) {
    return showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => DocumentPreviewDialog(
        url: url,
        backUrl: backUrl,
        docType: docType,
        guestName: guestName,
        initialBack: initialBack,
      ),
    );
  }

  @override
  State<DocumentPreviewDialog> createState() => _DocumentPreviewDialogState();
}

class _DocumentPreviewDialogState extends State<DocumentPreviewDialog> {
  final TransformationController _transformationController = TransformationController();
  int _rotationQuarterTurns = 0;
  bool _showingBack = false;
  Uint8List? _imageBytes;
  bool _isPdf = false;
  bool _hasError = false;

  @override
  void initState() {
    super.initState();
    _showingBack = widget.initialBack && (widget.backUrl != null && widget.backUrl!.isNotEmpty);
    _initDocument();
  }

  String get _currentUrl {
    if (_showingBack && widget.backUrl != null && widget.backUrl!.isNotEmpty) {
      return widget.backUrl!;
    }
    return widget.url;
  }

  void _initDocument() {
    _imageBytes = null;
    _hasError = false;
    _rotationQuarterTurns = 0;
    _transformationController.value = Matrix4.identity();

    final current = _currentUrl;
    final lower = current.toLowerCase();
    _isPdf = lower.contains('application/pdf') || lower.endsWith('.pdf');

    if (current.startsWith('data:')) {
      try {
        final commaIdx = current.indexOf(',');
        if (commaIdx != -1) {
          final base64Str = current.substring(commaIdx + 1);
          _imageBytes = base64Decode(base64Str);
        }
      } catch (e) {
        _hasError = true;
      }
    }
  }

  void _switchSide(bool showBack) {
    if (_showingBack == showBack) return;
    setState(() {
      _showingBack = showBack;
      _initDocument();
    });
  }

  void _rotate() {
    setState(() {
      _rotationQuarterTurns = (_rotationQuarterTurns + 1) % 4;
    });
  }

  void _resetZoom() {
    setState(() {
      _transformationController.value = Matrix4.identity();
    });
  }

  @override
  void dispose() {
    _transformationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sideLabel = (widget.backUrl != null && widget.backUrl!.isNotEmpty)
        ? (_showingBack ? ' (Back Side)' : ' (Front Side)')
        : '';
    final title = '${widget.docType ?? 'Government ID'}$sideLabel • ${widget.guestName}';
    final safeFileName = '${widget.guestName.replaceAll(RegExp(r'\s+'), '_')}_${widget.docType ?? 'ID_Scan'}${_showingBack ? '_Back' : '_Front'}';
    final hasBothSides = widget.backUrl != null && widget.backUrl!.isNotEmpty && widget.url.isNotEmpty;

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: Container(
        width: 860,
        height: 740,
        decoration: BoxDecoration(
          color: const Color(0xFF0F172A),
          borderRadius: BorderRadius.circular(16),
          boxShadow: const [
            BoxShadow(
              color: Colors.black54,
              blurRadius: 24,
              offset: Offset(0, 10),
            ),
          ],
        ),
        child: Column(
          children: [
            // Header Bar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              decoration: const BoxDecoration(
                color: Color(0xFF1E293B),
                borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0284C7).withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.badge_outlined, size: 20, color: Color(0xFF38BDF8)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        const Text(
                          'KYC Verified Document • Pinch or scroll to zoom, drag to pan',
                          style: TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
                        ),
                      ],
                    ),
                  ),

                  // Front / Back Switcher Pills
                  if (hasBothSides) ...[
                    Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0F172A),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFF334155)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          InkWell(
                            onTap: () => _switchSide(false),
                            borderRadius: BorderRadius.circular(6),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                              decoration: BoxDecoration(
                                color: !_showingBack ? const Color(0xFF0284C7) : Colors.transparent,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                'Front Side',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: !_showingBack ? Colors.white : const Color(0xFF94A3B8),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 2),
                          InkWell(
                            onTap: () => _switchSide(true),
                            borderRadius: BorderRadius.circular(6),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                              decoration: BoxDecoration(
                                color: _showingBack ? const Color(0xFF0284C7) : Colors.transparent,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                'Back Side',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: _showingBack ? Colors.white : const Color(0xFF94A3B8),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],

                  // Rotate Button
                  if (!_isPdf && !_hasError) ...[
                    IconButton(
                      tooltip: 'Rotate 90°',
                      onPressed: _rotate,
                      icon: const Icon(Icons.rotate_right, color: Colors.white70, size: 20),
                    ),
                    IconButton(
                      tooltip: 'Reset Zoom',
                      onPressed: _resetZoom,
                      icon: const Icon(Icons.zoom_out_map, color: Colors.white70, size: 20),
                    ),
                  ],
                  // Open in New Tab
                  IconButton(
                    tooltip: 'Open in New Tab',
                    onPressed: () => UrlLauncherHelper.openUrl(_currentUrl),
                    icon: const Icon(Icons.open_in_new, color: Color(0xFF38BDF8), size: 20),
                  ),
                  // Download
                  IconButton(
                    tooltip: 'Download File',
                    onPressed: () => UrlLauncherHelper.downloadUrl(
                      _currentUrl,
                      filename: _isPdf ? '$safeFileName.pdf' : '$safeFileName.jpg',
                    ),
                    icon: const Icon(Icons.download, color: Color(0xFF34D399), size: 20),
                  ),
                  const SizedBox(width: 4),
                  // Close Button
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close, color: Colors.white70, size: 22),
                  ),
                ],
              ),
            ),

            // Document Viewport
            Expanded(
              child: Container(
                color: const Color(0xFF020617),
                width: double.infinity,
                alignment: Alignment.center,
                child: _buildDocumentContent(),
              ),
            ),

            // Footer Bar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              decoration: const BoxDecoration(
                color: Color(0xFF1E293B),
                borderRadius: BorderRadius.vertical(bottom: Radius.circular(16)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.check_circle, size: 14, color: Color(0xFF34D399)),
                      const SizedBox(width: 6),
                      Text(
                        'Verified for: ${widget.guestName}${hasBothSides ? (_showingBack ? ' • Back Side' : ' • Front Side') : ''}',
                        style: const TextStyle(fontSize: 12, color: Color(0xFFE2E8F0), fontWeight: FontWeight.w500),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      if (hasBothSides) ...[
                        OutlinedButton.icon(
                          onPressed: () => _switchSide(!_showingBack),
                          icon: Icon(_showingBack ? Icons.arrow_back : Icons.arrow_forward, size: 14, color: const Color(0xFF38BDF8)),
                          label: Text(_showingBack ? 'View Front Side' : 'View Back Side', style: const TextStyle(fontSize: 11.5, color: Color(0xFF38BDF8))),
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: Color(0xFF0284C7)),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      TextButton.icon(
                        onPressed: () => UrlLauncherHelper.downloadUrl(
                          _currentUrl,
                          filename: _isPdf ? '$safeFileName.pdf' : '$safeFileName.jpg',
                        ),
                        icon: const Icon(Icons.download, size: 15, color: Color(0xFF38BDF8)),
                        label: const Text('Download Original', style: TextStyle(fontSize: 12, color: Color(0xFF38BDF8))),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        onPressed: () => Navigator.of(context).pop(),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF0284C7),
                          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                        child: const Text('Done', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.white)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDocumentContent() {
    if (_hasError) {
      return const Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.broken_image, size: 48, color: Color(0xFF94A3B8)),
          SizedBox(height: 12),
          Text('Unable to display preview image.', style: TextStyle(color: Colors.white70)),
        ],
      );
    }

    if (_isPdf) {
      return Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.picture_as_pdf, size: 64, color: Colors.redAccent),
          const SizedBox(height: 16),
          const Text(
            'PDF Document Attached',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
          ),
          const SizedBox(height: 8),
          const Text(
            'Click below to view or download the full PDF document in your browser.',
            style: TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
          ),
          const SizedBox(height: 20),
          ElevatedButton.icon(
            onPressed: () => UrlLauncherHelper.openUrl(_currentUrl),
            icon: const Icon(Icons.open_in_new, size: 16),
            label: const Text('Open PDF in New Tab'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF0284C7),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            ),
          ),
        ],
      );
    }

    Widget imageWidget;
    if (_imageBytes != null) {
      imageWidget = Image.memory(
        _imageBytes!,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => const Icon(Icons.broken_image, size: 48, color: Colors.white54),
      );
    } else {
      imageWidget = Image.network(
        _currentUrl,
        fit: BoxFit.contain,
        loadingBuilder: (context, child, loadingProgress) {
          if (loadingProgress == null) return child;
          return const Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(color: Colors.white),
                SizedBox(height: 12),
                Text(
                  'Loading KYC document...',
                  style: TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
                ),
              ],
            ),
          );
        },
        errorBuilder: (_, __, ___) => Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.broken_image_outlined, size: 48, color: Colors.white70),
            const SizedBox(height: 12),
            const Text(
              'Unable to render inline preview for this KYC document.',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.white),
            ),
            const SizedBox(height: 6),
            const Text(
              'You can open or download the original verified scan directly in a new tab.',
              style: TextStyle(fontSize: 11.5, color: Color(0xFF94A3B8)),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: () => UrlLauncherHelper.openUrl(_currentUrl),
              icon: const Icon(Icons.open_in_new, size: 16),
              label: const Text('Open Original Document'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0284C7),
                foregroundColor: Colors.white,
              ),
            ),
          ],
        ),
      );
    }

    return InteractiveViewer(
      transformationController: _transformationController,
      minScale: 0.5,
      maxScale: 5.0,
      boundaryMargin: const EdgeInsets.all(40),
      child: RotatedBox(
        quarterTurns: _rotationQuarterTurns,
        child: imageWidget,
      ),
    );
  }
}
