import 'dart:async';

import '../features/account/data/access_resolver.dart';
import 'access_policy.dart';
import 'first_analysis_store.dart';

enum PreviewOutcome {
  unchangedFlow, allowed, secondArtwork, confirmEmail, studentCodeRequired,
  unavailable,
}

class PreviewResult {
  final PreviewOutcome outcome;
  final String? firstArtworkId;

  const PreviewResult(this.outcome, {this.firstArtworkId});
}

/// F2.5-B/C: the catalogue preview and verified account access.
/// Extended areas remain outside this boundary until the next access phase.
class FirstAnalysisGate {
  final AccessReadGateway gateway;
  final FirstAnalysisStore store;
  final AccessPolicy policy;

  const FirstAnalysisGate(
    this.gateway,
    this.store, {
    this.policy = const AccessPolicy(),
  });

  Future<PreviewResult> check(
    AccessArtwork artwork, {
    required bool Function() isCurrent,
  }) async {
    const unavailable = PreviewResult(PreviewOutcome.unavailable);
    if (!isCurrent()) return unavailable;
    if (artwork.scope == AnalysisScope.extended) {
      return const PreviewResult(PreviewOutcome.unchangedFlow);
    }
    if (artwork.scope != AnalysisScope.catalog) return unavailable;

    StreamSubscription<String?>? subscription;
    String? id;
    var anonymous = false;
    var observed = false;
    var changed = false;
    var result = unavailable;

    bool sameSession() =>
        isCurrent() && observed && !changed &&
        gateway.userId == id && gateway.isAnonymous == anonymous;

    try {
      await gateway.initialize();
      if (!isCurrent()) return unavailable;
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

      if (!sameSession()) return unavailable;
      final snapshot = await AccessResolver(gateway).resolve();
      if (!sameSession() || snapshot.userId != id ||
          snapshot.isAnonymous != anonymous ||
          snapshot.mode == AccessMode.unavailable ||
          snapshot.mode == AccessMode.checking) return unavailable;

      if (snapshot.mode != AccessMode.guest) {
        final decision = policy.decide(snapshot, AccessFeature.analyzeArtwork,
          artwork: artwork);
        result = switch (decision) {
          AccessDecision.allowed =>
            const PreviewResult(PreviewOutcome.unchangedFlow),
          AccessDecision.confirmEmail =>
            const PreviewResult(PreviewOutcome.confirmEmail),
          AccessDecision.studentCodeRequired =>
            const PreviewResult(PreviewOutcome.studentCodeRequired),
          _ => unavailable,
        };
      } else {
        var first = store.read();
        var decision = policy.decide(snapshot, AccessFeature.analyzeArtwork,
          artwork: artwork, firstAnalysis: first);
        if (decision == AccessDecision.reserveFirstAnalysis) {
          first = await store.reserve(artwork.id, isCurrent: sameSession);
          decision = policy.decide(snapshot, AccessFeature.analyzeArtwork,
            artwork: artwork, firstAnalysis: first);
        }
        if (!sameSession()) return unavailable;
        result = switch (decision) {
          AccessDecision.allowed => PreviewResult(PreviewOutcome.allowed,
            firstArtworkId: first.artworkId),
          AccessDecision.createOrSignIn => PreviewResult(PreviewOutcome.secondArtwork,
            firstArtworkId: first.artworkId),
          _ => unavailable,
        };
      }
    } catch (_) {
      result = unavailable;
    } finally {
      try {
        if (subscription != null) await subscription.cancel();
      } catch (_) {
        result = unavailable;
      }
    }
    try {
      return sameSession() ? result : unavailable;
    } catch (_) {
      return unavailable;
    }
  }
}
