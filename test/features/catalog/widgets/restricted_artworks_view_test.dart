import 'package:art_analyst_app/data/repositories/artwork_repository.dart';
import 'package:art_analyst_app/features/catalog/cubit/catalog_cubit.dart';
import 'package:art_analyst_app/features/catalog/cubit/catalog_state.dart';
import 'package:art_analyst_app/features/catalog/views/widgets/restricted_artworks_view.dart';
import 'package:art_analyst_shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const monaId = 'a4000000-0000-0000-0000-000000000004';

void main() {
  test(
      'DEC-03: separa las 35 fichas sin reclasificar licencias ni alterar filtros',
      () async {
    final cubit =
        CatalogCubit(repository: ArtworkRepository(enableRemoteBackend: false));
    addTearDown(cubit.close);
    await cubit.loadCatalog();
    var state = cubit.state as CatalogLoaded;
    expect(state.artworks.length, 35);
    expect(state.restrictedArtworks.single.id, monaId);
    expect(state.catalogDisplayCount, 34);
    expect(state.catalogDisplayPage.length, 6);
    cubit.filterByMovement('Renacimiento');
    state = cubit.state as CatalogLoaded;
    expect(state.filteredArtworks.length, 6);
    expect(state.catalogDisplayArtworks.any((a) => a.id == monaId), isFalse);
    expect(state.restrictedArtworks.single.id, monaId);
    cubit.resetFilters();
    cubit.search('Mona Lisa');
    state = cubit.state as CatalogLoaded;
    expect(state.catalogDisplayCount, 0);
    expect(state.restrictedArtworks.single.id, monaId);
  });

  test('DEC-03: modos exclusivos y retorno sin perder las obras', () async {
    final cubit =
        CatalogCubit(repository: ArtworkRepository(enableRemoteBackend: false));
    addTearDown(cubit.close);
    await cubit.loadCatalog();
    cubit.setMuseumSearchMode(true);
    cubit.showRestrictedArtworks();
    var state = cubit.state as CatalogLoaded;
    expect(state.isRestrictedMode, isTrue);
    expect(state.isMuseumSearchMode, isFalse);
    cubit.setMuseumSearchMode(true);
    state = cubit.state as CatalogLoaded;
    expect(state.isRestrictedMode, isFalse);
    expect(state.isMuseumSearchMode, isTrue);
    cubit.filterBySemaphore(LicenseSemaphore.red);
    state = cubit.state as CatalogLoaded;
    expect(state.isRestrictedMode, isTrue);
    expect(state.isMuseumSearchMode, isFalse);
    cubit.setMuseumSearchMode(false);
    state = cubit.state as CatalogLoaded;
    expect(state.isRestrictedMode, isFalse);
    expect(state.filterSemaphore, isNull);
    expect(state.catalogDisplayCount, 34);
  });

  testWidgets(
      'DEC-03: ficha textual y enlace oficial, sin imágenes ni guardado',
      (tester) async {
    final repository = ArtworkRepository(enableRemoteBackend: false);
    final artwork =
        (await repository.fetchArtworks()).singleWhere((a) => a.id == monaId);
    String? copied;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData')
        copied = (call.arguments as Map)['text'] as String?;
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: RestrictedArtworksView(artworks: [artwork]))));
    expect(find.text(artwork.title), findsOneWidget);
    expect(find.textContaining('semáforo rojo'), findsWidgets);
    expect(find.byType(Image), findsNothing);
    expect(find.textContaining('Guardar'), findsNothing);
    final officialButton = find.text('Consultar ficha oficial');

    await tester.ensureVisible(officialButton);
    await tester.pumpAndSettle();
    await tester.tap(officialButton);
    await tester.pumpAndSettle();
    expect(copied, artwork.officialUrl);
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('DEC-03: sección vacía y enlace no seguro no habilitado',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: RestrictedArtworksView(artworks: []))));
    expect(find.text('No hay fichas con semáforo rojo en el catálogo actual.'),
        findsOneWidget);
    const artwork = Artwork(
        id: 'red-test',
        externalId: 'red-test',
        source: 'test',
        title: 'Ficha de prueba',
        officialUrl: 'javascript:alert(1)');
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: RestrictedArtworksView(artworks: [artwork]))));
    await tester.scrollUntilVisible(
        find.text('Enlace oficial HTTPS no disponible en esta ficha.'), 160);
    expect(find.text('Consultar ficha oficial'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('DEC-03: selector móvil con texto ampliado y tres acciones',
      (tester) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var action = '';
    const state = CatalogLoaded(artworks: [], primaryImages: {});
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: MediaQuery(
      data: const MediaQueryData(
          size: Size(320, 800), textScaler: TextScaler.linear(1.6)),
      child: CatalogSectionSelector(
          loaded: state,
          onCatalog: () => action = 'catalog',
          onMuseums: () => action = 'museums',
          onRestricted: () => action = 'restricted'),
    ))));
    await tester.tap(find.text('Derechos de reproducción (0)'));
    expect(action, 'restricted');
    await tester.tap(find.text('Museos Abiertos (PD)'));
    expect(action, 'museums');
    await tester.tap(find.text('Catálogo (0)'));
    expect(action, 'catalog');
    expect(tester.takeException(), isNull);
  });
}
