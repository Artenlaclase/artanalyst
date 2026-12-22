/// F2.5-A: central, side-effect-free educational access policy.
///
/// These are internal states, not account names or server authorization.
/// A verified snapshot is usable for the request that read it; it is not a
/// persisted permission. The future route/action boundary must revalidate it
/// and the current session. Nothing in this file grants a database write.
enum AccessMode {
  checking,
  unavailable,
  guest,
  unconfirmedAccount,
  account,
  inactiveStudent,
  student,
  patron,
}

enum AccessFeature {
  catalog,
  licenseGuide,
  analyzeArtwork,
  openMuseums,
  masterpieces,
  portraitSession,
  study,
  saveNewAnalysis,
  contribution,
  studentCode,
}

enum AccessDecision {
  allowed,
  reserveFirstAnalysis,
  createOrSignIn,
  confirmEmail,
  activeAccessRequired,
  studentCodeRequired,
  studentContributionUnavailable,
  signOutRequired,
  quotaFull,
  verificationRequired,
  artworkUnavailable,
  licenseRestricted,
}

/// Values produced by the catalogue classifier, never by a raw URL or label.
enum AnalysisScope { catalog, extended, unavailable, restricted }

class AccessArtwork {
  final String id;
  final AnalysisScope scope;
  const AccessArtwork(this.id, this.scope);
}

enum FirstAnalysisStatus { unchecked, available, claimed }

/// This describes the preview record read by a future storage adapter.
/// No visitor identity, storage write, or tracking is implemented in A.
class FirstAnalysis {
  final FirstAnalysisStatus status;
  final String? artworkId;

  const FirstAnalysis._(this.status, this.artworkId);
  static const unchecked = FirstAnalysis._(FirstAnalysisStatus.unchecked, null);
  static const available = FirstAnalysis._(FirstAnalysisStatus.available, null);

  factory FirstAnalysis.claimed(String canonicalArtworkId) {
    if (canonicalArtworkId.trim().isEmpty ||
        canonicalArtworkId.trim() != canonicalArtworkId) {
      throw ArgumentError.value(canonicalArtworkId, 'canonicalArtworkId');
    }
    return FirstAnalysis._(FirstAnalysisStatus.claimed, canonicalArtworkId);
  }
}

class AccessSnapshot {
  final AccessMode mode;
  final String? userId;
  final bool isAnonymous;
  /// Non-null only if the server reported a currently active entitlement.
  final DateTime? activeUntil;
  final int patronQuota;
  final int savedCount;

  const AccessSnapshot._(
    this.mode, {
    this.userId,
    this.isAnonymous = false,
    this.activeUntil,
    this.patronQuota = 0,
    this.savedCount = 0,
  });

  static const checking = AccessSnapshot._(AccessMode.checking);
  static const unavailable = AccessSnapshot._(AccessMode.unavailable);
  static const guest = AccessSnapshot._(AccessMode.guest);

  factory AccessSnapshot.unconfirmedAccount(String userId) {
    _checkId(userId);
    return AccessSnapshot._(AccessMode.unconfirmedAccount, userId: userId);
  }

  factory AccessSnapshot.student(
    String userId, {
    required DateTime? activeUntil,
    required bool isAnonymous,
  }) {
    _checkId(userId);
    // The current student entitlement RPC is for anonymous student sessions.
    // An adult profile flagged as student must never become a patron here.
    if (!isAnonymous && activeUntil != null) {
      throw const FormatException('Invalid student entitlement');
    }
    return AccessSnapshot._(
      activeUntil == null ? AccessMode.inactiveStudent : AccessMode.student,
      userId: userId,
      isAnonymous: isAnonymous,
      activeUntil: activeUntil,
    );
  }

  factory AccessSnapshot.confirmedAccount(
    String userId, {
    required DateTime? patronUntil,
    required int quota,
    required int savedCount,
  }) {
    _checkId(userId);
    const maxSafeInteger = 9007199254740991;
    if (quota < 0 || quota > maxSafeInteger ||
        savedCount < 0 || savedCount > maxSafeInteger) {
      throw const FormatException('Invalid analysis counts');
    }
    return AccessSnapshot._(
      patronUntil == null ? AccessMode.account : AccessMode.patron,
      userId: userId,
      activeUntil: patronUntil,
      patronQuota: quota,
      savedCount: savedCount,
    );
  }

