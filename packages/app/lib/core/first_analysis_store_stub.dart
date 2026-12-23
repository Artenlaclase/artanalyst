import 'first_analysis_store.dart';

/// This phase is web-only. Never pretend to persist on unsupported platforms.
FirstAnalysisStore createFirstAnalysisStore() =>
    const FirstAnalysisStore(_UnavailableBackend());

class _UnavailableBackend implements FirstAnalysisStorageBackend {
  const _UnavailableBackend();

  @override
  String? read() => throw UnsupportedError('Browser storage unavailable');

  @override
  void write(String canonicalId) =>
      throw UnsupportedError('Browser storage unavailable');

  @override
  Future<String> exclusively(String Function() operation) async =>
      throw UnsupportedError('Browser storage unavailable');
}
