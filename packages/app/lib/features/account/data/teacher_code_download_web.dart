import 'dart:async';
import 'dart:js_interop';

@JS('document')
external _Document get _document;

extension type _Document._(JSObject _) implements JSObject {
  external JSObject createElement(JSString tag);
  external _Body? get body;
}

extension type _Body._(JSObject _) implements JSObject {
  external JSObject appendChild(JSObject child);
}

extension type _Anchor(JSObject _) implements JSObject {
  external set href(JSString value);
  external set download(JSString value);
  external void click();
  external void remove();
}

@JS('Blob')
extension type _Blob._(JSObject _) implements JSObject {
  external _Blob(JSArray<JSString> parts);
}

@JS('URL.createObjectURL')
external JSString _createObjectURL(_Blob blob);

@JS('URL.revokeObjectURL')
external void _revokeObjectURL(JSString url);

const bool teacherCodeDownloadSupported = true;

/// Only via an explicit click; no network, persistent cache or plaintext URL.
void downloadTeacherCode(String content) {
  final body = _document.body;
  if (body == null) throw StateError('No document body');
  final anchor = _Anchor(_document.createElement('a'.toJS));
  final blob = _Blob([content.toJS].toJS);
  final url = _createObjectURL(blob);
  try {
    anchor.href = url;
    anchor.download = 'analiza-codigo-docente.txt'.toJS;
    body.appendChild(anchor);
    anchor.click();
  } finally {
    anchor.remove();
    Timer(const Duration(seconds: 1), () => _revokeObjectURL(url));
  }
}
