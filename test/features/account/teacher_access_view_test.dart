import 'dart:async';

import 'package:art_analyst_app/core/router/app_router.dart';
import 'package:art_analyst_app/core/router/app_routes.dart';
import 'package:art_analyst_app/features/account/data/account_gateway.dart';
import 'package:art_analyst_app/features/account/data/teacher_access_gateway.dart';
import 'package:art_analyst_app/features/account/views/teacher_access_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

class FakeAccess implements TeacherAccessGateway, AccountGateway {
  final changes = StreamController<String?>.broadcast(sync: true);
  String? id;
  bool anonymous = false;
  bool authorized = false;
  bool fail = false;
  DateTime? until;
  String? alias;
  int redemptionCalls = 0;
  int issuedCalls = 0;
  int rotatedCalls = 0;
  int revealCalls = 0;
  final archiveCalls = <String>[];
  final archivedCodes = <String>{};
  bool archiveFails = false;
  Completer<bool>? pendingArchive;
  bool revealFails = false;
  Completer<String?>? pendingReveal;
  final secrets = <String, String>{};
  bool rotationFails = false;
  int logoutCalls = 0;
  final codes = <TeacherCode>[];

  @override
  Future<void> initialize() async {}
  @override
  String? get userId => id;
  @override
  bool get isAnonymous => anonymous;
  @override
  Stream<String?> get sessionChanges => changes.stream;
  void changeUser(String? user, {bool anon = false, bool owner = false}) {
    id = user; anonymous = anon; authorized = owner;
    until = null; alias = null;
    changes.add(id);
  }
  @override
  Future<StudentAccess> loadStudentAccess() async {
    if (fail) throw StateError('offline');
    return StudentAccess(id!, alias, until);
  }
  @override
  Future<bool> redeemCode(String code) async {
    redemptionCalls++;
    if (id == null) changeUser('student-a', anon: true);
    if (code != '0123456789ABCDEFFEDC') return false;
    until = DateTime.utc(2027, 6, 1);
    return true;
  }
  @override
  Future<StudentAccess> saveStudentAlias(String value) async {
    alias = value;
    return loadStudentAccess();
  }
  @override
  Future<List<TeacherCode>?> listTeacherCodes() async {
    if (fail) throw StateError('offline');
    return authorized && id != null && !anonymous
        ? codes.where((code) => !archivedCodes.contains(code.id)).toList()
        : null;
  }
  @override
  Future<String?> revealTeacherCode(String codeId) async {
    revealCalls++;
    if (!authorized || revealFails) throw StateError('denied');
    if (pendingReveal != null) return pendingReveal!.future;
    return secrets[codeId];
  }
  @override
  Future<String> issueTeacherCode(TeacherCodeDraft draft) async {
    if (!authorized) throw StateError('denied');
    issuedCalls++;
    codes.add(TeacherCode(id: 'code-$issuedCalls', course: draft.course,
      capacity: draft.capacity, used: 0, startsAt: draft.startsAt, expiresAt: draft.expiresAt,
      canReveal: true));
    secrets['code-$issuedCalls'] = '0123456789ABCDEFFEDC';
    return '0123456789ABCDEFFEDC';
  }
  @override
  Future<String?> rotateTeacherCode(String codeId) async {
    if (!authorized) throw StateError('denied');
    rotatedCalls++;
    if (rotationFails) throw StateError('offline');
    final index = codes.indexWhere((c) => c.id == codeId && c.revokedAt == null);
    if (index < 0) return null;
    final c = codes[index];
    codes[index] = TeacherCode(id:c.id, course:c.course,capacity:c.capacity, used:c.used,
      startsAt:c.startsAt,expiresAt:c.expiresAt,canReveal:true);
    secrets[codeId] = 'ABCDEF1234567890ABCD';
    return secrets[codeId];
  }
  @override
  Future<bool> revokeTeacherCode(String codeId) async {
    if (!authorized) throw StateError('denied');
    final index = codes.indexWhere((c) => c.id == codeId);
    if (index < 0) return false;
    final c = codes[index];
    codes[index] = TeacherCode(id: c.id, course: c.course, capacity: c.capacity, used: c.used,
      startsAt: c.startsAt, expiresAt: c.expiresAt, revokedAt: DateTime.utc(2026, 12, 21));
    secrets.remove(codeId);
    return true;
  }
  @override
  Future<bool> archiveTeacherCode(String codeId) async {
    if (!authorized || id == null || anonymous) throw StateError('denied');
    archiveCalls.add(codeId);
    if (archiveFails) throw StateError('offline');
    if (pendingArchive != null && !(await pendingArchive!.future)) return false;
    if (!codes.any((c) => c.id == codeId)) return false;
    archivedCodes.add(codeId);
    secrets.remove(codeId);
    return true;
  }
  @override
  Future<void> signOut() async { logoutCalls++; changeUser(null); }
  @override
  Future<AccountProfile> loadProfile() async => AccountProfile(id!, alias);
  @override
  Future<AccountProfile> saveAlias(String? value) async { alias = value; return loadProfile(); }
  @override
  Future<void> signIn(String email, String password) async => changeUser('adult');
  @override
  Future<void> register(String email, String password) async {}
  @override
  Future<void> confirm(String email, String code) async {}
  @override
  Future<void> requestRecovery(String email) async {}
  @override
  Future<void> recover(String email, String code, String password) async {}
}

