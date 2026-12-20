import 'package:art_analyst_shared/shared.dart';
import '../../../data/content/educational_masterpieces.dart';
import '../../../data/content/catalog_discovery.dart';

abstract class CatalogState {
  const CatalogState();
}

class CatalogInitial extends CatalogState {
  const CatalogInitial();
}

class CatalogLoading extends CatalogState {
  const CatalogLoading();
}

class CatalogLoaded extends CatalogState {
  final List<Artwork> artworks;
  final List<EducationalMasterpiece> educationalArtworks;
  final Map<String, ArtworkImage> primaryImages;
  final String? filterSource;
  final LicenseSemaphore? filterSemaphore;
  final String? filterMovement;
  final String? filterArtist;
  final String? filterCountry;
  final String searchQuery;
  final int visibleCount;

  // --- Estado de búsqueda en vivo en Museos Abiertos ---
  final bool isMuseumSearchMode;
  final bool isRestrictedMode;
  final bool onlyPublicDomainRemote;
  final String remoteSourceFilter; // 'all', 'wikimedia', 'vam'
  final bool isSearchingRemote;
  final String lastRemoteQuery;
  final String? remoteSearchError;
  final List<Artwork> remoteArtworks;
  final Map<String, ArtworkImage> remoteImages;
  final int remotePublicDomainCount;
  final int remoteCreativeCommonsCount;

  const CatalogLoaded({
    required this.artworks,
    required this.primaryImages,
    this.educationalArtworks = const [],
    this.filterSource,
    this.filterSemaphore,
    this.filterMovement,
    this.filterArtist,
    this.filterCountry,
    this.searchQuery = '',
    this.visibleCount = 6,
    this.isMuseumSearchMode = false,
    this.isRestrictedMode = false,
    this.onlyPublicDomainRemote = true,
    this.remoteSourceFilter = 'all',
    this.isSearchingRemote = false,
    this.lastRemoteQuery = '',
    this.remoteSearchError,
    this.remoteArtworks = const [],
    this.remoteImages = const {},
    this.remotePublicDomainCount = 0,
    this.remoteCreativeCommonsCount = 0,
  });

  CatalogLoaded copyWith({
    List<Artwork>? artworks,
    List<EducationalMasterpiece>? educationalArtworks,
    Map<String, ArtworkImage>? primaryImages,
    String? filterSource,
    bool clearFilterSource = false,
    LicenseSemaphore? filterSemaphore,
    bool clearFilterSemaphore = false,
    String? filterMovement,
    bool clearFilterMovement = false,
    String? filterArtist,
    bool clearFilterArtist = false,
    String? filterCountry,
    bool clearFilterCountry = false,
    String? searchQuery,
    int? visibleCount,
    bool? isMuseumSearchMode,
    bool? isRestrictedMode,
    bool? onlyPublicDomainRemote,
    String? remoteSourceFilter,
    bool? isSearchingRemote,
    String? lastRemoteQuery,
    String? remoteSearchError,
    bool clearRemoteSearchError = false,
    List<Artwork>? remoteArtworks,
    Map<String, ArtworkImage>? remoteImages,
    int? remotePublicDomainCount,
    int? remoteCreativeCommonsCount,
  }) {
    return CatalogLoaded(
      artworks: artworks ?? this.artworks,
      educationalArtworks: educationalArtworks ?? this.educationalArtworks,
      primaryImages: primaryImages ?? this.primaryImages,
      filterSource: clearFilterSource ? null : (filterSource ?? this.filterSource),
      filterSemaphore: clearFilterSemaphore ? null : (filterSemaphore ?? this.filterSemaphore),
      filterMovement: clearFilterMovement ? null : (filterMovement ?? this.filterMovement),
      filterArtist: clearFilterArtist ? null : (filterArtist ?? this.filterArtist),
      filterCountry: clearFilterCountry ? null : (filterCountry ?? this.filterCountry),
      searchQuery: searchQuery ?? this.searchQuery,
      visibleCount: visibleCount ?? this.visibleCount,
      isMuseumSearchMode: isMuseumSearchMode ?? this.isMuseumSearchMode,
      isRestrictedMode: isRestrictedMode ?? this.isRestrictedMode,
      onlyPublicDomainRemote: onlyPublicDomainRemote ?? this.onlyPublicDomainRemote,
      remoteSourceFilter: remoteSourceFilter ?? this.remoteSourceFilter,
      isSearchingRemote: isSearchingRemote ?? this.isSearchingRemote,
      lastRemoteQuery: lastRemoteQuery ?? this.lastRemoteQuery,
      remoteSearchError: clearRemoteSearchError ? null : (remoteSearchError ?? this.remoteSearchError),
      remoteArtworks: remoteArtworks ?? this.remoteArtworks,
      remoteImages: remoteImages ?? this.remoteImages,
      remotePublicDomainCount: remotePublicDomainCount ?? this.remotePublicDomainCount,
      remoteCreativeCommonsCount: remoteCreativeCommonsCount ?? this.remoteCreativeCommonsCount,
    );
  }

