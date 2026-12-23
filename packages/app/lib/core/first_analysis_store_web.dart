import 'dart:js_interop';
import 'first_analysis_store.dart';

@JS('window.localStorage')
external _Storage get _storage;

@JS('navigator.locks')
external _LockManager? get _locks;

extension type _Storage(JSObject _) implements JSObject {
  external JSString? getItem(JSString key);
  external void setItem(JSString key, JSString value);
}

extension type _LockManager(JSObject _) implements JSObject {
  external JSPromise<JSString> request(JSString name, JSFunction callback);
}

FirstAnalysisStore createFirstAnalysisStore() =>
    const FirstAnalysisStore(_BrowserBackend());

class _BrowserBackend implements FirstAnalysisStorageBackend {
  const _BrowserBackend();

  static const _key = 'analiza.first_analysis.v1';
  static const _lockName = 'analiza.first_analysis.v1.reserve';

  @override
  String? read() => _storage.getItem(_key.toJS)?.toDart;

  @override
  void write(String canonicalId) =>
      _storage.setItem(_key.toJS, canonicalId.toJS);

  @override
  Future<String> exclusively(String Function() operation) async {
    final locks = _locks;
    if (locks == null) {
      throw UnsupportedError('Exclusive browser reservation unavailable');
    }
    // The default is exclusive. The synchronous storage operation occurs
    // inside the lock callback, so same-origin tabs cannot claim two works.
    // Capture Dart errors instead of throwing into the JS runtime.
    Object? error;
    StackTrace? trace;
    final callback = ((JSObject lock) {
      try {
        return operation().toJS;
      } catch (e, s) {
        error = e;
        trace = s;
        return ''.toJS;
      }
    }).toJS;
    final result = await locks.request(_lockName.toJS, callback).toDart;
    if (error != null) Error.throwWithStackTrace(error!, trace!);
    return result.toDart;
  }
}
