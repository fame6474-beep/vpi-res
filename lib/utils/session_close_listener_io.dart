typedef OnSessionCloseCallback = void Function();

void registerWindowCloseListener(OnSessionCloseCallback onClose) {
  // Handled via WidgetsBindingObserver on desktop/mobile
}
