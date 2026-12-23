import 'dart:async';

import 'package:art_analyst_app/core/access_policy.dart';
import 'package:art_analyst_app/core/first_analysis_gate.dart';
import 'package:art_analyst_app/core/first_analysis_store.dart';
import 'package:art_analyst_app/core/router/artwork_route_view.dart';
import 'package:art_analyst_app/core/router/app_routes.dart';
import 'package:art_analyst_app/core/router/catalogue_resume.dart';
import 'package:art_analyst_app/features/account/data/account_gateway.dart';
import 'package:art_analyst_app/features/account/views/account_view.dart';
import 'package:art_analyst_app/features/account/views/patron_session_boundary.dart';
import 'package:art_analyst_app/data/repositories/artwork_repository.dart';
import 'package:art_analyst_app/features/account/data/access_resolver.dart';
import 'package:art_analyst_app/features/account/data/patron_gateway.dart';
import 'package:art_analyst_app/features/account/data/teacher_access_gateway.dart';
import 'package:art_analyst_app/features/analysis/cubit/analysis_cubit.dart';
import 'package:art_analyst_app/features/analysis/views/analysis_view.dart';
import 'package:art_analyst_app/features/catalog/cubit/catalog_cubit.dart';
import 'package:art_analyst_app/features/catalog/cubit/catalog_state.dart';
import 'package:art_analyst_shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

const a = AccessArtwork('sp01-durero-1500', AnalysisScope.catalog);
const b = AccessArtwork(
    'a1000000-0000-0000-0000-000000000001', AnalysisScope.catalog);
const museum = AccessArtwork('live-wiki-100', AnalysisScope.extended);
const red = AccessArtwork('red', AnalysisScope.restricted);
const missing = AccessArtwork('missing', AnalysisScope.unavailable);
bool current() => true;

/// Simulates multiple clients sharing one origin and an exclusive lock.
/// Production uses the browser lock API and persistent storage instead.
class _Backend implements FirstAnalysisStorageBackend {
  String? value;
  int reads = 0;
  int writes = 0;
  int locks = 0;
  bool failRead = false;
  bool failWrite = false;
  bool dropWrite = false;
  bool failLock = false;
  Completer<void>? hold;
  final entered = Completer<void>();
  Future<void> _tail = Future<void>.value();

  @override
  String? read() {
    reads++;
    if (failRead) throw StateError('Read failed');
    return value;
  }

  @override
  void write(String canonicalId) {
    writes++;
    if (failWrite) throw StateError('Write failed');
    if (!dropWrite) value = canonicalId;
  }

  @override
  Future<String> exclusively(String Function() operation) async {
    locks++;
    if (failLock) throw StateError('Lock unavailable');
    final previous = _tail;
    final done = Completer<void>();
    _tail = done.future;
    try {
      await previous;
      if (!entered.isCompleted) entered.complete();
      if (hold != null) await hold!.future;
      return operation();
    } finally {
      done.complete();
    }
  }
}

class _Reader implements AccessReadGateway {
  final changes = StreamController<String?>.broadcast(sync: true);
  String? id;
  bool anonymous = false;
  bool failInit = false;
  bool confirmed = true;
  DateTime? until;

  @override
  String? get userId => id;
  @override
  bool get isAnonymous => anonymous;
  @override
  Stream<String?> get sessionChanges => changes.stream;

  void change(String? next, {bool anon = false}) {
    id = next;
    anonymous = anon;
    changes.add(next);
  }

  @override
  Future<void> initialize() async {
    if (failInit) throw StateError('Auth unavailable');
  }

  @override
  Future<PatronAudience> readPatronAudience() async => PatronAudience.account;

  @override
  Future<bool> readConfirmedAdultEmail() async => confirmed;

  @override
  Future<PatronStatus> loadPatronStatus() async =>
      PatronStatus(id!, until, 10, 0);

  @override
  Future<StudentAccess> loadStudentAccess() async =>
      StudentAccess(id!, null, until);
}

