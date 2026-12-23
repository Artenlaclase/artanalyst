import 'dart:async';

import 'package:art_analyst_app/core/backend/backend_config.dart';
import 'package:art_analyst_app/core/backend/backend_diagnostics.dart';
import 'package:art_analyst_app/core/router/app_router.dart';
import 'package:art_analyst_app/core/router/app_routes.dart';
import 'package:art_analyst_app/features/account/data/account_gateway.dart';
import 'package:art_analyst_app/features/account/views/account_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

const email = 'persona-a@example.test';
const password = 'Prueba-local-2026';

class FakeAccount implements AccountGateway {
  final changes = StreamController<String?>.broadcast(sync: true);
  final aliases = <String, String?>{};
  String? _user;
  bool failInit = false;
  bool failRecoveryRequest = false;
  int loginCalls = 0;
  int registerCalls = 0;
  int confirmCalls = 0;
  int recoveryRequests = 0;
  int recoveryCalls = 0;
  int saveCalls = 0;

  void setUser(String? id) { _user = id; changes.add(id); }
  @override
  String? get userId => _user;
  @override
  Stream<String?> get sessionChanges => changes.stream;
  @override
  Future<void> initialize() async {
    if (failInit) throw StateError('synthetic network failure');
  }
  @override
  Future<void> register(String email, String password) async { registerCalls++; }
  @override
  Future<void> confirm(String email, String code) async {
    confirmCalls++;
    setUser(email);
  }
  @override
  Future<void> signIn(String email, String password) async {
    loginCalls++;
    if (password != 'Prueba-local-2026') throw StateError('synthetic invalid credentials');
    setUser(email);
  }
  @override
  Future<void> signOut() async { setUser(null); }
  @override
  Future<void> requestRecovery(String email) async {
    recoveryRequests++;
    if (failRecoveryRequest) throw StateError('synthetic unknown address');
  }
  @override
  Future<void> recover(String email, String code, String password) async {
    recoveryCalls++;
  }
  @override
  Future<AccountProfile> loadProfile() async =>
      AccountProfile(_user!, aliases[_user]);
  @override
  Future<AccountProfile> saveAlias(String? alias) async {
    saveCalls++;
    final value = alias?.trim();
    aliases[_user!] = value == null || value.isEmpty ? null : value;
    return loadProfile();
  }
}

final emailField = find.byKey(const ValueKey('account-email'));
final passwordField = find.byKey(const ValueKey('account-password'));
final codeField = find.byKey(const ValueKey('account-code'));
final aliasField = find.byKey(const ValueKey('account-alias'));
final submit = find.byKey(const ValueKey('account-submit'));

Future<GoRouter> openAccount(WidgetTester tester, FakeAccount fake) async {
  final router = GoRouter(
    initialLocation: AppRoutes.account,
    routes: [
      GoRoute(path: AppRoutes.account, builder: (_, __) => AccountView(gateway: fake)),
      GoRoute(path: AppRoutes.catalog, builder: (_, __) => const Scaffold(body: Text('Catálogo público'))),
    ],
  );
  addTearDown(router.dispose);
  addTearDown(fake.changes.close);
  await tester.pumpWidget(MaterialApp.router(routerConfig: router));
  await tester.pumpAndSettle();
  return router;
}

