import 'dart:async';

import 'package:art_analyst_app/core/router/app_router.dart';
import 'package:art_analyst_app/core/router/app_routes.dart';
import 'package:art_analyst_app/data/repositories/artwork_repository.dart';
import 'package:art_analyst_app/features/account/data/access_resolver.dart';
import 'package:art_analyst_app/features/account/data/account_gateway.dart';
import 'package:art_analyst_app/features/account/data/patron_gateway.dart';
import 'package:art_analyst_app/features/account/data/teacher_access_gateway.dart';
import 'package:art_analyst_app/features/catalog/cubit/catalog_cubit.dart';
import 'package:art_analyst_app/features/catalog/cubit/catalog_state.dart';
import 'package:art_analyst_app/features/catalog/views/widgets/open_museum_explorer.dart';
import 'package:art_analyst_app/features/study/views/study_view.dart';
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
  _Catalogue() : super(repository: ArtworkRepository(enableRemoteBackend: false)) {
    emit(const CatalogLoaded(artworks: [], primaryImages: {}));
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
  String location = '/', bool mobile = false,
}) async {
  await tester.binding.setSurfaceSize(mobile ? const Size(360, 740) : const Size(1280, 1000));
  final router = AppRouter.createRouter(initialLocation: location, accountGateway: gateway);
  addTearDown(() async {
    router.dispose();
    await catalog.close();
    await tester.binding.setSurfaceSize(null);
  });
  await tester.pumpWidget(BlocProvider<CatalogCubit>.value(
    value: catalog,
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
}
