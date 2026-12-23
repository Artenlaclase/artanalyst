import 'access_policy.dart';

/// A single record per browser origin. The backend must serialize the entire
/// read/check/write callback across tabs, not just individual writes.
abstract class FirstAnalysisStorageBackend {
  String? read();
  void write(String canonicalId);
  Future<String> exclusively(String Function() operation);
}

/// No reset operation, account identifiers, dates, or analysis responses.
/// This is UX continuity, not a security or database permission.
class FirstAnalysisStore {
  final FirstAnalysisStorageBackend backend;

  const FirstAnalysisStore(this.backend);

  static final _idPattern = RegExp(r'^[a-zA-Z0-9_-]{1,160}$');

  static String _checkId(String value) {
    if (!_idPattern.hasMatch(value) || value.trim() != value) {
      throw const FormatException('Invalid first analysis record');
    }
    return value;
  }

  FirstAnalysis read() {
    final value = backend.read();
    return value == null
        ? FirstAnalysis.available
        : FirstAnalysis.claimed(_checkId(value));
  }

  /// Returns the winning canonical ID, even when another tab won the claim.
  /// A write must be acknowledged by reading the same value before granting.
  Future<FirstAnalysis> reserve(
    String canonicalId, {
    required bool Function() isCurrent,
  }) async {
    final id = _checkId(canonicalId);
    var waiting = true;
    bool active() => waiting && isCurrent();
    if (!active()) throw StateError('Request cancelled');
    try {
      final winner = await backend.exclusively(() {
        if (!active()) throw StateError('Request cancelled');
        final existing = read();
        if (existing.status == FirstAnalysisStatus.claimed) {
          return existing.artworkId!;
        }
        backend.write(id);
        // Do not grant on silently dropped writes or unexpected storage state.
        if (backend.read() != id) {
          throw StateError('First analysis could not be retained');
        }
        return id;
      }).timeout(const Duration(seconds: 12));
      if (!active()) throw StateError('Request cancelled');
      return FirstAnalysis.claimed(_checkId(winner));
    } finally {
      // If a lock is delivered after our timeout, its callback cannot write.
      waiting = false;
    }
  }
}
