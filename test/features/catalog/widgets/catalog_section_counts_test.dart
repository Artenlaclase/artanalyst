import 'package:art_analyst_app/data/repositories/artwork_repository.dart';
import 'package:art_analyst_app/features/catalog/cubit/catalog_cubit.dart';
import 'package:art_analyst_app/features/catalog/cubit/catalog_state.dart';
import 'package:art_analyst_app/features/catalog/views/widgets/restricted_artworks_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget selector(CatalogLoaded state) => MaterialApp(
  home: Scaffold(
    body: CatalogSectionSelector(
      loaded: state,
      onCatalog: () {},
      onMuseums: () {},
      onRestricted: () {},
    ),
  ),
);

void expectLocalCounts() {
  expect(find.text('Catálogo (34)'), findsOneWidget);
  expect(find.text('Museos Abiertos (PD)'), findsOneWidget);
  expect(find.text('Obras maestras (11)'), findsOneWidget);
  expect(find.text('Total registrado: 45 obras'), findsOneWidget);
}

void main() {
  testWidgets('DEC-03-A.1: totales independientes de filtros, paginación y sección', (tester) async {
    final cubit = CatalogCubit(repository: ArtworkRepository(enableRemoteBackend: false));
    addTearDown(cubit.close);
    await cubit.loadCatalog();
    await tester.pumpWidget(selector(cubit.state as CatalogLoaded));
    expectLocalCounts();
    cubit.loadMoreArtworks();
    var state = cubit.state as CatalogLoaded;
    expect(state.catalogDisplayPage.length, 12);
    await tester.pumpWidget(selector(state));
    expectLocalCounts();
    cubit.search('Mona Lisa');
    state = cubit.state as CatalogLoaded;
    expect(state.catalogDisplayCount, 0);
    await tester.pumpWidget(selector(state));
    expectLocalCounts();
    cubit.showRestrictedArtworks();
    await tester.pumpWidget(selector(cubit.state as CatalogLoaded));
    expectLocalCounts();
    cubit.setMuseumSearchMode(true);
    await tester.pumpWidget(selector(cubit.state as CatalogLoaded));
    expectLocalCounts();
    expect(tester.takeException(), isNull);
  });

  testWidgets('DEC-03-A.1: catálogo vacío y solo fichas restringidas', (tester) async {
    await tester.pumpWidget(selector(const CatalogLoaded(artworks: [], primaryImages: {})));
    expect(find.text('Catálogo (0)'), findsOneWidget);
    expect(find.text('Obras maestras (0)'), findsOneWidget);
    expect(find.text('Total registrado: 0 obras'), findsOneWidget);
    final cubit = CatalogCubit(repository: ArtworkRepository(enableRemoteBackend: false));
    addTearDown(cubit.close);
    await cubit.loadCatalog();
    final loaded = cubit.state as CatalogLoaded;
    final restricted = loaded.restrictedArtworks.single;
    await tester.pumpWidget(selector(CatalogLoaded(
      artworks: [restricted],
      primaryImages: {restricted.id: loaded.primaryImages[restricted.id]!},
    )));
    expect(find.text('Catálogo (0)'), findsOneWidget);
    expect(find.text('Obras maestras (1)'), findsOneWidget);
    expect(find.text('Total registrado: 1 obra'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
