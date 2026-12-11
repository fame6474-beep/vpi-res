import 'package:flutter/foundation.dart';
import 'url_launcher_stub.dart'
    if (dart.library.html) 'url_launcher_web.dart'
    if (dart.library.io) 'url_launcher_io.dart';

class UrlLauncherHelper {
  static void openUrl(String url) {
    if (url.isEmpty) return;
    String fullUrl = url;
    if (url.startsWith('/uploads/') || url.startsWith('/api/')) {
      if (kIsWeb) {
        fullUrl = '${Uri.base.origin}$url';
      } else {
        fullUrl = 'https://hotel-varkala-park-pms.web.app$url';
      }
    }
    openBrowserUrl(fullUrl);
  }

  static void downloadUrl(String url, {String? filename}) {
    if (url.isEmpty) return;
    final name = filename ?? 'document_${DateTime.now().millisecondsSinceEpoch}';
    downloadBrowserUrl(url, name);
  }
}
