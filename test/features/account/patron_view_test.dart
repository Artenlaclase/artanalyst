import 'dart:async';

import 'package:art_analyst_app/core/backend/backend_config.dart';
import 'package:art_analyst_app/main.dart';
import 'package:art_analyst_app/data/repositories/artwork_repository.dart';
import 'package:art_analyst_app/features/licensing/widgets/license_badge.dart';
import 'package:art_analyst_app/features/catalog/cubit/catalog_cubit.dart';
import 'package:art_analyst_app/features/catalog/cubit/catalog_state.dart';
import 'package:art_analyst_app/features/catalog/views/widgets/restricted_artworks_view.dart';
import 'package:art_analyst_shared/shared.dart';
import 'package:art_analyst_app/core/backend/backend_diagnostics.dart';
import 'package:art_analyst_app/core/router/app_router.dart';
import 'package:art_analyst_app/core/router/app_routes.dart';
import 'package:art_analyst_app/features/account/data/account_gateway.dart';
import 'package:art_analyst_app/features/account/data/patron_gateway.dart';
import 'package:art_analyst_app/features/account/views/patron_session_boundary.dart';
import 'package:art_analyst_app/features/account/views/patron_view.dart';
import 'package:art_analyst_app/features/session/views/self_portraits_session_view.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

class FakePatron implements PatronGateway, AccountGateway {
  final changes = StreamController<String?>.broadcast(sync: true);
  String? id;
  bool anonymous = false;
  bool studentProfile = false;
  bool failAudience = false;
  bool failStatus = false;
  int statusCalls = 0;
  int mutationCalls = 0;
  DateTime? until;
  int quota = 0;
  int saved = 0;
  Completer<PatronAudience>? pendingAudience;
  Completer<PatronStatus>? pendingStatus;

  @override
  String? get userId => id;
  @override
  bool get isAnonymous => anonymous;
  @override
  Stream<String?> get sessionChanges => changes.stream;
  @override
  Future<void> initialize() async {}

  void change(String? value, {bool anon = false, bool student = false}) {
    id = value;
    anonymous = anon;
    studentProfile = student;
    changes.add(value);
  }

  @override
  Future<PatronAudience> readPatronAudience() async {
    if (failAudience) throw StateError('Unavailable');
    final pending = pendingAudience;
    if (pending != null) return pending.future;
    if (anonymous || studentProfile) return PatronAudience.student;
    return id == null ? PatronAudience.guest : PatronAudience.account;
  }
  @override
  Future<PatronStatus> loadPatronStatus() async {
    statusCalls++;
    if (failStatus) throw StateError('Unavailable');
    final pending = pendingStatus;
    if (pending != null) return pending.future;
    return PatronStatus(id!, until, quota, saved);
  }
  @override
  Future<void> register(String email, String password) async { mutationCalls++; }
  @override
  Future<void> confirm(String email, String code) async { mutationCalls++; }
  @override
  Future<void> signIn(String email, String password) async { mutationCalls++; }
  @override
  Future<void> signOut() async { mutationCalls++; change(null); }
  @override
  Future<void> requestRecovery(String email) async { mutationCalls++; }
  @override
  Future<void> recover(String email, String code, String password) async { mutationCalls++; }
  @override
  Future<AccountProfile> loadProfile() async => AccountProfile(id!, null);
  @override
  Future<AccountProfile> saveAlias(String? alias) async {
    mutationCalls++;
    return AccountProfile(id!, alias);
  }
}

Finder key(String value) => find.byKey(ValueKey(value));

Future<GoRouter> openPatron(WidgetTester tester, FakePatron fake, {
  bool mobile = false, bool settle = true,
}) async {
  await tester.binding.setSurfaceSize(mobile ? const Size(320, 720) : const Size(1200, 1000));
  final router = AppRouter.createRouter(
    initialLocation: AppRoutes.patrons,
    accountGateway: fake,
  );
  addTearDown(() async {
    await tester.binding.setSurfaceSize(null);
    router.dispose();
    await fake.changes.close();
  });
  await tester.pumpWidget(MaterialApp.router(
    routerConfig: router,
    builder: mobile ? (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.75)),
      child: child!,
    ) : null,
  ));
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump();
  }
  return router;
}

