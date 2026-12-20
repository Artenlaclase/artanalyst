import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:art_analyst_shared/shared.dart';
import '../../../data/repositories/artwork_repository.dart';
import '../../../data/services/open_museum_search_service.dart';
import '../../../data/content/educational_masterpieces.dart';
import 'catalog_state.dart';

class CatalogCubit extends Cubit<CatalogState> {
  final ArtworkRepository _repository;
  final OpenMuseumSearchService _museumSearchService;

  CatalogCubit({
    required ArtworkRepository repository,
    OpenMuseumSearchService? museumSearchService,
  })  : _repository = repository,
        _museumSearchService = museumSearchService ?? OpenMuseumSearchService(),
        super(const CatalogInitial());

  Future<void> loadCatalog() async {
    emit(const CatalogLoading());
    try {
      final artworks = await _repository.fetchArtworks();
      final images = await _repository.fetchPrimaryImages();
      emit(CatalogLoaded(
        artworks: artworks,
        primaryImages: images,
        // Las fichas adicionales son locales. Un futuro backend necesita
        // reconciliar identidades e inventarios antes de sumar sus registros.
        educationalArtworks: _repository.enableRemoteBackend
            ? const []
            : educationalMasterpieces,
      ));
    } catch (e) {
      emit(CatalogError('Error al cargar catálogo: $e'));
    }
  }

  void filterBySource(String? source) {
    if (state is CatalogLoaded) {
      final current = state as CatalogLoaded;
      emit(current.copyWith(
        filterSource: source,
        clearFilterSource: source == null,
        visibleCount: 6,
      ));
    }
  }

  void filterBySemaphore(LicenseSemaphore? semaphore) {
    if (state is CatalogLoaded) {
      final current = state as CatalogLoaded;
      emit(current.copyWith(
        filterSemaphore: semaphore,
        clearFilterSemaphore: semaphore == null,
        isRestrictedMode: semaphore == LicenseSemaphore.red,
        isMuseumSearchMode: semaphore == LicenseSemaphore.red ? false : current.isMuseumSearchMode,
        visibleCount: 6,
      ));
    }
  }

  void filterByMovement(String? movement) {
    if (state is CatalogLoaded) {
      final current = state as CatalogLoaded;
      emit(current.copyWith(
        filterMovement: movement,
        clearFilterMovement: movement == null,
        isRestrictedMode: false,
        isMuseumSearchMode: false,
        clearFilterSemaphore: current.filterSemaphore == LicenseSemaphore.red,
        visibleCount: 6,
      ));
    }
  }

  void filterByArtist(String? artist) {
    if (state is CatalogLoaded) {
      final current = state as CatalogLoaded;
      emit(current.copyWith(
        filterArtist: artist,
        clearFilterArtist: artist == null,
        visibleCount: 6,
      ));
    }
  }

  void filterByCountry(String? country) {
    if (state is CatalogLoaded) {
      final current = state as CatalogLoaded;
      emit(current.copyWith(
        filterCountry: country,
        clearFilterCountry: country == null,
        visibleCount: 6,
      ));
    }
  }

  void search(String query) {
    if (state is CatalogLoaded) {
      final current = state as CatalogLoaded;
      emit(current.copyWith(
        searchQuery: query,
        visibleCount: 6,
      ));
    }
  }

  void loadMoreArtworks() {
    if (state is CatalogLoaded) {
      final current = state as CatalogLoaded;
      emit(current.copyWith(
        visibleCount: current.visibleCount + 6,
      ));
    }
  }

  void resetFilters() {
    if (state is CatalogLoaded) {
      final current = state as CatalogLoaded;
      emit(current.copyWith(
        clearFilterSource: true,
        clearFilterSemaphore: true,
        clearFilterMovement: true,
        clearFilterArtist: true,
        clearFilterCountry: true,
        searchQuery: '',
        visibleCount: 6,
      ));
    }
  }

  // =========================================================================
  // BÚSQUEDA EN VIVO EN MUSEOS ABIERTOS (DOMINIO PÚBLICO PRIMERO)
  // =========================================================================

  void setMuseumSearchMode(bool enabled) {
    if (state is CatalogLoaded) {
      final current = state as CatalogLoaded;
      emit(current.copyWith(
        isMuseumSearchMode: enabled,
        isRestrictedMode: false,
        clearFilterSemaphore: current.filterSemaphore == LicenseSemaphore.red,
        clearRemoteSearchError: true,
      ));
    }
  }

  /// DEC-03: sección educativa independiente de la búsqueda remota.
  void showRestrictedArtworks() {
    if (state is CatalogLoaded) {
      final current = state as CatalogLoaded;
      emit(current.copyWith(
        isRestrictedMode: true,
        isMuseumSearchMode: false,
      ));
    }
  }

  Future<void> setOnlyPublicDomainRemote(bool onlyPd) async {
    if (state is! CatalogLoaded) return;
    final current = state as CatalogLoaded;
    emit(current.copyWith(onlyPublicDomainRemote: onlyPd));
    if (current.lastRemoteQuery.trim().isNotEmpty) {
      await searchOpenMuseums(current.lastRemoteQuery);
    }
  }

  Future<void> setRemoteSourceFilter(String sourceFilter) async {
    if (state is! CatalogLoaded) return;
    final current = state as CatalogLoaded;
    emit(current.copyWith(remoteSourceFilter: sourceFilter));
    if (current.lastRemoteQuery.trim().isNotEmpty) {
      await searchOpenMuseums(current.lastRemoteQuery);
    }
  }

  Future<void> searchOpenMuseums(String query) async {
    if (state is! CatalogLoaded) return;
    final trimmed = query.trim();
    final current = state as CatalogLoaded;

    if (trimmed.isEmpty) {
      emit(current.copyWith(
        lastRemoteQuery: '',
        remoteArtworks: const [],
        remoteImages: const {},
        remotePublicDomainCount: 0,
        remoteCreativeCommonsCount: 0,
        isSearchingRemote: false,
        clearRemoteSearchError: true,
      ));
      return;
    }

    emit(current.copyWith(
      isMuseumSearchMode: true,
      isRestrictedMode: false,
      isSearchingRemote: true,
      lastRemoteQuery: trimmed,
      clearRemoteSearchError: true,
    ));

    try {
      final res = await _museumSearchService.search(
        query: trimmed,
        sourceFilter: current.remoteSourceFilter,
        onlyPublicDomain: current.onlyPublicDomainRemote,
      );

      if (state is! CatalogLoaded) return;
      final latest = state as CatalogLoaded;
      emit(latest.copyWith(
        isSearchingRemote: false,
        remoteArtworks: res.artworks,
        remoteImages: res.images,
        remotePublicDomainCount: res.publicDomainCount,
        remoteCreativeCommonsCount: res.creativeCommonsCount,
        clearRemoteSearchError: true,
      ));
    } catch (e) {
      if (state is! CatalogLoaded) return;
      final latest = state as CatalogLoaded;
      emit(latest.copyWith(
        isSearchingRemote: false,
        remoteSearchError: 'No se pudo consultar los museos abiertos en este momento. Verifica tu conexión e intenta nuevamente.',
      ));
    }
  }

  void clearRemoteSearch() {
    if (state is CatalogLoaded) {
      final current = state as CatalogLoaded;
      emit(current.copyWith(
        lastRemoteQuery: '',
        remoteArtworks: const [],
        remoteImages: const {},
        remotePublicDomainCount: 0,
        remoteCreativeCommonsCount: 0,
        isSearchingRemote: false,
        clearRemoteSearchError: true,
      ));
    }
  }
}
