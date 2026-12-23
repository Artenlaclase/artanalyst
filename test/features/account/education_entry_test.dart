import 'dart:async';

import 'package:art_analyst_app/core/first_analysis_gate.dart';
import 'package:art_analyst_app/core/first_analysis_store.dart';
import 'package:art_analyst_app/core/router/app_router.dart';
import 'package:art_analyst_app/core/router/artwork_route_view.dart';
import 'package:art_analyst_app/core/router/app_routes.dart';
import 'package:art_analyst_app/data/repositories/artwork_repository.dart';
import 'package:art_analyst_app/data/services/open_museum_search_service.dart';
import 'package:art_analyst_app/features/analysis/cubit/analysis_cubit.dart';
import 'package:art_analyst_app/features/analysis/cubit/analysis_state.dart';
import 'package:art_analyst_app/features/analysis/views/analysis_view.dart';
import 'package:art_analyst_app/features/account/data/access_resolver.dart';
import 'package:art_analyst_app/features/account/data/account_gateway.dart';
import 'package:art_analyst_app/features/account/data/patron_gateway.dart';
import 'package:art_analyst_app/features/account/data/teacher_access_gateway.dart';
import 'package:art_analyst_app/features/catalog/cubit/catalog_cubit.dart';
import 'package:art_analyst_app/features/catalog/cubit/catalog_state.dart';
import 'package:art_analyst_app/features/catalog/views/widgets/open_museum_explorer.dart';
import 'package:art_analyst_app/features/catalog/views/widgets/restricted_artworks_view.dart';
import 'package:art_analyst_app/features/session/views/self_portraits_session_view.dart';
import 'package:art_analyst_app/features/study/views/study_view.dart';
import 'package:art_analyst_shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

class _Session implements AccessReadGateway, AccountGateway, PatronGateway {
  String? id;
  bool anonymous = false;
  bool confirmed = true;
  bool fail = false;
  DateTime? until;
  int writes = 0;
  final _listeners = <StreamController<String?>>{};

  @override
  String? get userId => id;
  @override
  bool get isAnonymous => anonymous;

  // Each subscription receives its own cancellation Future in the test zone.
  @override
  Stream<String?> get sessionChanges {
    late StreamController<String?> controller;
    controller = StreamController<String?>(
      sync: true,
      onListen: () { _listeners.add(controller); },
      onCancel: () async {
        _listeners.remove(controller);
        await Future<void>.value();
      },
    );
    return controller.stream;
  }

  void change(String? next, {bool student = false, DateTime? expires}) {
    id = next;
    anonymous = student;
    until = expires;
    for (final listener in List.of(_listeners)) {
      if (_listeners.contains(listener)) listener.add(next);
    }
  }

  @override
  Future<void> initialize() async {
    if (fail) throw StateError('Unavailable');
  }
  @override
  Future<PatronAudience> readPatronAudience() async => id == null
      ? PatronAudience.guest : anonymous ? PatronAudience.student : PatronAudience.account;
  @override
  Future<bool> readConfirmedAdultEmail() async => confirmed;
  @override
  Future<StudentAccess> loadStudentAccess() async => StudentAccess(id!, null, until);
  @override
  Future<PatronStatus> loadPatronStatus() async => PatronStatus(id!, until, 0, 0);
  @override
  Future<void> register(String email, String password) async { writes++; }
  @override
  Future<void> confirm(String email, String code) async { writes++; }
  @override
  Future<void> signIn(String email, String password) async { writes++; }
  @override
  Future<void> signOut() async { writes++; change(null); }
  @override
  Future<void> requestRecovery(String email) async { writes++; }
  @override
  Future<void> recover(String email, String code, String password) async { writes++; }
  @override
  Future<AccountProfile> loadProfile() async => AccountProfile(id!, null);
  @override
  Future<AccountProfile> saveAlias(String? alias) async {
    writes++;
    return AccountProfile(id!, alias);
  }
}

class _Catalogue extends CatalogCubit {
  _Catalogue([CatalogLoaded loaded = const CatalogLoaded(artworks: [], primaryImages: {})])
      : super(repository: ArtworkRepository(enableRemoteBackend: false)) {
    emit(loaded);
  }