Future<void> login(WidgetTester tester, {String address = email}) async {
  await tester.enterText(emailField, address);
  await tester.enterText(passwordField, password);
  await tester.ensureVisible(submit);
  await tester.tap(submit);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('F2.5-C.2: registro distingue beneficio, privacidad y aviso local',
      (tester) async {
    final fake = FakeAccount();
    await tester.binding.setSurfaceSize(const Size(360, 740));
    addTearDown(() async => tester.binding.setSurfaceSize(null));
    await openAccount(tester, fake);
    final register = find.text('Crear una cuenta');
    await tester.ensureVisible(register);
    await tester.tap(register);
    await tester.pumpAndSettle();
    final lead = find.byKey(const ValueKey('account-register-lead'));
    final note = find.byKey(const ValueKey('account-local-note'));
    expect(lead, findsOneWidget);
    expect(note, findsOneWidget);
    expect(tester.widget<Text>(lead).style!.fontWeight, FontWeight.w600);
    expect(find.text('Entorno de prueba local'), findsOneWidget);
    expect(find.text('Solo para personas adultas. No introduzcas datos reales de estudiantes.'), findsOneWidget);
    expect(tester.getBottomLeft(lead).dy, lessThan(tester.getTopLeft(note).dy));
    expect(tester.getBottomLeft(note).dy, lessThan(tester.getTopLeft(emailField).dy));
    await tester.ensureVisible(submit);
    expect(tester.takeException(), isNull);
    expect(fake.registerCalls, 0);
  });

  testWidgets('F2.5-C.1: Cuenta conserva encabezado interior y regreso tonal',
      (tester) async {
    final fake = FakeAccount();
    final router = await openAccount(tester, fake);
    final bar = tester.widget<AppBar>(find.byType(AppBar));
    expect(bar.title, isNull);
    expect(find.byKey(const ValueKey('account-panel-back')), findsOneWidget);
    expect(find.byTooltip('Volver al catálogo'), findsOneWidget);
    expect(find.text('Iniciar sesión'), findsOneWidget);
    await login(tester);
    expect(find.text('Mi perfil'), findsOneWidget);
    final button = find.byKey(const ValueKey('account-return-catalog'));
    await tester.ensureVisible(button);
    final theme = Theme.of(tester.element(button));
    expect(tester.widget<FilledButton>(button).style!.backgroundColor!.resolve({}),
      theme.colorScheme.primaryContainer);
    expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, AppRoutes.catalog);
    expect(fake.userId, email);
    expect(tester.takeException(), isNull);
  });

  test('F2.2: email, password policy, OTP and alias input boundaries', () {
    expect(AccountInput.email(' a@example.test '), isTrue);
    expect(AccountInput.email('bad address'), isFalse);
    expect(AccountInput.newPassword('abc'), isFalse);
    expect(AccountInput.newPassword(password), isTrue);
    expect(AccountInput.newPassword(List.filled(73, 'a').join()), isFalse);
    expect(AccountInput.code('123456'), isTrue);
    expect(AccountInput.code('12345'), isFalse);
    expect(AccountInput.alias(''), isTrue);
    expect(AccountInput.alias(List.filled(41, 'a').join()), isFalse);
  });

  testWidgets('F2.2: invalid login fields are not submitted', (tester) async {
    final fake = FakeAccount();
    await openAccount(tester, fake);
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(fake.loginCalls, 0);
    expect(find.text('Introduce un correo válido.'), findsOneWidget);
  });

  testWidgets('F2.2: sign-in reveals only current profile, logout hides it', (tester) async {
    final fake = FakeAccount()..aliases[email] = 'Alias A';
    await openAccount(tester, fake);
    await login(tester);
    expect(fake.userId, email);
    expect(find.text('Mi perfil'), findsOneWidget);
    expect(tester.widget<TextField>(aliasField).controller!.text, 'Alias A');
    await tester.tap(find.text('Cerrar sesión'));
    await tester.pumpAndSettle();
    expect(find.text('Iniciar sesión'), findsOneWidget);
    expect(aliasField, findsNothing);
    expect(fake.userId, isNull);
  });

  testWidgets('F2.2: registration requires confirmation before displaying profile', (tester) async {
    final fake = FakeAccount();
    await openAccount(tester, fake);
    await tester.tap(find.text('Crear una cuenta'));
    await tester.pumpAndSettle();
    await tester.enterText(emailField, email);
    await tester.enterText(passwordField, password);
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(fake.registerCalls, 1);
    expect(fake.userId, isNull);
    expect(find.text('Mi perfil'), findsNothing);
    expect(find.text('Verificar correo'), findsOneWidget);
    await tester.enterText(emailField, email);
    await tester.enterText(codeField, '123456');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(fake.confirmCalls, 1);
    expect(find.text('Mi perfil'), findsOneWidget);
  });

  testWidgets('F2.2: wrong login shows generic error without leaving catalogue blocked', (tester) async {
    final fake = FakeAccount();
    await openAccount(tester, fake);
    await tester.enterText(emailField, email);
    await tester.enterText(passwordField, 'incorrecta');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.textContaining('No se pudo completar la solicitud'), findsOneWidget);
    expect(find.textContaining('synthetic'), findsNothing);
    await tester.ensureVisible(find.text('Continuar al catálogo'));
    await tester.tap(find.text('Continuar al catálogo'));
    await tester.pumpAndSettle();
    expect(find.text('Catálogo público'), findsOneWidget);
  });

  testWidgets('F2.2: profile alias persists on route reentry, no cached cross-user alias', (tester) async {
    final fake = FakeAccount()..aliases['persona-b@example.test'] = 'Alias B';
    final router = await openAccount(tester, fake);
    await login(tester);
    await tester.enterText(aliasField, ' Alias A ');
    await tester.tap(find.text('Guardar alias'));
    await tester.pumpAndSettle();
    expect(fake.saveCalls, 1);
    expect(fake.aliases[email], 'Alias A');
    router.go(AppRoutes.catalog);
    await tester.pumpAndSettle();
    router.go(AppRoutes.account);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(aliasField).controller!.text, 'Alias A');
    fake.setUser('persona-b@example.test');
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(aliasField).controller!.text, 'Alias B');
    fake.setUser(null);
    await tester.pumpAndSettle();
    expect(aliasField, findsNothing);
  });

  testWidgets('F2.2: recovery validates code and new password, returns to login', (tester) async {
    final fake = FakeAccount();
    await openAccount(tester, fake);
    await tester.tap(find.text('Olvidé mi contraseña'));
    await tester.pumpAndSettle();
    await tester.enterText(emailField, email);
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(fake.recoveryRequests, 1);
    expect(find.text('Nueva contraseña'), findsWidgets);
    await tester.enterText(emailField, email);
    await tester.enterText(codeField, '12');
    await tester.enterText(passwordField, password);
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(fake.recoveryCalls, 0);
    await tester.enterText(codeField, '123456');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(fake.recoveryCalls, 1);
    expect(find.text('Iniciar sesión'), findsOneWidget);
    expect(fake.userId, isNull);
  });

  testWidgets('F2.2: recovery request failure does not disclose account existence', (tester) async {
    final fake = FakeAccount()..failRecoveryRequest = true;
    await openAccount(tester, fake);
    await tester.tap(find.text('Olvidé mi contraseña'));
    await tester.pumpAndSettle();
    await tester.enterText(emailField, email);
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.textContaining('Si la cuenta existe'), findsOneWidget);
    expect(find.textContaining('synthetic'), findsNothing);
  });

  testWidgets('F2.2: unavailable SDK permits public navigation and retry', (tester) async {
    final fake = FakeAccount()..failInit = true;
    await openAccount(tester, fake);
    expect(find.textContaining('No se pudo conectar'), findsOneWidget);
    fake.failInit = false;
    await tester.tap(find.text('Comprobar conexión'));
    await tester.pumpAndSettle();
    expect(find.text('Iniciar sesión'), findsOneWidget);
    await tester.ensureVisible(find.text('Continuar al catálogo'));
    await tester.tap(find.text('Continuar al catálogo'));
    await tester.pumpAndSettle();
    expect(find.text('Catálogo público'), findsOneWidget);
  });

  testWidgets('F2.2: route /cuenta exists in actual router only if configured', (tester) async {
    final fake = FakeAccount();
    addTearDown(fake.changes.close);
    final router = AppRouter.createRouter(initialLocation: AppRoutes.account, accountGateway: fake);
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    expect(find.text('Iniciar sesión'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    final publicRouter = AppRouter.createRouter(initialLocation: AppRoutes.account);
    addTearDown(publicRouter.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: publicRouter));
    await tester.pumpAndSettle();
    expect(find.text('No encontramos esta página.'), findsOneWidget);
    expect(find.text('Iniciar sesión'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('F2.2: mobile account layout with enlarged text has no overflow', (tester) async {
    final fake = FakeAccount();
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    addTearDown(fake.changes.close);
    final router = AppRouter.createRouter(initialLocation: AppRoutes.account, accountGateway: fake);
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(
      routerConfig: router,
      builder: (_, child) => MediaQuery(data: const MediaQueryData(textScaler: TextScaler.linear(1.5)), child: child!),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Iniciar sesión'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('F2.2: account action in root router builder is safe on mobile', (tester) async {
    final fake = FakeAccount();
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    addTearDown(fake.changes.close);
    final router = GoRouter(initialLocation: '/', routes: [
      GoRoute(path: '/', builder: (_, __) => const Scaffold(body: Text('Catálogo público'))),
      GoRoute(path: AppRoutes.account, builder: (_, __) => AccountView(gateway: fake)),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(
      routerConfig: router,
      builder: (_, child) => MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
        child: BackendDiagnostics(
          config: const BackendConfig(url: 'http://127.0.0.1:54321',
              publicKey: 'sb_publishable_synthetic_test_only'),
          reader: (_) async => [],
          onOpenAccount: () => router.go(AppRoutes.account),
          child: child!,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Catálogo público'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('backend-account')));
    await tester.pumpAndSettle();
    expect(find.text('Iniciar sesión'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

}
