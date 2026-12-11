import 'dart:html' as html;

typedef OnSessionCloseCallback = void Function();

void registerWindowCloseListener(OnSessionCloseCallback onClose) {
  try {
    var fired = false;
    void fireOnce(html.Event _) {
      if (fired) return;
      fired = true;
      onClose();
    }

    html.window.addEventListener('beforeunload', fireOnce);
    html.window.addEventListener('pagehide', fireOnce);
  } catch (_) {}
}
