import 'package:art_analyst_app/core/access_catalog.dart';
import 'package:art_analyst_app/core/access_policy.dart';
import 'package:art_analyst_app/data/repositories/artwork_repository.dart';
import 'package:art_analyst_app/features/catalog/cubit/catalog_cubit.dart';
import 'package:art_analyst_app/features/catalog/cubit/catalog_state.dart';
import 'package:art_analyst_shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

const policy = AccessPolicy();
const catalogWork = AccessArtwork('catalog-a', AnalysisScope.catalog);
const anotherWork = AccessArtwork('catalog-b', AnalysisScope.catalog);
const museumWork = AccessArtwork('museum-a', AnalysisScope.extended);
const redWork = AccessArtwork('red-a', AnalysisScope.restricted);
const unknownWork = AccessArtwork('unknown', AnalysisScope.unavailable);
final serverUntil = DateTime.utc(2030, 1, 1);
final account = AccessSnapshot.confirmedAccount('a',
    patronUntil: null, quota: 0, savedCount: 0);
final expiredPatron = AccessSnapshot.confirmedAccount('p',
    patronUntil: null, quota: 30, savedCount: 20);
final patron = AccessSnapshot.confirmedAccount('p',
    patronUntil: serverUntil, quota: 20, savedCount: 10);
final student = AccessSnapshot.student('s',
    activeUntil: serverUntil, isAnonymous: true);
final inactiveStudent = AccessSnapshot.student('s',
    activeUntil: null, isAnonymous: true);
final flaggedStudentAccount = AccessSnapshot.student('s-adult',
    activeUntil: null, isAnonymous: false);
final unconfirmed = AccessSnapshot.unconfirmedAccount('u');
const extendedFeatures = [
  AccessFeature.openMuseums,
  AccessFeature.masterpieces,
  AccessFeature.portraitSession,
  AccessFeature.study,
];

AccessDecision analyze(AccessSnapshot session, AccessArtwork work, {
  FirstAnalysis first = FirstAnalysis.unchecked,
}) => policy.decide(session, AccessFeature.analyzeArtwork,
    artwork: work, firstAnalysis: first);

AccessDecision save(AccessSnapshot session, AccessArtwork work) =>
    policy.decide(session, AccessFeature.saveNewAnalysis, artwork: work);

Artwork item(String id) => Artwork(id: id, externalId: id,
    source: 'wikimedia', title: 'Test $id');

ArtworkImage reproduction(String id, {
  LicenseSemaphore color = LicenseSemaphore.green,
  String? url = 'https://example.invalid/image.jpg',
  String? imageId,
}) => ArtworkImage(
  id: imageId ?? 'image-$id', artworkId: id, imageUrl: url,
  licenseType: LicenseType.cc0, semaphoreColor: color,
);

