import 'package:art_analyst_app/data/repositories/artwork_repository.dart';
import 'package:art_analyst_app/features/catalog/cubit/catalog_cubit.dart';
import 'package:art_analyst_app/features/catalog/cubit/catalog_state.dart';
import 'package:art_analyst_shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('CatalogCubit — Carga, filtrado y búsqueda determinista local', () {
    late ArtworkRepository repository;
    late CatalogCubit cubit;

    setUp(() {
      repository = ArtworkRepository(enableRemoteBackend: false);
      cubit = CatalogCubit(repository: repository);
    });

    tearDown(() async {
      await cubit.close();
    });

    test('estado inicial es CatalogInitial antes de cargar el catálogo', () {
      expect(cubit.state, isA<CatalogInitial>());
    });

    test('loadCatalog carga las 35 obras locales sin consultas remotas', () async {
      await cubit.loadCatalog();

      expect(cubit.state, isA<CatalogLoaded>());
      final loaded = cubit.state as CatalogLoaded;

      expect(loaded.artworks.length, 35);
      expect(loaded.primaryImages.length, 35);
      expect(loaded.findArtworkById('sp01-durero-1500')?.artistName, 'Alberto Durero');

      // En vista inicial sin filtros explícitos se oculta la única obra en Semáforo Rojo (35 - 1 = 34)
      expect(loaded.totalMatchingCount, 34);
      expect(loaded.pagedArtworks.length, 6);
      expect(loaded.hasMoreToLoad, isTrue);
    });

    test('distingue colección total, resultados iniciales y reproducción restringida', () async {
      await cubit.loadCatalog();
      var loaded = cubit.state as CatalogLoaded;
      expect(loaded.artworks.length, 35);
      expect(loaded.totalMatchingCount, 34);
      expect(loaded.initiallyHiddenRestrictedCount, 1);
      expect(loaded.pagedArtworks.length, 6);
      cubit.filterBySemaphore(LicenseSemaphore.red);
      loaded = cubit.state as CatalogLoaded;
      expect(loaded.initiallyHiddenRestrictedCount, 0);
      expect(loaded.totalMatchingCount, 1);
      expect(loaded.pagedArtworks.single.id, 'a4000000-0000-0000-0000-000000000004');
      cubit.resetFilters();
      cubit.search('Durero');
      expect((cubit.state as CatalogLoaded).initiallyHiddenRestrictedCount, 0);
    });

    test('filtrado por movimiento, semáforo, paginación y búsqueda operan sobre datos locales', () async {
      await cubit.loadCatalog();

      // 1. Búsqueda por texto (artista/obra)
      cubit.search('Durero');
      var loaded = cubit.state as CatalogLoaded;
      expect(loaded.filteredArtworks.length, 1);
      expect(loaded.filteredArtworks.first.id, 'sp01-durero-1500');

      // 2. Restablecer filtros y filtrar por movimiento
      cubit.resetFilters();
      cubit.filterByMovement('Renacimiento');
      loaded = cubit.state as CatalogLoaded;
      expect(loaded.filteredArtworks.length, 6);
      expect(
        loaded.filteredArtworks.every((Artwork a) => a.department == 'Renacimiento'),
        isTrue,
      );

      // 3. Filtrado explícito por Semáforo Rojo muestra únicamente la obra protegida
      cubit.resetFilters();
      cubit.filterBySemaphore(LicenseSemaphore.red);
      loaded = cubit.state as CatalogLoaded;
      expect(loaded.filteredArtworks.length, 1);
      expect(loaded.filteredArtworks.first.source, 'louvre');
      expect(loaded.findImageById(loaded.filteredArtworks.first.id)?.imageUrl, isNull);

      // 4. Paginación local incrementa visibleCount de 6 a 12
      cubit.resetFilters();
      cubit.loadMoreArtworks();
      loaded = cubit.state as CatalogLoaded;
      expect(loaded.visibleCount, 12);
      expect(loaded.pagedArtworks.length, 12);
    });
  });
}