/// These UI integration cases have a static guest session. Supply a fresh
/// subscription per read with an explicit, zone-local cancellation Future.
/// The 20 domain tests above still exercise real broadcast session changes,
/// failures, cancellation and concurrent requests with the original reader.
class _WidgetReader extends _Reader {
  int initializations = 0;
  int subscriptions = 0;
  int cancellations = 0;

  @override
  Future<void> initialize() async {
    initializations++;
    await super.initialize();
  }

  @override
  Stream<String?> get sessionChanges {
    final controller = StreamController<String?>(
      sync: true,
      onListen: () {
        subscriptions++;
      },
      onCancel: () async {
        // Do not return the SDK's shared, already-completed cancellation
        // Future, which may have been created in a different test zone.
        await Future<void>.value();
        cancellations++;
      },
    );
    return controller.stream;
  }
}

/// Static, zone-local subscriptions keep these integration tests independent
/// of the SDK's cancellation timing. Identity is read again on every request.
class _ContextAccount extends _WidgetReader
    implements AccountGateway, PatronGateway {
  int registrations = 0;
  int confirmations = 0;
  int signIns = 0;
  bool flaggedStudent = false;

  @override
  Future<PatronAudience> readPatronAudience() async => id == null
      ? PatronAudience.guest
      : anonymous || flaggedStudent
          ? PatronAudience.student
          : PatronAudience.account;

  @override
  Future<void> register(String email, String password) async {
    registrations++;
  }

  @override
  Future<void> confirm(String email, String code) async {
    confirmations++;
    id = email;
    confirmed = true;
  }

  @override
  Future<void> signIn(String email, String password) async {
    signIns++;
    id = email;
  }

  @override
  Future<void> signOut() async {
    id = null;
  }

  @override
  Future<void> requestRecovery(String email) async {}

  @override
  Future<void> recover(String email, String code, String password) async {}

  @override
  Future<AccountProfile> loadProfile() async => AccountProfile(id!, null);

  @override
  Future<AccountProfile> saveAlias(String? alias) async =>
      AccountProfile(id!, alias);
}

/// Records the entry into the existing analysis loader without rendering
/// or downloading artwork images. Route tests verify the decision boundary.
class _RecordingAnalysis extends AnalysisCubit {
  final opened = <String>[];
  _RecordingAnalysis(ArtworkRepository repository)
      : super(repository: repository);

  @override
  Future<void> loadArtworkAnalysis(Artwork artwork, ArtworkImage? image) async {
    opened.add(artwork.id);
  }
}