  int searches = 0;
  @override
  Future<void> searchOpenMuseums(String query) async { searches++; }
}

Finder byKey(String value) => find.byKey(ValueKey(value));
Finder lockOn(String value) => find.descendant(
  of: byKey(value), matching: find.byIcon(Icons.lock_outline_rounded),
);

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<GoRouter> open(WidgetTester tester, _Session gateway, _Catalogue catalog, {
  String location = '/', bool mobile = false, _RecordingAnalysis? analysis,
}) async {
  await tester.binding.setSurfaceSize(mobile ? const Size(360, 740) : const Size(1280, 1000));
  final router = AppRouter.createRouter(initialLocation: location, accountGateway: gateway);
  addTearDown(() async {
    router.dispose();
    await catalog.close();
    if (analysis != null) await analysis.close();
    await tester.binding.setSurfaceSize(null);
  });
  await tester.pumpWidget(MultiBlocProvider(
    providers: [
      BlocProvider<CatalogCubit>.value(value: catalog),
      if (analysis != null) BlocProvider<AnalysisCubit>.value(value: analysis),
    ],
    child: MaterialApp.router(
      routerConfig: router,
      builder: mobile ? (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.2)),
        child: child!,
      ) : null,
    ),
  ));
  await tester.pumpAndSettle();
  return router;
}

const _remote = Artwork(id: 'live-wiki-100', externalId: '100',
  source: 'wikimedia', title: 'Obra externa de prueba');
const _remoteImage = ArtworkImage(id: 'remote-reproduction', artworkId: 'live-wiki-100',
  imageUrl: 'https://example.invalid/remote.jpg', licenseType: LicenseType.cc0,
  semaphoreColor: LicenseSemaphore.green);
const _restrictedRemote = ArtworkImage(id: 'remote-restricted', artworkId: 'live-wiki-100',
  licenseType: LicenseType.copyright, semaphoreColor: LicenseSemaphore.red);

class _RecordingAnalysis extends AnalysisCubit {
  final opened = <String>[];
  _RecordingAnalysis() : super(repository: ArtworkRepository(enableRemoteBackend: false));
  @override
  Future<void> loadArtworkAnalysis(Artwork artwork, ArtworkImage? image) async {
    opened.add(artwork.id);
  }
  void showStaleRemote() {
    emit(const AnalysisLoaded(artwork: _remote, image: _remoteImage,
      guides: [], regions: [], userProgress: []));
  }
}

class _PreviewStorage implements FirstAnalysisStorageBackend {
  int reads = 0;
  int writes = 0;
  int locks = 0;
  @override
  String? read() { reads++; return null; }
  @override
  void write(String canonicalId) { writes++; }
  @override
  Future<String> exclusively(String Function() operation) async {
    locks++;
    return operation();
  }
}

class _MuseumService extends OpenMuseumSearchService {
  int fetches = 0;
  final ArtworkImage image;
  Completer<OpenMuseumSearchResult>? pending;
  _MuseumService({this.image = _remoteImage});
  OpenMuseumSearchResult get result => OpenMuseumSearchResult(
    artworks: const [_remote], images: {_remote.id: image},
    publicDomainCount: image.semaphoreColor == LicenseSemaphore.green ? 1 : 0,
    creativeCommonsCount: 0,
  );
  @override
  Future<OpenMuseumSearchResult> fetchWikimediaById(String pageId) async {
    fetches++;
    if (pageId != '100') throw StateError('Unexpected museum reference');
    return pending == null ? result : await pending!.future;
  }
}

/// The recording analysis intentionally keeps AnalysisInitial; use bounded
/// frames rather than pumpAndSettle for the indeterminate analysis spinner.
Future<void> untilVisible(WidgetTester tester, Finder target) async {
  for (var i = 0; i < 40; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (target.evaluate().isNotEmpty) return;
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  }
  expect(target, findsOneWidget);
}

