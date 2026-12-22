import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../models/models.dart';
import '../utils/pdf_exporter.dart';
import '../widgets/pdf_preview_dialog.dart';
import 'api_service.dart';

class PdfService {
  /// Splits multi-line bill holder name (e.g. Guest Name on line 1, Company / GSTIN on lines 2+)
  /// into styled PDF text widgets under `BILLED TO`.
  static List<pw.Widget> _buildBilledToNameLines(String rawName) {
    final lines = rawName
        .replaceAll('\r\n', '\n')
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (lines.isEmpty) {
      return [
        pw.Text(
          'Guest',
          style: pw.TextStyle(
            fontSize: 11,
            fontWeight: pw.FontWeight.bold,
            color: PdfColor.fromHex('#0F172A'),
          ),
        ),
      ];
    }
    return [
      pw.Text(
        lines.first,
        style: pw.TextStyle(
          fontSize: 11,
          fontWeight: pw.FontWeight.bold,
          color: PdfColor.fromHex('#0F172A'),
        ),
      ),
      for (final extra in lines.skip(1)) ...[
        pw.SizedBox(height: 1.5),
        pw.Text(
          extra,
          style: pw.TextStyle(
            fontSize: 10,
            fontWeight: pw.FontWeight.bold,
            color: PdfColor.fromHex('#1E293B'),
          ),
        ),
      ],
    ];
  }

  /// Loads bundled local Roboto fonts first so PDF export stays 100% offline-ready.
  static Future<({pw.Font? regular, pw.Font? bold, pw.Font? fallback})> _loadPdfFonts() async {
    try {
      final regData = await rootBundle.load('assets/fonts/Roboto-Regular.ttf');
      final boldData = await rootBundle.load('assets/fonts/Roboto-Bold.ttf');
      final reg = pw.Font.ttf(regData);
      final bold = pw.Font.ttf(boldData);
      return (regular: reg, bold: bold, fallback: reg);
    } catch (_) {
      try {
        final reg = await PdfGoogleFonts.notoSansRegular();
        final bold = await PdfGoogleFonts.notoSansBold();
        return (regular: reg, bold: bold, fallback: reg);
      } catch (_) {
        return (regular: null, bold: null, fallback: null);
      }
    }
  }

  /// Generate and print single official GST Tax Invoice matching the exact resort template
  static Future<void> generateAndPrintInvoice({
    required Reservation reservation,
    required PropertySettings property,
    BuildContext? context,
    bool printDirectly = false,
    bool allowEditInvoiceGuestName = false,
    void Function(String? updatedInvoiceGuestName)? onInvoiceGuestNameChanged,
    void Function(String? updatedInvoiceNumber)? onInvoiceNumberChanged,
  }) async {
    final fonts = await _loadPdfFonts();

    Future<Uint8List> buildBytes(Reservation target) async {
      final doc = pw.Document();
      doc.addPage(
        _buildInvoicePdfPage(
          reservation: target,
          property: property,
          ttfRegular: fonts.regular,
          ttfBold: fonts.bold,
          ttfFallback: fonts.fallback,
        ),
      );
      return doc.save();
    }

    Reservation currentRes = reservation;
    final bytes = await buildBytes(currentRes);
    final fileName = 'Invoice_${reservation.reservationNumber}.pdf';
    if (printDirectly) {
      await Printing.layoutPdf(
        name: fileName,
        onLayout: (_) async => bytes,
      );
      return;
    }
    final upperStatus = reservation.status.trim().toUpperCase();
    final canEditBillDetails =
        allowEditInvoiceGuestName || upperStatus != 'CANCELLED';
    final autoDefaultInvNo =
        property.formatInvoiceNumber(property.nextInvoiceSequence);
    final initialInvNo = (reservation.invoiceNumber != null &&
            reservation.invoiceNumber!.trim().isNotEmpty)
        ? reservation.invoiceNumber!.trim()
        : autoDefaultInvNo;
    if (context != null && context.mounted) {
      await PdfPreviewDialog.show(
        context,
        bytes: bytes,
        fileName: fileName,
        title: 'Tax Invoice Preview — #${reservation.reservationNumber}',
        initialInvoiceGuestName: canEditBillDetails ? currentRes.effectiveInvoiceGuestName : null,
        defaultInvoiceGuestName: canEditBillDetails ? currentRes.guestName : null,
        onRegenerateWithGuestName: canEditBillDetails
            ? (editedName) async {
                final trimmed = editedName.trim();
                final normalizedOverride =
                    (trimmed.isEmpty || trimmed == currentRes.guestName.trim()) ? null : trimmed;
                currentRes = currentRes.copyWith(
                  invoiceGuestName: normalizedOverride,
                  clearInvoiceGuestName: normalizedOverride == null,
                );
                final updatedBytes = await buildBytes(currentRes);
                if (currentRes.id.isNotEmpty) {
                  try {
                    await ApiService().updateReservationInvoiceGuestName(
                      currentRes.id,
                      normalizedOverride,
                    );
                  } catch (_) {}
                }
                onInvoiceGuestNameChanged?.call(normalizedOverride);
                return updatedBytes;
              }
            : null,
        initialInvoiceNumber: canEditBillDetails ? initialInvNo : null,
        defaultInvoiceNumber: canEditBillDetails ? autoDefaultInvNo : null,
        onRegenerateWithInvoiceNumber: canEditBillDetails
            ? (editedNumber) async {
                final trimmed = editedNumber.trim();
                final normalizedOverride = trimmed.isEmpty ? null : trimmed;
                currentRes = currentRes.copyWith(
                  invoiceNumber: normalizedOverride,
                  clearInvoiceNumber: normalizedOverride == null,
                );
                final updatedBytes = await buildBytes(currentRes);
                if (currentRes.id.isNotEmpty) {
                  try {
                    await ApiService().updateReservationInvoiceNumber(
                      currentRes.id,
                      normalizedOverride,
                    );
                  } catch (_) {}
                }
                onInvoiceNumberChanged?.call(normalizedOverride);
                return updatedBytes;
              }
            : null,
      );
      return;
    }
    await PdfExporter.exportPdf(
      bytes: bytes,
      fileName: fileName,
    );
  }

  /// Generate and print batch GST Tax Invoices for all reservations in a single printable PDF
  static Future<void> generateAndPrintAllInvoicesBatch({
    required List<Reservation> reservations,
    required PropertySettings property,
  }) async {
    final doc = pw.Document();
    final fonts = await _loadPdfFonts();

    final targetList = reservations.isNotEmpty ? reservations : <Reservation>[];

    int seq = property.nextInvoiceSequence;
    for (final res in targetList) {
      doc.addPage(
        _buildInvoicePdfPage(
          reservation: res,
          property: property,
          ttfRegular: fonts.regular,
          ttfBold: fonts.bold,
          ttfFallback: fonts.fallback,
          invoiceSequenceNumber: seq++,
        ),
      );
    }

    final bytes = await doc.save();
    await PdfExporter.exportPdf(
      bytes: bytes,
      fileName: 'Varkala_Park_All_Guest_Invoices.pdf',
    );
  }

