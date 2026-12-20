import 'package:art_analyst_shared/shared.dart';
import 'educational_masterpieces.dart';

enum MasterpieceFacet { movement, context, country }

/// Normaliza búsquedas de español y títulos internacionales, sin alterar
/// los textos originales. Las palabras pueden encontrarse en distinto orden.
String normalizeMasterpieceSearch(String text) {
  var result = text.toLowerCase();
  const groups = <String, String>{
    'áàäâãå': 'a',
    'éèëê': 'e',
    'íìïî': 'i',
    'óòöôõ': 'o',
    'úùüû': 'u',
    'ñ': 'n',
    'ç': 'c',
  };
  for (final group in groups.entries) {
    for (final character in group.key.split('')) {
      result = result.replaceAll(character, group.value);
    }
  }
  return result
      .replaceAll(RegExp(r'[\u0300-\u036f]'), '')
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .trim();
}

/// Proyección de lectura de las dos fuentes locales ya existentes.
/// No crea obras, imágenes, licencias ni rutas; conserva la referencia
/// al registro real al que pertenece cada ficha.
class MasterpieceDiscoveryEntry {
  static const unclassified = 'Sin clasificar';

  final Artwork? restrictedArtwork;
  final EducationalMasterpiece? educationalArtwork;
  final String id;
  final String title;
  final String artist;
  final String sourceTitle;
  final List<String> movements;
  final List<String> contexts;
  final List<String> countries;

  const MasterpieceDiscoveryEntry._({
    this.restrictedArtwork,
    this.educationalArtwork,
    required this.id,
    required this.title,
    required this.artist,
    required this.sourceTitle,
    required this.movements,
    required this.contexts,
    required this.countries,
  });

  /// El catálogo canónico no dispone de etiquetas curatoriales para todos
  /// los registros. La Gioconda está clasificada por su identificador; los
  /// futuros registros sin curaduría quedan explícitamente sin clasificar.
  factory MasterpieceDiscoveryEntry.restricted(Artwork artwork) {
    final isMonaLisa = artwork.id == 'a4000000-0000-0000-0000-000000000004';
    final department = (artwork.department ?? '').trim();
    return MasterpieceDiscoveryEntry._(
      restrictedArtwork: artwork,
      id: artwork.id,
      title: artwork.title,
      artist: artwork.artistName ?? '',
      sourceTitle: '',
      movements: department.isEmpty
          ? const [unclassified]
          : List.unmodifiable([department]),
      contexts: isMonaLisa ? const ['Renacimiento europeo'] : const [unclassified],
      countries: isMonaLisa ? const ['Italia'] : const [unclassified],
    );
  }

  factory MasterpieceDiscoveryEntry.educational(EducationalMasterpiece artwork) {
    return MasterpieceDiscoveryEntry._(
      educationalArtwork: artwork,
      id: artwork.id,
      title: artwork.title,
      artist: artwork.artist,
      sourceTitle: artwork.sourceTitle,
      movements: _facetValues(artwork.movementFacets),
      contexts: _facetValues(artwork.culturalContexts),
      countries: _facetValues(artwork.relatedCountries),
    );
  }

  static List<String> _facetValues(List<String> raw) {
    final values = raw.map((value) => value.trim())
        .where((value) => value.isNotEmpty).toSet();
    return values.isEmpty
        ? const [unclassified]
        : List.unmodifiable(values);
  }

  List<String> values(MasterpieceFacet facet) {
    switch (facet) {
      case MasterpieceFacet.movement:
        return movements;
      case MasterpieceFacet.context:
        return contexts;
      case MasterpieceFacet.country:
        return countries;
    }
  }
}

/// Índice determinista derivado de los registros que realmente se presentan.
/// Las opciones y las cantidades se recalculan al ampliar la colección.
class MasterpieceDiscovery {
  final List<MasterpieceDiscoveryEntry> entries;

  MasterpieceDiscovery({
    required Iterable<Artwork> restricted,
    required Iterable<EducationalMasterpiece> educational,
  }) : entries = List.unmodifiable([
    for (final artwork in restricted) MasterpieceDiscoveryEntry.restricted(artwork),
    for (final artwork in educational) MasterpieceDiscoveryEntry.educational(artwork),
  ]);

  List<String> options(MasterpieceFacet facet) {
    final values = <String>{
      for (final entry in entries) ...entry.values(facet),
    }.toList();
    values.sort((a, b) {
      if (a == MasterpieceDiscoveryEntry.unclassified) return b == a ? 0 : 1;
      if (b == MasterpieceDiscoveryEntry.unclassified) return -1;
      final comparison = normalizeMasterpieceSearch(a)
          .compareTo(normalizeMasterpieceSearch(b));
      return comparison == 0 ? a.compareTo(b) : comparison;
    });
    return values;
  }

  List<MasterpieceDiscoveryEntry> matching({
    String query = '',
    String? movement,
    String? context,
    String? country,
  }) {
    final normalized = normalizeMasterpieceSearch(query);
    final tokens = normalized.isEmpty ? const <String>[] : normalized.split(' ');
    return entries.where((entry) {
      if (movement != null && !entry.movements.contains(movement)) return false;
      if (context != null && !entry.contexts.contains(context)) return false;
      if (country != null && !entry.countries.contains(country)) return false;
      final searchable = normalizeMasterpieceSearch(
          '${entry.title} ${entry.artist} ${entry.sourceTitle}');
      return tokens.every((token) => searchable.contains(token));
    }).toList(growable: false);
  }
}
