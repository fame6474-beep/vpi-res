import 'csv_exporter_stub.dart'
    if (dart.library.html) 'csv_exporter_web.dart'
    if (dart.library.io) 'csv_exporter_io.dart';

class CsvExporter {
  /// Exports and triggers browser download of CSV content with proper UTF-8 encoding
  static void exportCsv({
    required String content,
    required String fileName,
  }) {
    downloadCsvFile(content: content, fileName: fileName);
  }
}
