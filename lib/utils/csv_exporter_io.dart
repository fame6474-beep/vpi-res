import 'dart:io';

void downloadCsvFile({required String content, required String fileName}) {
  try {
    final file = File(fileName);
    file.writeAsStringSync(content);
  } catch (_) {}
}