void main() {
  group('F2.5-A: central access policy', () {
    final sessions = [
      AccessSnapshot.checking, AccessSnapshot.unavailable,
      AccessSnapshot.guest, unconfirmed, account, expiredPatron,
      inactiveStudent, flaggedStudentAccount, student, patron,
    ];

    test('public catalogue and legal guide do not depend on connectivity', () {
      for (final session in sessions) {
        expect(policy.decide(session, AccessFeature.catalog), AccessDecision.allowed);
        expect(policy.decide(session, AccessFeature.licenseGuide), AccessDecision.allowed);
      }
    });
    test('a guest without a verified preview record cannot load analysis', () {
      expect(analyze(AccessSnapshot.guest, catalogWork), AccessDecision.verificationRequired);
    });
    test('first free analysis requires reservation before showing it', () {
      expect(analyze(AccessSnapshot.guest, catalogWork, first: FirstAnalysis.available),
        AccessDecision.reserveFirstAnalysis);
    });
    test('a guest can reopen the same canonical artwork', () {
      expect(analyze(AccessSnapshot.guest, catalogWork,
        first: FirstAnalysis.claimed(catalogWork.id)), AccessDecision.allowed);
    });
    test('a different second catalogue artwork asks for an account', () {
      expect(analyze(AccessSnapshot.guest, anotherWork,
        first: FirstAnalysis.claimed(catalogWork.id)), AccessDecision.createOrSignIn);
    });
    test('museum results cannot consume or reuse the public preview', () {
      for (final trial in [FirstAnalysis.available, FirstAnalysis.claimed(museumWork.id)]) {
        expect(analyze(AccessSnapshot.guest, museumWork, first: trial),
          AccessDecision.activeAccessRequired);
      }
    });
    test('confirmed account analyzes any ordinary catalogue artwork', () {
      for (final work in [catalogWork, anotherWork]) {
        expect(analyze(account, work), AccessDecision.allowed);
      }
      expect(analyze(account, museumWork), AccessDecision.activeAccessRequired);
    });
    test('unconfirmed account does not receive confirmed-account access', () {
      expect(analyze(unconfirmed, catalogWork), AccessDecision.confirmEmail);
      expect(policy.decide(unconfirmed, AccessFeature.study), AccessDecision.confirmEmail);
    });
    test('expired or revoked patron keeps counts but loses paid access', () {
      expect(expiredPatron.mode, AccessMode.account);
      expect(expiredPatron.patronQuota, 30);
      expect(expiredPatron.remainingPatronSlots, 10);
      expect(analyze(expiredPatron, catalogWork), AccessDecision.allowed);
      expect(analyze(expiredPatron, museumWork), AccessDecision.activeAccessRequired);
      expect(save(expiredPatron, catalogWork), AccessDecision.activeAccessRequired);
    });
    test('paid and student access can analyze catalogue and museum works', () {
      for (final session in [student, patron]) {
        expect(analyze(session, catalogWork), AccessDecision.allowed);
        expect(analyze(session, museumWork), AccessDecision.allowed);
      }
    });
    test('private educational sections are gated consistently', () {
      for (final feature in extendedFeatures) {
        for (final session in [AccessSnapshot.guest, account, expiredPatron]) {
          expect(policy.decide(session, feature), AccessDecision.activeAccessRequired);
        }
        for (final session in [student, patron]) {
          expect(policy.decide(session, feature), AccessDecision.allowed);
        }
        expect(policy.decide(inactiveStudent, feature), AccessDecision.studentCodeRequired);
      }
    });
    test('inactive student cannot fall back to adult account or guest trial', () {
      for (final session in [inactiveStudent, flaggedStudentAccount]) {
        expect(analyze(session, catalogWork, first: FirstAnalysis.available),
          AccessDecision.studentCodeRequired);
        expect(save(session, catalogWork), AccessDecision.studentCodeRequired);
      }
    });
    test('guest and free account have no persistent saving eligibility', () {
      for (final session in [AccessSnapshot.guest, account, expiredPatron]) {
        expect(save(session, catalogWork), AccessDecision.activeAccessRequired);
      }
    });
    test('active student has saving eligibility without assigned patron quota', () {
      expect(student.patronQuota, 0);
      expect(save(student, catalogWork), AccessDecision.allowed);
    });
    test('active patron with a remaining slot is eligible to save', () {
      expect(patron.remainingPatronSlots, 10);
      expect(save(patron, catalogWork), AccessDecision.allowed);
    });
    test('full or over-quota patron can analyze without creating another saved work', () {
      for (final saved in [20, 21]) {
        final full = AccessSnapshot.confirmedAccount('p',
          patronUntil: serverUntil, quota: 20, savedCount: saved);
        expect(full.remainingPatronSlots, 0);
        expect(save(full, catalogWork), AccessDecision.quotaFull);
        expect(analyze(full, museumWork), AccessDecision.allowed);
      }
    });
    test('restricted reproduction has priority for every mode and saving', () {
      for (final session in sessions) {
        expect(analyze(session, redWork), AccessDecision.licenseRestricted);
        expect(save(session, redWork), AccessDecision.licenseRestricted);
        expect(analyze(session, unknownWork), AccessDecision.artworkUnavailable);
        expect(policy.decide(session, AccessFeature.analyzeArtwork), AccessDecision.artworkUnavailable);
      }
    });
    test('student contribution entry is unavailable regardless of entitlement', () {
      for (final session in [student, inactiveStudent, flaggedStudentAccount]) {
        expect(policy.decide(session, AccessFeature.contribution),
          AccessDecision.studentContributionUnavailable);
      }
      for (final session in [AccessSnapshot.guest, account, expiredPatron, patron]) {
        expect(policy.decide(session, AccessFeature.contribution), AccessDecision.allowed);
      }
    });
    test('student redemption requires guest or anonymous student session', () {
      for (final session in [AccessSnapshot.guest, student, inactiveStudent]) {
        expect(policy.decide(session, AccessFeature.studentCode), AccessDecision.allowed);
      }
      for (final session in [account, patron, unconfirmed, flaggedStudentAccount]) {
        expect(policy.decide(session, AccessFeature.studentCode), AccessDecision.signOutRequired);
      }
    });
    test('pending or unavailable verification cannot grant private access', () {
      for (final session in [AccessSnapshot.checking, AccessSnapshot.unavailable]) {
        expect(analyze(session, catalogWork, first: FirstAnalysis.available),
          AccessDecision.verificationRequired);
        expect(save(session, catalogWork), AccessDecision.verificationRequired);
        for (final feature in [...extendedFeatures, AccessFeature.contribution, AccessFeature.studentCode]) {
          expect(policy.decide(session, feature), AccessDecision.verificationRequired);
        }
      }
    });
    test('malformed identity, count or student facts cannot become a grant', () {
      expect(() => FirstAnalysis.claimed(' '), throwsArgumentError);
      expect(() => AccessSnapshot.unconfirmedAccount(''), throwsFormatException);
      expect(() => AccessSnapshot.student('s', activeUntil: serverUntil,
        isAnonymous: false), throwsFormatException);
      for (final value in [-1, 9007199254740992]) {
        expect(() => AccessSnapshot.confirmedAccount('p', patronUntil: serverUntil,
          quota: value, savedCount: 0), throwsFormatException);
        expect(() => AccessSnapshot.confirmedAccount('p', patronUntil: serverUntil,
          quota: 10, savedCount: value), throwsFormatException);
      }
    });
  });

  group('F2.5-A: canonical catalogue classification', () {
    const classifier = AccessCatalog();
    final a = item('a');
    final b = item('red');
    final remote = item('live-wiki-123');
    final imageA = reproduction(a.id);
    final imageB = reproduction(b.id, color: LicenseSemaphore.red);
    final imageRemote = reproduction(remote.id);
    final loaded = CatalogLoaded(
      artworks: [a, b],
      primaryImages: {a.id: imageA, b.id: imageB},
      remoteArtworks: [remote], remoteImages: {remote.id: imageRemote},
      searchQuery: 'no matching title',
    );

    test('free membership is independent of filters and remote results', () {
      expect(classifier.classify(loaded, a, imageA).scope, AnalysisScope.catalog);
      expect(classifier.classify(loaded, remote, imageRemote).scope, AnalysisScope.extended);
    });
    test('catalogue restricted reproduction cannot be replaced by a green result', () {
      expect(classifier.classify(loaded, b, reproduction(b.id)).scope,
        AnalysisScope.restricted);
    });
    test('missing, mismatched, or duplicate catalogue evidence is unavailable', () {
      expect(classifier.classify(loaded, a, null).scope, AnalysisScope.unavailable);
      expect(classifier.classify(loaded, a, imageRemote).scope, AnalysisScope.unavailable);
      expect(classifier.classify(loaded, a, reproduction(a.id, imageId: 'other')).scope,
        AnalysisScope.unavailable);
      final duplicates = CatalogLoaded(artworks: [a, a], primaryImages: {a.id: imageA});
      expect(classifier.classify(duplicates, a, imageA).scope, AnalysisScope.unavailable);
    });
    test('resolved fresh museum link is never a free catalogue member', () {
      final fresh = item('live-wiki-456');
      expect(classifier.classify(loaded, fresh, reproduction(fresh.id)).scope,
        AnalysisScope.extended);
      expect(classifier.classify(loaded, fresh, reproduction(fresh.id, url: null)).scope,
        AnalysisScope.unavailable);
      expect(classifier.classify(loaded, fresh,
        reproduction(fresh.id, color: LicenseSemaphore.red)).scope, AnalysisScope.restricted);
    });
    testWidgets('actual local catalogue retains all 34 eligible works',
      (tester) async {
        final cubit = CatalogCubit(repository: ArtworkRepository(enableRemoteBackend: false));
        addTearDown(cubit.close);
        await tester.runAsync(cubit.loadCatalog);
        final current = cubit.state as CatalogLoaded;
        final works = current.artworks.map((work) =>
          classifier.classify(current, work, current.primaryImages[work.id])).toList();
        expect(current.ordinaryRegisteredCount, 34);
        expect(works.where((work) => work.scope == AnalysisScope.catalog).length, 34);
        expect(works.any((work) => work.scope == AnalysisScope.restricted), isTrue);
      },
    );
  });
}
