import 'dart:io';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:intl/intl.dart';

void main() async {
  final doc = pw.Document();

  final propertyName = 'Hotel Varkala Park International';
  final address = 'Station Road, Varkala - 695 141, Kerala';
  final phone = '+91-470 2605958';
  final email = 'varkalapark@gmail.com';
  final website = 'www.varkalapark.com';
  final gstin = '32AXTPS9216Q1ZF';

  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      build: (ctx) {
        return pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            // Header
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        propertyName,
                        style: pw.TextStyle(
                          fontSize: 18,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColor.fromHex('#0369A1'),
                        ),
                      ),
                      pw.SizedBox(height: 3),
                      pw.Text(
                        '$address | Tel: $phone',
                        style: pw.TextStyle(
                          fontSize: 9.5,
                          color: PdfColor.fromHex('#64748B'),
                        ),
                      ),
                      pw.SizedBox(height: 2),
                      pw.Text(
                        'Website: $website | Email: $email | GSTIN: $gstin',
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
                      'Invoice No: VP-INV-0224',
                      style: pw.TextStyle(
                        fontSize: 10.5,
                        fontWeight: pw.FontWeight.bold,
                        color: PdfColor.fromHex('#004AC6'),
                      ),
                    ),
                    pw.SizedBox(height: 2),
                    pw.Text(
                      'Booking Ref: #VP-2026-4794',
                      style: pw.TextStyle(
                        fontSize: 9.5,
                        color: PdfColor.fromHex('#64748B'),
                      ),
                    ),
                    pw.SizedBox(height: 2),
                    pw.Text(
                      'Date: 25 Nov 2026',
                      style: pw.TextStyle(
                        fontSize: 9.5,
                        color: PdfColor.fromHex('#64748B'),
                      ),
                    ),
                    pw.SizedBox(height: 4),
                    pw.Container(
                      padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: pw.BoxDecoration(
                        color: PdfColor.fromHex('#DCFCE7'),
                        borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
                      ),
                      child: pw.Text(
                        'PAID',
                        style: pw.TextStyle(
                          fontSize: 8.5,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColor.fromHex('#16A34A'),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            pw.SizedBox(height: 12),
            pw.Divider(color: PdfColor.fromHex('#004AC6'), thickness: 1.5),
            pw.SizedBox(height: 12),

            // Guest info box
            pw.Container(
              padding: const pw.EdgeInsets.all(12),
              decoration: pw.BoxDecoration(
                color: PdfColor.fromHex('#F8FAFC'),
                borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
                border: pw.Border.all(color: PdfColor.fromHex('#E2E8F0'), width: 1),
              ),
              child: pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Expanded(
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text('BILLED TO (GUEST DETAILS)', style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: PdfColor.fromHex('#004AC6'))),
                        pw.SizedBox(height: 4),
                        pw.Text('Sharath P', style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: PdfColor.fromHex('#0F172A'))),
                        pw.Text('Mobile: 8943749068', style: pw.TextStyle(fontSize: 9, color: PdfColor.fromHex('#475569'))),
                        pw.Text('ID Proof: 9048 8204 5973', style: pw.TextStyle(fontSize: 9, color: PdfColor.fromHex('#475569'))),
                      ],
                    ),
                  ),
                  pw.Expanded(
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text('STAY & BOOKING REFERENCE', style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: PdfColor.fromHex('#004AC6'))),
                        pw.SizedBox(height: 4),
                        pw.Text('Reservation #: VP-2026-4794', style: pw.TextStyle(fontSize: 9, color: PdfColor.fromHex('#475569'))),
                        pw.Text('Room Assigned: Room 201 (Deluxe AC Room)', style: pw.TextStyle(fontSize: 9, color: PdfColor.fromHex('#475569'))),
                        pw.Text('Stay Dates: 2026-11-19 -> 2026-11-20', style: pw.TextStyle(fontSize: 9, color: PdfColor.fromHex('#475569'))),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 16),

            // Line items
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              color: PdfColor.fromHex('#0F172A'),
              child: pw.Row(
                children: [
                  pw.Expanded(flex: 4, child: pw.Text('DESCRIPTION / ITEM', style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: PdfColors.white))),
                  pw.Expanded(flex: 2, child: pw.Text('CATEGORY', style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: PdfColors.white))),
                  pw.Expanded(flex: 2, child: pw.Text('RATE (INR)', textAlign: pw.TextAlign.right, style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: PdfColors.white))),
                  pw.Expanded(flex: 2, child: pw.Text('AMOUNT (INR)', textAlign: pw.TextAlign.right, style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: PdfColors.white))),
                ],
              ),
            ),
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: PdfColor.fromHex('#E2E8F0'), width: 1))),
              child: pw.Row(
                children: [
                  pw.Expanded(flex: 4, child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                    pw.Text('Room Accommodation', style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
                    pw.Text('Deluxe AC Room | 2026-11-19 -> 2026-11-20', style: pw.TextStyle(fontSize: 8, color: PdfColor.fromHex('#64748B'))),
                  ])),
                  pw.Expanded(flex: 2, child: pw.Text('ACCOMMODATION', style: const pw.TextStyle(fontSize: 8))),
                  pw.Expanded(flex: 2, child: pw.Text('Rs. 2,000.00', textAlign: pw.TextAlign.right, style: const pw.TextStyle(fontSize: 9))),
                  pw.Expanded(flex: 2, child: pw.Text('Rs. 2,000.00', textAlign: pw.TextAlign.right, style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold))),
                ],
              ),
            ),
            pw.SizedBox(height: 20),

            // Totals
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.end,
              children: [
                pw.Container(
                  width: 220,
                  child: pw.Column(
                    children: [
                      pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
                        pw.Text('Net Taxable Subtotal:', style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
                        pw.Text('Rs. 1,904.76', style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
                      ]),
                      pw.SizedBox(height: 3),
                      pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
                        pw.Text('CGST (2.5%):', style: const pw.TextStyle(fontSize: 8.5)),
                        pw.Text('Rs. 47.62', style: const pw.TextStyle(fontSize: 8.5)),
                      ]),
                      pw.SizedBox(height: 3),
                      pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
                        pw.Text('SGST (2.5%):', style: const pw.TextStyle(fontSize: 8.5)),
                        pw.Text('Rs. 47.62', style: const pw.TextStyle(fontSize: 8.5)),
                      ]),
                      pw.Divider(color: PdfColor.fromHex('#CBD5E1')),
                      pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
                        pw.Text('Total Invoice Value:', style: pw.TextStyle(fontSize: 10.5, fontWeight: pw.FontWeight.bold, color: PdfColor.fromHex('#004AC6'))),
                        pw.Text('Rs. 2,000', style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: PdfColor.fromHex('#004AC6'))),
                      ]),
                    ],
                  ),
                ),
              ],
            ),
          ],
        );
      },
    ),
  );

  final pdfBytes = await doc.save();
  final pdfFile = File(r'd:\crm\sample_invoice_updated.pdf');
  await pdfFile.writeAsBytes(pdfBytes);
  print('Saved sample_invoice_updated.pdf (${pdfBytes.length} bytes)');
}
