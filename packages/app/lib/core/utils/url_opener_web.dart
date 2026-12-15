import 'dart:js_interop';

@JS('window.open')
external void _jsWindowOpen(JSString url, JSString target, JSString features);

/// Only compiled for web. Prevent access to the original window.
bool tryOpenBrowserWindow(String url) {
  _jsWindowOpen(url.toJS, '_blank'.toJS, 'noopener,noreferrer'.toJS);
  return true;
}
