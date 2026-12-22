import 'package:art_analyst_shared/shared.dart';

import '../features/catalog/cubit/catalog_state.dart';
import 'access_policy.dart';

/// Classifies an already resolved canonical artwork against the actual
/// unfiltered catalogue. A URL prefix, a filter, or a result count never
/// determines free access.
class AccessCatalog {
  const AccessCatalog();

  AccessArtwork classify(
    CatalogLoaded catalog,
    Artwork resolved,
    ArtworkImage? reproduction,
  ) {
    final id = resolved.id;
    final unavailable = AccessArtwork(id, AnalysisScope.unavailable);
    if (id.trim().isEmpty) return unavailable;

    final local = catalog.artworks.where((a) => a.id == id).toList();
    if (local.length > 1) return unavailable;
    if (local.length == 1) {
      // The registered reproduction is authoritative for a catalogue member.
      // A remote result with the same id cannot replace its license.
      final registered = catalog.primaryImages[id];
      if (registered == null || registered.artworkId != id) {
        return unavailable;
      }
      if (registered.semaphoreColor == LicenseSemaphore.red) {
        return AccessArtwork(id, AnalysisScope.restricted);
      }
      if (reproduction == null ||
          reproduction.artworkId != id ||
          reproduction.id != registered.id ||
          reproduction.imageUrl != registered.imageUrl ||
          !registered.canDisplayDirectly) {
        return unavailable;
      }
      if (reproduction.semaphoreColor == LicenseSemaphore.red) {
        return AccessArtwork(id, AnalysisScope.restricted);
      }
      return AccessArtwork(
        id,
        reproduction.canDisplayDirectly
            ? AnalysisScope.catalog
            : AnalysisScope.unavailable,
      );
    }

    // A fresh museum deep link may not yet occur in remoteArtworks.
    // Its resolved reproduction must still be validated, and it is never a
    // free catalogue analysis. The future route first resolves the official
    // remote source with its existing artwork resolver.
    if (reproduction == null || reproduction.artworkId != id) {
      return unavailable;
    }
    if (reproduction.semaphoreColor == LicenseSemaphore.red) {
      return AccessArtwork(id, AnalysisScope.restricted);
    }
    return AccessArtwork(
      id,
      reproduction.canDisplayDirectly
          ? AnalysisScope.extended
          : AnalysisScope.unavailable,
    );
  }
}
