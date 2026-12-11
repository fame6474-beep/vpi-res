import 'dart:html' as html;

typedef OnSessionCloseCallback = void Function();

void registerWindowCloseListener(OnSessionCloseCallback onClose) {
  try {
    html.window.addEventListener('beforeunload', (event) {
      onClose();
    });
    html.window.addEventListener('pagehide', (event) {
      onClose();
    });
  } catch (_) {}
}