  static void _checkId(String id) {
    if (id.trim().isEmpty || id.trim() != id) {
      throw const FormatException('Invalid identity');
    }
  }

  int get remainingPatronSlots =>
      savedCount >= patronQuota ? 0 : patronQuota - savedCount;

  bool get hasActiveEducationAccess =>
      mode == AccessMode.student || mode == AccessMode.patron;
}

class AccessPolicy {
  const AccessPolicy();

  AccessDecision decide(
    AccessSnapshot session,
    AccessFeature feature, {
    AccessArtwork? artwork,
    FirstAnalysis firstAnalysis = FirstAnalysis.unchecked,
  }) {
    // Educational catalogue and the existing legal guide remain public,
    // even if connectivity or identity verification fails.
    if (feature == AccessFeature.catalog ||
        feature == AccessFeature.licenseGuide) {
      return AccessDecision.allowed;
    }

    // Licensing and existence are independent of contribution or student
    // status. No entitlement overrides reproduction restrictions.
    if (feature == AccessFeature.analyzeArtwork ||
        feature == AccessFeature.saveNewAnalysis) {
      if (artwork == null || artwork.id.trim().isEmpty ||
          artwork.scope == AnalysisScope.unavailable) {
        return AccessDecision.artworkUnavailable;
      }
      if (artwork.scope == AnalysisScope.restricted) {
        return AccessDecision.licenseRestricted;
      }
    }

    final mode = session.mode;
    if (mode == AccessMode.checking || mode == AccessMode.unavailable) {
      return AccessDecision.verificationRequired;
    }

    if (feature == AccessFeature.studentCode) {
      // Existing redemption must not replace a signed-in adult.
      return mode == AccessMode.guest || session.isAnonymous
          ? AccessDecision.allowed
          : AccessDecision.signOutRequired;
    }

    if (feature == AccessFeature.contribution) {
      // Never invite a student, even if the anonymous code is expired.
      if (mode == AccessMode.student || mode == AccessMode.inactiveStudent) {
        return AccessDecision.studentContributionUnavailable;
      }
      if (mode == AccessMode.unconfirmedAccount) {
        return AccessDecision.confirmEmail;
      }
      return AccessDecision.allowed; // informational only during F2.5-A
    }

    if (mode == AccessMode.inactiveStudent) {
      return AccessDecision.studentCodeRequired;
    }

    if (mode == AccessMode.unconfirmedAccount) {
      return AccessDecision.confirmEmail;
    }

    if (feature == AccessFeature.analyzeArtwork) {
      final target = artwork!;
      if (session.hasActiveEducationAccess) return AccessDecision.allowed;
      if (target.scope != AnalysisScope.catalog) {
        return AccessDecision.activeAccessRequired;
      }
      if (mode == AccessMode.account) return AccessDecision.allowed;
      // A preview must be claimed before loading protected analysis. Only the
      // same canonical artwork can reopen; aliases are resolved by the caller.
      return switch (firstAnalysis.status) {
        FirstAnalysisStatus.unchecked => AccessDecision.verificationRequired,
        FirstAnalysisStatus.available => AccessDecision.reserveFirstAnalysis,
        FirstAnalysisStatus.claimed =>
          firstAnalysis.artworkId == target.id
              ? AccessDecision.allowed
              : AccessDecision.createOrSignIn,
      };
    }

    if (feature == AccessFeature.saveNewAnalysis) {
      if (!session.hasActiveEducationAccess) {
        return AccessDecision.activeAccessRequired;
      }
      if (mode == AccessMode.patron && session.remainingPatronSlots == 0) {
        return AccessDecision.quotaFull;
      }
      // Student quota and all actual writes must be enforced by a future
      // persistence/server phase. This is eligibility, not unlimited storage.
      return AccessDecision.allowed;
    }

    // Remaining private educational areas.
    return session.hasActiveEducationAccess
        ? AccessDecision.allowed
        : AccessDecision.activeAccessRequired;
  }
}
