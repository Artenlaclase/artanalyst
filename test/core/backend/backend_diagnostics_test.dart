import 'dart:async';

import 'package:art_analyst_app/core/backend/backend_config.dart';
import 'package:art_analyst_app/core/backend/backend_diagnostics.dart';
import 'package:art_analyst_app/data/repositories/artwork_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

const config = BackendConfig(
  url: 'http://127.0.0.1:54321',
  publicKey: 'sb_publishable_synthetic_test_only',
);

void main() {
  testWidgets('F2.1: normal build has no indicator or request', (tester) async {
    var calls = 0;
    await tester.pumpWidget(MaterialApp(
      home: BackendDiagnostics(
        config: const BackendConfig.disabled(),
        reader: (_) async {
          calls++;
          return [];
        },
        child: const Scaffold(body: Text('Catálogo local')),
      ),
    ));
    expect(find.text('Catálogo local'), findsOneWidget);
    expect(find.byKey(const ValueKey('backend-retry')), findsNothing);
    expect(calls, 0);
  });

  testWidgets('F2.1: loading, failure and retry retain interactive child',
      (tester) async {
    final artworks = await tester.runAsync(
      () => ArtworkRepository(enableRemoteBackend: false).fetchArtworks(),
    );
    final rows = artworks!.map((a) => <String, dynamic>{
      'app_id': a.id,
      'slug': a.effectiveSlug,
      'is_demo_featured': a.id == 'sp01-durero-1500',
      'analysis_enabled': false,
    }).toList();
    final pending = Completer<List<Map<String, dynamic>>>();
    var calls = 0;
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
      home: BackendDiagnostics(
        config: config,
        reader: (_) {
          calls++;
          if (calls == 1) return pending.future;
          return Future.value(rows);
        },
        child: Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () => taps++,
              child: const Text('Abrir catálogo'),
            ),
          ),
        ),
      ),
    ));
    expect(find.textContaining('Comprobando'), findsOneWidget);
    await tester.tap(find.text('Abrir catálogo'));
    expect(taps, 1);
    pending.completeError(StateError('synthetic failure'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Supabase no disponible'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('backend-retry')));
    await tester.pumpAndSettle();
    expect(find.textContaining('35/35 identidades verificadas'), findsOneWidget);
    expect(calls, 2);
    await tester.tap(find.text('Abrir catálogo'));
    expect(taps, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('F2.1: invalid config does not request or expose the key',
      (tester) async {
    var calls = 0;
    await tester.pumpWidget(MaterialApp(
      home: BackendDiagnostics(
        config: const BackendConfig(
          url: 'http://127.0.0.1:54321',
          publicKey: 'sb_secret_synthetic_test_only',
        ),
        reader: (_) async {
          calls++;
          return [];
        },
        child: const Scaffold(body: Text('Catálogo local')),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('Configuración de Supabase local inválida'),
        findsOneWidget);
    expect(find.textContaining('sb_secret'), findsNothing);
    expect(calls, 0);
  });

  testWidgets('F2.1: narrow layout with enlarged text and empty response',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(1.8)),
        child: BackendDiagnostics(
          config: config,
          reader: (_) async => [],
          child: const Scaffold(body: Text('Catálogo local')),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('Identidades no coinciden'), findsOneWidget);
    expect(find.text('Catálogo local'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('F2.1: closing the view during the request is safe', (tester) async {
    final pending = Completer<List<Map<String, dynamic>>>();
    await tester.pumpWidget(MaterialApp(
      home: BackendDiagnostics(
        config: config,
        reader: (_) => pending.future,
        child: const SizedBox(),
      ),
    ));
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    pending.complete([]);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('F2.1.1: router builder above Navigator supports retry without Overlay',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var calls = 0;
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) =>
              const Scaffold(body: Text('Catálogo local')),
        ),
      ],
    );
    addTearDown(router.dispose);
    // Match the production placement: the banner is a sibling of Navigator,
    // not a descendant of its Overlay. The previous Tooltip asserted here.
    await tester.pumpWidget(MaterialApp.router(
      routerConfig: router,
      builder: (context, child) => BackendDiagnostics(
        config: config,
        reader: (_) async {
          calls++;
          if (calls == 1) throw StateError('synthetic unavailable');
          return [];
        },
        child: child!,
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Catálogo local'), findsOneWidget);
    expect(find.textContaining('Supabase no disponible'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const ValueKey('backend-retry')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Identidades no coinciden'), findsOneWidget);
    expect(find.text('Catálogo local'), findsOneWidget);
    expect(calls, 2);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
