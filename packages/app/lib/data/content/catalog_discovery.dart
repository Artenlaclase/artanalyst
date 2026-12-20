import 'package:art_analyst_shared/shared.dart';
import 'masterpiece_discovery.dart' show normalizeMasterpieceSearch;

/// Clasificación editorial del artista, no del museo, ni del lugar
/// exacto de nacimiento o de ejecución de la obra. Los nombres se toman
/// del catálogo local; los autores no documentados quedan sin clasificar.
const _artistCountry = <String, String>{
  'Vincent van Gogh': 'Países Bajos',
  'Claude Monet': 'Francia',
  'Johannes Vermeer': 'Países Bajos',
  'Caspar David Friedrich': 'Alemania',
  'Leonardo da Vinci': 'Italia',
  'Rembrandt van Rijn': 'Países Bajos',
  'Francisco de Goya': 'España',
  'Sandro Botticelli': 'Italia',
  'Edgar Degas': 'Francia',
  'Paul Cézanne': 'Francia',
  'Katsushika Hokusai': 'Japón',
  'Edvard Munch': 'Noruega',
  'Gustav Klimt': 'Austria',
  'Alberto Durero': 'Alemania',
  'Parmigianino': 'Italia',
  'Sofonisba Anguissola': 'Italia',
  'Tiziano': 'Italia',
  // Flandes histórico: referencia geográfica actual, no nacionalidad.
  'Peter Paul Rubens': 'Bélgica',
  'Judith Leyster': 'Países Bajos',
  'Artemisia Gentileschi': 'Italia',
  'Diego Velázquez': 'España',
  'Élisabeth Vigée Le Brun': 'Francia',
  'Gustave Courbet': 'Francia',
  'Mary Cassatt': 'Estados Unidos',
  'Paul Gauguin': 'Francia',
  'Egon Schiele': 'Austria',
};

const unclassifiedCatalogValue = 'Sin clasificar';

String catalogArtistCountry(Artwork artwork) =>
    _artistCountry[artwork.artistName?.trim()] ?? unclassifiedCatalogValue;

String catalogFacetLabel(String? value) {
  final trimmed = value?.trim() ?? '';
  return trimmed.isEmpty ? unclassifiedCatalogValue : trimmed;
}

List<String> catalogFacetOptions(Iterable<Artwork> artworks,
    String Function(Artwork) extract) {
  final values = artworks.map(extract).toSet().toList();
  values.sort((a, b) {
    if (a == unclassifiedCatalogValue) return b == a ? 0 : 1;
    if (b == unclassifiedCatalogValue) return -1;
    final compare = normalizeMasterpieceSearch(a)
        .compareTo(normalizeMasterpieceSearch(b));
    return compare == 0 ? a.compareTo(b) : compare;
  });
  return values;
}

/// Mantiene la búsqueda histórica por título, artista, movimiento y fuente.
/// Acepta también tildes, mayúsculas, puntuación y palabras en otro orden.
bool matchesCatalogQuery(Artwork artwork, String query) {
  final normalized = normalizeMasterpieceSearch(query);
  if (normalized.isEmpty) return query.trim().isEmpty;
  final text = normalizeMasterpieceSearch(
    '${artwork.title} ${artwork.artistName ?? ''} '
    '${artwork.department ?? ''} ${artwork.source}',
  );
  return normalized.split(' ').every(text.contains);
}

bool matchesCatalogFacet(String? selected, String current,
    {bool contains = false}) {
  if (selected == null || selected.trim().isEmpty) return true;
  final query = normalizeMasterpieceSearch(selected);
  final label = normalizeMasterpieceSearch(current);
  return contains ? label.contains(query) : label == query;
}
