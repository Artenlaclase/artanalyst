import 'package:art_analyst_app/data/content/educational_masterpieces.dart';
import 'package:art_analyst_app/data/content/masterpiece_discovery.dart';
import 'package:art_analyst_app/data/repositories/artwork_repository.dart';
import 'package:art_analyst_app/features/catalog/cubit/catalog_cubit.dart';
import 'package:art_analyst_app/features/catalog/cubit/catalog_state.dart';
import 'package:art_analyst_shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late CatalogLoaded loaded;
  late MasterpieceDiscovery discovery;

  setUp(() async {
    final cubit = CatalogCubit(repository: ArtworkRepository(enableRemoteBackend: false));
    addTearDown(cubit.close);
    await cubit.loadCatalog();
    loaded = cubit.state as CatalogLoaded;
    discovery = MasterpieceDiscovery(
      restricted: loaded.restrictedArtworks,
      educational: loaded.educationalArtworks,
    );
  });

  test('DEC-03-B.3: índice de las once fichas sin modificar el catálogo canónico', () {
    expect(discovery.entries, hasLength(11));
    expect(discovery.entries.map((entry) => entry.id).toSet(), hasLength(11));
    expect(discovery.entries.first.restrictedArtwork, same(loaded.restrictedArtworks.single));
    expect(discovery.entries.first.educationalArtwork, isNull);
    expect(discovery.entries.skip(1).every((entry) =>
      entry.restrictedArtwork == null && entry.educationalArtwork != null), isTrue);
    expect(loaded.ordinaryRegisteredCount, 34);
    expect(loaded.totalRegisteredCount, 45);
    expect(loaded.primaryImages, hasLength(35));
    expect(discovery.matching(), hasLength(11));
  });

  test('DEC-03-B.3: búsqueda sin tildes, mayúsculas, orden y títulos de fuente', () {
    expect(discovery.matching(query: '  DALI  ').single.artist, 'Salvador Dalí');
    expect(discovery.matching(query: 'AVINON senoritas Picasso').single.id,
      'edu-picasso-senoritas-avinon-1907');
    expect(discovery.matching(query: 'vertigo of eros').single.artist, 'Roberto Matta');
    expect(discovery.matching(query: 'Mona Lisa').single.restrictedArtwork, isNotNull);
    expect(discovery.matching(query: 'Pablo Picasso'), hasLength(2));
    expect(discovery.matching(query: '  '), hasLength(11));
    expect(discovery.matching(query: 'obra inexistente'), isEmpty);
    expect(normalizeMasterpieceSearch('Dali\u0301'), 'dali');
  });

  test('DEC-03-B.3: filtros de movimiento canónico sin confundir descripción con etiqueta', () {
    expect(discovery.matching(movement: 'Surrealismo').map((entry) => entry.artist),
      unorderedEquals(['Salvador Dalí', 'René Magritte', 'Roberto Matta', 'Leonora Carrington']));
    expect(discovery.matching(movement: 'Cubismo y antecedentes'), hasLength(2));
    expect(discovery.matching(movement: 'Renacimiento').single.restrictedArtwork, isNotNull);
    expect(discovery.options(MasterpieceFacet.movement), contains('Arte moderno mexicano'));
  });

  test('DEC-03-B.3: países vinculados, contextos y criterios combinados por intersección', () {
    expect(discovery.matching(country: 'México').map((entry) => entry.artist),
      unorderedEquals(['Frida Kahlo', 'Diego Rivera', 'Leonora Carrington']));
    expect(discovery.matching(country: 'Chile').single.artist, 'Roberto Matta');
    expect(discovery.matching(country: 'Estados Unidos').single.artist, 'Roberto Matta');
    expect(discovery.matching(country: 'Reino Unido').single.artist, 'Leonora Carrington');
    expect(discovery.matching(country: 'Italia').single.restrictedArtwork, isNotNull);
    expect(discovery.matching(
      movement: 'Surrealismo', country: 'México', context: 'Arte mexicano del siglo XX',
      query: 'Carrington',
    ).single.id, 'edu-carrington-hija-minotauro-1953');
    expect(discovery.matching(movement: 'Surrealismo', country: 'México',
      context: 'Vanguardias europeas'), isEmpty);
    expect(discovery.options(MasterpieceFacet.country), isNot(contains('Sin clasificar')));
  });

  test('DEC-03-B.3: incorporación futura genera opciones y resultados sin tocar el índice', () {
    const future = EducationalMasterpiece(
      id: 'test-future', title: 'Ficha de prueba', artist: 'Autor de prueba',
      date: '2000', movement: 'Movimiento de prueba',
      movementFacets: ['Movimiento de prueba'],
      culturalContexts: ['Contexto de prueba'], relatedCountries: ['País de prueba'],
      medium: 'Técnica', dimensions: 'Medidas', institution: 'Institución',
      consultationLabel: 'Consulta', consultationUrl: 'https://example.org/obra',
      rightsNote: 'Referencia de prueba', rightsUrl: 'https://example.org/derechos',
      narrative: 'Relato', preiconography: 'Pregunta 1', iconography: 'Pregunta 2',
      iconology: 'Pregunta 3', observationHint: 'Pista', corrective: 'Contraste',
    );
    const unknown = Artwork(id: 'test-restricted', externalId: 'test-restricted',
      source: 'test', title: 'Ficha sin clasificación', department: 'Otro movimiento');
    final expanded = MasterpieceDiscovery(
      restricted: [...loaded.restrictedArtworks, unknown],
      educational: [...loaded.educationalArtworks, future],
    );
    expect(expanded.entries, hasLength(13));
    expect(expanded.options(MasterpieceFacet.movement), contains('Movimiento de prueba'));
    expect(expanded.options(MasterpieceFacet.context), contains('Contexto de prueba'));
    expect(expanded.options(MasterpieceFacet.country), contains('País de prueba'));
    expect(expanded.matching(country: 'País de prueba').single.educationalArtwork, same(future));
    expect(expanded.matching(context: 'Sin clasificar').single.restrictedArtwork, same(unknown));
    expect(expanded.options(MasterpieceFacet.country).last, 'Sin clasificar');
    expect(discovery.entries, hasLength(11));
  });
}