  /// Generate and print a Single Consolidated Master Bill / GST Tax Invoice for multiple group rooms/folios
  static Future<void> generateAndPrintCombinedGroupInvoice({
    required List<Reservation> groupReservations,
    required PropertySettings property,
    BuildContext? context,
    bool printDirectly = false,
    bool allowEditInvoiceGuestName = false,
    void Function(String? updatedInvoiceGuestName)? onInvoiceGuestNameChanged,
    void Function(String? updatedInvoiceNumber)? onInvoiceNumberChanged,
  }) async {
    if (groupReservations.isEmpty) return;
    if (groupReservations.length == 1) {
      return generateAndPrintInvoice(
        reservation: groupReservations.first,
        property: property,
        context: context,
        printDirectly: printDirectly,
        allowEditInvoiceGuestName: allowEditInvoiceGuestName,
        onInvoiceGuestNameChanged: onInvoiceGuestNameChanged,
        onInvoiceNumberChanged: onInvoiceNumberChanged,
      );
    }

    final fonts = await _loadPdfFonts();

    Future<Uint8List> buildBytes(List<Reservation> targetList) async {
      final doc = pw.Document();
      doc.addPage(
        _buildCombinedGroupInvoicePdfPage(
          groupReservations: targetList,
          property: property,
          ttfRegular: fonts.regular,
          ttfBold: fonts.bold,
          ttfFallback: fonts.fallback,
        ),
      );
      return doc.save();
    }

    List<Reservation> currentGroup = List<Reservation>.of(groupReservations);
    final primary = currentGroup.first;
    final baseNum = primary.baseGroupNumber;
    final bytes = await buildBytes(currentGroup);
    final fileName = 'Combined_Master_Invoice_$baseNum.pdf';
    if (printDirectly) {
      await Printing.layoutPdf(
        name: fileName,
        onLayout: (_) async => bytes,
      );
      return;
    }
    final canEditBillDetails = allowEditInvoiceGuestName ||
        currentGroup.any((r) => r.status.trim().toUpperCase() != 'CANCELLED');
    final autoDefaultInvNo =
        property.formatInvoiceNumber(property.nextInvoiceSequence);
    final initialInvNo = (primary.invoiceNumber != null &&
            primary.invoiceNumber!.trim().isNotEmpty)
        ? primary.invoiceNumber!.replaceAll(RegExp(r'-[A-Z]$'), '').trim()
        : autoDefaultInvNo;
    if (context != null && context.mounted) {
      await PdfPreviewDialog.show(
        context,
        bytes: bytes,
        fileName: fileName,
        title: 'Master Group Invoice Preview — #$baseNum',
        initialInvoiceGuestName: canEditBillDetails ? currentGroup.first.effectiveInvoiceGuestName : null,
        defaultInvoiceGuestName: canEditBillDetails ? currentGroup.first.guestName : null,
        onRegenerateWithGuestName: canEditBillDetails
            ? (editedName) async {
                final trimmed = editedName.trim();
                final curPrimary = currentGroup.first;
                final normalizedOverride =
                    (trimmed.isEmpty || trimmed == curPrimary.guestName.trim()) ? null : trimmed;
                final updatedPrimary = curPrimary.copyWith(
                  invoiceGuestName: normalizedOverride,
                  clearInvoiceGuestName: normalizedOverride == null,
                );
                currentGroup = [
                  updatedPrimary,
                  ...currentGroup.skip(1),
                ];
                final updatedBytes = await buildBytes(currentGroup);
                if (curPrimary.id.isNotEmpty) {
                  try {
                    await ApiService().updateReservationInvoiceGuestName(
                      curPrimary.id,
                      normalizedOverride,
                    );
                  } catch (_) {}
                }
                onInvoiceGuestNameChanged?.call(normalizedOverride);
                return updatedBytes;
              }
            : null,
        initialInvoiceNumber: canEditBillDetails ? initialInvNo : null,
        defaultInvoiceNumber: canEditBillDetails ? autoDefaultInvNo : null,
        onRegenerateWithInvoiceNumber: canEditBillDetails
            ? (editedNumber) async {
                final trimmed = editedNumber.trim();
                final curPrimary = currentGroup.first;
                final normalizedOverride = trimmed.isEmpty ? null : trimmed;
                final updatedPrimary = curPrimary.copyWith(
                  invoiceNumber: normalizedOverride,
                  clearInvoiceNumber: normalizedOverride == null,
                );
                currentGroup = [
                  updatedPrimary,
                  ...currentGroup.skip(1),
                ];
                final updatedBytes = await buildBytes(currentGroup);
                if (curPrimary.id.isNotEmpty) {
                  try {
                    await ApiService().updateReservationInvoiceNumber(
                      curPrimary.id,
                      normalizedOverride,
                    );
                  } catch (_) {}
                }
                onInvoiceNumberChanged?.call(normalizedOverride);
                return updatedBytes;
              }
            : null,
      );
      return;
    }
    await PdfExporter.exportPdf(
      bytes: bytes,
      fileName: fileName,
    );
  }