Future<void> openFreshMuseum(WidgetTester tester, _Session gateway,
    _Catalogue catalog, _RecordingAnalysis analysis, _MuseumService service,
    _PreviewStorage storage) async {
  final gate = FirstAnalysisGate(gateway, FirstAnalysisStore(storage));
  final router = GoRouter(
    initialLocation: AppRoutes.artwork(_remote),
    overridePlatformDefaultLocation: true,
    routes: [
      GoRoute(path: '/obra/:slug', builder: (_, state) => Scaffold(
        body: ArtworkRouteView(reference: state.pathParameters['slug']!,
          museumService: service, previewGate: gate),
      )),
      GoRoute(path: AppRoutes.catalog, builder: (_, __) => const Scaffold(
        body: Text('Catálogo de prueba'))),
    ],
  );
  addTearDown(() async {
    router.dispose();
    await catalog.close();
    await analysis.close();
  });
  await tester.pumpWidget(MultiBlocProvider(
    providers: [
      BlocProvider<CatalogCubit>.value(value: catalog),
      BlocProvider<AnalysisCubit>.value(value: analysis),
    ],
    child: MaterialApp.router(routerConfig: router),
  ));
}

void main() {
  testWidgets('F2.5-D.1: visitante ve dos candados y Estudio no abre por tarjeta ni URL',
      (tester) async {
    final gateway = _Session();
    final catalog = _Catalogue();
    final router = await open(tester, gateway, catalog);
    expect(lockOn('welcome-study'), findsOneWidget);
    expect(lockOn('welcome-museums'), findsOneWidget);
    await tap(tester, find.text('Comenzar'));
    expect(router.routeInformationProvider.value.uri.path, AppRoutes.catalog);
    expect(byKey('education-locked'), findsNothing);
    router.go('/');
    await tester.pumpAndSettle();
    await tap(tester, byKey('welcome-study'));
    expect(router.routeInformationProvider.value.uri.path, AppRoutes.study);
    expect(byKey('education-locked'), findsOneWidget);
    expect(find.byType(StudyView), findsNothing);
    expect(find.text('Conoce cómo ser Mecenas'), findsOneWidget);
    router.go('/study?tab=3');
    await tester.pumpAndSettle();
    expect(find.byType(StudyView), findsNothing);
    expect(byKey('education-public-licenses'), findsNothing);
    expect(find.text('Semáforo Legal'), findsNothing);
    expect(find.text('Comprobar mi acceso'), findsNothing);
    // Removing the shortcut does not remove the public legal guide.
    router.go(AppRoutes.licenses);
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, AppRoutes.licenses);
    expect(gateway.writes, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('F2.5-D.1: Museos bloqueado desde inicio, catálogo y URL; catálogo sigue abierto',
      (tester) async {
    final gateway = _Session()..id = 'adult';
    final catalog = _Catalogue();
    final router = await open(tester, gateway, catalog, mobile: true);
    expect(lockOn('welcome-study'), findsOneWidget);
    expect(lockOn('welcome-museums'), findsOneWidget);
    await tap(tester, byKey('welcome-museums'));
    expect(router.routeInformationProvider.value.uri.queryParameters['seccion'], 'museos');
    expect(byKey('education-locked'), findsOneWidget);
    expect(find.byType(OpenMuseumExplorer), findsNothing);
    await tap(tester, find.text('Volver al catálogo'));
    expect(router.routeInformationProvider.value.uri.queryParameters['seccion'], isNull);
    expect(byKey('education-locked'), findsNothing);
    await tap(tester, find.text('Museos Abiertos (PD)'));
    expect(byKey('education-locked'), findsOneWidget);
    router.go(AppRoutes.catalog);
    await tester.pumpAndSettle();
    router.go('${AppRoutes.catalog}?seccion=museos');
    await tester.pumpAndSettle();
    expect(find.byType(OpenMuseumExplorer), findsNothing);
    expect(catalog.searches, 0);
    expect(gateway.writes, 0);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('F2.5-D.1.1: bloqueo móvil con jerarquía y sin acciones redundantes',
      (tester) async {
    final gateway = _Session()..id = 'adult';
    final catalog = _Catalogue();
    final router = await open(tester, gateway, catalog,
      location: AppRoutes.study, mobile: true);
    final primary = find.ancestor(of: find.text('Ir a Cuenta'),
      matching: find.byWidgetPredicate((widget) => widget is FilledButton));
    final secondary = byKey('education-patrons');
    final back = find.ancestor(of: find.text('Volver al catálogo'),
      matching: find.byWidgetPredicate((widget) => widget is FilledButton));
    expect(primary, findsOneWidget);
    expect(secondary, findsOneWidget);
    expect(tester.widget(secondary), isA<OutlinedButton>());
    expect(back, findsOneWidget);
    final colors = Theme.of(tester.element(back)).colorScheme;
    expect(tester.widget<FilledButton>(back).style!.backgroundColor!
        .resolve(<WidgetState>{}), colors.primaryContainer);
    expect(tester.getTopLeft(primary).dy, lessThan(tester.getTopLeft(secondary).dy));
    expect(tester.getTopLeft(secondary).dy, lessThan(tester.getTopLeft(back).dy));
    expect(find.text('Comprobar mi acceso'), findsNothing);
    expect(find.text('Semáforo Legal'), findsNothing);
    expect(find.text('Reintentar'), findsNothing);
    await tap(tester, secondary);
    expect(router.routeInformationProvider.value.uri.path, AppRoutes.patrons);
    expect(gateway.writes, 0);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('F2.5-D.1: estudiante vigente abre ambas áreas y al salir pierde acceso',
      (tester) async {
    final gateway = _Session()
      ..change('student', student: true,
        expires: DateTime.now().add(const Duration(days: 1)));
    final catalog = _Catalogue();
    final router = await open(tester, gateway, catalog);
    expect(lockOn('welcome-study'), findsNothing);
    expect(lockOn('welcome-museums'), findsNothing);
    await tap(tester, byKey('welcome-study'));
    expect(find.byType(StudyView), findsOneWidget);
    router.go('/');
    await tester.pumpAndSettle();
    await tap(tester, byKey('welcome-museums'));
    expect(find.byType(OpenMuseumExplorer), findsOneWidget);
    gateway.change('student', student: true); // verified inactive snapshot
    await tester.pumpAndSettle();
    expect(find.byType(OpenMuseumExplorer), findsNothing);
    expect(find.text('Tu acceso estudiantil necesita un código vigente.'), findsOneWidget);
    expect(find.text('Conoce cómo ser Mecenas'), findsNothing);
    expect(byKey('patron-coffee-entry'), findsNothing);
    gateway.change(null);
    await tester.pumpAndSettle();
    expect(byKey('education-locked'), findsOneWidget);
    expect(gateway.writes, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('F2.5-D.1: Mecenas vigente accede; fallo y reintento verifican de nuevo',
      (tester) async {
    final gateway = _Session()
      ..change('adult', expires: DateTime.now().add(const Duration(days: 1)))
      ..fail = true;
    final catalog = _Catalogue();
    final router = await open(tester, gateway, catalog);
    expect(lockOn('welcome-study'), findsOneWidget);
    await tap(tester, byKey('welcome-study'));
    expect(find.byType(StudyView), findsNothing);
    expect(find.text('No pudimos verificar tu acceso.'), findsOneWidget);
    expect(find.text('Conoce cómo ser Mecenas'), findsNothing);
    expect(find.text('Comprobar mi acceso'), findsNothing);
    expect(find.text('Semáforo Legal'), findsNothing);
    gateway.fail = false;
    await tap(tester, find.text('Reintentar'));
    expect(find.byType(StudyView), findsOneWidget);
    router.go('${AppRoutes.catalog}?seccion=museos');
    await tester.pumpAndSettle();
    expect(find.byType(OpenMuseumExplorer), findsOneWidget);
    expect(gateway.writes, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('F2.5-D.2: Autorretratos se protege por navegación, rutas y vigencia',
      (tester) async {
    final gateway = _Session();
    final catalog = _Catalogue();
    final router = await open(tester, gateway, catalog,
      location: AppRoutes.catalog, mobile: true);
    await tap(tester, find.text('Autorretratos'));
    expect(byKey('education-locked'), findsOneWidget);
    expect(find.byType(SelfPortraitsSessionView), findsNothing);
    router.go('/session/self-portraits?tab=1');
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, AppRoutes.portraits);
    expect(find.byType(SelfPortraitsSessionView), findsNothing);
    gateway.change('adult');
    await tester.pumpAndSettle();
    expect(find.byType(SelfPortraitsSessionView), findsNothing);
    // Use the gallery tab (empty deterministic catalogue fixture).
    router.go(AppRoutes.portraits);
    await tester.pumpAndSettle();
    gateway.change('student', student: true,
      expires: DateTime.now().add(const Duration(days: 1)));
    await tester.pumpAndSettle();
    expect(find.byType(SelfPortraitsSessionView), findsOneWidget);
    gateway.change('student', student: true);
    await tester.pumpAndSettle();
    expect(find.byType(SelfPortraitsSessionView), findsNothing);
    expect(find.text('Conoce cómo ser Mecenas'), findsNothing);
    expect(byKey('education-locked'), findsOneWidget);
    expect(gateway.writes, 0);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('F2.5-D.2: Obras maestras se protege por selector, URL y sesión',
      (tester) async {
    final gateway = _Session()..id = 'adult';
    final catalog = _Catalogue();
    final router = await open(tester, gateway, catalog, location: AppRoutes.catalog);
    catalog.showRestrictedArtworks(); // stale Cubit selection is not a grant
    await tester.pumpAndSettle();
    expect(find.byType(RestrictedArtworksView), findsNothing);
    expect(byKey('education-locked'), findsNothing);
    final masterButton = find.ancestor(of: find.text('Obras maestras (0)'),
      matching: find.byWidgetPredicate((widget) => widget is OutlinedButton));
    expect(find.descendant(of: masterButton,
      matching: find.byIcon(Icons.lock_outline_rounded)), findsOneWidget);
    await tap(tester, find.text('Obras maestras (0)'));
    expect(router.routeInformationProvider.value.uri.queryParameters['seccion'], 'obras-maestras');
    expect(byKey('education-locked'), findsOneWidget);
    expect(find.byType(RestrictedArtworksView), findsNothing);
    await tap(tester, find.text('Volver al catálogo'));
    expect(router.routeInformationProvider.value.uri.queryParameters['seccion'], isNull);
    router.go('${AppRoutes.catalog}?seccion=obras-maestras');
    await tester.pumpAndSettle();
    expect(find.byType(RestrictedArtworksView), findsNothing);
    gateway.change('adult', expires: DateTime.now().add(const Duration(days: 1)));
    await tester.pumpAndSettle();
    expect(find.byType(RestrictedArtworksView), findsOneWidget);
    gateway.change(null);
    await tester.pumpAndSettle();
    expect(find.byType(RestrictedArtworksView), findsNothing);
    expect(byKey('education-locked'), findsOneWidget);
    expect(gateway.writes, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('F2.5-D.2: ruta real de obra remota en caché requiere vigencia',
      (tester) async {
    final gateway = _Session();
    final catalog = _Catalogue(const CatalogLoaded(artworks: [], primaryImages: {},
      remoteArtworks: [_remote], remoteImages: {'live-wiki-100': _remoteImage}));
    final analysis = _RecordingAnalysis();
    await open(tester, gateway, catalog,
      location: AppRoutes.artwork(_remote), analysis: analysis);
    expect(byKey('education-locked'), findsOneWidget);
    expect(analysis.opened, isEmpty);
    gateway.change('adult');
    await tester.pumpAndSettle();
    expect(byKey('education-locked'), findsOneWidget);
    expect(analysis.opened, isEmpty);
    gateway.change('adult', expires: DateTime.now().add(const Duration(days: 1)));
    await untilVisible(tester, find.byType(AnalysisView));
    expect(analysis.opened, [_remote.id]);
    gateway.change(null);
    await tester.pumpAndSettle();
    expect(find.byType(AnalysisView), findsNothing);
    expect(byKey('education-locked'), findsOneWidget);
    expect(analysis.opened, [_remote.id]);
    expect(gateway.writes, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('F2.5-D.2: enlace nuevo no consulta Wikimedia ni consume vista previa sin vigencia',
      (tester) async {
    final gateway = _Session();
    final catalog = _Catalogue();
    final analysis = _RecordingAnalysis();
    final service = _MuseumService();
    final storage = _PreviewStorage();
    await openFreshMuseum(tester, gateway, catalog, analysis, service, storage);
    await tester.pumpAndSettle();
    expect(byKey('education-locked'), findsOneWidget);
    expect(service.fetches, 0);
    gateway.change('student', student: true);
    await tester.pumpAndSettle();
    expect(service.fetches, 0);
    expect(find.text('Conoce cómo ser Mecenas'), findsNothing);
    gateway.change('student', student: true,
      expires: DateTime.now().add(const Duration(days: 1)));
    await untilVisible(tester, find.byType(AnalysisView));
    expect(service.fetches, 1);
    expect(analysis.opened, [_remote.id]);
    expect(storage.reads, 0);
    expect(storage.writes, 0);
    expect(storage.locks, 0);
    expect(gateway.writes, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('F2.5-D.2: una respuesta remota tardía no abre la obra tras perder acceso',
      (tester) async {
    final gateway = _Session()
      ..change('adult', expires: DateTime.now().add(const Duration(days: 1)));
    final catalog = _Catalogue();
    final analysis = _RecordingAnalysis();
    final service = _MuseumService()
      ..pending = Completer<OpenMuseumSearchResult>();
    final storage = _PreviewStorage();
    await openFreshMuseum(tester, gateway, catalog, analysis, service, storage);
    for (var i = 0; i < 30 && service.fetches == 0; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(service.fetches, 1);
    gateway.change(null);
    await tester.pumpAndSettle();
    service.pending!.complete(service.result);
    await tester.pumpAndSettle();
    expect(byKey('education-locked'), findsOneWidget);
    expect(find.byType(AnalysisView), findsNothing);
    expect(analysis.opened, isEmpty);
    expect(storage.reads, 0);
    expect(storage.writes, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('F2.5-D.2: vigencia no autoriza una reproducción remota roja',
      (tester) async {
    final gateway = _Session()
      ..change('adult', expires: DateTime.now().add(const Duration(days: 1)));
    final catalog = _Catalogue();
    final analysis = _RecordingAnalysis();
    final service = _MuseumService(image: _restrictedRemote);
    final storage = _PreviewStorage();
    await openFreshMuseum(tester, gateway, catalog, analysis, service, storage);
    await tester.pumpAndSettle();
    expect(service.fetches, 1);
    expect(find.text('La reproducción de esta obra no está disponible en Analiza.'),
      findsOneWidget);
    expect(find.byType(AnalysisView), findsNothing);
    expect(analysis.opened, isEmpty);
    expect(storage.reads, 0);
    expect(storage.writes, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('F2.5-D.2: el visor de una obra local no muestra un resultado remoto ajeno',
      (tester) async {
    final analysis = _RecordingAnalysis();
    addTearDown(analysis.close);
    analysis.showStaleRemote();
    await tester.pumpWidget(BlocProvider<AnalysisCubit>.value(
      value: analysis,
      child: const MaterialApp(home: AnalysisView(artworkId: 'sp01-durero-1500')),
    ));
    expect(find.text('Selecciona la obra nuevamente para continuar.'), findsOneWidget);
    expect(find.text(_remote.title), findsNothing);
    expect(find.text('Análisis Formal & Iconográfico'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final mobile in [false, true]) {
    testWidgets('F2.5-D.4: volver de Museos conserva búsqueda y resultados (móvil: $mobile)',
        (tester) async {
      final gateway = _Session()
        ..change(mobile ? 'student' : 'adult', student: mobile,
          expires: DateTime.now().add(const Duration(days: 1)));
      const query = 'Johann Moritz Rugendas';
      // A bundled placeholder keeps this navigation test independent of HTTP.
      const cachedImage = ArtworkImage(id: 'cached-reproduction',
        artworkId: 'live-wiki-100', imageUrl: 'assets/images/monet.jpg',
        licenseType: LicenseType.cc0, semaphoreColor: LicenseSemaphore.green);
      final catalog = _Catalogue(const CatalogLoaded(
        artworks: [], primaryImages: {},
        lastRemoteQuery: query,
        remoteArtworks: [_remote],
        remoteImages: {'live-wiki-100': cachedImage},
        remotePublicDomainCount: 1,
      ));
      final analysis = _RecordingAnalysis();
      final router = await open(tester, gateway, catalog,
        location: '${AppRoutes.catalog}?seccion=museos',
        mobile: mobile, analysis: analysis);
      final explorer = find.byType(OpenMuseumExplorer);
      expect(explorer, findsOneWidget);
      expect(tester.widget<OpenMuseumExplorer>(explorer).loaded.lastRemoteQuery, query);
      if (!mobile) expect(byKey('museum-results-label'), findsOneWidget);
      // Use the real explorer callback wired to the public artwork route.
      tester.widget<OpenMuseumExplorer>(explorer).onOpenArtwork(_remote.id);
      await untilVisible(tester, find.byType(AnalysisView));
      expect(router.routeInformationProvider.value.uri.path, AppRoutes.artwork(_remote));
      expect(analysis.opened, [_remote.id]);
      await tap(tester, byKey('analysis-back'));
      final uri = router.routeInformationProvider.value.uri;
      expect(uri.path, AppRoutes.catalog);
      expect(uri.queryParameters['seccion'], 'museos');
      expect(explorer, findsOneWidget);
      final restored = tester.widget<OpenMuseumExplorer>(explorer).loaded;
      expect(restored.lastRemoteQuery, query);
      expect(restored.remoteArtworks, [_remote]);
      expect(restored.remoteImages[_remote.id], cachedImage);
      if (!mobile) expect(byKey('museum-results-label'), findsOneWidget);
      expect(catalog.searches, 0);
      expect(gateway.writes, 0);
      // Re-entering the collection never bypasses its session boundary.
      gateway.change(null);
      await tester.pumpAndSettle();
      expect(explorer, findsNothing);
      expect(byKey('education-locked'), findsOneWidget);
      expect(catalog.searches, 0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('F2.5-D.4: una obra local vuelve al catálogo aun con búsqueda remota en caché',
      (tester) async {
    final gateway = _Session()..id = 'adult';
    const local = Artwork(id: 'sp01-durero-1500', externalId: 'local',
      source: 'local', title: 'Autorretrato de prueba');
    const localImage = ArtworkImage(id: 'local-reproduction',
      artworkId: 'sp01-durero-1500', imageUrl: 'assets/images/monet.jpg',
      licenseType: LicenseType.cc0, semaphoreColor: LicenseSemaphore.green);
    final catalog = _Catalogue(const CatalogLoaded(
      artworks: [local], primaryImages: {'sp01-durero-1500': localImage},
      lastRemoteQuery: 'Johann Moritz Rugendas',
      remoteArtworks: [_remote], remoteImages: {'live-wiki-100': _remoteImage},
    ));
    final analysis = _RecordingAnalysis();
    final router = await open(tester, gateway, catalog,
      location: AppRoutes.catalog, analysis: analysis);
    router.go(AppRoutes.artwork(local));
    await untilVisible(tester, find.byType(AnalysisView));
    expect(analysis.opened, [local.id]);
    await tap(tester, byKey('analysis-back'));
    expect(router.routeInformationProvider.value.uri.path, AppRoutes.catalog);
    expect(router.routeInformationProvider.value.uri.queryParameters['seccion'], isNull);
    expect(find.byType(OpenMuseumExplorer), findsNothing);
    expect((catalog.state as CatalogLoaded).lastRemoteQuery, 'Johann Moritz Rugendas');
    expect(catalog.searches, 0);
    expect(gateway.writes, 0);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
