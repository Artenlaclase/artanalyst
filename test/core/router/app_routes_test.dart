import 'package:art_analyst_app/core/router/app_routes.dart';
import 'package:art_analyst_app/data/repositories/artwork_repository.dart';
import 'package:art_analyst_shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('DEC-13: las 35 identidades conservan alias únicos y estables', () async {
    final artworks = await ArtworkRepository(enableRemoteBackend: false).fetchArtworks();
    expect(artworks, hasLength(35));
    final slugs = artworks.map((a) => a.effectiveSlug).toSet();
    expect(slugs, hasLength(35));
    for (final artwork in artworks) {
      expect(artwork.effectiveSlug, matches(r'^[a-z0-9]+(?:-[a-z0-9]+)*$'));
      expect(artwork.effectiveSlug, isNot(artwork.id));
      expect(Artwork.curatedIdForSlug(artwork.effectiveSlug), artwork.id);
      expect(AppRoutes.findLocal(artworks, artwork.effectiveSlug)?.id, artwork.id);
      expect(AppRoutes.findLocal(artworks, artwork.id)?.id, artwork.id);
      expect(artwork.copyWith(title: 'Título corregido').effectiveSlug, artwork.effectiveSlug);
    }
  });

  test('DEC-13: UUID y rutas anteriores se convierten sin perder consulta', () {
    expect(AppRoutes.redirect(Uri.parse('/artwork/a2000000-0000-0000-0000-000000000002')),
        '/obra/nenufares-claude-monet');
    expect(AppRoutes.redirect(Uri.parse('/obra/sp01-durero-1500?tab=2')),
        '/obra/autorretrato-durero-1500?tab=2');
    expect(AppRoutes.redirect(Uri.parse('/catalog')), '/catalogo');
    expect(AppRoutes.redirect(Uri.parse('/study?tab=1')), '/estudio?tab=1');
    expect(AppRoutes.redirect(Uri.parse('/session/self-portraits?tab=2')), '/autorretratos?tab=2');
    expect(AppRoutes.redirect(Uri.parse('/licenses-guide')), '/semaforo-legal');
    expect(AppRoutes.redirect(Uri.parse('/obra/nenufares-claude-monet')), isNull);
    expect(AppRoutes.redirect(Uri.parse('/obra/live-wiki-abc')), isNull);
  });

  test('DEC-13: homónimos y futuros slugs almacenados', () async {
    final artworks = await ArtworkRepository(enableRemoteBackend: false).fetchArtworks();
    final vanGogh = artworks.firstWhere((a) => a.id == 'a1000000-0000-0000-0000-000000000001');
    final vigee = artworks.firstWhere((a) => a.id == 'sp11-vigeelbrun-1782');
    expect(vanGogh.title, vigee.title);
    expect(AppRoutes.artwork(vanGogh), isNot(AppRoutes.artwork(vigee)));
    const future = Artwork(id: 'future-1', externalId: '1', source: 'met',
        title: 'Título editable', slug: 'obra-futura');
    final restored = Artwork.fromJson(future.toJson());
    expect(restored.effectiveSlug, 'obra-futura');
    expect(Artwork.fromJson(vanGogh.toJson()).effectiveSlug, vanGogh.effectiveSlug);
    expect(AppRoutes.findLocal([future, future.copyWith(id: 'future-2')], 'obra-futura'), isNull);
    expect(AppRoutes.findLocal(artworks, 'obra-inexistente'), isNull);
  });

  test('DEC-13: Wikimedia conserva el pageid exacto y normaliza acentos', () {
    const artwork = Artwork(id: 'live-wiki-123', externalId: '123', source: 'wikimedia',
        title: 'Paisaje de Cézanne (óleo)');
    expect(AppRoutes.artwork(artwork), '/obra/paisaje-de-cezanne-oleo--wiki-123');
    expect(Artwork.wikiPageIdForRoute(artwork.effectiveSlug), '123');
    expect(Artwork.wikiPageIdForRoute(artwork.copyWith(title: 'Nuevo título').effectiveSlug), '123');
    expect(AppRoutes.redirect(Uri.parse('/artwork/live-wiki-123')), '/obra/obra--wiki-123');
    expect(Artwork.wikiPageIdForRoute('live-wiki-0'), isNull);
    expect(Artwork.wikiPageIdForRoute('live-vam-123'), isNull);
  });
}