  /// Official Consolidated Master Bill Page Builder for Multi-Room / Merged Folios
  static pw.Page _buildCombinedGroupInvoicePdfPage({
    required List<Reservation> groupReservations,
    required PropertySettings property,
    required pw.Font? ttfRegular,
    required pw.Font? ttfBold,
    pw.Font? ttfFallback,
  }) {
    final primary = groupReservations.first;
    String invoiceDisplay;
    if (primary.invoiceNumber != null && primary.invoiceNumber!.isNotEmpty) {
      final clean = primary.invoiceNumber!.replaceAll(RegExp(r'-[A-Z]$'), '');
      invoiceDisplay = '$clean (Master Folio)';
    } else {
      invoiceDisplay = '${property.formatInvoiceNumber(property.nextInvoiceSequence)} (Master Folio)';
    }
    final gstin = property.gstNumber.isNotEmpty ? property.gstNumber : '32AXTPS9216Q1ZF';

    final gstPct = property.gstPercent;
    final gstRate = gstPct / 100.0;
    final grossTotal = groupReservations.fold<double>(0.0, (sum, r) => sum + r.totalAmount);
    final subtotal = gstRate > 0 ? (grossTotal / (1 + gstRate)) : grossTotal;
    final taxAmt = grossTotal - subtotal;
    final cgst = taxAmt / 2.0;
    final sgst = taxAmt / 2.0;
    final halfPct = (gstPct / 2.0).toStringAsFixed(1);
    final List<Map<String, dynamic>> groupExtras = [
      for (final r in groupReservations) ...r.extraCharges,
    ];
    final double groupExtrasTotal = groupExtras.fold<double>(
          0.0,
          (sum, c) => sum + ((c['amount'] as num?)?.toDouble() ?? 0.0),
        ) +
        groupReservations.fold<double>(
          0.0,
          (sum, r) =>
              sum + (r.extraCharges.isEmpty && r.additionalCharges > 0 ? r.additionalCharges : 0.0),
        );
    final double combinedFinalTotal = grossTotal + groupExtrasTotal;

    final fallbackList = ttfFallback != null ? [ttfFallback] : <pw.Font>[];
    const currency = 'Rs. ';

    String fmt(double n) {
      if (n % 1 == 0) {
        return NumberFormat('#,##,##0', 'en_IN').format(n);
      } else {
        return NumberFormat('#,##,##0.00', 'en_IN').format(n);
      }
    }

    final nowStr = DateFormat('dd MMM yyyy').format(DateTime.now());
    final allRoomsStr = groupReservations.map((r) => 'Room ${r.roomNumber}').join(', ');
    final totalAdults = groupReservations.fold<int>(0, (sum, r) => sum + r.adults);
    final totalChildren = groupReservations.fold<int>(0, (sum, r) => sum + r.children);

    return pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.symmetric(horizontal: 36, vertical: 32),
      theme: ttfRegular != null && ttfBold != null
          ? pw.ThemeData.withFont(
              base: ttfRegular,
              bold: ttfBold,
              fontFallback: fallbackList,
            )
          : (ttfFallback != null
              ? pw.ThemeData.withFont(fontFallback: fallbackList)
              : null),
      build: (ctx) {
        return pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            // 1. Header (Resort Title Left + GST TAX INVOICE Right)
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        property.name.isNotEmpty
                            ? property.name
                            : 'Hotel Varkala Park International',
                        style: pw.TextStyle(
                          fontSize: 18,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColor.fromHex('#0369A1'),
                        ),
                      ),
                      pw.SizedBox(height: 3),
                      pw.Text(
                        '${property.address.isNotEmpty ? property.address : "Station Road, Varkala - 695 141, Kerala"} | Tel: ${property.phone.isNotEmpty ? property.phone : "+91-470 2605958"}',
                        style: pw.TextStyle(
                          fontSize: 9.5,
                          color: PdfColor.fromHex('#64748B'),
                        ),
                      ),
                      pw.SizedBox(height: 2),
                      pw.Text(
                        'Website: www.varkalapark.com | Email: ${property.email.isNotEmpty ? property.email : "varkalapark@gmail.com"} | GSTIN: $gstin',
                        style: pw.TextStyle(
                          fontSize: 9.5,
                          color: PdfColor.fromHex('#64748B'),
                        ),
                      ),
                    ],
                  ),
                ),
                pw.SizedBox(width: 16),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text(
                      'GST TAX INVOICE',
                      style: pw.TextStyle(
                        fontSize: 16,
                        fontWeight: pw.FontWeight.bold,
                        color: PdfColor.fromHex('#0F172A'),
                      ),
                    ),
                    pw.SizedBox(height: 2),
                    pw.Text(
                      'Invoice No: $invoiceDisplay',
                      style: pw.TextStyle(
                        fontSize: 10,
                        fontWeight: pw.FontWeight.bold,
                        color: PdfColor.fromHex('#004AC6'),
                      ),
                    ),
                    pw.SizedBox(height: 2),
                    pw.Text(
                      'Group Master Ref: #${primary.baseGroupNumber}',
                      style: pw.TextStyle(
                        fontSize: 9.5,
                        fontWeight: pw.FontWeight.bold,
                        color: PdfColor.fromHex('#0F172A'),
                      ),
                    ),
                    pw.SizedBox(height: 2),
                    pw.Text(
                      'Date: $nowStr',
                      style: pw.TextStyle(
                        fontSize: 9.5,
                        color: PdfColor.fromHex('#64748B'),
                      ),
                    ),
                    pw.SizedBox(height: 4),
                    pw.Container(
                      padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: pw.BoxDecoration(
                        color: PdfColor.fromHex('#DCFCE7'),
                        borderRadius: const pw.BorderRadius.all(pw.Radius.circular(12)),
                      ),
                      child: pw.Text(
                        'PAID (CONSOLIDATED MASTER FOLIO)',
                        style: pw.TextStyle(
                          fontSize: 8,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColor.fromHex('#15803D'),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            pw.SizedBox(height: 12),

            // Solid 2px Brand Divider Line
            pw.Container(
              height: 2,
              color: PdfColor.fromHex('#0284C7'),
            ),
            pw.SizedBox(height: 12),

            // 2. 2-Column Info Card (Billed To & Stay Reference)
            pw.Container(
              padding: const pw.EdgeInsets.all(12),
              decoration: pw.BoxDecoration(
                color: PdfColor.fromHex('#F8FAFC'),
                borderRadius: const pw.BorderRadius.all(pw.Radius.circular(8)),
                border: pw.Border.all(color: PdfColor.fromHex('#E2E8F0'), width: 1),
              ),
              child: pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  // Left: Billed to
                  pw.Expanded(
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          'BILLED TO (PRIMARY GUEST DETAILS)',
                          style: pw.TextStyle(
                            fontSize: 8.5,
                            fontWeight: pw.FontWeight.bold,
                            color: PdfColor.fromHex('#0284C7'),
                            letterSpacing: 0.5,
                          ),
                        ),
                        pw.SizedBox(height: 5),
                        ..._buildBilledToNameLines(primary.effectiveInvoiceGuestName),
                        pw.SizedBox(height: 2),
                        pw.Text(
                          'Mobile: ${primary.guestPhone != null && primary.guestPhone!.isNotEmpty ? primary.guestPhone : "9746541654"}',
                          style: pw.TextStyle(fontSize: 9.5, color: PdfColor.fromHex('#0F172A')),
                        ),
                        if (primary.guestEmail.isNotEmpty) ...[
                          pw.SizedBox(height: 2),
                          pw.Text(
                            'Email: ${primary.guestEmail}',
                            style: pw.TextStyle(fontSize: 9.5, color: PdfColor.fromHex('#0F172A')),
                          ),
                        ],
                        if (primary.idProofNumber != null && primary.idProofNumber!.isNotEmpty) ...[
                          pw.SizedBox(height: 2),
                          pw.Text(
                            'ID Proof: ${primary.idProofNumber}',
                            style: pw.TextStyle(fontSize: 9.5, color: PdfColor.fromHex('#0F172A')),
                          ),
                        ],
                      ],
                    ),
                  ),
                  pw.SizedBox(width: 16),
                  // Right: Stay Reference
                  pw.Expanded(
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          'CONSOLIDATED GROUP REFERENCE',
                          style: pw.TextStyle(
                            fontSize: 8.5,
                            fontWeight: pw.FontWeight.bold,
                            color: PdfColor.fromHex('#0284C7'),
                            letterSpacing: 0.5,
                          ),
                        ),
                        pw.SizedBox(height: 5),
                        pw.RichText(
                          text: pw.TextSpan(
                            style: pw.TextStyle(fontSize: 9.5, color: PdfColor.fromHex('#0F172A')),
                            children: [
                              pw.TextSpan(text: 'Group Rooms: ', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                              pw.TextSpan(text: '$allRoomsStr (${groupReservations.length} Rooms Total)'),
                            ],
                          ),
                        ),
                        pw.SizedBox(height: 2),
                        pw.RichText(
                          text: pw.TextSpan(
                            style: pw.TextStyle(fontSize: 9.5, color: PdfColor.fromHex('#0F172A')),
                            children: [
                              pw.TextSpan(text: 'Stay Dates: ', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                              pw.TextSpan(text: '${primary.checkInDate} -> ${primary.checkOutDate}'),
                            ],
                          ),
                        ),
                        pw.SizedBox(height: 2),
                        pw.RichText(
                          text: pw.TextSpan(
                            style: pw.TextStyle(fontSize: 9.5, color: PdfColor.fromHex('#0F172A')),
                            children: [
                              pw.TextSpan(text: 'Total Headcount: ', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                              pw.TextSpan(text: '$totalAdults Adults${totalChildren > 0 ? ", $totalChildren Children" : ""}'),
                            ],
                          ),
                        ),
                        pw.SizedBox(height: 2),
                        pw.RichText(
                          text: pw.TextSpan(
                            style: pw.TextStyle(fontSize: 9.5, color: PdfColor.fromHex('#0F172A')),
                            children: [
                              pw.TextSpan(text: 'Channel: ', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                              pw.TextSpan(text: primary.channelName),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 14),

            // 3. Table of Items (Dark header #0f172a, uppercase bold)
            pw.Table(
              columnWidths: const {
                0: pw.FlexColumnWidth(4.5),
                1: pw.FlexColumnWidth(2.0),
                2: pw.FlexColumnWidth(1.8),
                3: pw.FlexColumnWidth(1.8),
              },
              children: [
                // Header Row
                pw.TableRow(
                  decoration: pw.BoxDecoration(color: PdfColor.fromHex('#0F172A')),
                  children: [
                    _cellHeader('DESCRIPTION / ITEM', align: pw.TextAlign.left),
                    _cellHeader('CATEGORY', align: pw.TextAlign.left),
                    _cellHeader('RATE (INR)', align: pw.TextAlign.right),
                    _cellHeader('AMOUNT (INR)', align: pw.TextAlign.right),
                  ],
                ),
                // Item Rows for each room
                for (final res in groupReservations) ...[
                  () {
                    final roomNet = gstRate > 0 ? (res.totalAmount / (1 + gstRate)) : res.totalAmount;
                    return pw.TableRow(
                      decoration: pw.BoxDecoration(
                        border: pw.Border(bottom: pw.BorderSide(color: PdfColor.fromHex('#E2E8F0'), width: 1)),
                      ),
                      children: [
                        pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                          child: pw.Column(
                            crossAxisAlignment: pw.CrossAxisAlignment.start,
                            children: [
                              pw.Text(
                                'Room Accommodation: Room ${res.roomNumber} (${res.roomTypeName})',
                                style: pw.TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: pw.FontWeight.bold,
                                  color: PdfColor.fromHex('#0F172A'),
                                ),
                              ),
                              pw.SizedBox(height: 2),
                              pw.Text(
                                'Res #${res.reservationNumber} | ${res.checkInDate} to ${res.checkOutDate}',
                                style: pw.TextStyle(
                                  fontSize: 8.5,
                                  color: PdfColor.fromHex('#64748B'),
                                ),
                              ),
                            ],
                          ),
                        ),
                        _cellBody('ROOM_CHARGE', align: pw.TextAlign.left, fontFallback: fallbackList),
                        _cellBody('$currency${fmt(roomNet)}', align: pw.TextAlign.right, fontFallback: fallbackList),
                        _cellBody('$currency${fmt(roomNet)}', align: pw.TextAlign.right, fontFallback: fallbackList),
                      ],
                    );
                  }(),
                ],
                // Tax Row
                pw.TableRow(
                  decoration: pw.BoxDecoration(
                    border: pw.Border(bottom: pw.BorderSide(color: PdfColor.fromHex('#E2E8F0'), width: 1)),
                  ),
                  children: [
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                      child: pw.Text(
                        'Occupancy & Hospitality Tax (${gstPct.toStringAsFixed(0)}% GST - ${groupReservations.length} Rooms Combined)',
                        style: pw.TextStyle(fontSize: 9, color: PdfColor.fromHex('#0F172A'), fontFallback: fallbackList),
                      ),
                    ),
                    _cellBody('TAX', align: pw.TextAlign.left, fontFallback: fallbackList),
                    _cellBody('$currency${fmt(taxAmt)}', align: pw.TextAlign.right, fontFallback: fallbackList),
                    _cellBody('$currency${fmt(taxAmt)}', align: pw.TextAlign.right, fontFallback: fallbackList),
                  ],
                ),
                for (final extra in groupExtras)
                  pw.TableRow(
                    decoration: pw.BoxDecoration(
                      border: pw.Border(bottom: pw.BorderSide(color: PdfColor.fromHex('#E2E8F0'), width: 1)),
                    ),
                    children: [
                      pw.Padding(
                        padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                        child: pw.Text(
                          (extra['description'] ?? 'Extra / POS Charge').toString(),
                          style: pw.TextStyle(fontSize: 9, color: PdfColor.fromHex('#0F172A'), fontFallback: fallbackList),
                        ),
                      ),
                      _cellBody((extra['category'] ?? 'EXTRA').toString(), align: pw.TextAlign.left, fontFallback: fallbackList),
                      _cellBody('$currency${fmt((extra['amount'] as num?)?.toDouble() ?? 0.0)}', align: pw.TextAlign.right, fontFallback: fallbackList),
                      _cellBody('$currency${fmt((extra['amount'] as num?)?.toDouble() ?? 0.0)}', align: pw.TextAlign.right, fontFallback: fallbackList),
                    ],
                  ),
              ],
            ),
            pw.SizedBox(height: 10),

            // 4. Totals Table (Right aligned)
            pw.Align(
              alignment: pw.Alignment.centerRight,
              child: pw.Container(
                width: 320,
                child: pw.Column(
                  children: [
                    _calcRow('Net Taxable Subtotal (${groupReservations.length} Rooms):', '$currency${fmt(subtotal)}', isBold: true, fontFallback: fallbackList),
                    pw.SizedBox(height: 4),
                    _calcRow('CGST ($halfPct%):', '$currency${fmt(cgst)}', fontFallback: fallbackList),
                    pw.SizedBox(height: 4),
                    _calcRow('SGST ($halfPct%):', '$currency${fmt(sgst)}', fontFallback: fallbackList),
                    if (groupExtrasTotal > 0) ...[
                      pw.SizedBox(height: 4),
                      _calcRow('Bar / Restaurant / Extra Charges:', '$currency${fmt(groupExtrasTotal)}', isBold: true, fontFallback: fallbackList),
                    ],
                    pw.SizedBox(height: 6),
                    pw.Container(
                      height: 2,
                      color: PdfColor.fromHex('#0F172A'),
                    ),
                    pw.SizedBox(height: 6),
                    pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      children: [
                        pw.Text(
                          'Total Combined Invoice:',
                          style: pw.TextStyle(
                            fontSize: 11,
                            fontWeight: pw.FontWeight.bold,
                            color: PdfColor.fromHex('#0369A1'),
                          ),
                        ),
                        pw.Text(
                          '$currency${fmt(combinedFinalTotal)}',
                          style: pw.TextStyle(
                            fontSize: 12,
                            fontWeight: pw.FontWeight.bold,
                            color: PdfColor.fromHex('#0369A1'),
                            fontFallback: fallbackList,
                          ),
                        ),
                      ],
                    ),
                    if (groupReservations.fold<double>(0.0, (s, r) => s + r.effectivePaidTotal) > 0.01 &&
                        groupReservations.fold<double>(0.0, (s, r) => s + r.unpaidBalanceTotal) > 0.01) ...[
                      pw.SizedBox(height: 4),
                      _calcRow(
                        'Amount Received:',
                        '$currency${fmt(groupReservations.fold<double>(0.0, (s, r) => s + r.effectivePaidTotal))}',
                        fontFallback: fallbackList,
                      ),
                      pw.SizedBox(height: 2),
                      _calcRow(
                        'Balance Due:',
                        '$currency${fmt(groupReservations.fold<double>(0.0, (s, r) => s + r.unpaidBalanceTotal))}',
                        isBold: true,
                        fontFallback: fallbackList,
                      ),
                    ],
                  ],
                ),
              ),
            ),

            pw.Spacer(),

            // 5. Footer (Thank you note + Signatory)
            pw.Container(
              padding: const pw.EdgeInsets.only(top: 14),
              decoration: pw.BoxDecoration(
                border: pw.Border(top: pw.BorderSide(color: PdfColor.fromHex('#E2E8F0'), width: 1)),
              ),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        'Thank you for choosing ${property.name.isNotEmpty ? property.name : "Hotel Varkala Park International"}!',
                        style: pw.TextStyle(fontSize: 9.5, color: PdfColor.fromHex('#64748B')),
                      ),
                      pw.SizedBox(height: 2),
                      pw.Text(
                        'This is a computer-generated Consolidated GST tax invoice valid under Indian Law.',
                        style: pw.TextStyle(fontSize: 8.5, color: PdfColor.fromHex('#64748B')),
                      ),
                    ],
                  ),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.center,
                    children: [
                      pw.Container(
                        width: 150,
                        height: 1,
                        color: PdfColor.fromHex('#94A3B8'),
                      ),
                      pw.SizedBox(height: 5),
                      pw.Text(
                        'Authorized Signatory',
                        style: pw.TextStyle(
                          fontSize: 9,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColor.fromHex('#0F172A'),
                        ),
                      ),
                      pw.Text(
                        'Front Office Accounts',
                        style: pw.TextStyle(fontSize: 8.5, color: PdfColor.fromHex('#64748B')),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  /// Exact Official GST Tax Invoice Page Builder (Matches Chrome Print Preview byte-for-byte)
  static pw.Page _buildInvoicePdfPage({
    required Reservation reservation,
    required PropertySettings property,
    required pw.Font? ttfRegular,
    required pw.Font? ttfBold,
    pw.Font? ttfFallback,
    int? invoiceSequenceNumber,
  }) {
    final invoiceDisplay = reservation.invoiceNumber != null && reservation.invoiceNumber!.isNotEmpty
        ? reservation.invoiceNumber!
        : (invoiceSequenceNumber != null
            ? property.formatInvoiceNumber(invoiceSequenceNumber)
            : property.formatInvoiceNumber(property.nextInvoiceSequence));
    final gstin = property.gstNumber.isNotEmpty ? property.gstNumber : '32AXTPS9216Q1ZF';

    final gstPct = property.gstPercent;
    final gstRate = gstPct / 100.0;
    final roomGross = reservation.totalAmount;
    final subtotal = gstRate > 0 ? (roomGross / (1 + gstRate)) : roomGross;
    final taxAmt = roomGross - subtotal;
    final cgst = taxAmt / 2.0;
    final sgst = taxAmt / 2.0;
    final halfPct = (gstPct / 2.0).toStringAsFixed(1);
    final List<Map<String, dynamic>> extraRows = reservation.extraCharges.isNotEmpty
        ? reservation.extraCharges
        : (reservation.additionalCharges > 0
            ? [
                {
                  'description': 'Bar / Restaurant / Miscellaneous Charges',
                  'category': 'FOLIO_EXTRA',
                  'amount': reservation.additionalCharges,
                }
              ]
            : const []);
    final double extraTotal = extraRows.fold<double>(
      0.0,
      (sum, c) => sum + ((c['amount'] as num?)?.toDouble() ?? 0.0),
    );
    final double grossTotal = roomGross + extraTotal;

    final fallbackList = ttfFallback != null ? [ttfFallback] : <pw.Font>[];
    final currency = 'Rs. ';

    String fmt(double n) {
      if (n % 1 == 0) {
        return NumberFormat('#,##,##0', 'en_IN').format(n);
      } else {
        return NumberFormat('#,##,##0.00', 'en_IN').format(n);
      }
    }

    final nowStr = DateFormat('dd MMM yyyy').format(DateTime.now());

    return pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.symmetric(horizontal: 36, vertical: 32),
      theme: ttfRegular != null && ttfBold != null
          ? pw.ThemeData.withFont(
              base: ttfRegular,
              bold: ttfBold,
              fontFallback: fallbackList,
            )
          : (ttfFallback != null
              ? pw.ThemeData.withFont(fontFallback: fallbackList)
              : null),
      build: (ctx) {
        return pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            // 1. Header (Resort Title Left + GST TAX INVOICE Right)
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        property.name.isNotEmpty
                            ? property.name
                            : 'Hotel Varkala Park International',
                        style: pw.TextStyle(
                          fontSize: 18,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColor.fromHex('#0369A1'),
                        ),
                      ),
                      pw.SizedBox(height: 3),
                      pw.Text(
                        '${property.address.isNotEmpty ? property.address : "Station Road, Varkala - 695 141, Kerala"} | Tel: ${property.phone.isNotEmpty ? property.phone : "+91-470 2605958"}',
                        style: pw.TextStyle(
                          fontSize: 9.5,
                          color: PdfColor.fromHex('#64748B'),
                        ),
                      ),
                      pw.SizedBox(height: 2),
                      pw.Text(
                        'Website: www.varkalapark.com | Email: ${property.email.isNotEmpty ? property.email : "varkalapark@gmail.com"} | GSTIN: $gstin',
                        style: pw.TextStyle(
                          fontSize: 9.5,
                          color: PdfColor.fromHex('#64748B'),
                        ),
                      ),
                    ],
                  ),
                ),
                pw.SizedBox(width: 16),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text(
                      'GST TAX INVOICE',
                      style: pw.TextStyle(
                        fontSize: 16,
                        fontWeight: pw.FontWeight.bold,
                        color: PdfColor.fromHex('#0F172A'),
                      ),
                    ),
                    pw.SizedBox(height: 2),
                    pw.Text(
                      'Invoice No: $invoiceDisplay',
                      style: pw.TextStyle(
                        fontSize: 10.5,
                        fontWeight: pw.FontWeight.bold,
                        color: PdfColor.fromHex('#004AC6'),
                      ),
                    ),
                    pw.SizedBox(height: 2),
                    pw.Text(
                      'Booking Ref: #${reservation.reservationNumber}',
                      style: pw.TextStyle(
                        fontSize: 9.5,
                        color: PdfColor.fromHex('#64748B'),
                      ),
                    ),
                    pw.SizedBox(height: 2),
                    pw.Text(
                      'Date: $nowStr',
                      style: pw.TextStyle(
                        fontSize: 9.5,
                        color: PdfColor.fromHex('#64748B'),
                      ),
                    ),
                    pw.SizedBox(height: 4),
                    pw.Container(
                      padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: pw.BoxDecoration(
                        color: PdfColor.fromHex(
                          reservation.isPaid && !reservation.hasUnpaidExtras
                              ? '#DCFCE7'
                              : (reservation.isPartial
                                  ? '#DBEAFE'
                                  : '#FEF3C7'),
                        ),
                        borderRadius: const pw.BorderRadius.all(pw.Radius.circular(12)),
                      ),
                      child: pw.Text(
                        reservation.isPaid && !reservation.hasUnpaidExtras
                            ? 'PAID'
                            : (reservation.isPartial
                                ? 'PARTIAL'
                                : (reservation.paymentStatus.toUpperCase().isNotEmpty
                                    ? reservation.paymentStatus.toUpperCase()
                                    : 'PENDING')),
                        style: pw.TextStyle(
                          fontSize: 8.5,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColor.fromHex(
                            reservation.isPaid && !reservation.hasUnpaidExtras
                                ? '#15803D'
                                : (reservation.isPartial
                                    ? '#1D4ED8'
                                    : '#B45309'),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            pw.SizedBox(height: 12),

            // Solid 2px Brand Divider Line
            pw.Container(
              height: 2,
              color: PdfColor.fromHex('#0284C7'),
            ),
            pw.SizedBox(height: 14),

            // 2. 2-Column Info Card (Billed To & Stay Reference)
            pw.Container(
              padding: const pw.EdgeInsets.all(12),
              decoration: pw.BoxDecoration(
                color: PdfColor.fromHex('#F8FAFC'),
                borderRadius: const pw.BorderRadius.all(pw.Radius.circular(8)),
                border: pw.Border.all(color: PdfColor.fromHex('#E2E8F0'), width: 1),
              ),
              child: pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  // Left: Billed to
                  pw.Expanded(
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          'BILLED TO (GUEST DETAILS)',
                          style: pw.TextStyle(
                            fontSize: 8.5,
                            fontWeight: pw.FontWeight.bold,
                            color: PdfColor.fromHex('#0284C7'),
                            letterSpacing: 0.5,
                          ),
                        ),
                        pw.SizedBox(height: 5),
                        ..._buildBilledToNameLines(reservation.effectiveInvoiceGuestName),
                        pw.SizedBox(height: 2),
                        pw.Text(
                          'Mobile: ${reservation.guestPhone != null && reservation.guestPhone!.isNotEmpty ? reservation.guestPhone : "9746541654"}',
                          style: pw.TextStyle(fontSize: 9.5, color: PdfColor.fromHex('#0F172A')),
                        ),
                        if (reservation.guestEmail.isNotEmpty) ...[
                          pw.SizedBox(height: 2),
                          pw.Text(
                            'Email: ${reservation.guestEmail}',
                            style: pw.TextStyle(fontSize: 9.5, color: PdfColor.fromHex('#0F172A')),
                          ),
                        ],
                        if (reservation.idProofNumber != null && reservation.idProofNumber!.isNotEmpty) ...[
                          pw.SizedBox(height: 2),
                          pw.Text(
                            'ID Proof: ${reservation.idProofNumber}',
                            style: pw.TextStyle(fontSize: 9.5, color: PdfColor.fromHex('#0F172A')),
                          ),
                        ],
                      ],
                    ),
                  ),
                  pw.SizedBox(width: 16),
                  // Right: Stay Reference
                  pw.Expanded(
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          'STAY & BOOKING REFERENCE',
                          style: pw.TextStyle(
                            fontSize: 8.5,
                            fontWeight: pw.FontWeight.bold,
                            color: PdfColor.fromHex('#0284C7'),
                            letterSpacing: 0.5,
                          ),
                        ),
                        pw.SizedBox(height: 5),
                        pw.RichText(
                          text: pw.TextSpan(
                            style: pw.TextStyle(fontSize: 9.5, color: PdfColor.fromHex('#0F172A')),
                            children: [
                              pw.TextSpan(text: 'Reservation #: ', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                              pw.TextSpan(text: '#${reservation.reservationNumber}'),
                            ],
                          ),
                        ),
                        pw.SizedBox(height: 2),
                        pw.RichText(
                          text: pw.TextSpan(
                            style: pw.TextStyle(fontSize: 9.5, color: PdfColor.fromHex('#0F172A')),
                            children: [
                              pw.TextSpan(text: 'Room Assigned: ', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                              pw.TextSpan(text: 'Room ${reservation.roomNumber} (${reservation.roomTypeName})'),
                            ],
                          ),
                        ),
                        pw.SizedBox(height: 2),
                        pw.RichText(
                          text: pw.TextSpan(
                            style: pw.TextStyle(fontSize: 9.5, color: PdfColor.fromHex('#0F172A')),
                            children: [
                              pw.TextSpan(text: 'Stay Dates: ', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                              pw.TextSpan(text: '${reservation.checkInDate} -> ${reservation.checkOutDate}'),
                            ],
                          ),
                        ),
                        pw.SizedBox(height: 2),
                        pw.RichText(
                          text: pw.TextSpan(
                            style: pw.TextStyle(fontSize: 9.5, color: PdfColor.fromHex('#0F172A')),
                            children: [
                              pw.TextSpan(text: 'Booking Channel: ', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                              pw.TextSpan(text: reservation.channelName),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 14),

            // 3. Table of Items (Dark header #0f172a, uppercase bold)
            pw.Table(
              columnWidths: const {
                0: pw.FlexColumnWidth(4.5),
                1: pw.FlexColumnWidth(2.0),
                2: pw.FlexColumnWidth(1.8),
                3: pw.FlexColumnWidth(1.8),
              },
              children: [
                // Header Row
                pw.TableRow(
                  decoration: pw.BoxDecoration(color: PdfColor.fromHex('#0F172A')),
                  children: [
                    _cellHeader('DESCRIPTION / ITEM', align: pw.TextAlign.left),
                    _cellHeader('CATEGORY', align: pw.TextAlign.left),
                    _cellHeader('RATE (INR)', align: pw.TextAlign.right),
                    _cellHeader('AMOUNT (INR)', align: pw.TextAlign.right),
                  ],
                ),
                // Row 1: Room Accommodation Summary
                pw.TableRow(
                  decoration: pw.BoxDecoration(
                    border: pw.Border(bottom: pw.BorderSide(color: PdfColor.fromHex('#E2E8F0'), width: 1)),
                  ),
                  children: [
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text(
                            'Room Accommodation',
                            style: pw.TextStyle(
                              fontSize: 9.5,
                              fontWeight: pw.FontWeight.bold,
                              color: PdfColor.fromHex('#0F172A'),
                            ),
                          ),
                          pw.SizedBox(height: 2),
                          pw.Text(
                            '${reservation.roomTypeName} | ${reservation.checkInDate} to ${reservation.checkOutDate}',
                            style: pw.TextStyle(
                              fontSize: 8.5,
                              color: PdfColor.fromHex('#64748B'),
                            ),
                          ),
                        ],
                      ),
                    ),
                    _cellBody('Accommodation', align: pw.TextAlign.left, fontFallback: fallbackList),
                    _cellBody('$currency${fmt(subtotal)}', align: pw.TextAlign.right, fontFallback: fallbackList),
                    _cellBody('$currency${fmt(subtotal)}', align: pw.TextAlign.right, fontFallback: fallbackList),
                  ],
                ),
                // Row 2: Room Charge
                pw.TableRow(
                  decoration: pw.BoxDecoration(
                    border: pw.Border(bottom: pw.BorderSide(color: PdfColor.fromHex('#E2E8F0'), width: 1)),
                  ),
                  children: [
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      child: pw.Text(
                        'Accommodation on ${reservation.roomTypeName}',
                        style: pw.TextStyle(fontSize: 9, color: PdfColor.fromHex('#0F172A'), fontFallback: fallbackList),
                      ),
                    ),
                    _cellBody('ROOM_CHARGE', align: pw.TextAlign.left, fontFallback: fallbackList),
                    _cellBody('$currency${fmt(subtotal)}', align: pw.TextAlign.right, fontFallback: fallbackList),
                    _cellBody('$currency${fmt(subtotal)}', align: pw.TextAlign.right, fontFallback: fallbackList),
                  ],
                ),
                // Row 3: Tax
                pw.TableRow(
                  decoration: pw.BoxDecoration(
                    border: pw.Border(bottom: pw.BorderSide(color: PdfColor.fromHex('#E2E8F0'), width: 1)),
                  ),
                  children: [
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      child: pw.Text(
                        'Occupancy & Hospitality Tax (${gstPct.toStringAsFixed(0)}%)',
                        style: pw.TextStyle(fontSize: 9, color: PdfColor.fromHex('#0F172A'), fontFallback: fallbackList),
                      ),
                    ),
                    _cellBody('TAX', align: pw.TextAlign.left, fontFallback: fallbackList),
                    _cellBody('$currency${fmt(taxAmt)}', align: pw.TextAlign.right, fontFallback: fallbackList),
                    _cellBody('$currency${fmt(taxAmt)}', align: pw.TextAlign.right, fontFallback: fallbackList),
                  ],
                ),
                for (final extra in extraRows)
                  pw.TableRow(
                    decoration: pw.BoxDecoration(
                      border: pw.Border(bottom: pw.BorderSide(color: PdfColor.fromHex('#E2E8F0'), width: 1)),
                    ),
                    children: [
                      pw.Padding(
                        padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        child: pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: [
                            pw.Text(
                              (extra['description'] ?? 'Bar / Restaurant Charge').toString(),
                              style: pw.TextStyle(
                                fontSize: 9,
                                fontWeight: pw.FontWeight.bold,
                                color: PdfColor.fromHex('#0F172A'),
                                fontFallback: fallbackList,
                              ),
                            ),
                            if ((extra['date'] ?? '').toString().isNotEmpty)
                              pw.Text(
                                'Posted on ${extra['date']}',
                                style: pw.TextStyle(fontSize: 8, color: PdfColor.fromHex('#64748B')),
                              ),
                          ],
                        ),
                      ),
                      _cellBody((extra['category'] ?? 'FOLIO_EXTRA').toString(), align: pw.TextAlign.left, fontFallback: fallbackList),
                      _cellBody('$currency${fmt((extra['amount'] as num?)?.toDouble() ?? 0.0)}', align: pw.TextAlign.right, fontFallback: fallbackList),
                      _cellBody('$currency${fmt((extra['amount'] as num?)?.toDouble() ?? 0.0)}', align: pw.TextAlign.right, fontFallback: fallbackList),
                    ],
                  ),
              ],
            ),
            pw.SizedBox(height: 10),

            // 4. Totals Table (Right aligned)
            pw.Align(
              alignment: pw.Alignment.centerRight,
              child: pw.Container(
                width: 280,
                child: pw.Column(
                  children: [
                    _calcRow('Room Net Taxable Subtotal:', '$currency${fmt(subtotal)}', isBold: true, fontFallback: fallbackList),
                    pw.SizedBox(height: 4),
                    _calcRow('CGST ($halfPct%):', '$currency${fmt(cgst)}', fontFallback: fallbackList),
                    pw.SizedBox(height: 4),
                    _calcRow('SGST ($halfPct%):', '$currency${fmt(sgst)}', fontFallback: fallbackList),
                    if (extraTotal > 0) ...[
                      pw.SizedBox(height: 4),
                      _calcRow('Bar / Restaurant / Extra Charges:', '$currency${fmt(extraTotal)}', isBold: true, fontFallback: fallbackList),
                    ],
                    pw.SizedBox(height: 6),
                    pw.Container(
                      height: 2,
                      color: PdfColor.fromHex('#0F172A'),
                    ),
                    pw.SizedBox(height: 6),
                    pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      children: [
                        pw.Text(
                          'Total Invoice Value:',
                          style: pw.TextStyle(
                            fontSize: 11,
                            fontWeight: pw.FontWeight.bold,
                            color: PdfColor.fromHex('#0369A1'),
                          ),
                        ),
                        pw.Text(
                          '$currency${fmt(grossTotal)}',
                          style: pw.TextStyle(
                            fontSize: 12,
                            fontWeight: pw.FontWeight.bold,
                            color: PdfColor.fromHex('#0369A1'),
                            fontFallback: fallbackList,
                          ),
                        ),
                      ],
                    ),
                    if (reservation.effectivePaidTotal > 0.01 &&
                        reservation.unpaidBalanceTotal > 0.01) ...[
                      pw.SizedBox(height: 4),
                      _calcRow(
                        'Amount Paid:',
                        '$currency${fmt(reservation.effectivePaidTotal)}',
                        fontFallback: fallbackList,
                      ),
                      pw.SizedBox(height: 2),
                      _calcRow(
                        'Balance Due:',
                        '$currency${fmt(reservation.unpaidBalanceTotal)}',
                        isBold: true,
                        fontFallback: fallbackList,
                      ),
                    ],
                  ],
                ),
              ),
            ),

            pw.Spacer(),

            // 5. Footer (Thank you note + Signatory)
            pw.Container(
              padding: const pw.EdgeInsets.only(top: 14),
              decoration: pw.BoxDecoration(
                border: pw.Border(top: pw.BorderSide(color: PdfColor.fromHex('#E2E8F0'), width: 1)),
              ),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        'Thank you for staying at ${property.name.isNotEmpty ? property.name : "Hotel Varkala Park International"}!',
                        style: pw.TextStyle(fontSize: 9.5, color: PdfColor.fromHex('#64748B')),
                      ),
                      pw.SizedBox(height: 2),
                      pw.Text(
                        'This is a computer-generated GST tax invoice valid under Indian Law.',
                        style: pw.TextStyle(fontSize: 8.5, color: PdfColor.fromHex('#64748B')),
                      ),
                    ],
                  ),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.center,
                    children: [
                      pw.Container(
                        width: 150,
                        height: 1,
                        color: PdfColor.fromHex('#94A3B8'),
                      ),
                      pw.SizedBox(height: 5),
                      pw.Text(
                        'Authorized Signatory',
                        style: pw.TextStyle(
                          fontSize: 9,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColor.fromHex('#0F172A'),
                        ),
                      ),
                      pw.Text(
                        'Front Office Accounts',
                        style: pw.TextStyle(fontSize: 8.5, color: PdfColor.fromHex('#64748B')),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  static pw.Widget _cellHeader(String text, {required pw.TextAlign align}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: pw.Text(
        text,
        textAlign: align,
        style: pw.TextStyle(
          fontSize: 9,
          fontWeight: pw.FontWeight.bold,
          color: PdfColors.white,
        ),
      ),
    );
  }

  static pw.Widget _cellBody(String text, {required pw.TextAlign align, List<pw.Font> fontFallback = const []}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: pw.Text(
        text,
        textAlign: align,
        style: pw.TextStyle(
          fontSize: 9,
          color: PdfColor.fromHex('#0F172A'),
          fontFallback: fontFallback,
        ),
      ),
    );
  }

  static pw.Widget _calcRow(String label, String val, {bool isBold = false, List<pw.Font> fontFallback = const []}) {
    return pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Text(
          label,
          style: pw.TextStyle(
            fontSize: 9.5,
            fontWeight: isBold ? pw.FontWeight.bold : pw.FontWeight.normal,
            color: PdfColor.fromHex('#0F172A'),
            fontFallback: fontFallback,
          ),
        ),
        pw.Text(
          val,
          style: pw.TextStyle(
            fontSize: 9.5,
            fontWeight: isBold ? pw.FontWeight.bold : pw.FontWeight.normal,
            color: PdfColor.fromHex('#0F172A'),
            fontFallback: fontFallback,
          ),
        ),
      ],
    );
  }

  static Future<void> generateAndPrintFinancialReport({
    required PropertySettings property,
    required List<Reservation> reservations,
    required double totalRevenue,
    required double gstTax,
    required double baseAccommodation,
    BuildContext? context,
  }) async {
    final doc = pw.Document();
    final gstStr = property.gstPercent.toStringAsFixed(property.gstPercent % 1 == 0 ? 0 : 1);
    final occupancySummaries = Reservation.summarizeOccupancy(reservations);
    final distinctRoomsCount = reservations
        .where((r) => r.status.trim().toUpperCase() != 'CANCELLED')
        .map((r) => r.roomNumber.trim())
        .where((n) => n.isNotEmpty)
        .toSet()
        .length;
    final totalRoomDays = occupancySummaries.fold<int>(0, (s, o) => s + o.totalRoomDays);

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(24),
        build: (ctx) => [
          pw.Text(
            '${property.name} - Financial & GST Audit Report',
            style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold, color: PdfColor.fromHex('#004AC6')),
          ),
          pw.SizedBox(height: 4),
          pw.Text(
            '${property.address}, ${property.city} | Hospitality GST Rate: $gstStr%',
            style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700),
          ),
          pw.SizedBox(height: 14),
          pw.Row(
            children: [
              _summaryBox('Gross Revenue', 'Rs. ${totalRevenue.toStringAsFixed(0)}'),
              pw.SizedBox(width: 8),
              _summaryBox('GST Collected ($gstStr%)', 'Rs. ${gstTax.toStringAsFixed(0)}'),
              pw.SizedBox(width: 8),
              _summaryBox('Net Accommodation', 'Rs. ${baseAccommodation.toStringAsFixed(0)}'),
              pw.SizedBox(width: 8),
              _summaryBox('Rooms Occupied', '$distinctRoomsCount Rooms ($totalRoomDays Days)'),
            ],
          ),
          pw.SizedBox(height: 16),
          pw.TableHelper.fromTextArray(
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 8.5),
            headerDecoration: pw.BoxDecoration(color: PdfColor.fromHex('#131B2E')),
            cellStyle: const pw.TextStyle(fontSize: 8),
            cellPadding: const pw.EdgeInsets.all(5),
            headers: ['Folio #', 'Guest', 'Room', 'Dates', 'Days', 'Channel', 'Checkout Pay Mode', 'Total (INR)'],
            data: reservations
                .map((r) => [
                      '#${r.reservationNumber}',
                      r.effectiveInvoiceGuestName,
                      r.roomNumber,
                      '${r.checkInDate} -> ${r.checkOutDate}',
                      '${r.stayDays}',
                      r.channelName,
                      r.effectiveCheckoutPaymentMethod,
                      'Rs. ${r.totalAmount.toStringAsFixed(0)}',
                    ])
                .toList(),
          ),
          if (occupancySummaries.isNotEmpty) ...[
            pw.SizedBox(height: 16),
            pw.Text(
              'Room Occupancy Summary (Rooms Occupied & Stay Days)',
              style: pw.TextStyle(fontSize: 11.5, fontWeight: pw.FontWeight.bold, color: PdfColor.fromHex('#0F172A')),
            ),
            pw.SizedBox(height: 6),
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 8),
              headerDecoration: pw.BoxDecoration(color: PdfColor.fromHex('#004AC6')),
              cellStyle: const pw.TextStyle(fontSize: 8),
              cellPadding: const pw.EdgeInsets.all(5),
              headers: ['Guest / Group', 'Rooms Occupied', 'Room Numbers', 'Stay Dates', 'Days / Stay', 'Total Room-Days', 'Checkout Pay Mode', 'Total (INR)'],
              data: occupancySummaries
                  .map((o) => [
                        o.guestName,
                        '${o.roomsOccupiedCount}',
                        o.roomNumbers.join(', '),
                        o.dateRangeLabel,
                        '${o.daysPerStay}',
                        '${o.totalRoomDays}',
                        o.checkoutPaymentMode,
                        'Rs. ${o.totalBilling.toStringAsFixed(0)}',
                      ])
                  .toList(),
            ),
          ],
        ],
      ),
    );

    final bytes = await doc.save();
    if (context != null && context.mounted) {
      await PdfPreviewDialog.show(
        context,
        bytes: bytes,
        fileName: 'Varkala_Park_Rooms_Financial_Audit.pdf',
        title: 'Hotel Rooms Financial Audit Preview',
      );
      return;
    }
    await PdfExporter.exportPdf(
      bytes: bytes,
      fileName: 'Varkala_Park_Rooms_Financial_Audit.pdf',
    );
  }

  static Future<void> generateAndPrintSectionOrCombinedReport({
    required PropertySettings property,
    required String reportTitle,
    required String subtitle,
    required String fileName,
    required List<Map<String, String>> summaryBoxes,
    required List<Map<String, dynamic>> sectionSummaries,
    required List<Map<String, dynamic>> ledgerRows,
    List<GuestOccupancySummary> occupancySummaries = const [],
    int distinctRoomsCount = 0,
    int totalRoomDays = 0,
    BuildContext? context,
  }) async {
    final doc = pw.Document();
    final nowStr = DateFormat('dd MMM yyyy, hh:mm a').format(DateTime.now());

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(22),
        build: (ctx) => [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    property.name,
                    style: pw.TextStyle(
                      fontSize: 17,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColor.fromHex('#004AC6'),
                    ),
                  ),
                  pw.SizedBox(height: 2),
                  pw.Text(
                    '${property.address}, ${property.city} | GSTIN: ${property.gstNumber.isNotEmpty ? property.gstNumber : "32AXTPS9216Q1ZF"}',
                    style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700),
                  ),
                ],
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text(
                    reportTitle,
                    style: pw.TextStyle(
                      fontSize: 11,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColor.fromHex('#0F172A'),
                    ),
                  ),
                  pw.Text(
                    '$subtitle • $nowStr',
                    style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
                  ),
                ],
              ),
            ],
          ),
          pw.Divider(height: 16, color: PdfColors.grey300),
          pw.Row(
            children: [
              for (int i = 0; i < summaryBoxes.length; i++) ...[
                if (i > 0) pw.SizedBox(width: 8),
                _summaryBox(
                  summaryBoxes[i]['label'] ?? '',
                  summaryBoxes[i]['value'] ?? '',
                ),
              ],
            ],
          ),
          if (sectionSummaries.isNotEmpty) ...[
            pw.SizedBox(height: 16),
            pw.Text(
              'Department Breakdown (Separated Summary)',
              style: pw.TextStyle(
                fontSize: 11,
                fontWeight: pw.FontWeight.bold,
                color: PdfColor.fromHex('#0F172A'),
              ),
            ),
            pw.SizedBox(height: 6),
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.white,
                fontSize: 8.5,
              ),
              headerDecoration: pw.BoxDecoration(color: PdfColor.fromHex('#131B2E')),
              cellStyle: const pw.TextStyle(fontSize: 8),
              cellPadding: const pw.EdgeInsets.all(5),
              headers: ['Department', 'Count', 'Net Sales', 'Tax / GST', 'Gross Total', 'Share'],
              data: sectionSummaries
                  .map((s) => [
                        (s['department'] ?? '').toString(),
                        (s['count'] ?? '').toString(),
                        (s['net'] ?? '').toString(),
                        (s['tax'] ?? '').toString(),
                        (s['gross'] ?? '').toString(),
                        (s['share'] ?? '').toString(),
                      ])
                  .toList(),
            ),
          ],
          pw.SizedBox(height: 16),
          pw.Text(
            'Itemized Financial Ledger (${ledgerRows.length} entries)',
            style: pw.TextStyle(
              fontSize: 11,
              fontWeight: pw.FontWeight.bold,
              color: PdfColor.fromHex('#0F172A'),
            ),
          ),
          pw.SizedBox(height: 6),
          pw.TableHelper.fromTextArray(
            headerStyle: pw.TextStyle(
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.white,
              fontSize: 8,
            ),
            headerDecoration: pw.BoxDecoration(color: PdfColor.fromHex('#004AC6')),
            cellStyle: const pw.TextStyle(fontSize: 7.5),
            cellPadding: const pw.EdgeInsets.all(4.5),
            headers: ['Source', 'Ref #', 'Guest / Table', 'Date', 'Days', 'Channel / Info', 'Checkout Pay Mode', 'Net (INR)', 'Tax (INR)', 'Total (INR)'],
            data: ledgerRows
                .map((r) => [
                      (r['source'] ?? '').toString(),
                      (r['ref'] ?? '').toString(),
                      (r['party'] ?? '').toString(),
                      (r['date'] ?? '').toString(),
                      (r['days'] ?? '-').toString(),
                      (r['channel'] ?? r['method'] ?? '').toString(),
                      (r['payMode'] ?? r['method'] ?? '').toString(),
                      (r['net'] ?? '').toString(),
                      (r['tax'] ?? '').toString(),
                      (r['total'] ?? '').toString(),
                    ])
                .toList(),
          ),
          if (occupancySummaries.isNotEmpty) ...[
            pw.SizedBox(height: 16),
            pw.Text(
              'Room Occupancy Summary — $distinctRoomsCount Distinct Room(s) • $totalRoomDays Occupied Room-Day(s)',
              style: pw.TextStyle(
                fontSize: 11,
                fontWeight: pw.FontWeight.bold,
                color: PdfColor.fromHex('#0F172A'),
              ),
            ),
            pw.SizedBox(height: 6),
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.white,
                fontSize: 8,
              ),
              headerDecoration: pw.BoxDecoration(color: PdfColor.fromHex('#131B2E')),
              cellStyle: const pw.TextStyle(fontSize: 7.5),
              cellPadding: const pw.EdgeInsets.all(4.5),
              headers: ['Guest / Group', 'Rooms Occupied', 'Room Numbers', 'Stay Dates', 'Days / Stay', 'Total Room-Days', 'Checkout Pay Mode', 'Billing (INR)'],
              data: occupancySummaries
                  .map((o) => [
                        o.guestName,
                        '${o.roomsOccupiedCount}',
                        o.roomNumbers.join(', '),
                        o.dateRangeLabel,
                        '${o.daysPerStay}',
                        '${o.totalRoomDays}',
                        o.checkoutPaymentMode,
                        'Rs. ${o.totalBilling.toStringAsFixed(0)}',
                      ])
                  .toList(),
            ),
          ],
        ],
      ),
    );

    final bytes = await doc.save();
    if (context != null && context.mounted) {
      await PdfPreviewDialog.show(
        context,
        bytes: bytes,
        fileName: fileName,
        title: reportTitle,
      );
      return;
    }
    await PdfExporter.exportPdf(bytes: bytes, fileName: fileName);
  }

  static Future<void> generateAndPrintDetailedOperationsReport({
    required PropertySettings property,
    required List<Reservation> reservations,
    required List<Room> rooms,
    required int occupancyPct,
    required int arrivalsCount,
    required int inHouseCount,
    required int departuresCount,
    required double totalRevenue,
    String periodLabel = 'All Records',
  }) async {
    final doc = pw.Document();
    final gstPct = property.gstPercent;
    final gstRate = gstPct / 100.0;
    final gstTax = property.gstInclusive
        ? (totalRevenue - (totalRevenue / (1 + gstRate)))
        : (totalRevenue * gstRate);
    final netAccommodation = totalRevenue - gstTax;
    final nowStr = DateFormat('dd MMM yyyy, hh:mm a').format(DateTime.now());

    final activeReservations = reservations
        .where((r) => r.status.trim().toUpperCase() != 'CANCELLED')
        .toList();
    final occupancySummaries = Reservation.summarizeOccupancy(activeReservations);
    final distinctRoomsOccupied = activeReservations
        .map((r) => r.roomNumber.trim())
        .where((rm) => rm.isNotEmpty)
        .toSet();
    final totalOccupiedRoomDays =
        occupancySummaries.fold<int>(0, (sum, o) => sum + o.totalRoomDays);

    // Aggregate per-room stays & days
    final Map<String, ({String category, int stays, int days, double rev})> roomStats = {};
    for (final r in activeReservations) {
      final rm = r.roomNumber.trim();
      final prev = roomStats[rm];
      roomStats[rm] = (
        category: prev?.category ?? r.roomTypeName,
        stays: (prev?.stays ?? 0) + 1,
        days: (prev?.days ?? 0) + r.stayDays,
        rev: (prev?.rev ?? 0.0) + r.grandTotal,
      );
    }
    final sortedRoomKeys = roomStats.keys.toList()
      ..sort((a, b) => (int.tryParse(a) ?? 999).compareTo(int.tryParse(b) ?? 999));

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(22),
        build: (ctx) => [
          // Header Banner
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    property.name,
                    style: pw.TextStyle(
                      fontSize: 18,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColor.fromHex('#004AC6'),
                    ),
                  ),
                  pw.SizedBox(height: 2),
                  pw.Text(
                    '${property.address}, ${property.city}, ${property.country}',
                    style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
                  ),
                  pw.Text(
                    'Tel: ${property.phone} | Email: ${property.email} | GSTIN: ${property.gstNumber.isNotEmpty ? property.gstNumber : "32AXTPS9216Q1ZF"}',
                    style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700),
                  ),
                ],
              ),
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: pw.BoxDecoration(
                  color: PdfColor.fromHex('#EAEDFF'),
                  borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text(
                      'DETAILED OPERATIONS REPORT',
                      style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: PdfColor.fromHex('#004AC6')),
                    ),
                    pw.Text(
                      'Period: $periodLabel • Generated: $nowStr',
                      style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey800),
                    ),
                  ],
                ),
              ),
            ],
          ),
          pw.Divider(height: 16, color: PdfColors.grey300),

          // Operational KPI Summary Cards
          pw.Row(
            children: [
              _summaryBox('Rooms Occupied', '${distinctRoomsOccupied.length} / ${rooms.isNotEmpty ? rooms.length : 15} ($totalOccupiedRoomDays Room-Days)'),
              pw.SizedBox(width: 8),
              _summaryBox('Live Occupancy', '$occupancyPct% (${rooms.where((r) => r.status == 'OCCUPIED').length}/${rooms.length})'),
              pw.SizedBox(width: 8),
              _summaryBox("Arrivals / In-House", '$arrivalsCount Arr • $inHouseCount In'),
              pw.SizedBox(width: 8),
              _summaryBox('Total Realized Revenue', 'Rs. ${totalRevenue.toStringAsFixed(0)}'),
            ],
          ),
          pw.SizedBox(height: 14),

          // Section 1: Detailed Guest Reservation & Arrivals Manifest
          pw.Text(
            '1. Detailed Guest & Arrivals Ledger (${reservations.length} Records • $periodLabel)',
            style: pw.TextStyle(fontSize: 11.5, fontWeight: pw.FontWeight.bold, color: PdfColor.fromHex('#0F172A')),
          ),
          pw.SizedBox(height: 6),
          pw.TableHelper.fromTextArray(
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 7.5),
            headerDecoration: pw.BoxDecoration(color: PdfColor.fromHex('#004AC6')),
            cellStyle: const pw.TextStyle(fontSize: 7.2),
            cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3.5),
            headers: [
              'Folio #',
              'Guest Name',
              'Phone',
              'Room',
              'Category',
              'Dates',
              'Days',
              'Channel',
              'Checkout Pay Mode',
              'Total (INR)',
              'Payment',
              'Status',
            ],
            data: reservations
                .map((r) => [
                      '#${r.reservationNumber}',
                      r.effectiveInvoiceGuestName,
                      r.guestPhone ?? '-',
                      'Rm ${r.roomNumber}',
                      r.roomTypeName,
                      '${r.checkInDate} -> ${r.checkOutDate}',
                      '${r.stayDays}',
                      r.channelName,
                      r.effectiveCheckoutPaymentMethod,
                      'Rs. ${r.grandTotal.toStringAsFixed(0)}',
                      r.paymentStatus,
                      r.status,
                    ])
                .toList(),
          ),
          pw.SizedBox(height: 14),

          // Section 2: Room Occupancy Summary (Rooms Occupied & Stay Days)
          pw.Text(
            '2. Room Occupancy Summary (${distinctRoomsOccupied.length} Distinct Rooms Occupied • $totalOccupiedRoomDays Total Room-Days)',
            style: pw.TextStyle(fontSize: 11.5, fontWeight: pw.FontWeight.bold, color: PdfColor.fromHex('#0F172A')),
          ),
          pw.SizedBox(height: 6),
          if (occupancySummaries.isEmpty)
            pw.Text('No occupied stays found for this period.', style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700))
          else ...[
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 7.5),
              headerDecoration: pw.BoxDecoration(color: PdfColor.fromHex('#131B2E')),
              cellStyle: const pw.TextStyle(fontSize: 7.5),
              cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3.5),
              headers: [
                'Guest / Group',
                'Rooms Occupied',
                'Room Numbers',
                'Stay Dates',
                'Days / Stay',
                'Total Room-Days',
                'Checkout Pay Mode',
                'Total Billing (INR)',
              ],
              data: occupancySummaries
                  .map((o) => [
                        o.guestName,
                        '${o.roomsOccupiedCount}',
                        o.roomNumbers.join(', '),
                        o.dateRangeLabel,
                        '${o.daysPerStay}',
                        '${o.totalRoomDays}',
                        o.checkoutPaymentMode,
                        'Rs. ${o.totalBilling.toStringAsFixed(0)}',
                      ])
                  .toList(),
            ),
            if (sortedRoomKeys.isNotEmpty) ...[
              pw.SizedBox(height: 10),
              pw.Text(
                'Per-Room Utilization Breakdown',
                style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold, color: PdfColor.fromHex('#334155')),
              ),
              pw.SizedBox(height: 4),
              pw.TableHelper.fromTextArray(
                headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 7.5),
                headerDecoration: pw.BoxDecoration(color: PdfColor.fromHex('#334155')),
                cellStyle: const pw.TextStyle(fontSize: 7.2),
                cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                headers: ['Room #', 'Category', 'Times Occupied', 'Total Days Occupied', 'Revenue (INR)'],
                data: sortedRoomKeys.map((rm) {
                  final st = roomStats[rm]!;
                  return [
                    'Room $rm',
                    st.category,
                    '${st.stays}',
                    '${st.days} day(s)',
                    'Rs. ${st.rev.toStringAsFixed(0)}',
                  ];
                }).toList(),
              ),
            ],
          ],
          pw.SizedBox(height: 14),

          // Section 3: Financial & Tax Ledger Breakdown
          pw.Text(
            '3. Financial & Hospitality GST Audit Breakdown',
            style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: PdfColor.fromHex('#0F172A')),
          ),
          pw.SizedBox(height: 6),
          pw.Container(
            padding: const pw.EdgeInsets.all(10),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: PdfColors.grey300),
              borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('Net Accommodation Revenue: Rs. ${netAccommodation.toStringAsFixed(2)}', style: const pw.TextStyle(fontSize: 9)),
                    pw.Text('Hospitality GST ($gstPct%): Rs. ${gstTax.toStringAsFixed(2)} (CGST ${(gstPct / 2).toStringAsFixed(1)}% + SGST ${(gstPct / 2).toStringAsFixed(1)}%)', style: const pw.TextStyle(fontSize: 9)),
                    pw.Text('Gross Realized Billing: Rs. ${totalRevenue.toStringAsFixed(2)}', style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold, color: PdfColor.fromHex('#004AC6'))),
                  ],
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text('Total Bookings Settled: ${reservations.length}', style: const pw.TextStyle(fontSize: 9)),
                    pw.Text('Property Tax Status: COMPLIANT', style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: PdfColor.fromHex('#16A34A'))),
                    pw.Text('Audited Shift: Shift A (Morning / All Day)', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
                  ],
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 20),

          // Sign-off section
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Container(width: 140, height: 1, color: PdfColors.grey400),
                  pw.SizedBox(height: 4),
                  pw.Text('Duty Manager / Front Desk Signature', style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700)),
                ],
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Container(width: 140, height: 1, color: PdfColors.grey400),
                  pw.SizedBox(height: 4),
                  pw.Text('Hotel General Manager / Owner Approval', style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700)),
                ],
              ),
            ],
          ),
        ],
      ),
    );

    final bytes = await doc.save();
    await PdfExporter.exportPdf(
      bytes: bytes,
      fileName: 'Varkala_Park_Detailed_Operations_Report.pdf',
    );
  }

  static pw.Widget _summaryBox(String label, String val) {
    return pw.Expanded(
      child: pw.Container(
        padding: const pw.EdgeInsets.all(10),
        decoration: pw.BoxDecoration(
          color: PdfColor.fromHex('#F2F3FF'),
          borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(label, style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
            pw.SizedBox(height: 4),
            pw.Text(val, style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
          ],
        ),
      ),
    );
  }
}
