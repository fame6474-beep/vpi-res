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
  final String? initialInvoiceGuestName;
  final String? defaultInvoiceGuestName;
  final Future<Uint8List> Function(String guestName)? onRegenerateWithGuestName;
  final String? initialInvoiceNumber;
  final String? defaultInvoiceNumber;
  final Future<Uint8List> Function(String invoiceNumber)?
      onRegenerateWithInvoiceNumber;

  const PdfPreviewDialog({
    super.key,
    required this.bytes,
    required this.fileName,
    required this.title,
    this.initialInvoiceGuestName,
    this.defaultInvoiceGuestName,
    this.onRegenerateWithGuestName,
    this.initialInvoiceNumber,
    this.defaultInvoiceNumber,
    this.onRegenerateWithInvoiceNumber,
  });

  static Future<void> show(
    BuildContext context, {
    required Uint8List bytes,
    required String fileName,
    String? title,
    String? initialInvoiceGuestName,
    String? defaultInvoiceGuestName,
    Future<Uint8List> Function(String guestName)? onRegenerateWithGuestName,
    String? initialInvoiceNumber,
    String? defaultInvoiceNumber,
    Future<Uint8List> Function(String invoiceNumber)?
        onRegenerateWithInvoiceNumber,
  }) async {
    await showDialog(
      context: context,
      builder: (_) => PdfPreviewDialog(
        bytes: bytes,
        fileName: fileName,
        title: title ?? 'PDF Invoice Preview',
        initialInvoiceGuestName: initialInvoiceGuestName,
        defaultInvoiceGuestName: defaultInvoiceGuestName,
        onRegenerateWithGuestName: onRegenerateWithGuestName,
        initialInvoiceNumber: initialInvoiceNumber,
        defaultInvoiceNumber: defaultInvoiceNumber,
        onRegenerateWithInvoiceNumber: onRegenerateWithInvoiceNumber,
      ),
    );
  }

  @override
  State<PdfPreviewDialog> createState() => _PdfPreviewDialogState();
}

class _PdfPreviewDialogState extends State<PdfPreviewDialog> {
  bool _printing = false;
  bool _downloading = false;
  late Uint8List _currentBytes;
  int _pdfVersion = 0;
  late String _currentGuestName;
  bool _editingGuestName = false;
  bool _savingGuestName = false;
  late final TextEditingController _guestNameController;

  late String _currentInvoiceNumber;
  bool _editingInvoiceNumber = false;
  bool _savingInvoiceNumber = false;
  late final TextEditingController _invoiceNumberController;

  @override
  void initState() {
    super.initState();
    _currentBytes = widget.bytes;
    _currentGuestName = widget.initialInvoiceGuestName?.trim() ?? '';
    _guestNameController = TextEditingController(text: _currentGuestName);
    _currentInvoiceNumber = widget.initialInvoiceNumber?.trim() ?? '';
    _invoiceNumberController =
        TextEditingController(text: _currentInvoiceNumber);
  }

  @override
  void dispose() {
    _guestNameController.dispose();
    _invoiceNumberController.dispose();
    super.dispose();
  }

  Future<void> _applyGuestNameEdit([String? overrideName]) async {
    final regenerator = widget.onRegenerateWithGuestName;
    if (regenerator == null || _savingGuestName) return;
    final raw = (overrideName ?? _guestNameController.text)
        .replaceAll('\r\n', '\n')
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .join('\n');
    final fallbackName = (widget.defaultInvoiceGuestName ?? '').trim();
    final effectiveName = raw.isNotEmpty ? raw : fallbackName;

    setState(() => _savingGuestName = true);
    try {
      final updatedBytes = await regenerator(effectiveName);
      if (!mounted) return;
      setState(() {
        _currentBytes = updatedBytes;
        _pdfVersion++;
        _currentGuestName = effectiveName;
        _guestNameController.text = effectiveName;
        _editingGuestName = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            effectiveName.isNotEmpty
                ? 'Checkout bill guest name updated to "$effectiveName"'
                : 'Checkout bill guest name updated',
          ),
          backgroundColor: AppTheme.cleanGreen,
          duration: const Duration(seconds: 2),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not update guest name: $e'),
            backgroundColor: AppTheme.errorRed,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _savingGuestName = false);
    }
  }