void main() {
  test(
      'F2.5-C: contextual target cannot be an external URL or duplicate parameter',
      () {
    expect(
        CatalogueResume.fromUri(
            Uri.parse(CatalogueResume.account(a.id, register: true))),
        a.id);
    expect(
        CatalogueResume.fromUri(
            Uri.parse('/cuenta?obra=https%3A%2F%2Fevil.test')),
        isNull);
    expect(CatalogueResume.fromUri(Uri.parse('/cuenta?obra=one&obra=two')),
        isNull);
    expect(CatalogueResume.fromUri(Uri.parse('/cuenta?obra=..%2Festudio')),
        isNull);
  });

  test('F2.5-C: continuation requires a licensed member of the local catalogue',
      () async {
    final repository = ArtworkRepository(enableRemoteBackend: false);
    final catalog = CatalogCubit(repository: repository);
    addTearDown(catalog.close);
    await catalog.loadCatalog();
    final state = catalog.state as CatalogLoaded;
    expect(CatalogueResume.destination(state, a.id),
        AppRoutes.artworkReference('autorretrato-durero-1500'));
    expect(CatalogueResume.destination(state, 'live-wiki-100'), isNull);
    final restricted = state.artworks.firstWhere((art) =>
        state.primaryImages[art.id]?.semaphoreColor == LicenseSemaphore.red);
    expect(CatalogueResume.destination(state, restricted.id), isNull);
    expect(CatalogueResume.destination(const CatalogInitial(), a.id), isNull);
  });

  late _Backend backend;
  late _Reader reader;
  late FirstAnalysisStore store;
  late FirstAnalysisGate gate;

  setUp(() {
    backend = _Backend();
    reader = _Reader();
    store = FirstAnalysisStore(backend);
    gate = FirstAnalysisGate(reader, store);
  });
  tearDown(() async {
    await reader.changes.close();
  });

  Future<PreviewResult> open(AccessArtwork work) =>
      gate.check(work, isCurrent: current);

  group('F2.5-B: reservation persistence', () {
    test('reading a fresh visit never writes or acquires a claim', () {
      expect(store.read().status, FirstAnalysisStatus.available);
      expect(backend.writes, 0);
      expect(backend.locks, 0);
    });

    test('a reservation returns the persisted canonical ID', () async {
      final result = await store.reserve(a.id, isCurrent: current);
      expect(result.artworkId, a.id);
      expect(backend.value, a.id);
      expect(backend.writes, 1);
      expect(FirstAnalysisStore(backend).read().artworkId, a.id);
    });

    test('an existing record is never overwritten by a different work',
        () async {
      await store.reserve(a.id, isCurrent: current);
      final result = await store.reserve(b.id, isCurrent: current);
      expect(result.artworkId, a.id);
      expect(backend.value, a.id);
      expect(backend.writes, 1);
    });

    test('two clients racing for two works agree on one winner', () async {
      final results = await Future.wait([
        store.reserve(a.id, isCurrent: current),
        FirstAnalysisStore(backend).reserve(b.id, isCurrent: current),
      ]);
      expect(results[0].artworkId, a.id);
      expect(results[1].artworkId, a.id);
      expect(backend.writes, 1);
    });

    test('malformed stored values are not interpreted as a fresh visit',
        () async {
      for (final value in ['', ' ', 'not/a/canonical/id', 'x' * 161]) {
        backend.value = value;
        expect(store.read, throwsFormatException);
        await expectLater(
            store.reserve(a.id, isCurrent: current), throwsFormatException);
      }
      expect(backend.writes, 0);
    });

    test('silent storage write failure cannot grant a reservation', () async {
      backend.dropWrite = true;
      await expectLater(
          store.reserve(a.id, isCurrent: current), throwsStateError);
      expect(backend.value, isNull);
    });

    testWidgets('lock delivered after timeout cannot consume a work',
        (tester) async {
      // The simulated lock's initial Future must belong to the fake clock.
      final backend = _Backend();
      final store = FirstAnalysisStore(backend);
      backend.hold = Completer<void>();
      final pending = store.reserve(a.id, isCurrent: current);
      final rejection = expectLater(pending, throwsA(isA<TimeoutException>()));
      await tester.pump();
      expect(backend.entered.isCompleted, isTrue);
      await tester.pump(const Duration(seconds: 12));
      await rejection;
      backend.hold!.complete();
      await tester.pump();
      expect(backend.writes, 0);
    });

    test('cancelled request waiting for the lock cannot consume a work',
        () async {
      var active = true;
      backend.hold = Completer<void>();
      final pending = store.reserve(a.id, isCurrent: () => active);
      final rejection = expectLater(pending, throwsStateError);
      await backend.entered.future;
      active = false;
      backend.hold!.complete();
      await rejection;
      expect(backend.writes, 0);
    });
  });

  group('F2.5-B: guest analysis boundary', () {
    test('guest opens any eligible catalogue work and can return to it',
        () async {
      expect((await open(b)).outcome, PreviewOutcome.allowed);
      final reloaded = FirstAnalysisGate(reader, FirstAnalysisStore(backend));
      expect((await reloaded.check(b, isCurrent: current)).outcome,
          PreviewOutcome.allowed);
      expect(backend.value, b.id);
      expect(backend.writes, 1);
    });

    test('a distinct second work returns the first ID without another write',
        () async {
      expect((await open(a)).outcome, PreviewOutcome.allowed);
      final second = await open(b);
      expect(second.outcome, PreviewOutcome.secondArtwork);
      expect(second.firstArtworkId, a.id);
      expect(backend.writes, 1);
      expect((await open(a)).outcome, PreviewOutcome.allowed);
    });

    test(
        'extended areas, restricted and missing works never consume the preview',
        () async {
      expect((await open(museum)).outcome, PreviewOutcome.unchangedFlow);
      expect((await open(red)).outcome, PreviewOutcome.unavailable);
      expect((await open(missing)).outcome, PreviewOutcome.unavailable);
      expect(backend.reads + backend.writes + backend.locks, 0);
      expect((await open(a)).outcome, PreviewOutcome.allowed);
    });

    test(
        'existing adult, patron and student flows do not read or write a preview',
        () async {
      reader.change('adult');
      expect((await open(a)).outcome, PreviewOutcome.unchangedFlow);
      reader.until = DateTime.utc(2030);
      expect((await open(a)).outcome, PreviewOutcome.unchangedFlow);
      reader.change('student', anon: true);
      expect((await open(a)).outcome, PreviewOutcome.unchangedFlow);
      reader.until = null;
      expect((await open(a)).outcome, PreviewOutcome.studentCodeRequired);
      expect(backend.reads + backend.writes + backend.locks, 0);
    });

    test('F2.5-C: an unconfirmed account cannot consume or bypass the preview',
        () async {
      reader.change('adult');
      reader.confirmed = false;
      expect((await open(a)).outcome, PreviewOutcome.confirmEmail);
      expect(backend.reads + backend.writes + backend.locks, 0);
      reader.confirmed = true;
      expect((await open(a)).outcome, PreviewOutcome.unchangedFlow);
    });

    test('sign-in and sign-out do not reset the visitor record', () async {
      expect((await open(a)).outcome, PreviewOutcome.allowed);
      reader.change('adult');
      expect((await open(b)).outcome, PreviewOutcome.unchangedFlow);
      reader.change(null);
      expect((await open(b)).outcome, PreviewOutcome.secondArtwork);
      expect(backend.value, a.id);
      expect(backend.writes, 1);
    });

    test('identity verification failure never creates a preview', () async {
      reader.failInit = true;
      expect((await open(a)).outcome, PreviewOutcome.unavailable);
      expect(backend.reads + backend.writes, 0);
    });

    test('storage or locking failures never grant a new preview', () async {
      backend.failRead = true;
      expect((await open(a)).outcome, PreviewOutcome.unavailable);
      backend.failRead = false;
      backend.failLock = true;
      expect((await open(a)).outcome, PreviewOutcome.unavailable);
      backend.failLock = false;
      backend.failWrite = true;
      expect((await open(a)).outcome, PreviewOutcome.unavailable);
      backend.failWrite = false;
      backend.dropWrite = true;
      expect((await open(a)).outcome, PreviewOutcome.unavailable);
      expect(backend.value, isNull);
    });

    test('an invalid guest record is preserved and access withheld', () async {
      backend.value = 'invalid/record';
      expect((await open(a)).outcome, PreviewOutcome.unavailable);
      expect(backend.value, 'invalid/record');
      expect(backend.writes, 0);
    });

    test('concurrent guest decisions on different works allow only the winner',
        () async {
      final results = await Future.wait([
        open(a),
        FirstAnalysisGate(reader, FirstAnalysisStore(backend))
            .check(b, isCurrent: current),
      ]);
      expect(
          results.where((r) => r.outcome == PreviewOutcome.allowed).length, 1);
      expect(
          results
              .where((r) => r.outcome == PreviewOutcome.secondArtwork)
              .length,
          1);
      expect(results[0].firstArtworkId, results[1].firstArtworkId);
      expect(backend.writes, 1);
    });

    test('session changes while waiting for reservation cannot consume a work',
        () async {
      backend.hold = Completer<void>();
      final pending = open(a);
      await backend.entered.future;
      reader.change('adult');
      reader.change(null);
      backend.hold!.complete();
      expect((await pending).outcome, PreviewOutcome.unavailable);
      expect(backend.writes, 0);
    });

    test('abandoned route waiting for reservation cannot consume a work',
        () async {
      var active = true;
      backend.hold = Completer<void>();
      final pending = gate.check(a, isCurrent: () => active);
      await backend.entered.future;
      active = false;
      backend.hold!.complete();
      expect((await pending).outcome, PreviewOutcome.unavailable);
      expect(backend.writes, 0);
    });

    test('session stream error invalidates pending reservation', () async {
      backend.hold = Completer<void>();
      final pending = open(a);
      await backend.entered.future;
      reader.changes.addError(StateError('Session unavailable'));
      backend.hold!.complete();
      expect((await pending).outcome, PreviewOutcome.unavailable);
      expect(backend.writes, 0);
    });
  });

  group('F2.5-B: actual catalogue route boundary', () {
    GoRouter routerFor(
      FirstAnalysisGate gate,
      String slug, {
      _ContextAccount? account,
    }) =>
        GoRouter(
          initialLocation: AppRoutes.artworkReference(slug),
          overridePlatformDefaultLocation: true,
          redirect: (_, state) => AppRoutes.redirect(state.uri),
          routes: [
            if (account != null) ...[
              GoRoute(
                  path: AppRoutes.account,
                  builder: (_, state) => AccountView(
                        gateway: account,
                        resumeArtworkId: CatalogueResume.fromUri(state.uri),
                        registerInitially:
                            state.uri.queryParameters['modo'] == 'registro',
                      )),
              GoRoute(
                  path: AppRoutes.patrons,
                  builder: (_, __) =>
                      const Scaffold(body: Text('Mecenas de prueba'))),
            ],
            GoRoute(
              path: '/obra/:slug',
              pageBuilder: (_, state) {
                final reference = state.pathParameters['slug']!;
                return NoTransitionPage<void>(
                  key: state.pageKey,
                  child: Scaffold(
                      body: ArtworkRouteView(
                    key: ValueKey(reference),
                    reference: reference,
                    previewGate: gate,
                  )),
                );
              },
            ),
            GoRoute(
              path: AppRoutes.catalog,
              builder: (_, __) =>
                  const Scaffold(body: Text('Catálogo de prueba')),
            ),
          ],
        );

    Future<void> mount(
      WidgetTester tester,
      GoRouter router,
      CatalogCubit catalog,
      _RecordingAnalysis analysis, {
      PatronGateway? patron,
    }) async {
      expect(catalog.state, isA<CatalogLoaded>(),
          reason: 'El catálogo debe estar cargado antes de navegar.');
      await tester.pumpWidget(MultiBlocProvider(
        providers: [
          BlocProvider.value(value: catalog),
          BlocProvider<AnalysisCubit>.value(value: analysis),
        ],
        child: PatronHeaderScope(
            gateway: patron, child: MaterialApp.router(routerConfig: router)),
      ));
    }

    Future<void> waitFor(
      WidgetTester tester,
      Finder expected,
      _Backend backend,
      _WidgetReader reader,
      GoRouter router,
      CatalogCubit catalog,
      _RecordingAnalysis analysis,
    ) async {
      // The recording loader intentionally leaves AnalysisInitial, so
      // pumpAndSettle would wait on the indeterminate progress indicator.
      // Poll only until the expected screen exists, never on a fixed delay.
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (expected.evaluate().isNotEmpty) break;
        // Repository/catalogue and SDK futures can originate outside the
        // simulated clock. Yield to the real event loop between frames.
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      }
      final visible = tester
          .widgetList<Text>(find.byType(Text))
          .map((t) => t.data ?? t.textSpan?.toPlainText() ?? '')
          .join(' | ');
      expect(expected, findsOneWidget,
          reason: 'Ruta: ${router.routeInformationProvider.value.uri.path}; '
              'catálogo: ${catalog.state.runtimeType}; '
              'Auth init: ${reader.initializations}, '
              'suscripciones: ${reader.subscriptions}, cierres: ${reader.cancellations}; '
              'lecturas: ${backend.reads}, locks: ${backend.locks}, '
              'escrituras: ${backend.writes}; análisis: ${analysis.opened}; '
              'textos: $visible');
    }

    testWidgets('first opens loader, second does not, reopening first works',
        (tester) async {
      final backend = _Backend();
      final reader = _WidgetReader();
      final gate = FirstAnalysisGate(reader, FirstAnalysisStore(backend));
      addTearDown(reader.changes.close);
      final repository = ArtworkRepository(enableRemoteBackend: false);
      final catalog = CatalogCubit(repository: repository);
      final analysis = _RecordingAnalysis(repository);
      final router = routerFor(gate, 'mona-lisa-leonardo-da-vinci');
      addTearDown(catalog.close);
      addTearDown(analysis.close);
      addTearDown(router.dispose);
      await tester.runAsync(catalog.loadCatalog);

      await mount(tester, router, catalog, analysis);
      await waitFor(
          tester,
          find.textContaining(
              'La reproducción de esta obra no está disponible'),
          backend,
          reader,
          router,
          catalog,
          analysis);
      expect(analysis.opened, isEmpty);
      expect(backend.value, isNull);

      router.go(AppRoutes.artworkReference('autorretrato-durero-1500'));
      await waitFor(tester, find.byType(AnalysisView), backend, reader, router,
          catalog, analysis);
      expect(analysis.opened, [a.id]);
      expect(backend.value, a.id);

      router.go(AppRoutes.artworkReference(
          'autorretrato-con-sombrero-de-paja-van-gogh'));
      await waitFor(tester, find.text('Volver a mi primera obra'), backend,
          reader, router, catalog, analysis);
      expect(analysis.opened, [a.id]);
      expect(find.byType(AnalysisView), findsNothing);
      expect(find.text('¡Sigue descubriendo el arte!'), findsOneWidget);
      expect(find.text('Crear una cuenta gratuita'), findsOneWidget);

      // Exercise the actual button instead of forcing the destination in the test.
      await tester.ensureVisible(find.text('Volver a mi primera obra'));
      await tester.tap(find.text('Volver a mi primera obra'));
      await waitFor(tester, find.byType(AnalysisView), backend, reader, router,
          catalog, analysis);
      expect(router.routeInformationProvider.value.uri.path,
          AppRoutes.artworkReference('autorretrato-durero-1500'));
      expect(analysis.opened, [a.id, a.id]);
      expect(backend.writes, 1);
      expect(reader.subscriptions, greaterThan(0));
      expect(reader.cancellations, reader.subscriptions,
          reason: 'La verificación debe cerrar las suscripciones.');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('failed storage offers retry without entering the loader',
        (tester) async {
      final backend = _Backend()..failRead = true;
      final reader = _WidgetReader();
      final gate = FirstAnalysisGate(reader, FirstAnalysisStore(backend));
      addTearDown(reader.changes.close);
      final repository = ArtworkRepository(enableRemoteBackend: false);
      final catalog = CatalogCubit(repository: repository);
      final analysis = _RecordingAnalysis(repository);
      final router = routerFor(gate, 'autorretrato-durero-1500');
      addTearDown(catalog.close);
      addTearDown(analysis.close);
      addTearDown(router.dispose);
      await tester.runAsync(catalog.loadCatalog);

      await mount(tester, router, catalog, analysis);
      await waitFor(tester, find.text('Reintentar'), backend, reader, router,
          catalog, analysis);
      expect(analysis.opened, isEmpty);
      expect(backend.value, isNull);

      backend.failRead = false;
      await tester.tap(find.text('Reintentar'));
      await waitFor(tester, find.byType(AnalysisView), backend, reader, router,
          catalog, analysis);
      expect(analysis.opened, [a.id]);
      expect(backend.writes, 1);
      expect(reader.subscriptions, greaterThan(0));
      expect(reader.cancellations, reader.subscriptions,
          reason: 'La verificación debe cerrar las suscripciones.');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets(
        'F2.5-C: guest register confirms email and returns to selected work',
        (tester) async {
      final backend = _Backend()..value = a.id;
      final reader = _ContextAccount();
      final gate = FirstAnalysisGate(reader, FirstAnalysisStore(backend));
      addTearDown(reader.changes.close);
      final repository = ArtworkRepository(enableRemoteBackend: false);
      final catalog = CatalogCubit(repository: repository);
      final analysis = _RecordingAnalysis(repository);
      final router = routerFor(
          gate, 'autorretrato-con-sombrero-de-paja-van-gogh',
          account: reader);
      addTearDown(catalog.close);
      addTearDown(analysis.close);
      addTearDown(router.dispose);
      await tester.runAsync(catalog.loadCatalog);
      await mount(tester, router, catalog, analysis, patron: reader);
      Future<void> wait(Finder finder) =>
          waitFor(tester, finder, backend, reader, router, catalog, analysis);
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pump();
      }

      await wait(find.byKey(const ValueKey('continuation-patron')));
      expect(analysis.opened, isEmpty);
      expect(find.text('Crear una cuenta gratuita'), findsOneWidget);
      final target = (catalog.state as CatalogLoaded).artworks.singleWhere(
          (art) =>
              art.effectiveSlug ==
              'autorretrato-con-sombrero-de-paja-van-gogh');
      await tap(find.byKey(const ValueKey('continuation-register')));
      await wait(find.byKey(const ValueKey('account-password')));
      expect(router.routeInformationProvider.value.uri.path, AppRoutes.account);
      expect(CatalogueResume.fromUri(router.routeInformationProvider.value.uri),
          target.id);
      expect(find.text('Crear cuenta'), findsOneWidget);
      await tester.enterText(
          find.byKey(const ValueKey('account-email')), 'test@example.test');
      await tester.enterText(
          find.byKey(const ValueKey('account-password')), 'Prueba-local-2026');
      await tap(find.byKey(const ValueKey('account-submit')));
      await wait(find.byKey(const ValueKey('account-code')));
      expect(reader.registrations, 1);
      expect(analysis.opened, isEmpty);
      expect(reader.userId, isNull);
      await tester.enterText(
          find.byKey(const ValueKey('account-code')), '123456');
      await tap(find.byKey(const ValueKey('account-submit')));
      await wait(find.byType(AnalysisView));
      expect(reader.confirmations, 1);
      expect(analysis.opened, [target.id]);
      expect(backend.value, a.id);
      expect(backend.writes, 0);
      expect(router.routeInformationProvider.value.uri.path,
          AppRoutes.artwork(target));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets(
        'F2.5-C: sign in without verified email does not return; retry does',
        (tester) async {
      final backend = _Backend()..value = a.id;
      final reader = _ContextAccount()..confirmed = false;
      final gate = FirstAnalysisGate(reader, FirstAnalysisStore(backend));
      addTearDown(reader.changes.close);
      final repository = ArtworkRepository(enableRemoteBackend: false);
      final catalog = CatalogCubit(repository: repository);
      final analysis = _RecordingAnalysis(repository);
      final router = routerFor(
          gate, 'autorretrato-con-sombrero-de-paja-van-gogh',
          account: reader);
      addTearDown(catalog.close);
      addTearDown(analysis.close);
      addTearDown(router.dispose);
      await tester.runAsync(catalog.loadCatalog);
      await mount(tester, router, catalog, analysis, patron: reader);
      Future<void> wait(Finder finder) =>
          waitFor(tester, finder, backend, reader, router, catalog, analysis);
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pump();
      }

      await wait(find.byKey(const ValueKey('continuation-login')));
      await tap(find.byKey(const ValueKey('continuation-login')));
      await wait(find.byKey(const ValueKey('account-password')));
      expect(find.text('Iniciar sesión'), findsOneWidget);
      await tester.enterText(
          find.byKey(const ValueKey('account-email')), 'test@example.test');
      await tester.enterText(
          find.byKey(const ValueKey('account-password')), 'Prueba-local-2026');
      await tap(find.byKey(const ValueKey('account-submit')));
      await wait(
          find.textContaining('No pudimos comprobar tu correo y acceso'));
      expect(analysis.opened, isEmpty);
      expect(router.routeInformationProvider.value.uri.path, AppRoutes.account);
      expect(reader.signIns, 1);
      reader.confirmed = true;
      await tap(find.byKey(const ValueKey('account-resume')));
      await wait(find.byType(AnalysisView));
      expect(analysis.opened.length, 1);
      expect(backend.value, a.id);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets(
        'F2.5-C: an inactive student sees neutral access, not a contribution',
        (tester) async {
      final backend = _Backend()..value = a.id;
      final reader = _ContextAccount()
        ..id = 'student'
        ..anonymous = true;
      final gate = FirstAnalysisGate(reader, FirstAnalysisStore(backend));
      addTearDown(reader.changes.close);
      final repository = ArtworkRepository(enableRemoteBackend: false);
      final catalog = CatalogCubit(repository: repository);
      final analysis = _RecordingAnalysis(repository);
      final router = routerFor(
          gate, 'autorretrato-con-sombrero-de-paja-van-gogh',
          account: reader);
      addTearDown(catalog.close);
      addTearDown(analysis.close);
      addTearDown(router.dispose);
      await tester.runAsync(catalog.loadCatalog);
      await mount(tester, router, catalog, analysis, patron: reader);
      await waitFor(
          tester,
          find.text('Tu acceso estudiantil necesita un código vigente.'),
          backend,
          reader,
          router,
          catalog,
          analysis);
      expect(find.byKey(const ValueKey('continuation-patron')), findsNothing);
      expect(find.byKey(const ValueKey('continuation-register')), findsNothing);
      expect(analysis.opened, isEmpty);
      expect(backend.reads, 0);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('F2.5-C: mobile tonal return buttons and actual Mecenas route',
        (tester) async {
      tester.view.physicalSize = const Size(360, 720);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final backend = _Backend()..value = a.id;
      final reader = _ContextAccount();
      final gate = FirstAnalysisGate(reader, FirstAnalysisStore(backend));
      addTearDown(reader.changes.close);
      final repository = ArtworkRepository(enableRemoteBackend: false);
      final catalog = CatalogCubit(repository: repository);
      final analysis = _RecordingAnalysis(repository);
      final router = routerFor(
          gate, 'autorretrato-con-sombrero-de-paja-van-gogh',
          account: reader);
      addTearDown(catalog.close);
      addTearDown(analysis.close);
      addTearDown(router.dispose);
      await tester.runAsync(catalog.loadCatalog);
      await mount(tester, router, catalog, analysis, patron: reader);
      final first = find.byKey(const ValueKey('continuation-first'));
      final catalogue = find.byKey(const ValueKey('continuation-catalogue'));
      final patron = find.byKey(const ValueKey('continuation-patron'));
      await waitFor(tester, patron, backend, reader, router, catalog, analysis);
      expect(tester.getTopLeft(first).dy,
          lessThan(tester.getTopLeft(catalogue).dy));
      final firstStyle = tester.widget<FilledButton>(first).style!;
      final catalogueStyle = tester.widget<FilledButton>(catalogue).style!;
      final colors = Theme.of(tester.element(first)).colorScheme;
      expect(firstStyle.backgroundColor!.resolve({}), colors.primaryContainer);
      expect(
          catalogueStyle.backgroundColor!.resolve({}), colors.primaryContainer);
      await tester.ensureVisible(patron);
      await tester.tap(patron);
      await waitFor(tester, find.text('Mecenas de prueba'), backend, reader,
          router, catalog, analysis);
      expect(router.routeInformationProvider.value.uri.path, AppRoutes.patrons);
      expect(analysis.opened, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
