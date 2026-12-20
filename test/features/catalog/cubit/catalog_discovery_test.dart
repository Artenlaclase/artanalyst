import 'package:art_analyst_app/data/content/catalog_discovery.dart';
import 'package:art_analyst_app/data/repositories/artwork_repository.dart';
import 'package:art_analyst_app/features/catalog/cubit/catalog_cubit.dart';
import 'package:art_analyst_app/features/catalog/cubit/catalog_state.dart';
import 'package:art_analyst_shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late CatalogCubit cubit;
  CatalogLoaded getState() => cubit.state as CatalogLoaded;

  setUp(() async {
    cubit = CatalogCubit(repository: ArtworkRepository(enableRemoteBackend: false));
    addTearDown(cubit.close);
    await cubit.loadCatalog();
  });

  test('DEC-03-B.4: opciones derivadas de las 34 fichas, no de la página ni del filtro', () {
    final state = getState();
    expect(state.ordinaryArtworks, hasLength(34));
    expect(state.catalogCountryOptions, containsAll(['Países Bajos', 'Francia', 'Italia', 'Japón']));
    expect(state.catalogCountryOptions, isNot(contains(unclassifiedCatalogValue)));
    expect(state.catalogArtistOptions, contains('Paul Cézanne'));
    expect(state.catalogMovementOptions, contains('Postimpresionismo'));
    cubit.search('Van Gogh');
    expect(getState().catalogDisplayCount, 3);
    expect(getState().catalogArtistOptions, state.catalogArtistOptions);
    expect(getState().catalogMovementOptions, state.catalogMovementOptions);
    expect(getState().catalogCountryOptions, state.catalogCountryOptions);
  });

  test('DEC-03-B.4: búsqueda tolerante a tildes, mayúsculas y orden de palabras', () {
    cubit.search('CEZANNE');
    expect(getState().catalogDisplayCount, 2);
    cubit.search('PAJA van Gogh');
    expect(getState().catalogDisplayArtworks.single.title, 'Autorretrato con sombrero de paja');
    cubit.search('nenufares');
    expect(getState().catalogDisplayArtworks.single.artistName, 'Claude Monet');
    cubit.search('Mona Lisa');
    expect(getState().catalogDisplayArtworks, isEmpty);
    expect(getState().restrictedArtworks.single.artistName, 'Leonardo da Vinci');
    cubit.search('obra inexistente');
    expect(getState().catalogDisplayCount, 0);
  });

  test('DEC-03-B.4: país, movimiento, artista y texto se intersectan', () {
    cubit.filterByCountry('Países Bajos');
    expect(getState().catalogDisplayCount, 7);
    cubit.filterByMovement('Postimpresionismo');
    expect(getState().catalogDisplayCount, 3);
    cubit.filterByArtist('Vincent van Gogh');
    expect(getState().catalogDisplayCount, 3);
    cubit.search('noche');
    expect(getState().catalogDisplayArtworks.single.title, 'La noche estrellada');
    cubit.filterByCountry('España');
    expect(getState().catalogDisplayCount, 0);
    cubit.filterByCountry(null);
    expect(getState().catalogDisplayCount, 1);
    cubit.resetFilters();
    expect(getState().catalogDisplayCount, 34);
    expect(getState().hasCatalogFilters, isFalse);
    expect(getState().masterpieceCount, 11);
    expect(getState().totalRegisteredCount, 45);
  });

  test('DEC-03-B.4: paginación, conservación de filtros al cambiar de sección y reset', () {
    cubit.loadMoreArtworks();
    expect(getState().catalogDisplayPage, hasLength(12));
    cubit.filterByCountry('Países Bajos');
    expect(getState().visibleCount, 6);
    expect(getState().catalogDisplayPage, hasLength(6));
    expect(getState().hasMoreCatalogDisplay, isTrue);
    cubit.loadMoreArtworks();
    expect(getState().catalogDisplayPage, hasLength(7));
    expect(getState().hasMoreCatalogDisplay, isFalse);
    cubit.showRestrictedArtworks();
    expect(getState().masterpieceCount, 11);
    cubit.setMuseumSearchMode(true);
    expect(getState().lastRemoteQuery, isEmpty);
    cubit.setMuseumSearchMode(false);
    expect(getState().filterCountry, 'Países Bajos');
    expect(getState().catalogDisplayCount, 7);
    cubit.resetFilters();
    expect(getState().visibleCount, 6);
    expect(getState().catalogDisplayCount, 34);
  });

  test('DEC-03-B.4: ampliaciones sin inventar países y sin confundir museo con artista', () {
    const unknown = Artwork(id: 'unknown', externalId: 'unknown', source: 'louvre',
      title: 'Obra de prueba', artistName: 'Autor no clasificado');
    final state = getState().copyWith(artworks: [...getState().artworks, unknown]);
    expect(state.catalogCountryOptions.last, unclassifiedCatalogValue);
    expect(state.catalogArtistOptions, contains('Autor no clasificado'));
    expect(state.copyWith(filterCountry: unclassifiedCatalogValue).catalogDisplayArtworks.single.id,
      unknown.id);
    final hokusai = state.artworks.singleWhere((a) => a.artistName == 'Katsushika Hokusai');
    expect(catalogArtistCountry(hokusai), 'Japón');
    expect(hokusai.source, 'met');
    expect(state.catalogDisplayArtworks.any((a) => a.source == 'louvre' && a.id != unknown.id), isFalse);
  });
}