  Future<void> _applyInvoiceNumberEdit([String? overrideNumber]) async {
    final regenerator = widget.onRegenerateWithInvoiceNumber;
    if (regenerator == null || _savingInvoiceNumber) return;
    final raw = (overrideNumber ?? _invoiceNumberController.text).trim();
    final fallbackNumber = (widget.defaultInvoiceNumber ?? '').trim();
    final effectiveNumber = raw.isNotEmpty ? raw : fallbackNumber;

    setState(() => _savingInvoiceNumber = true);
    try {
      final updatedBytes = await regenerator(raw);
      if (!mounted) return;
      setState(() {
        _currentBytes = updatedBytes;
        _pdfVersion++;
        _currentInvoiceNumber = effectiveNumber;
        _invoiceNumberController.text = effectiveNumber;
        _editingInvoiceNumber = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            raw.isNotEmpty
                ? 'Bill number updated to "$raw"'
                : 'Bill number reset to auto sequence',
          ),
          backgroundColor: AppTheme.cleanGreen,
          duration: const Duration(seconds: 2),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not update bill number: $e'),
            backgroundColor: AppTheme.errorRed,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _savingInvoiceNumber = false);
    }
  }

  Future<void> _handlePrint() async {
    setState(() => _printing = true);
    try {
      await Printing.layoutPdf(
        name: widget.fileName,
        onLayout: (_) async => _currentBytes,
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
        bytes: _currentBytes,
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
    final sizeKb = (_currentBytes.length / 1024).toStringAsFixed(1);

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

            // Optional Checkout Bill Guest Name & Bill Number editor (only for Hotel Room Checkout invoices)
            if (widget.onRegenerateWithGuestName != null ||
                widget.onRegenerateWithInvoiceNumber != null)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                decoration: const BoxDecoration(
                  color: Color(0xFFF8FAFC),
                  border: Border(bottom: BorderSide(color: AppTheme.border)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.onRegenerateWithGuestName != null)
                      _editingGuestName
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Padding(
                            padding: EdgeInsets.only(top: 10),
                            child: Icon(Icons.badge_outlined, size: 17, color: AppTheme.primary),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: _guestNameController,
                              autofocus: true,
                              enabled: !_savingGuestName,
                              keyboardType: TextInputType.multiline,
                              textInputAction: TextInputAction.newline,
                              minLines: 2,
                              maxLines: 4,
                              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppTheme.textPrimary),
                              decoration: const InputDecoration(
                                hintText: 'Guest Name\nCompany Name / GSTIN (press Enter for next line)',
                                helperText: 'Press Enter to go to the next line, then click Update Bill.',
                                helperStyle: TextStyle(fontSize: 10.5, color: AppTheme.textMuted),
                                isDense: true,
                                contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                filled: true,
                                fillColor: Colors.white,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: ElevatedButton.icon(
                              onPressed: _savingGuestName ? null : () => _applyGuestNameEdit(),
                              icon: const Icon(Icons.check, size: 15),
                              label: Text(
                                _savingGuestName ? 'Updating...' : 'Update Bill',
                                style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppTheme.primaryContainer,
                                foregroundColor: Colors.white,
                                elevation: 0,
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: TextButton(
                              onPressed: _savingGuestName
                                  ? null
                                  : () => setState(() {
                                        _guestNameController.text = _currentGuestName;
                                        _editingGuestName = false;
                                      }),
                              child: const Text('Cancel', style: TextStyle(fontSize: 11.5, color: AppTheme.textMuted)),
                            ),
                          ),
                        ],
                      )
                    : Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 10,
                        runSpacing: 6,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Padding(
                                padding: EdgeInsets.only(top: 1),
                                child: Icon(Icons.person_outline, size: 16, color: AppTheme.primary),
                              ),
                              const SizedBox(width: 6),
                              const Text(
                                'Checkout Bill Guest: ',
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.textSecondary),
                              ),
                              Flexible(
                                child: Text(
                                  _currentGuestName.isNotEmpty ? _currentGuestName : 'Guest',
                                  maxLines: 3,
                                  softWrap: true,
                                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppTheme.textPrimary),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (widget.defaultInvoiceGuestName != null &&
                                  widget.defaultInvoiceGuestName!.trim().isNotEmpty &&
                                  _currentGuestName != widget.defaultInvoiceGuestName!.trim()) ...[
                                TextButton(
                                  onPressed: _savingGuestName
                                      ? null
                                      : () => _applyGuestNameEdit(widget.defaultInvoiceGuestName!.trim()),
                                  child: const Text('Reset', style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary)),
                                ),
                                const SizedBox(width: 4),
                              ],
                              OutlinedButton.icon(
                                onPressed: () => setState(() {
                                  _guestNameController.text = _currentGuestName;
                                  _editingGuestName = true;
                                }),
                                icon: const Icon(Icons.edit_outlined, size: 14),
                                label: const Text('Edit Guest Name', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: AppTheme.primary,
                                  backgroundColor: Colors.white,
                                  side: const BorderSide(color: Color(0xFFBFDBFE)),
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    if (widget.onRegenerateWithGuestName != null &&
                        widget.onRegenerateWithInvoiceNumber != null)
                      const SizedBox(height: 8),
                    if (widget.onRegenerateWithInvoiceNumber != null)
                      _editingInvoiceNumber
                          ? Row(
                              children: [
                                const Icon(Icons.tag, size: 16, color: AppTheme.primary),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: TextField(
                                    controller: _invoiceNumberController,
                                    autofocus: true,
                                    enabled: !_savingInvoiceNumber,
                                    textInputAction: TextInputAction.done,
                                    onSubmitted: (_) => _applyInvoiceNumberEdit(),
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      fontFamily: 'monospace',
                                      color: AppTheme.textPrimary,
                                    ),
                                    decoration: const InputDecoration(
                                      hintText: 'e.g. VP-INV-0280',
                                      isDense: true,
                                      contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                      filled: true,
                                      fillColor: Colors.white,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                ElevatedButton.icon(
                                  onPressed: _savingInvoiceNumber
                                      ? null
                                      : () => _applyInvoiceNumberEdit(),
                                  icon: const Icon(Icons.check, size: 15),
                                  label: Text(
                                    _savingInvoiceNumber ? 'Saving...' : 'Update Bill No.',
                                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                                  ),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppTheme.primaryContainer,
                                    foregroundColor: Colors.white,
                                    elevation: 0,
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                TextButton(
                                  onPressed: _savingInvoiceNumber
                                      ? null
                                      : () => setState(() {
                                            _invoiceNumberController.text =
                                                _currentInvoiceNumber;
                                            _editingInvoiceNumber = false;
                                          }),
                                  child: const Text('Cancel', style: TextStyle(fontSize: 11.5, color: AppTheme.textMuted)),
                                ),
                              ],
                            )
                          : Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 10,
                              runSpacing: 6,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.receipt_long_outlined, size: 16, color: AppTheme.primary),
                                    const SizedBox(width: 6),
                                    const Text(
                                      'Bill Number: ',
                                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.textSecondary),
                                    ),
                                    Text(
                                      _currentInvoiceNumber.isNotEmpty
                                          ? _currentInvoiceNumber
                                          : 'Auto',
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w800,
                                        fontFamily: 'monospace',
                                        color: AppTheme.textPrimary,
                                      ),
                                    ),
                                  ],
                                ),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (widget.defaultInvoiceNumber != null &&
                                        widget.defaultInvoiceNumber!.trim().isNotEmpty &&
                                        _currentInvoiceNumber != widget.defaultInvoiceNumber!.trim()) ...[
                                      TextButton(
                                        onPressed: _savingInvoiceNumber
                                            ? null
                                            : () => _applyInvoiceNumberEdit(''),
                                        child: const Text('Reset Auto', style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary)),
                                      ),
                                      const SizedBox(width: 4),
                                    ],
                                    OutlinedButton.icon(
                                      onPressed: () => setState(() {
                                        _invoiceNumberController.text =
                                            _currentInvoiceNumber;
                                        _editingInvoiceNumber = true;
                                      }),
                                      icon: const Icon(Icons.edit_outlined, size: 14),
                                      label: const Text('Edit Bill No.', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: AppTheme.primary,
                                        backgroundColor: Colors.white,
                                        side: const BorderSide(color: Color(0xFFBFDBFE)),
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                      ),
                                    ),
                                  ],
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
                child: KeyedSubtree(
                  key: ValueKey(_pdfVersion),
                  child: buildPdfPreviewPane(
                    bytes: _currentBytes,
                    fileName: widget.fileName,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
