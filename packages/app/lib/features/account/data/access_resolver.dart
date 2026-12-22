import 'dart:async';

import '../../../core/access_policy.dart';
import 'patron_gateway.dart';
import 'teacher_access_gateway.dart';

/// Minimal read-only view of the existing gateways.
/// Does not create a session, redeem a code, contribute or save work.
abstract class AccessReadGateway {
  Future<void> initialize();
  String? get userId;
  bool get isAnonymous;
  Stream<String?> get sessionChanges;
  Future<PatronAudience> readPatronAudience();
  Future<StudentAccess> loadStudentAccess();
  Future<PatronStatus> loadPatronStatus();
  Future<bool> readConfirmedAdultEmail();
}

/// Per-request verification. Never caches a prior successful response.
/// Fail closed on stale requests, session changes, malformed data or RPC
/// failures. The consumer must still invalidate displayed data on later
/// session changes and re-read before each protected operation.
class AccessResolver {
  final AccessReadGateway gateway;
  int _revision = 0;

  AccessResolver(this.gateway);

  /// Invalidate any currently running verification (e.g. a route change).
  void invalidate() {
    _revision++;
  }

  Future<AccessSnapshot> resolve() async {
    final revision = ++_revision;
    StreamSubscription<String?>? subscription;
    String? id;
    var anonymous = false;
    var observed = false;
    var changed = false;
    var result = AccessSnapshot.unavailable;

    bool sameSession() =>
        observed && !changed && revision == _revision &&
        gateway.userId == id && gateway.isAnonymous == anonymous;

    void requireSameSession() {
      if (!sameSession()) throw StateError('Session changed');
    }

    try {
      await gateway.initialize();
      if (revision != _revision) return AccessSnapshot.unavailable;
      id = gateway.userId;
      anonymous = gateway.isAnonymous;
      observed = true;
      subscription = gateway.sessionChanges.listen(
        (next) {
          if (next != id) changed = true;
        },
        onError: (Object _, StackTrace __) { changed = true; },
        onDone: () { changed = true; },
      );
      requireSameSession();
      final userId = id;
      if (userId == null) {
        if (anonymous) throw StateError('Invalid guest identity');
        result = AccessSnapshot.guest;
      } else if (anonymous) {
        final student = await gateway.loadStudentAccess();
        requireSameSession();
        if (student.userId != userId) throw StateError('Wrong student identity');
        result = AccessSnapshot.student(userId,
          activeUntil: student.activeUntil, isAnonymous: true);
      } else {
        final audience = await gateway.readPatronAudience();
        requireSameSession();
        if (audience == PatronAudience.student) {
          // A flagged student profile is not an eligible patron account.
          result = AccessSnapshot.student(userId,
            activeUntil: null, isAnonymous: false);
        } else if (audience == PatronAudience.account) {
          final confirmed = await gateway.readConfirmedAdultEmail();
          requireSameSession();
          if (!confirmed) {
            result = AccessSnapshot.unconfirmedAccount(userId);
          } else {
            final patron = await gateway.loadPatronStatus();
            requireSameSession();
            if (patron.userId != userId) throw StateError('Wrong patron identity');
            result = AccessSnapshot.confirmedAccount(userId,
              patronUntil: patron.activeUntil, quota: patron.quota,
              savedCount: patron.savedCount);
          }
        } else {
          throw StateError('Invalid account audience');
        }
      }
      requireSameSession();
    } catch (_) {
      result = AccessSnapshot.unavailable;
    } finally {
      try {
        if (subscription != null) await subscription.cancel();
      } catch (_) {
        result = AccessSnapshot.unavailable;
      }
    }
    // Cancellation is asynchronous. Reject a changed identity before return.
    try {
      return sameSession() ? result : AccessSnapshot.unavailable;
    } catch (_) {
      return AccessSnapshot.unavailable;
    }
  }
}
