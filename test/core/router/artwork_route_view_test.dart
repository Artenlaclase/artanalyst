import 'dart:async';
import 'package:art_analyst_app/core/router/artwork_route_view.dart';
import 'package:art_analyst_app/core/router/app_router.dart';
import 'package:art_analyst_app/data/repositories/artwork_repository.dart';
import 'package:art_analyst_app/features/analysis/cubit/analysis_cubit.dart';
import 'package:art_analyst_app/features/analysis/cubit/analysis_state.dart';
import 'package:art_analyst_app/features/catalog/cubit/catalog_cubit.dart';
import 'package:art_analyst_shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

class DelayedRepository extends ArtworkRepository {
  final ready = Completer<void>();

  @override
  Future<List<Artwork>> fetchArtworks() async {
    await ready.future;
    return super.fetchArtworks();
  }
}

void main() {
  testWidgets('DEC-13: enlace directo espera al catálogo y carga el análisis', (tester) async {
    final repository = DelayedRepository();
    final catalog = CatalogCubit(repository: repository);
    final analysis = AnalysisCubit(repository: repository);
    addTearDown(catalog.close);
    addTearDown(analysis.close);
    final loading = catalog.loadCatalog();
    await tester.binding.setSurfaceSize(const Size(1500, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MultiBlocProvider(
      providers: [
        BlocProvider.value(value: catalog),
        BlocProvider.value(value: analysis),
      ],
      child: const MaterialApp(home: Scaffold(
          body: ArtworkRouteView(reference: 'autorretrato-durero-1500'))),
    ));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(analysis.state, isA<AnalysisInitial>());
    repository.ready.complete();
    await loading;
    // Pump enough for the route and the asynchronous mock repositories.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(analysis.state, isA<AnalysisLoaded>());
    expect((analysis.state as AnalysisLoaded).artwork.id, 'sp01-durero-1500');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('DEC-13: URL desconocida y obra restringida no abren análisis', (tester) async {
    final repository = ArtworkRepository(enableRemoteBackend: false);
    final catalog = CatalogCubit(repository: repository);
    final analysis = AnalysisCubit(repository: repository);
    addTearDown(catalog.close);
    addTearDown(analysis.close);
    await catalog.loadCatalog();
    Future<void> open(String slug) async {
      await tester.pumpWidget(MultiBlocProvider(
        providers: [
          BlocProvider.value(value: catalog),
          BlocProvider.value(value: analysis),
        ],
        child: MaterialApp(home: Scaffold(
            body: ArtworkRouteView(key: ValueKey(slug), reference: slug))),
      ));
      await tester.pumpAndSettle();
    }
    await open('obra-inexistente');
    expect(find.textContaining('No encontramos esta obra'), findsOneWidget);
    expect(find.text('Volver al catálogo'), findsOneWidget);
    await open('mona-lisa-leonardo-da-vinci');
    expect(find.textContaining('La reproducción de esta obra no está disponible'), findsOneWidget);
    expect(analysis.state, isA<AnalysisInitial>());
    expect(tester.takeException(), isNull);
  });

  testWidgets('DEC-13: GoRouter abre el UUID antiguo en su ruta canónica', (tester) async {
    final repository = ArtworkRepository(enableRemoteBackend: false);
    final catalog = CatalogCubit(repository: repository);
    final analysis = AnalysisCubit(repository: repository);
    final router = AppRouter.createRouter(
        initialLocation: '/artwork/a4000000-0000-0000-0000-000000000004');
    addTearDown(catalog.close);
    addTearDown(analysis.close);
    addTearDown(router.dispose);
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await catalog.loadCatalog();
    await tester.pumpWidget(MultiBlocProvider(
      providers: [
        BlocProvider.value(value: catalog),
        BlocProvider.value(value: analysis),
      ],
      child: MaterialApp.router(routerConfig: router),
    ));
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/obra/mona-lisa-leonardo-da-vinci');
    expect(find.textContaining('La reproducción de esta obra no está disponible'), findsOneWidget);
    expect(analysis.state, isA<AnalysisInitial>());
    await tester.pumpWidget(const SizedBox.shrink());
  });

}
