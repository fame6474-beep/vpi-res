import 'dart:convert';
import 'dart:html' as html;

void openBrowserUrl(String url) {
  if (url.startsWith('data:')) {
    try {
      final commaIdx = url.indexOf(',');
      if (commaIdx != -1) {
        final meta = url.substring(0, commaIdx);
        final base64Str = url.substring(commaIdx + 1);
        final mimeMatch = RegExp(r'data:([^;]+)').firstMatch(meta);
        final mimeType = mimeMatch != null ? mimeMatch.group(1)! : 'image/jpeg';
        final bytes = base64Decode(base64Str);
        final blob = html.Blob([bytes], mimeType);
        final blobUrl = html.Url.createObjectUrlFromBlob(blob);
        html.window.open(blobUrl, '_blank');
        return;
      }
    } catch (_) {}
  }
  html.window.open(url, '_blank');
}

void downloadBrowserUrl(String url, String filename) {
  try {
    String downloadUrl = url;
    if (url.startsWith('data:')) {
      final commaIdx = url.indexOf(',');
      if (commaIdx != -1) {
        final meta = url.substring(0, commaIdx);
        final base64Str = url.substring(commaIdx + 1);
        final mimeMatch = RegExp(r'data:([^;]+)').firstMatch(meta);
        final mimeType = mimeMatch != null ? mimeMatch.group(1)! : 'image/jpeg';
        final bytes = base64Decode(base64Str);
        final blob = html.Blob([bytes], mimeType);
        downloadUrl = html.Url.createObjectUrlFromBlob(blob);
      }
    }
    final anchor = html.AnchorElement(href: downloadUrl)
      ..target = '_blank'
      ..download = filename;
    html.document.body?.append(anchor);
    anchor.click();
    anchor.remove();
  } catch (_) {}
}