  /// Busca una obra por ID tanto en el catálogo local como en los resultados en vivo de museos.
  Artwork? findArtworkById(String id) {
    for (final a in artworks) {
      if (a.id == id) return a;
    }
    for (final a in remoteArtworks) {
      if (a.id == id) return a;
    }
    return null;
  }

  /// Obtiene la imagen de una obra (local o remota).
  ArtworkImage? findImageById(String id) {
    return primaryImages[id] ?? remoteImages[id];
  }

  List<Artwork> get filteredArtworks {
    final isSearching = searchQuery.trim().isNotEmpty;
    final explicitlyFilteredRed = filterSemaphore == LicenseSemaphore.red;

    return artworks.where((a) {
      final img = primaryImages[a.id];

      // En la pantalla inicial (sin búsqueda, sin filtro rojo específico):
      // Ocultar obras con derechos reservados solo si no se filtró explícitamente
      if (!isSearching && !explicitlyFilteredRed && filterSemaphore == null && filterMovement == null && filterArtist == null && filterCountry == null) {
        if (img?.semaphoreColor == LicenseSemaphore.red) {
          return false;
        }
      }

      if (filterSource != null && filterSource!.isNotEmpty && a.source != filterSource) {
        return false;
      }
      if (filterSemaphore != null && img?.semaphoreColor != filterSemaphore) {
        return false;
      }
      if (!matchesCatalogFacet(filterMovement, catalogFacetLabel(a.department))) {
        return false;
      }
      if (!matchesCatalogFacet(filterArtist, catalogFacetLabel(a.artistName),
          contains: true)) {
        return false;
      }
      if (!matchesCatalogFacet(filterCountry, catalogArtistCountry(a))) {
        return false;
      }
      if (isSearching && !matchesCatalogQuery(a, searchQuery)) return false;
      return true;
    }).toList();
  }

  /// Fichas rojas: clasificación existente, sin reinterpretar derechos.
  List<Artwork> get restrictedArtworks => artworks.where((artwork) =>
      primaryImages[artwork.id]?.semaphoreColor == LicenseSemaphore.red).toList();

  /// Las opciones se obtienen de toda la colección ordinaria, no de una
  /// página ni de la selección actual. Nunca incluyen fichas rojas.
  List<Artwork> get ordinaryArtworks => artworks.where((artwork) =>
      primaryImages[artwork.id]?.semaphoreColor != LicenseSemaphore.red).toList();

  List<String> get catalogMovementOptions =>
      catalogFacetOptions(ordinaryArtworks, (a) => catalogFacetLabel(a.department));

  List<String> get catalogArtistOptions =>
      catalogFacetOptions(ordinaryArtworks, (a) => catalogFacetLabel(a.artistName));

  List<String> get catalogCountryOptions =>
      catalogFacetOptions(ordinaryArtworks, catalogArtistCountry);

  bool get hasCatalogFilters => searchQuery.trim().isNotEmpty ||
      filterSource != null || filterSemaphore != null ||
      filterMovement != null || filterArtist != null || filterCountry != null;

  /// Totales independientes de filtros, paginación y resultados remotos.
  int get ordinaryRegisteredCount => artworks.length - restrictedArtworks.length;

  int get masterpieceCount => restrictedArtworks.length + educationalArtworks.length;

  int get totalRegisteredCount => artworks.length + educationalArtworks.length;

  /// La grilla ordinaria nunca incluye fichas rojas, incluso con filtros.
  /// Se conserva filteredArtworks para los consumidores anteriores del estado.
  List<Artwork> get catalogDisplayArtworks => filteredArtworks.where((artwork) =>
      primaryImages[artwork.id]?.semaphoreColor != LicenseSemaphore.red).toList();

  List<Artwork> get catalogDisplayPage =>
      catalogDisplayArtworks.take(visibleCount).toList();

  int get catalogDisplayCount => catalogDisplayArtworks.length;

  bool get hasMoreCatalogDisplay => catalogDisplayCount > visibleCount;

  /// Paged subset of artworks according to current visibleCount
  List<Artwork> get pagedArtworks {
    final list = filteredArtworks;
    if (list.length <= visibleCount) return list;
    return list.take(visibleCount).toList();
  }

  bool get hasMoreToLoad => filteredArtworks.length > visibleCount;

  int get totalMatchingCount => filteredArtworks.length;

  /// Solo explica la exclusión por política inicial cuando no hay filtros activos.
  int get initiallyHiddenRestrictedCount {
    if (searchQuery.trim().isNotEmpty || filterSource != null ||
        filterSemaphore != null || filterMovement != null || filterArtist != null || filterCountry != null) {
      return 0;
    }
    return artworks.where((a) =>
      primaryImages[a.id]?.semaphoreColor == LicenseSemaphore.red).length;
  }
}

class CatalogError extends CatalogState {
  final String message;
  const CatalogError(this.message);
}
