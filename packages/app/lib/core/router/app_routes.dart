import 'package:art_analyst_shared/shared.dart';

/// Canonical public paths and compatibility with all previously shared links.
class AppRoutes {
  static const catalog = '/catalogo';
  static const study = '/estudio';
  static const portraits = '/autorretratos';
  static const licenses = '/semaforo-legal';
  static const account = '/cuenta';
  static const studentAccess = '/acceso-estudiante';
  static const teacherCodes = '/codigos-docentes';
  static const patrons = '/mecenas';

  static String artwork(Artwork artwork) => artworkReference(artwork.effectiveSlug);

  static String artworkReference(String reference) =>
      Uri(pathSegments: ['', 'obra', reference]).toString();

  static String artworkById(String id) {
    final slug = Artwork.curatedSlugForId(id);
    if (slug != null) return artworkReference(slug);
    final wiki = Artwork.wikiPageIdForRoute(id);
    return artworkReference(wiki == null ? id : 'obra--wiki-$wiki');
  }

  /// Returns a replacement only for a legacy path or a known legacy ID.
  /// The original query (e.g. the study tab) remains intact.
  static String? redirect(Uri uri) {
    const aliases = {
      '/catalog': catalog, '/study': study,
      '/session/self-portraits': portraits, '/licenses-guide': licenses,
    };
    final legacy = aliases[uri.path];
    if (legacy != null) return uri.replace(path: legacy).toString();
    final segments = uri.pathSegments;
    if (segments.length != 2) return null;
    final reference = segments[1];
    if (segments[0] == 'artwork') {
      return _withPath(uri, artworkById(reference));
    }
    if (segments[0] == 'obra') {
      final known = Artwork.curatedSlugForId(reference);
      if (known != null) return _withPath(uri, artworkReference(known));
      if (reference.startsWith('live-wiki-') &&
          Artwork.wikiPageIdForRoute(reference) != null) {
        return _withPath(uri, artworkById(reference));
      }
    }
    return null;
  }

  static String _withPath(Uri original, String path) {
    final target = Uri.parse(path);
    return original.replace(pathSegments: ['', ...target.pathSegments]).toString();
  }

  /// Resolve by stable alias, ID or stored slug. Do not pick an arbitrary
  /// record if future data contains a duplicate slug.
  static Artwork? findLocal(Iterable<Artwork> artworks, String reference) {
    final id = Artwork.curatedIdForSlug(reference) ?? reference;
    final exact = artworks.where((a) => a.id == id).toList();
    if (exact.length == 1) return exact.single;
    if (exact.isNotEmpty) return null;
    final matches = artworks.where((a) => a.effectiveSlug == reference).toList();
    return matches.length == 1 ? matches.single : null;
  }
}