Future<void> tapKey(WidgetTester tester, String value) async {
  final target = key(value);
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

// Fixtures only: test layout/filter/navigation without external image requests.
const _durero = Artwork(
  id: 'sp01-durero-1500',
  externalId: 'test-durero',
  source: 'wikimedia',
  title: 'Autorretrato a los 28 años',
  artistName: 'Alberto Durero',
  dateDisplay: '1500',
  department: 'Renacimiento',
);
const _parmigianino = Artwork(
  id: 'sp02-parmigianino-1524',
  externalId: 'test-parmigianino',
  source: 'wikimedia',
  title: 'Autorretrato en un espejo convexo',
  artistName: 'Parmigianino',
  dateDisplay: '1524',
  department: 'Manierismo',
);

class _PortraitLayoutCubit extends CatalogCubit {
  _PortraitLayoutCubit()
      : super(repository: ArtworkRepository(enableRemoteBackend: false)) {
    emit(const CatalogLoaded(
      artworks: [
        _durero, _parmigianino,
        Artwork(id: 'other', externalId: 'other', source: 'met', title: 'Otra obra'),
      ],
      primaryImages: {},
    ));
  }
}

Future<GoRouter> openPortraitGallery(WidgetTester tester, {
  required Size size, double textScale = 1,
}) async {
  final cubit = _PortraitLayoutCubit();
  await tester.binding.setSurfaceSize(size);
  final router = GoRouter(
    initialLocation: AppRoutes.portraits,
    routes: [
      GoRoute(
        path: AppRoutes.portraits,
        builder: (_, __) => BlocProvider<CatalogCubit>.value(
          value: cubit, child: const SelfPortraitsSessionView()),
      ),
      GoRoute(
        path: '/obra/:slug',
        builder: (_, __) => const Scaffold(body: Text('Vista de análisis')),
      ),
    ],
  );
  addTearDown(() async {
    await tester.binding.setSurfaceSize(null);
    router.dispose();
    await cubit.close();
  });
  await tester.pumpWidget(MaterialApp.router(
    routerConfig: router,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
  ));
  await tester.pumpAndSettle();
  return router;
}

void expectCompactPortrait(WidgetTester tester, String id) {
  final focus = key('portrait-focus-$id');
  final action = key('portrait-analyze-$id');
  final gap = tester.getTopLeft(action).dy - tester.getBottomLeft(focus).dy;
  expect(gap, inInclusiveRange(8, 24));
  expect(tester.widget(action), isA<FilledButton>());
  expect(tester.getSize(action).height, greaterThanOrEqualTo(48));
}

void main() {
  testWidgets('F2.5-C.2: monto sugerido editable y conserva elección personalizada',
      (tester) async {
    final fake = FakePatron();
    await openPatron(tester, fake, mobile: true);
    expect(find.text(r'Monto sugerido: $10.000 CLP'), findsOneWidget);
    expect(find.text(r'$3.000 CLP'), findsOneWidget);
    await tapKey(tester, 'patron-custom');
    expect(tester.widget<TextField>(key('patron-amount')).controller!.text, '10000');
    expect(find.text(r'$10.000 CLP'), findsOneWidget);
    expect(find.text('30 días de acceso'), findsOneWidget);
    expect(find.text('33 análisis adicionales para guardar'), findsOneWidget);
    await tester.ensureVisible(key('patron-amount'));
    await tester.enterText(key('patron-amount'), '4500');
    await tester.pumpAndSettle();
    await tapKey(tester, 'patron-two');
    expect(find.text('20 análisis adicionales para guardar'), findsOneWidget);
    await tapKey(tester, 'patron-custom');
    expect(tester.widget<TextField>(key('patron-amount')).controller!.text, '4500');
    expect(find.text('15 análisis adicionales para guardar'), findsOneWidget);
    expect(fake.mutationCalls, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('F2.5-C.1: Mecenas explica otro monto sin modificar la cotización',
      (tester) async {
    final fake = FakePatron();
    await openPatron(tester, fake, mobile: true);
    expect(tester.widget<AppBar>(find.byType(AppBar)).title, isNull);
    expect(find.byKey(const ValueKey('account-panel-back')), findsOneWidget);
    expect(find.text('Elegir otro monto'), findsOneWidget);
    expect(find.text(r'Tú decides cuánto aportar, desde $3.000 CLP.'), findsOneWidget);
    await tapKey(tester, 'patron-custom');
    await tester.ensureVisible(key('patron-amount'));
    await tester.enterText(key('patron-amount'), '4500');
    await tester.pumpAndSettle();
    expect(find.text('30 días de acceso'), findsOneWidget);
    expect(find.text('15 análisis adicionales para guardar'), findsOneWidget);
    await tester.enterText(key('patron-amount'), '2999');
    await tester.pumpAndSettle();
    expect(key('patron-quote'), findsNothing);
    expect(find.text('Introduce un monto válido.'), findsOneWidget);
    expect(fake.mutationCalls, 0);
    expect(tester.takeException(), isNull);
  });

  test('F2.4-B.3: fixed activation period, proportional quota and integer bounds', () {
    for (final entry in [
      (3000, 30, 10), (4500, 30, 15), (6000, 30, 20),
      (3001, 30, 10), (3300, 30, 11), (9000, 30, 30),
    ]) {
      final quote = PatronQuote.parse('${entry.$1}')!;
      expect(quote.days, entry.$2);
      expect(quote.slots, entry.$3);
    }
    for (final value in ['', '2999', '-3000', '3000.5', '3e3', '2147483648']) {
      expect(PatronQuote.parse(value), isNull);
    }
    expect(PatronQuote.parse('2147483647'), isNotNull);
    expect(PatronQuote.formatClp(15000), r'$15.000');
  });

  test('F2.4-B: invalid counts rejected, no negative remaining quota', () {
    expect(PatronStatus.parseCount(10), 10);
    expect(PatronStatus.parseCount('15'), 15);
    for (final value in [null, -1, '4.5', '-1', true, '9007199254740992']) {
      expect(() => PatronStatus.parseCount(value), throwsFormatException);
    }
    expect(const PatronStatus('adult', null, 1, 2).remaining, 0);
  });

  testWidgets('F2.4-B: guest calculates contribution without account or mutation', (tester) async {
    final fake = FakePatron();
    await openPatron(tester, fake);
    expect(find.text('Invítame un café'), findsOneWidget);
    expect(find.text('30 días de acceso'), findsOneWidget);
    expect(find.text('10 análisis adicionales para guardar'), findsOneWidget);
    await tapKey(tester, 'patron-two');
    expect(find.text('30 días de acceso'), findsOneWidget);
    expect(find.text('20 análisis adicionales para guardar'), findsOneWidget);
    await tapKey(tester, 'patron-custom');
    await tester.enterText(key('patron-amount'), '4500');
    await tester.pumpAndSettle();
    expect(find.text('30 días de acceso'), findsOneWidget);
    expect(find.text('15 análisis adicionales para guardar'), findsOneWidget);
    await tester.enterText(key('patron-amount'), '2999');
    await tester.pumpAndSettle();
    expect(key('patron-quote'), findsNothing);
    expect(key('patron-no-payment'), findsOneWidget);
    expect(fake.statusCalls, 0);
    expect(fake.mutationCalls, 0);
  });

  testWidgets('F2.4-B: guest account link uses existing account route', (tester) async {
    final router = await openPatron(tester, FakePatron());
    await tester.ensureVisible(find.text('Ir a Cuenta'));
    await tester.tap(find.text('Ir a Cuenta'));
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, AppRoutes.account);
    expect(find.text('Iniciar sesión'), findsOneWidget);
  });

  testWidgets('F2.4-B: reads active quota and saved count without mutation', (tester) async {
    final fake = FakePatron()
      ..change('adult-a')
      ..quota = 25
      ..saved = 3
      ..until = DateTime.now().add(const Duration(days: 30));
    await openPatron(tester, fake);
    expect(key('patron-active'), findsOneWidget);
    expect(find.text('Cupos asignados: 25'), findsOneWidget);
    expect(find.text('Análisis guardados: 3'), findsOneWidget);
    expect(find.text('Cupos sin utilizar: 22'), findsOneWidget);
    expect(fake.statusCalls, greaterThanOrEqualTo(1));
    expect(fake.mutationCalls, 0);
  });

  testWidgets('F2.4-B: inactive access retains assigned quota', (tester) async {
    final fake = FakePatron()
      ..change('adult-a')
      ..quota = 20
      ..saved = 7;
    await openPatron(tester, fake);
    expect(key('patron-inactive'), findsOneWidget);
    expect(find.text('Cupos asignados: 20'), findsOneWidget);
    expect(find.text('Conservas los cupos asignados.'), findsOneWidget);
    expect(find.text('Cupos sin utilizar: 13'), findsOneWidget);
  });

  testWidgets('F2.4-B: failed refresh removes previous quota and expiry', (tester) async {
    final fake = FakePatron()
      ..change('adult-a')
      ..quota = 10
      ..until = DateTime.now().add(const Duration(days: 10));
    await openPatron(tester, fake);
    fake.failStatus = true;
    await tapKey(tester, 'patron-refresh-status');
    expect(key('patron-active'), findsNothing);
    expect(key('patron-quota'), findsNothing);
    expect(key('patron-status-error'), findsOneWidget);
    expect(key('patron-quote'), findsNothing);
    expect(key('patron-quote-withheld'), findsOneWidget);
    fake.failStatus = false;
    await tapKey(tester, 'patron-refresh-status');
    expect(key('patron-quota'), findsOneWidget);
  });

  testWidgets('F2.5-D.1.1: actualización manual informa el resultado aunque no cambie la vigencia',
      (tester) async {
    final fake = FakePatron()..change('adult-a');
    await openPatron(tester, fake, mobile: true);
    final initialCalls = fake.statusCalls;
    expect(key('patron-inactive'), findsOneWidget);
    expect(key('patron-refresh-success'), findsNothing);
    expect(find.text('Comprobar mi acceso'), findsNothing);
    expect(find.text('Actualizar estado'), findsOneWidget);
    await tapKey(tester, 'patron-refresh-status');
    expect(fake.statusCalls, initialCalls + 1);
    expect(key('patron-inactive'), findsOneWidget);
    expect(find.text('Estado actualizado.'), findsOneWidget);
    fake.until = DateTime.now().add(const Duration(days: 30));
    fake.quota = 10;
    await tapKey(tester, 'patron-refresh-status');
    expect(key('patron-active'), findsOneWidget);
    expect(find.text('Cupos asignados: 10'), findsOneWidget);
    expect(find.text('Estado actualizado.'), findsOneWidget);
    fake.failStatus = true;
    await tapKey(tester, 'patron-refresh-status');
    expect(key('patron-refresh-success'), findsNothing);
    expect(key('patron-active'), findsNothing);
    expect(key('patron-quota'), findsNothing);
    expect(key('patron-status-error'), findsOneWidget);
    expect(fake.mutationCalls, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('F2.4-B: late personal response discarded after sign out', (tester) async {
    final result = Completer<PatronStatus>();
    final fake = FakePatron()
      ..change('adult-a')
      ..pendingStatus = result;
    await openPatron(tester, fake, settle: false);
    expect(fake.statusCalls, greaterThanOrEqualTo(1));
    fake.change(null);
    await tester.pumpAndSettle();
    result.complete(const PatronStatus('adult-a', null, 999, 9));
    await tester.pumpAndSettle();
    expect(find.text('Cupos asignados: 999'), findsNothing);
    expect(find.text('Tu cuenta'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('F2.4-B: anonymous student direct route is neutral', (tester) async {
    final fake = FakePatron()..change('student-a', anon: true);
    await openPatron(tester, fake);
    expect(find.text('Tu acceso estudiantil es gratuito.'), findsOneWidget);
    expect(find.text('Invítame un café'), findsNothing);
    expect(key('patron-no-payment'), findsNothing);
    expect(fake.statusCalls, 0);
  });

  testWidgets('F2.4-B: student profile also hides all invites on direct route', (tester) async {
    final fake = FakePatron()..change('student-b', student: true);
    await openPatron(tester, fake);
    expect(key('patron-neutral'), findsOneWidget);
    expect(key('patron-quote'), findsNothing);
    expect(fake.statusCalls, 0);
  });

  testWidgets('F2.4-B: coffee entry waits for session and hides on student or error', (tester) async {
    final pending = Completer<PatronAudience>();
    final fake = FakePatron()..pendingAudience = pending;
    var opens = 0;
    addTearDown(fake.changes.close);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: PatronCoffeeButton(gateway: fake, onOpen: () => opens++)),
    ));
    await tester.pump();
    expect(key('patron-coffee-entry'), findsNothing);
    // The guest response is obsolete by the time it arrives.
    fake.pendingAudience = null;
    fake.change('student-a', anon: true);
    pending.complete(PatronAudience.guest);
    await tester.pumpAndSettle();
    expect(key('patron-coffee-entry'), findsNothing);
    fake.change(null);
    await tester.pumpAndSettle();
    await tester.tap(key('patron-coffee-entry'));
    expect(opens, 1);
    fake.failAudience = true;
    fake.change('adult-b');
    await tester.pumpAndSettle();
    expect(key('patron-coffee-entry'), findsNothing);
    expect(fake.mutationCalls, 0);
  });

  testWidgets('F2.4-B: direct route withheld until verification and retry works', (tester) async {
    final fake = FakePatron()..failAudience = true;
    await openPatron(tester, fake);
    expect(find.text('No se pudo verificar la sesión.'), findsOneWidget);
    expect(key('patron-quote'), findsNothing);
    fake.failAudience = false;
    await tester.tap(find.text('Comprobar sesión'));
    await tester.pumpAndSettle();
    expect(key('patron-quote'), findsOneWidget);
  });

  testWidgets('F2.4-B: route absent without local account gateway', (tester) async {
    final router = AppRouter.createRouter(initialLocation: AppRoutes.patrons);
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    expect(find.text('No encontramos esta página.'), findsOneWidget);
    expect(key('patron-quote'), findsNothing);
  });

  testWidgets('F2.4-B: mobile enlarged text and custom amount without overflow', (tester) async {
    final fake = FakePatron()..change('adult-a')..quota = 10;
    await openPatron(tester, fake, mobile: true);
    await tapKey(tester, 'patron-custom');
    await tester.ensureVisible(key('patron-amount'));
    await tester.enterText(key('patron-amount'), '9000');
    await tester.pumpAndSettle();
    expect(find.text('30 días de acceso'), findsOneWidget);
    expect(find.text('30 análisis adicionales para guardar'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('F2.4-B: local diagnostics can display coffee at enlarged mobile width', (tester) async {
    final fake = FakePatron();
    addTearDown(fake.changes.close);
    await tester.binding.setSurfaceSize(const Size(320, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var opens = 0;
    // The optional technical diagnostics still support an isolated icon above Navigator.
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, __) => const Scaffold(body: Text('Catálogo'))),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(
      routerConfig: router,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.75)),
        child: BackendDiagnostics(
          config: const BackendConfig(
            url: 'http://127.0.0.1:54321',
            publicKey: 'sb_publishable_synthetic_test_only',
          ),
          reader: (_) async => [],
          onOpenAccount: () {},
          patronAction: PatronCoffeeButton(gateway: fake, onOpen: () => opens++),
          child: child!,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(key('patron-coffee-entry'), findsOneWidget);
    await tester.tap(key('patron-coffee-entry'));
    expect(opens, 1);
    fake.change('student-a', anon: true);
    await tester.pumpAndSettle();
    expect(key('patron-coffee-entry'), findsNothing);
    expect(find.text('Catálogo'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('F2.4-B.1: public layout uses brand and no diagnostics by default', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final fake = FakePatron();
    addTearDown(fake.changes.close);
    await tester.pumpWidget(ArtAnalystApp(
      accountGateway: fake,
      repository: ArtworkRepository(),
      backendConfig: const BackendConfig(
        url: 'http://127.0.0.1:54321',
        publicKey: 'sb_publishable_synthetic_test_only',
      ),
    ));
    await tester.pumpAndSettle();
    expect(tester.widget<MaterialApp>(find.byType(MaterialApp)).title, 'ANALIZA Arte en la Clase');
    expect(find.byType(BackendDiagnostics), findsNothing);
    expect(find.text('ANALIZA'), findsOneWidget);
    expect(find.text('Arte en la Clase'), findsOneWidget);
    expect(key('patron-coffee-entry'), findsOneWidget);
    expect(find.text('Invítame un café'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('F2.4-B.1: desktop Cuenta replaces Semaforo and coffee opens patrons', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final fake = FakePatron();
    addTearDown(fake.changes.close);
    final router = AppRouter.createRouter(initialLocation: AppRoutes.study, accountGateway: fake);
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    final rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
    expect(rail.destinations.length, 4);
    expect((rail.destinations[3].label as Text).data, 'Cuenta');
    expect(rail.selectedIndex, 2);
    expect(key('study-license-guide'), findsOneWidget);
    expect(key('patron-coffee-entry'), findsOneWidget);
    expect(find.byTooltip('Colaborar con ANALIZA'), findsOneWidget);
    expect(find.text('Invítame un café'), findsNothing);
    await tester.tap(find.text('Cuenta'));
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, AppRoutes.account);
    expect(tester.widget<NavigationRail>(find.byType(NavigationRail)).selectedIndex, 3);
    await tapKey(tester, 'patron-coffee-entry');
    expect(router.routeInformationProvider.value.uri.path, AppRoutes.patrons);
    expect(find.text('Invítame un café'), findsOneWidget);
    expect(fake.mutationCalls, 0);
  });

  testWidgets('F2.4-B.1: mobile Cuenta is last and student has no coffee entry', (tester) async {
    final fake = FakePatron()..change('student-a', student: true);
    final router = await openPatron(tester, fake, mobile: true);
    final nav = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect(nav.destinations.length, 4);
    expect((nav.destinations[3] as NavigationDestination).label, 'Cuenta');
    expect(nav.selectedIndex, 3);
    router.go(AppRoutes.account);
    await tester.pumpAndSettle();
    expect(key('patron-coffee-entry'), findsNothing);
    expect(find.byType(BackendDiagnostics), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('F2.4-B.1: Study keeps license guide and no account navigation when unconfigured', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final router = AppRouter.createRouter(initialLocation: AppRoutes.study);
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    expect(tester.widget<NavigationRail>(find.byType(NavigationRail)).destinations.length, 3);
    expect(key('patron-coffee-entry'), findsNothing);
    await tapKey(tester, 'study-license-guide');
    expect(router.routeInformationProvider.value.uri.path, AppRoutes.licenses);
    expect(tester.widget<NavigationRail>(find.byType(NavigationRail)).selectedIndex, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('F2.4-B.1: license badge opens the educational guide from its dialog', (tester) async {
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, __) => const Scaffold(
        body: Center(child: LicenseBadge(semaphore: LicenseSemaphore.green, licenseType: LicenseType.cc0)),
      )),
      GoRoute(path: AppRoutes.licenses, builder: (_, __) => const Scaffold(body: Text('Guía legal'))),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(LicenseBadge));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Semáforo Legal'));
    await tester.pumpAndSettle();
    expect(find.text('Guía legal'), findsOneWidget);
  });

  testWidgets('F2.4-B.2: Cuenta distingue entrada, registro y ayuda', (tester) async {
    final fake = FakePatron();
    final router = await openPatron(tester, fake);
    router.go(AppRoutes.account);
    await tester.pumpAndSettle();
    expect(tester.widget(key('account-submit')), isA<FilledButton>());
    expect(tester.getSize(key('account-submit')).height, greaterThanOrEqualTo(48));
    expect(tester.widget(key('account-register')), isA<OutlinedButton>());
    for (final label in ['Olvidé mi contraseña', 'Verificar mi correo']) {
      expect(find.ancestor(of: find.text(label),
        matching: find.byWidgetPredicate((w) => w is TextButton)), findsOneWidget);
    }
    await tapKey(tester, 'account-register');
    expect(find.text('Crear cuenta'), findsOneWidget);
    expect(fake.mutationCalls, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('F2.4-B.2: móvil ofrece aporte antes de Mi acceso y no muta datos', (tester) async {
    final fake = FakePatron()..change('adult-a');
    await openPatron(tester, fake, mobile: true);
    expect(tester.getTopLeft(find.text('Elige tu aporte')).dy,
      lessThan(tester.getTopLeft(find.text('Mi acceso')).dy));
    expect(find.text('Que el arte llegue a más aulas.'), findsOneWidget);
    await tapKey(tester, 'patron-two');
    expect(find.text('30 días de acceso'), findsOneWidget);
    expect(find.text('20 análisis adicionales para guardar'), findsOneWidget);
    expect(fake.mutationCalls, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('F2.4-B.2: selector de catálogo iguala alturas y conserva acciones', (tester) async {
    final cubit = CatalogCubit(repository: ArtworkRepository(enableRemoteBackend: false));
    addTearDown(cubit.close);
    await tester.runAsync(cubit.loadCatalog);
    final loaded = cubit.state as CatalogLoaded;
    await tester.binding.setSurfaceSize(const Size(390, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var selected = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(
      body: CatalogSectionSelector(
        loaded: loaded,
        onCatalog: () => selected = 1,
        onMuseums: () => selected = 2,
        onRestricted: () => selected = 3,
      ),
    )));
    final catalog = find.text('Catálogo (34)');
    final museums = find.text('Museos Abiertos (PD)');
    final masters = find.text('Obras maestras (11)');
    Finder buttonFor(Finder label) => find.ancestor(of: label,
      matching: find.byWidgetPredicate((w) => w is OutlinedButton));
    expect(tester.getSize(buttonFor(catalog)).height,
      tester.getSize(buttonFor(museums)).height);
    for (final entry in [(catalog, 1), (museums, 2), (masters, 3)]) {
      await tester.tap(entry.$1);
      await tester.pumpAndSettle();
      expect(selected, entry.$2);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('F2.4-B.2: Cuenta con texto móvil ampliado mantiene registro accesible', (tester) async {
    final fake = FakePatron();
    final router = await openPatron(tester, fake, mobile: true);
    router.go(AppRoutes.account);
    await tester.pumpAndSettle();
    await tapKey(tester, 'account-register');
    expect(find.text('Crear cuenta'), findsOneWidget);
    expect(fake.mutationCalls, 0);
    expect(tester.takeException(), isNull);
  });

  test('F2.4-B.3: voluntary estimate never grants days or slots', () {
    for (final amount in ['3000', '4500', '6000', '9000', '2147483647']) {
      final quote = PatronQuote.parse(amount, voluntary: true)!;
      expect(quote.voluntary, isTrue);
      expect(quote.days, 0);
      expect(quote.slots, 0);
      expect(quote.amountClp, int.parse(amount));
    }
    expect(PatronQuote.parse('2999', voluntary: true), isNull);
  });

  testWidgets('F2.4-B.3: active patron sees voluntary contribution and no new benefits', (tester) async {
    final fake = FakePatron()
      ..change('adult-a')
      ..quota = 20
      ..saved = 4
      ..until = DateTime.now().add(const Duration(days: 20));
    await openPatron(tester, fake);
    expect(key('patron-voluntary-notice'), findsOneWidget);
    expect(find.text('Sin días ni cupos adicionales'), findsOneWidget);
    expect(find.text('30 días de acceso'), findsNothing);
    expect(find.text('Cupos asignados: 20'), findsOneWidget);
    await tapKey(tester, 'patron-two');
    expect(find.text('Sin días ni cupos adicionales'), findsOneWidget);
    expect(find.text('20 análisis adicionales para guardar'), findsNothing);
    await tapKey(tester, 'patron-custom');
    expect(tester.widget<TextField>(key('patron-amount')).controller!.text, '10000');
    expect(find.text('Sin días ni cupos adicionales'), findsOneWidget);
    expect(find.text('33 análisis adicionales para guardar'), findsNothing);
    await tester.ensureVisible(key('patron-amount'));
    await tester.enterText(key('patron-amount'), '9000');
    await tester.pumpAndSettle();
    expect(find.text('Sin días ni cupos adicionales'), findsOneWidget);
    expect(fake.mutationCalls, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('F2.4-B.3: refresh changes voluntary to activation after expiry', (tester) async {
    final fake = FakePatron()
      ..change('adult-a')
      ..quota = 20
      ..saved = 4
      ..until = DateTime.now().add(const Duration(days: 2));
    await openPatron(tester, fake);
    expect(key('patron-voluntary-notice'), findsOneWidget);
    fake.until = null;
    await tapKey(tester, 'patron-refresh-status');
    expect(key('patron-voluntary-notice'), findsNothing);
    expect(find.text('30 días de acceso'), findsOneWidget);
    expect(find.text('10 análisis adicionales para guardar'), findsOneWidget);
    expect(find.text('Cupos asignados: 20'), findsOneWidget);
    expect(find.text('Análisis guardados: 4'), findsOneWidget);
    expect(fake.mutationCalls, 0);
  });

  testWidgets('F2.4-B.3: mobile voluntary mode is readable with enlarged text', (tester) async {
    final fake = FakePatron()
      ..change('adult-a')
      ..until = DateTime.now().add(const Duration(days: 10));
    await openPatron(tester, fake, mobile: true);
    expect(key('patron-voluntary-notice'), findsOneWidget);
    await tapKey(tester, 'patron-custom');
    await tester.ensureVisible(key('patron-amount'));
    await tester.enterText(key('patron-amount'), '4500');
    await tester.pumpAndSettle();
    expect(find.text('Sin días ni cupos adicionales'), findsOneWidget);
    expect(fake.mutationCalls, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('F2.4-B.4: botón de catálogo con color, tamaño y ruta real', (tester) async {
    final fake = FakePatron();
    final router = GoRouter(
      initialLocation: AppRoutes.patrons,
      routes: [
        GoRoute(path: AppRoutes.patrons, builder: (_, __) => PatronView(gateway: fake)),
        GoRoute(path: AppRoutes.catalog, builder: (_, __) => const Scaffold(body: Text('Catálogo de prueba'))),
      ],
    );
    await tester.binding.setSurfaceSize(const Size(1200, 1000));
    addTearDown(() async {
      await tester.binding.setSurfaceSize(null);
      router.dispose();
      await fake.changes.close();
    });
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    final target = key('patron-return-catalog');
    await tester.ensureVisible(target);
    expect(tester.widget(target), isA<FilledButton>());
    expect(tester.getSize(target).width, lessThanOrEqualTo(360));
    expect(tester.getSize(target).height, greaterThanOrEqualTo(48));
    await tester.tap(target);
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, AppRoutes.catalog);
    expect(fake.mutationCalls, 0);
  });

  testWidgets('F2.4-B.4: regreso destacado también en vista estudiantil móvil', (tester) async {
    final fake = FakePatron()..change('student-a', student: true);
    await openPatron(tester, fake, mobile: true);
    final target = key('patron-return-catalog');
    await tester.ensureVisible(target);
    expect(tester.widget(target), isA<FilledButton>());
    expect(tester.getSize(target).height, greaterThanOrEqualTo(48));
    expect(find.text('Tu acceso estudiantil es gratuito.'), findsOneWidget);
    expect(find.text('Elige tu aporte'), findsNothing);
    expect(fake.mutationCalls, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('F2.4-B.4: escritorio usa filas compactas y movimientos visibles', (tester) async {
    await openPortraitGallery(tester, size: const Size(1440, 1000));
    expect(key('portrait-movement-chips'), findsOneWidget);
    expect(find.byType(ChoiceChip), findsNWidgets(10));
    expect(tester.widget<ChoiceChip>(key('portrait-movement-Todos')).selected, isTrue);
    final first = key('portrait-card-${_durero.id}');
    final second = key('portrait-card-${_parmigianino.id}');
    expect(tester.getTopLeft(first).dy, tester.getTopLeft(second).dy);
    expect(tester.getTopLeft(first).dx, lessThan(tester.getTopLeft(second).dx));
    expectCompactPortrait(tester, _durero.id);
    expectCompactPortrait(tester, _parmigianino.id);
    expect(find.text('Otra obra'), findsNothing);
    await tapKey(tester, 'portrait-movement-Manierismo');
    expect(key('portrait-card-${_durero.id}'), findsNothing);
    expect(second, findsOneWidget);
    expect(find.text('Mostrando 1 de 2 autorretratos en Dominio Público'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('F2.4-B.4: filtro móvil, texto ampliado, tarjeta compacta y análisis', (tester) async {
    final router = await openPortraitGallery(tester,
      size: const Size(320, 760), textScale: 1.75);
    final menu = key('portrait-movement-menu');
    final vertical = find.byWidgetPredicate((w) =>
      w is Scrollable && w.axisDirection == AxisDirection.down).first;
    await tester.scrollUntilVisible(menu, 160, scrollable: vertical);
    await tester.pumpAndSettle();
    final dropdown = tester.widget<DropdownButton<String>>(menu);
    expect(dropdown.value, 'Todos');
    expect(dropdown.items!.length, 10);
    await tester.tap(menu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manierismo').last);
    await tester.pumpAndSettle();
    expect(tester.widget<DropdownButton<String>>(menu).value, 'Manierismo');
    final action = key('portrait-analyze-${_parmigianino.id}');
    await tester.scrollUntilVisible(action, 160, scrollable: vertical);
    await tester.pumpAndSettle();
    expectCompactPortrait(tester, _parmigianino.id);
    expect(key('portrait-card-${_durero.id}'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path,
      AppRoutes.artwork(_parmigianino));
    expect(find.text('Vista de análisis'), findsOneWidget);
  });


}