Finder key(String value) => find.byKey(ValueKey(value));

Future<void> tapText(WidgetTester tester, String text) async {
  final target = find.text(text).last;
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> showView(WidgetTester tester, FakeAccess gateway, {bool owner = false, bool mobile = false}) async {
  await tester.binding.setSurfaceSize(mobile ? const Size(360, 640) : const Size(960, 1200));
  addTearDown(() async {
    await tester.binding.setSurfaceSize(null);
    await gateway.changes.close();
  });
  await tester.pumpWidget(MaterialApp(
    builder: mobile ? (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.75)),
      child: child!,
    ) : null,
    home: TeacherAccessView(gateway: gateway, ownerMode: owner),
  ));
  await tester.pumpAndSettle();
}

Future<void> fillOwner(WidgetTester tester) async {
  if (key('owner-course').evaluate().isEmpty) await tapText(tester,'Nuevo código');
  for (final entry in {
    'owner-course':'Curso prueba',
    'owner-seats':'2',
    'owner-start':'2027-01-01',
    'owner-end':'2027-03-30',
  }.entries) {
    await tester.ensureVisible(key(entry.key));
    await tester.enterText(key(entry.key), entry.value);
  }
}

void main() {
  testWidgets('F2.5-C.2: vigencia separada y confirmación de salida legible',
      (tester) async {
    final gateway = FakeAccess()
      ..changeUser('student-a', anon: true)
      ..until = DateTime.utc(2027, 6, 1, 12);
    await showView(tester, gateway, mobile: true);
    final status = key('student-active');
    expect(status, findsOneWidget);
    expect(find.descendant(of: status, matching: find.text('Acceso vigente')), findsOneWidget);
    expect(find.descendant(of: status, matching: find.textContaining('Vence:')), findsOneWidget);
    expect(find.descendant(of: status, matching: find.text('Según la última comprobación.')), findsOneWidget);
    expect(tester.getBottomLeft(status).dy, lessThan(
      tester.getTopLeft(find.text('Mi perfil escolar')).dy));
    await tapText(tester, 'Cerrar sesión estudiantil');
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('Un nuevo acceso puede consumir otro cupo.'), findsOneWidget);
    expect(find.ancestor(of: find.text('Conservar sesión'),
      matching: find.byWidgetPredicate((w) => w is FilledButton)), findsOneWidget);
    await tapText(tester, 'Conservar sesión');
    expect(gateway.logoutCalls, 0);
    gateway.until = null;
    await tapText(tester, 'Comprobar vigencia');
    expect(status, findsNothing);
    expect(find.text('Acceso no vigente'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('F2.5-C.1: panel estudiantil compacto, regreso tonal y cierre seguro',
      (tester) async {
    final gateway = FakeAccess()
      ..changeUser('student-a', anon: true)
      ..until = DateTime.utc(2027, 6, 1);
    final router = GoRouter(
      initialLocation: AppRoutes.studentAccess,
      routes: [
        GoRoute(path: AppRoutes.studentAccess,
          builder: (_, __) => TeacherAccessView(gateway: gateway)),
        GoRoute(path: AppRoutes.catalog,
          builder: (_, __) => const Scaffold(body: Text('Catálogo de prueba'))),
      ],
    );
    await tester.binding.setSurfaceSize(const Size(360, 740));
    addTearDown(() async {
      await tester.binding.setSurfaceSize(null);
      router.dispose();
      await gateway.changes.close();
    });
    await tester.pumpWidget(MaterialApp.router(
      routerConfig: router,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.5)),
        child: child!,
      ),
    ));
    await tester.pumpAndSettle();
    expect(tester.widget<AppBar>(find.byType(AppBar)).title, isNull);
    expect(find.byTooltip('Volver a Cuenta'), findsOneWidget);
    expect(find.text('Acceso estudiantil'), findsOneWidget);
    expect(key('student-active'), findsOneWidget);
    expect(tester.widget(key('student-logout')), isA<OutlinedButton>());
    await tapText(tester, 'Cerrar sesión estudiantil');
    await tapText(tester, 'Conservar sesión');
    expect(gateway.logoutCalls, 0);
    final target = key('student-return-catalog');
    await tester.ensureVisible(target);
    expect(tester.widget<FilledButton>(target).style!.backgroundColor!.resolve({}),
      Theme.of(tester.element(target)).colorScheme.primaryContainer);
    expect(tester.getSize(target).height, greaterThanOrEqualTo(48));
    await tester.tap(target);
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, AppRoutes.catalog);
    expect(gateway.userId, 'student-a');
    expect(gateway.redemptionCalls, 0);
    expect(tester.takeException(), isNull);
  });

  test('F2.3-B: normalizacion y fechas calendario estrictas', () {
    expect(AccessInput.normalizeCode('0123-4567-89ab-cdef-fedc'), '0123456789ABCDEFFEDC');
    expect(AccessInput.normalizeCode('mal'), isNull);
    expect(AccessInput.calendarDate('2027-02-29'), isNull);
    expect(AccessInput.calendarDate('2028-02-29'), DateTime(2028,2,29));
    final draft = TeacherCodeDraft.parse(' Curso ', '30', '2027-02-28', '2027-02-28')!;
    expect(draft.course,'Curso');
    expect(draft.expiresAt,DateTime(2027,3,1));
    expect(TeacherCodeDraft.parse('Curso','0','2027-01-01','2027-01-02'),isNull);
    expect(TeacherCodeDraft.parse('Curso','2','2027-02-01','2027-01-01'),isNull);
  });

  testWidgets('F2.3-B: abrir vista no crea identidad; formato invalido no llama gateway', (tester) async {
    final gateway = FakeAccess();
    await showView(tester,gateway);
    expect(gateway.userId,isNull);
    await tester.enterText(key('student-code'),'incorrecto');
    await tapText(tester,'Canjear código');
    expect(gateway.redemptionCalls,0);
    expect(gateway.userId,isNull);
  });

  testWidgets('F2.3-B: rechazo conserva identidad, reintento verifica vigencia', (tester) async {
    final gateway = FakeAccess();
    await showView(tester,gateway);
    await tester.enterText(key('student-code'),'AAAAAAAAAAAAAAAAAAAA');
    await tapText(tester,'Canjear código');
    expect(gateway.userId,'student-a');
    expect(key('student-active'),findsNothing);
    await tester.enterText(key('student-code'),'0123-4567-89ab-cdef-fedc');
    await tapText(tester,'Canjear código');
    expect(gateway.userId,'student-a');
    expect(key('student-active'),findsOneWidget);
    expect(gateway.redemptionCalls,2);
    await tester.enterText(key('student-alias'),'Pincel');
    await tapText(tester,'Guardar alias');
    expect(gateway.alias,'Pincel');
  });

  testWidgets('F2.3-B: adulto no reemplazado por sesion anonima', (tester) async {
    final gateway = FakeAccess()..changeUser('adult');
    await showView(tester,gateway);
    expect(key('student-code'),findsNothing);
    expect(find.text('Ir a Cuenta'),findsOneWidget);
    expect(gateway.redemptionCalls,0);
  });

  testWidgets('F2.3-B: recarga refleja revocacion y fallo sin estado activo', (tester) async {
    final gateway = FakeAccess()
      ..changeUser('student',anon:true)
      ..until=DateTime.utc(2027,1,1);
    await showView(tester,gateway);
    expect(key('student-active'),findsOneWidget);
    gateway.until=null;
    await tapText(tester,'Comprobar vigencia');
    expect(key('student-active'),findsNothing);
    gateway.fail=true;
    await tapText(tester,'Comprobar vigencia');
    expect(key('student-active'),findsNothing);
    expect(find.text('No se pudo comprobar el estado. Intenta nuevamente.'),findsOneWidget);
  });

  testWidgets('F2.3-B: cierre anonimo exige confirmacion', (tester) async {
    final gateway = FakeAccess()..changeUser('student',anon:true);
    await showView(tester,gateway);
    await tapText(tester,'Cerrar sesión estudiantil');
    await tapText(tester,'Conservar sesión');
    expect(gateway.logoutCalls,0);
    await tapText(tester,'Cerrar sesión estudiantil');
    await tapText(tester,'Cerrar sesión');
    expect(gateway.logoutCalls,1);
    expect(gateway.userId,isNull);
  });

  testWidgets('F2.3-B: panel niega acceso a adulto no titular', (tester) async {
    final gateway = FakeAccess()..changeUser('adult');
    await showView(tester,gateway,owner:true);
    expect(key('owner-course'),findsNothing);
    expect(find.text('Generar código'),findsNothing);
    expect(gateway.issuedCalls,0);
  });

  testWidgets('F2.3-B: titular emite, oculta secreto y revoca con confirmacion', (tester) async {
    final gateway = FakeAccess()..changeUser('owner',owner:true);
    await showView(tester,gateway,owner:true);
    await tapText(tester,'Nuevo código');
    await tapText(tester,'Generar código');
    expect(gateway.issuedCalls,0);
    await fillOwner(tester);
    await tapText(tester,'Generar código');
    expect(gateway.issuedCalls,1);
    expect(key('issued-code'),findsOneWidget);
    await tapText(tester,'Ocultar código');
    await tapText(tester,'Ocultar ahora');
    expect(key('issued-code'),findsNothing);
    await tapText(tester,'Revocar código');
    await tapText(tester,'Cancelar');
    expect(gateway.codes.single.revokedAt,isNull);
    await tapText(tester,'Revocar código');
    await tapText(tester,'Revocar');
    expect(gateway.codes.single.revokedAt,isNotNull);
    expect(find.text('Revocado'),findsOneWidget);
  });

  testWidgets('F2.3-B: cambio de cuenta elimina secreto y listado', (tester) async {
    final gateway = FakeAccess()..changeUser('owner',owner:true);
    await showView(tester,gateway,owner:true);
    await fillOwner(tester);
    await tapText(tester,'Generar código');
    expect(key('issued-code'),findsOneWidget);
    gateway.changeUser('adult');
    await tester.pumpAndSettle();
    expect(key('issued-code'),findsNothing);
    expect(find.text('Curso prueba'),findsNothing);
    expect(find.text('Generar código'),findsNothing);
  });

  testWidgets('F2.3-B: movil con texto ampliado, estudiante y titular sin overflow', (tester) async {
    final gateway = FakeAccess();
    await showView(tester,gateway,mobile:true);
    expect(tester.takeException(),isNull);
    gateway.changeUser('owner',owner:true);
    await tester.pumpWidget(MaterialApp(
      builder:(context,child)=>MediaQuery(data:MediaQuery.of(context).copyWith(textScaler:const TextScaler.linear(1.75)),child:child!),
      home: TeacherAccessView(key: const ValueKey('owner-view'),gateway:gateway,ownerMode:true),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(),isNull);
    await tapText(tester,'Nuevo código');
    await tester.ensureVisible(find.text('Generar código'));
    expect(tester.takeException(),isNull);
  });

  testWidgets('F2.3-B: cuenta ofrece acceso estudiantil solo en gateway local', (tester) async {
    final gateway = FakeAccess();
    final router = AppRouter.createRouter(initialLocation: AppRoutes.account,accountGateway:gateway);
    addTearDown(router.dispose);
    addTearDown(gateway.changes.close);
    await tester.pumpWidget(MaterialApp.router(routerConfig:router));
    await tester.pumpAndSettle();
    await tapText(tester,'Acceso estudiante');
    expect(key('student-code'),findsOneWidget);
    expect(gateway.userId,isNull);
  });

  testWidgets('F2.3-B: rutas nuevas ausentes sin configuracion local', (tester) async {
    final router=AppRouter.createRouter(initialLocation:AppRoutes.studentAccess);
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig:router));
    await tester.pumpAndSettle();
    expect(find.text('No encontramos esta página.'),findsOneWidget);
    expect(key('student-code'),findsNothing);
  });
  testWidgets('F2.3-B: enlace administrativo confirmado y retirado al cambiar de cuenta', (tester) async {
    final gateway = FakeAccess()..changeUser('owner',owner:true);
    final router = AppRouter.createRouter(initialLocation: AppRoutes.account,accountGateway:gateway);
    addTearDown(router.dispose);
    addTearDown(gateway.changes.close);
    await tester.pumpWidget(MaterialApp.router(routerConfig:router));
    await tester.pumpAndSettle();
    expect(find.text('Administrar códigos docentes'),findsOneWidget);
    gateway.changeUser('adult');
    await tester.pumpAndSettle();
    expect(find.text('Administrar códigos docentes'),findsNothing);
  });

  testWidgets('F2.3-B.1: ocultar exige confirmacion y se puede conservar secreto', (tester) async {
    final gateway = FakeAccess()..changeUser('owner',owner:true);
    await showView(tester,gateway,owner:true);
    await fillOwner(tester);
    await tapText(tester,'Generar código');
    await tapText(tester,'Ocultar código');
    await tapText(tester,'Conservar código');
    expect(key('issued-code'),findsOneWidget);
    await tapText(tester,'Ocultar código');
    await tapText(tester,'Ocultar ahora');
    expect(key('issued-code'),findsNothing);
  });

  testWidgets('F2.3-B.1: regenerar conserva curso, cupos y solicita confirmacion', (tester) async {
    final gateway = FakeAccess()..changeUser('owner',owner:true);
    gateway.codes.add(TeacherCode(id:'existing',course:'Curso con alumnos',
      capacity:2,used:1,startsAt:DateTime.utc(2026,1,1),expiresAt:DateTime.utc(2028,1,1)));
    await showView(tester,gateway,owner:true);
    await tapText(tester,'Regenerar código');
    await tapText(tester,'Cancelar');
    expect(gateway.rotatedCalls,0);
    await tapText(tester,'Regenerar código');
    await tapText(tester,'Regenerar');
    expect(gateway.rotatedCalls,1);
    expect(tester.widget<SelectableText>(key('issued-code')).data,'ABCDEF1234567890ABCD');
    expect(find.text('Canjes: 1 / 2'),findsOneWidget);
    expect(gateway.codes.single.id,'existing');
    expect(tester.widget<OutlinedButton>(find.ancestor(of: find.text('Regenerar código'),
      matching: find.byWidgetPredicate((w) => w is OutlinedButton))).onPressed,isNull);
    await tapText(tester,'Ocultar código');
    await tapText(tester,'Ocultar ahora');
    expect(key('issued-code'),findsNothing);
  });

  testWidgets('F2.3-B.1: error de regeneracion no muestra secreto ni reintenta', (tester) async {
    final gateway = FakeAccess()..changeUser('owner',owner:true)..rotationFails=true;
    gateway.codes.add(TeacherCode(id:'existing',course:'Curso con alumnos',
      capacity:2,used:1,startsAt:DateTime.utc(2026,1,1),expiresAt:DateTime.utc(2028,1,1)));
    await showView(tester,gateway,owner:true);
    await tapText(tester,'Regenerar código');
    await tapText(tester,'Regenerar');
    expect(gateway.rotatedCalls,1);
    expect(key('issued-code'),findsNothing);
    expect(find.text('Regenerar código'),findsNothing);
    expect(find.text('No se pudo confirmar la regeneración. Actualiza el listado antes de volver a intentarlo.'),findsOneWidget);
    await tapText(tester,'Actualizar listado');
    expect(find.text('Regenerar código'),findsOneWidget);
    expect(gateway.rotatedCalls,1);
  });


  testWidgets('F2.3-B.2: emisión oculta y consulta repetida sin regenerar', (tester) async {
    final gateway = FakeAccess()..changeUser('owner',owner:true);
    await showView(tester,gateway,owner:true);
    await fillOwner(tester);
    await tapText(tester,'Generar código');
    await tapText(tester,'Ocultar código');
    await tapText(tester,'Ocultar ahora');
    expect(gateway.revealCalls,0);
    expect(key('masked-code-code-1'),findsOneWidget);
    expect(key('revealed-code-code-1'),findsNothing);
    await tapText(tester,'Mostrar código');
    expect(tester.widget<SelectableText>(key('revealed-code-code-1')).data,'0123456789ABCDEFFEDC');
    await tapText(tester,'Ocultar código vigente');
    expect(key('revealed-code-code-1'),findsNothing);
    await tapText(tester,'Mostrar código');
    expect(gateway.revealCalls,2);
    await tapText(tester,'Actualizar listado');
    expect(key('revealed-code-code-1'),findsNothing);
    expect(key('masked-code-code-1'),findsOneWidget);
    await tapText(tester,'Mostrar código');
    expect(gateway.revealCalls,3);
    expect(gateway.rotatedCalls,0);
    gateway.changeUser('adult');
    await tester.pumpAndSettle();
    expect(key('revealed-code-code-1'),findsNothing);
    expect(key('masked-code-code-1'),findsNothing);
  });

  testWidgets('F2.3-B.2: antiguo requiere regeneracion unica; revocado no se muestra', (tester) async {
    final gateway = FakeAccess()..changeUser('owner',owner:true);
    gateway.codes.add(TeacherCode(id:'old',course:'Curso anterior',capacity:2,used:1,
      startsAt:DateTime.utc(2026,1,1),expiresAt:DateTime.utc(2028,1,1)));
    await showView(tester,gateway,owner:true);
    expect(find.text('Mostrar código'),findsNothing);
    expect(find.textContaining('Regenera una vez'),findsOneWidget);
    await tapText(tester,'Regenerar código');
    await tapText(tester,'Regenerar');
    await tapText(tester,'Ocultar código');
    await tapText(tester,'Ocultar ahora');
    await tapText(tester,'Mostrar código');
    expect(tester.widget<SelectableText>(key('revealed-code-old')).data,'ABCDEF1234567890ABCD');
    expect(find.text('Canjes: 1 / 2'),findsOneWidget);
    await tapText(tester,'Revocar código');
    await tapText(tester,'Revocar');
    expect(key('revealed-code-old'),findsNothing);
    expect(find.text('Mostrar código'),findsNothing);
    expect(gateway.rotatedCalls,1);
  });

  testWidgets('F2.3-B.2: fallo y cambio de cuenta durante consulta no exponen secreto', (tester) async {
    final gateway = FakeAccess()..changeUser('owner',owner:true);
    gateway.codes.add(TeacherCode(id:'saved',course:'Curso',capacity:2,used:0,
      startsAt:DateTime.utc(2026,1,1),expiresAt:DateTime.utc(2028,1,1),canReveal:true));
    gateway.secrets['saved'] = '0123456789ABCDEFFEDC';
    await showView(tester,gateway,owner:true);
    gateway.revealFails=true;
    await tapText(tester,'Mostrar código');
    expect(key('revealed-code-saved'),findsNothing);
    gateway.revealFails=false;
    gateway.pendingReveal=Completer<String?>();
    final target=find.text('Mostrar código');
    await tester.ensureVisible(target);
    await tester.tap(target);
    await tester.pump();
    gateway.changeUser('adult');
    gateway.pendingReveal!.complete('0123456789ABCDEFFEDC');
    await tester.pumpAndSettle();
    expect(key('revealed-code-saved'),findsNothing);
    expect(find.text('Mostrar código'),findsNothing);
  });


  testWidgets('F2.3-B.3: cursos visibles primero y formulario solo bajo demanda', (tester) async {
    final gateway = FakeAccess()..changeUser('owner',owner:true);
    final now = DateTime.now();
    gateway.codes.add(TeacherCode(id:'group',course:'Artes visuales 1',capacity:25,used:3,
      startsAt:now.subtract(const Duration(days:1)),expiresAt:now.add(const Duration(days:20)),canReveal:true));
    await showView(tester,gateway,owner:true);
    expect(find.text('Cursos y códigos (1)'),findsOneWidget);
    expect(find.text('Artes visuales 1'),findsOneWidget);
    expect(find.text('Cupos disponibles: 22'),findsOneWidget);
    expect(key('owner-course'),findsNothing);
    expect(key('masked-code-group'),findsOneWidget);
    expect(gateway.revealCalls,0);
    await tapText(tester,'Nuevo código');
    expect(key('owner-course'),findsOneWidget);
    await tapText(tester,'Cerrar formulario');
    expect(key('owner-course'),findsNothing);
    expect(find.text('Artes visuales 1'),findsOneWidget);
    expect(gateway.issuedCalls,0);
  });

  testWidgets('F2.3-B.3: estados y cupos legibles sin alterar permisos', (tester) async {
    final gateway = FakeAccess()..changeUser('owner',owner:true);
    final now = DateTime.now();
    final before = now.subtract(const Duration(days:10));
    final after = now.add(const Duration(days:10));
    gateway.codes.addAll([
      TeacherCode(id:'open',course:'Curso vigente',capacity:2,used:2,
        startsAt:before,expiresAt:after,canReveal:true),
      TeacherCode(id:'future',course:'Curso programado',capacity:5,used:0,
        startsAt:after,expiresAt:after.add(const Duration(days:10)),canReveal:true),
      TeacherCode(id:'expired',course:'Curso vencido',capacity:5,used:1,
        startsAt:before,expiresAt:now.subtract(const Duration(days:1)),canRotate:false),
      TeacherCode(id:'revoked',course:'Curso revocado',capacity:5,used:1,
        startsAt:before,expiresAt:after,revokedAt:now,canRotate:false),
    ]);
    await showView(tester,gateway,owner:true);
    for (final entry in {'open':'Vigente','future':'Programado','expired':'Vencido','revoked':'Revocado'}.entries) {
      final card = key('teacher-code-${entry.key}');
      expect(find.descendant(of:card,matching:find.text(entry.value)),findsOneWidget);
    }
    expect(find.text('Sin cupos disponibles'),findsOneWidget);
    expect(find.descendant(of:key('teacher-code-expired'),matching:find.text('Mostrar código')),findsNothing);
    expect(find.descendant(of:key('teacher-code-revoked'),matching:find.text('Revocar código')),findsNothing);
    expect(gateway.revealCalls,0);
    expect(gateway.rotatedCalls,0);
  });

  testWidgets('F2.3-B.3: ficha móvil ampliada, código visible y formulario sin overflow', (tester) async {
    final gateway = FakeAccess()..changeUser('owner',owner:true);
    final now = DateTime.now();
    gateway.codes.add(TeacherCode(id:'small',course:'Artes visuales y tecnología - curso de prueba',
      capacity:25,used:3,startsAt:now.subtract(const Duration(days:1)),
      expiresAt:now.add(const Duration(days:10)),canReveal:true));
    gateway.secrets['small']='0123456789ABCDEFFEDC';
    await showView(tester,gateway,owner:true,mobile:true);
    expect(tester.takeException(),isNull);
    await tapText(tester,'Mostrar código');
    expect(key('revealed-code-small'),findsOneWidget);
    expect(tester.takeException(),isNull);
    await tapText(tester,'Nuevo código');
    expect(key('revealed-code-small'),findsNothing);
    expect(key('owner-course'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });


  TeacherCode fixture(String id, {bool expired = false, bool revoked = false}) {
    final now = DateTime.now();
    return TeacherCode(id: id, course: 'Curso $id', capacity: 5, used: 1,
      startsAt: now.subtract(const Duration(days: 3)),
      expiresAt: now.add(Duration(days: expired ? -1 : 2)),
      revokedAt: revoked ? now : null,
      canReveal: !expired && !revoked, canRotate: !expired && !revoked);
  }

  Future<void> openArchive(WidgetTester tester, String id) async {
    final target = key('archive-code-$id');
    expect(target, findsOneWidget);
    await tester.ensureVisible(target);
    await tester.tap(target);
    await tester.pumpAndSettle();
    expect(find.text('¿Eliminar código docente?'), findsOneWidget);
  }

  testWidgets('F2.5-D.3: vencido y revocado se pueden eliminar en movil',
      (tester) async {
    final gateway = FakeAccess()..changeUser('owner', owner: true);
    gateway.codes.addAll([fixture('vencido', expired: true), fixture('revocado', revoked: true)]);
    await showView(tester, gateway, owner: true, mobile: true);
    expect(find.text('No admite nuevos canjes'), findsNWidgets(2));
    await openArchive(tester, 'vencido');
    await tapText(tester, 'Cancelar');
    expect(gateway.archiveCalls, isEmpty);
    expect(key('teacher-code-vencido'), findsOneWidget);
    await openArchive(tester, 'vencido');
    await tapText(tester, 'Eliminar');
    expect(key('teacher-code-vencido'), findsNothing);
    expect(key('teacher-code-revocado'), findsOneWidget);
    await openArchive(tester, 'revocado');
    await tapText(tester, 'Eliminar');
    expect(gateway.archiveCalls, ['vencido', 'revocado']);
    expect(find.text('Cursos y códigos (0)'), findsOneWidget);
    expect(gateway.codes.length, 2);
    await tapText(tester, 'Actualizar listado');
    expect(find.text('Cursos y códigos (0)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('F2.5-D.3: vigente advierte y retira solo el curso elegido',
      (tester) async {
    final gateway = FakeAccess()..changeUser('owner', owner: true);
    gateway.codes.addAll([fixture('elegido'), fixture('otro')]);
    gateway.secrets['elegido'] = '0123456789ABCDEFFEDC';
    await showView(tester, gateway, owner: true);
    final reveal = find.descendant(of: key('teacher-code-elegido'), matching: find.text('Mostrar código'));
    await tester.ensureVisible(reveal);
    await tester.tap(reveal);
    await tester.pumpAndSettle();
    expect(key('revealed-code-elegido'), findsOneWidget);
    await openArchive(tester, 'elegido');
    expect(find.textContaining('Los permisos asociados quedarán revocados'), findsOneWidget);
    expect(key('revealed-code-elegido'), findsNothing);
    await tapText(tester, 'Eliminar');
    expect(gateway.archiveCalls, ['elegido']);
    expect(key('teacher-code-elegido'), findsNothing);
    expect(key('teacher-code-otro'), findsOneWidget);
    expect(find.text('Código eliminado del listado. Historial conservado.'), findsOneWidget);
    expect(gateway.secrets.containsKey('elegido'), isFalse);
    expect(gateway.codes.firstWhere((c) => c.id == 'elegido').used, 1);
  });

  testWidgets('F2.5-D.3: error no declara exito ni permite reintento ciego',
      (tester) async {
    final gateway = FakeAccess()..changeUser('owner', owner: true)..archiveFails = true;
    gateway.codes.add(fixture('curso'));
    await showView(tester, gateway, owner: true);
    await openArchive(tester, 'curso');
    await tapText(tester, 'Eliminar');
    expect(gateway.archiveCalls, ['curso']);
    expect(gateway.archivedCodes, isEmpty);
    expect(find.textContaining('No se pudo confirmar la eliminación.'), findsOneWidget);
    expect(key('archive-code-curso'), findsNothing);
    gateway.archiveFails = false;
    await tapText(tester, 'Actualizar listado');
    expect(key('archive-code-curso'), findsOneWidget);
    expect(gateway.archiveCalls.length, 1);
  });

  testWidgets('F2.5-D.3: adulto no titular y alumno no tienen eliminacion',
      (tester) async {
    final gateway = FakeAccess()..changeUser('adult');
    gateway.codes.add(fixture('privado'));
    await showView(tester, gateway, owner: true);
    expect(key('archive-code-privado'), findsNothing);
    gateway.changeUser('student-a', anon: true);
    await tester.pumpAndSettle();
    expect(find.text('Eliminar código'), findsNothing);
    expect(gateway.archiveCalls, isEmpty);
  });

  testWidgets('F2.5-D.3: cambio de cuenta durante confirmacion no elimina',
      (tester) async {
    final gateway = FakeAccess()..changeUser('owner', owner: true);
    gateway.codes.add(fixture('curso'));
    await showView(tester, gateway, owner: true);
    await openArchive(tester, 'curso');
    gateway.changeUser('adult');
    await tester.pumpAndSettle();
    await tapText(tester, 'Eliminar');
    expect(gateway.archiveCalls, isEmpty);
    expect(key('archive-code-curso'), findsNothing);
  });

  testWidgets('F2.5-D.3: respuesta tardia no muestra estado a otra cuenta',
      (tester) async {
    final gateway = FakeAccess()..changeUser('owner', owner: true);
    gateway.codes.add(fixture('curso'));
    gateway.pendingArchive = Completer<bool>();
    await showView(tester, gateway, owner: true);
    await openArchive(tester, 'curso');
    final button = find.text('Eliminar');
    await tester.tap(button);
    await tester.pump(const Duration(milliseconds: 400));
    expect(gateway.archiveCalls, ['curso']);
    gateway.changeUser('adult');
    gateway.pendingArchive!.complete(true);
    await tester.pumpAndSettle();
    expect(key('archive-code-curso'), findsNothing);
    expect(find.text('Código eliminado del listado. Historial conservado.'), findsNothing);
  });
}
