import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import '../theme/app_theme.dart';
import '../utils/pdf_exporter.dart';

import 'pdf_preview_dialog_stub.dart'
    if (dart.library.html) 'pdf_preview_dialog_web.dart'
    if (dart.library.io) 'pdf_preview_dialog_io.dart';

class PdfPreviewDialog extends StatefulWidget {
  final Uint8List bytes;
  final String fileName;
  final String title;

  const PdfPreviewDialog({
    super.key,
    required this.bytes,
    required this.fileName,
    required this.title,
  });

  static Future<void> show(
    BuildContext context, {
    required Uint8List bytes,
    required String fileName,
    String? title,
  }) async {
    await showDialog(
      context: context,
      builder: (_) => PdfPreviewDialog(
        bytes: bytes,
        fileName: fileName,
        title: title ?? 'PDF Invoice Preview',
      ),
    );
  }

  @override
  State<PdfPreviewDialog> createState() => _PdfPreviewDialogState();
}

class _PdfPreviewDialogState extends State<PdfPreviewDialog> {
  bool _printing = false;
  bool _downloading = false;

  Future<void> _handlePrint() async {
    setState(() => _printing = true);
    try {
      await Printing.layoutPdf(
        name: widget.fileName,
        onLayout: (_) async => widget.bytes,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not open print dialog: $e'),
            backgroundColor: AppTheme.errorRed,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  Future<void> _handleDownload() async {
    setState(() => _downloading = true);
    try {
      await PdfExporter.exportPdf(
        bytes: widget.bytes,
        fileName: widget.fileName,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Downloaded ${widget.fileName}'),
            backgroundColor: AppTheme.cleanGreen,
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final screenW = MediaQuery.of(context).size.width;
    final screenH = MediaQuery.of(context).size.height;
    final sizeKb = (widget.bytes.length / 1024).toStringAsFixed(1);

    return Dialog(
      insetPadding: EdgeInsets.symmetric(
        horizontal: screenW < 700 ? 12 : 36,
        vertical: screenH < 700 ? 14 : 24,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      backgroundColor: AppTheme.surface,
      child: SizedBox(
        width: screenW < 980 ? screenW - 24 : 920,
        height: screenH < 820 ? screenH - 40 : 760,
        child: Column(
          children: [
            // Header with Preview title + Print + Download PDF + Close
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              decoration: const BoxDecoration(
                color: AppTheme.surfaceLow,
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(16),
                  topRight: Radius.circular(16),
                ),
                border: Border(bottom: BorderSide(color: AppTheme.border)),
              ),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 8,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFDBEAFE),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(Icons.picture_as_pdf, color: AppTheme.primary, size: 20),
                      ),
                      const SizedBox(width: 10),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.title,
                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppTheme.textPrimary),
                          ),
                          Text(
                            '${widget.fileName} • $sizeKb KB',
                            style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                          ),
                        ],
                      ),
                    ],
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _printing ? null : _handlePrint,
                        icon: const Icon(Icons.print, size: 16),
                        label: Text(_printing ? 'Opening Print...' : 'Print', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppTheme.textPrimary,
                          backgroundColor: Colors.white,
                          side: const BorderSide(color: AppTheme.borderStrong),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton.icon(
                        onPressed: _downloading ? null : _handleDownload,
                        icon: const Icon(Icons.download, size: 16),
                        label: Text(_downloading ? 'Saving...' : 'Download PDF', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.primaryContainer,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                      const SizedBox(width: 6),
                      IconButton(
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close, size: 20, color: AppTheme.textSecondary),
                        tooltip: 'Close Preview',
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // Embedded PDF Preview Body
            Expanded(
              child: Container(
                color: const Color(0xFFE2E8F0),
                padding: const EdgeInsets.all(12),
                child: buildPdfPreviewPane(
                  bytes: widget.bytes,
                  fileName: widget.fileName,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
