import 'dart:io';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

void main() async {
  final doc = pw.Document();
  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a4,
      build: (pw.Context context) {
        return pw.Center(
          child: pw.Text('Test PDF Generation'),
        );
      },
    ),
  );

  final bytes = await doc.save();
  final file = File('test_generated.pdf');
  await file.writeAsBytes(bytes);
  print('PDF generated successfully: ${bytes.length} bytes');
}
