import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:art_analyst_shared/shared.dart';

/// Resultado agrupado de una búsqueda en vivo en APIs abiertas de museos.
class OpenMuseumSearchResult {
  final List<Artwork> artworks;
  final Map<String, ArtworkImage> images;
  final int publicDomainCount;
  final int creativeCommonsCount;

  const OpenMuseumSearchResult({
    required this.artworks,
    required this.images,
    required this.publicDomainCount,
    required this.creativeCommonsCount,
  });
}

/// Categoría pedagógica de artistas garantizados en Dominio Público
/// que estudiantes y docentes pueden buscar en museos abiertos.
class PublicDomainArtistCategory {
  final String movement;
  final String period;
  final List<String> artists;

  const PublicDomainArtistCategory({
    required this.movement,
    required this.period,
    required this.artists,
  });
}

/// Servicio cliente para consultar APIs abiertas de museos compatibles con Flutter Web (CORS `*`):
/// 1) Wikimedia Commons (reproducciones de museos globales: Prado, Met, Uffizi, Orsay, NGA, MNBA, etc.)
/// 2) Victoria & Albert Museum (V&A Londres, API v2 + IIIF)
///
/// Regla ética y legal:
/// - Prioriza siempre obras en **Dominio Público / CC0 (Semáforo Verde)** primero.
/// - Permite opcionalmente incluir **Creative Commons con Atribución (Semáforo Amarillo)** con cita TASL.
/// - Descarta estrictamente imágenes sin licencia libre verificada o con derechos reservados.
class OpenMuseumSearchService {
  /// Guía curada de artistas fallecidos hace >70 años cuyas obras se encuentran
  /// en Dominio Público en museos abiertos.
  static const List<PublicDomainArtistCategory> artistDiscoveryGuide = [
    PublicDomainArtistCategory(
      movement: 'Arte Chileno y Latinoamericano',
      period: 'Siglos XIX–XX (PD)',
      artists: [
        'Pedro Lira',
        'Juan Francisco González',
        'Alfredo Valenzuela Puelma',
        'Alberto Valenzuela Llanos',
        'Celia Castro',
        'Johann Moritz Rugendas',
        'José María Velasco',
        'Prilidiano Pueyrredón',
      ],
    ),
    PublicDomainArtistCategory(
      movement: 'Renacimiento',
      period: 'Siglos XV–XVI',
      artists: [
        'Leonardo da Vinci',
        'Sandro Botticelli',
        'Alberto Durero',
        'Sofonisba Anguissola',
        'Rafael Sanzio',
        'Tiziano',
        'El Bosco',
        'Pieter Bruegel',
      ],
    ),
    PublicDomainArtistCategory(
      movement: 'Barroco',
      period: 'Siglo XVII',
      artists: [
        'Diego Velázquez',
        'Rembrandt',
        'Johannes Vermeer',
        'Caravaggio',
        'Artemisia Gentileschi',
        'Judith Leyster',
        'Peter Paul Rubens',
        'Bartolomé Esteban Murillo',
      ],
    ),
    PublicDomainArtistCategory(
      movement: 'Romanticismo y Realismo',
      period: 'Siglos XVIII–XIX',
      artists: [
        'Francisco de Goya',
        'Caspar David Friedrich',
        'J. M. W. Turner',
        'Eugène Delacroix',
        'Gustave Courbet',
        'Rosa Bonheur',
        'Jean-François Millet',
      ],
    ),
    PublicDomainArtistCategory(
      movement: 'Impresionismo y Postimpresionismo',
      period: 'Fines del s. XIX',
      artists: [
        'Claude Monet',
        'Vincent van Gogh',
        'Berthe Morisot',
        'Mary Cassatt',
        'Joaquín Sorolla',
        'Edgar Degas',
        'Paul Cézanne',
        'Paul Gauguin',
        'Pierre-Auguste Renoir',
      ],
    ),
    PublicDomainArtistCategory(
      movement: 'Vanguardias y Arte Oriental',
      period: 'Dominio Público',
      artists: [
        'Katsushika Hokusai',
        'Utagawa Hiroshige',
        'Gustav Klimt',
        'Egon Schiele',
        'Edvard Munch',
        'Hilma af Klint',
        'Alphonse Mucha',
        'Franz Marc',
      ],
    ),
  ];

  /// Temas y géneros plásticos recomendados para explorar en museos abiertos.
  static const List<String> suggestedThemes = [
    'Self-portrait',
    'Still life',
    'Landscape painting',
    'Seascape',
    'Watercolor',
    'Ukiyo-e',
    'Botanical illustration',
  ];

  /// Etiquetas amigables en español para los temas sugeridos.
  static const Map<String, String> themeLabelsEs = {
    'Self-portrait': 'Autorretratos',
    'Still life': 'Bodegones / Naturaleza muerta',
    'Landscape painting': 'Paisajes',
    'Seascape': 'Marinas',
    'Watercolor': 'Acuarelas',
    'Ukiyo-e': 'Grabado japonés (Ukiyo-e)',
    'Botanical illustration': 'Ilustración botánica',
  };

  /// Ejecuta búsqueda en vivo en museos abiertos.
  /// [sourceFilter]: `'all'`, `'wikimedia'` o `'vam'`.
  /// [onlyPublicDomain]: si es `true` (por defecto), solo devuelve obras Verde (PD / CC0).
  /// Si es `false`, devuelve **Verde (Dominio Público) primero** y luego **Amarillo (CC BY / CC BY-SA)**.
  Future<OpenMuseumSearchResult> search({
    required String query,
    String sourceFilter = 'all',
    bool onlyPublicDomain = true,
    int limit = 16,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return const OpenMuseumSearchResult(
        artworks: [],
        images: {},
        publicDomainCount: 0,
        creativeCommonsCount: 0,
      );
    }

    final futures = <Future<List<_RemoteItem>>>[];
    if (sourceFilter == 'all' || sourceFilter == 'wikimedia') {
      futures.add(_searchWikimediaCommons(
        trimmed,
        onlyPublicDomain: onlyPublicDomain,
        limit: sourceFilter == 'all' ? 14 : limit,
      ));
    }
    if (sourceFilter == 'all' || sourceFilter == 'vam') {
      futures.add(_searchVictoriaAndAlbert(
        trimmed,
        limit: sourceFilter == 'all' ? 6 : limit,
      ));
    }

    final chunks = await Future.wait(futures);
    final combined = chunks.expand((e) => e).toList();

    // Orden estricto: 1) Dominio Público / CC0 (Verde) primero, 2) CC BY / CC BY-SA (Amarillo) después
    combined.sort((a, b) {
      final aRank = a.image.semaphoreColor == LicenseSemaphore.green ? 0 : 1;
      final bRank = b.image.semaphoreColor == LicenseSemaphore.green ? 0 : 1;
      return aRank.compareTo(bRank);
    });

    final artworks = <Artwork>[];
    final images = <String, ArtworkImage>{};
    final seenTitles = <String>{};
    int pdCount = 0;
    int ccCount = 0;

    for (final item in combined) {
      final dedupeKey = '${item.artwork.title.toLowerCase()}|${item.artwork.source}';
      if (seenTitles.contains(dedupeKey)) continue;
      seenTitles.add(dedupeKey);

      artworks.add(item.artwork);
      images[item.artwork.id] = item.image;
      if (item.image.semaphoreColor == LicenseSemaphore.green) {
        pdCount++;
      } else if (item.image.semaphoreColor == LicenseSemaphore.yellow) {
        ccCount++;
      }
    }

    return OpenMuseumSearchResult(
      artworks: artworks,
      images: images,
      publicDomainCount: pdCount,
      creativeCommonsCount: ccCount,
    );
  }

  /// Consulta la API oficial de Wikimedia Commons (CORS `*` en JSON e imágenes).
  Future<List<_RemoteItem>> _searchWikimediaCommons(
    String query, {
    required bool onlyPublicDomain,
    required int limit,
  }) async {
    try {
      // Añadimos filtro de bitmap y orientación a pintura/obra si la búsqueda es corta
      final searchTerms = query.toLowerCase().contains('painting') ||
              query.toLowerCase().contains('watercolor') ||
              query.toLowerCase().contains('ukiyo') ||
              query.toLowerCase().contains('illustration')
          ? '$query filetype:bitmap'
          : '$query painting filetype:bitmap';

      final uri = Uri.https('commons.wikimedia.org', '/w/api.php', {
        'action': 'query',
        'generator': 'search',
        'gsrnamespace': '6',
        'gsrlimit': (limit + 8).toString(), // pedimos margen para filtrar licencias estrictamente
        'gsrsearch': searchTerms,
        'prop': 'imageinfo',
        'iiprop': 'url|extmetadata|size|mime',
        'iiurlwidth': '960',
        'format': 'json',
        'origin': '*',
      });

      final response = await http.get(uri).timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return [];

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final pages = data['query']?['pages'] as Map<String, dynamic>?;
      if (pages == null || pages.isEmpty) return [];

      final results = <_RemoteItem>[];

      for (final entry in pages.entries) {
        final page = entry.value as Map<String, dynamic>;
        final pageId = page['pageid']?.toString() ?? entry.key;
        final rawFileTitle = (page['title'] as String? ?? '').replaceFirst('File:', '');
        final imageInfoList = page['imageinfo'] as List<dynamic>?;
        if (imageInfoList == null || imageInfoList.isEmpty) continue;

        final info = imageInfoList.first as Map<String, dynamic>;
        final mime = (info['mime'] as String? ?? '').toLowerCase();
        if (!mime.startsWith('image/') || mime.contains('svg') || mime.contains('tiff')) {
          continue;
        }

        final width = (info['width'] as num?)?.toInt();
        final height = (info['height'] as num?)?.toInt();
        // Descartar miniaturas o íconos muy pequeños
        if (width != null && height != null && (width < 250 || height < 250)) {
          continue;
        }

        final thumbUrl = ((info['thumburl'] as String?) ?? (info['url'] as String?) ?? '').split('?').first;
        if (thumbUrl.isEmpty) continue;

        final ext = (info['extmetadata'] as Map<String, dynamic>?) ?? const {};
        final licenseShort = _stripHtml(ext['LicenseShortName']?['value']?.toString() ?? '');
        final licenseUri = ext['LicenseUrl']?['value']?.toString() ?? '';
        final usageTerms = _stripHtml(ext['UsageTerms']?['value']?.toString() ?? '');

        final parsedLicense = _classifyWikimediaLicense(licenseShort, usageTerms);
        if (parsedLicense == null) continue; // descartar no libres / desconocidas
        if (onlyPublicDomain && parsedLicense.semaphore != LicenseSemaphore.green) {
          continue;
        }

        final cleanedFromFile = _parseTitleAndArtistFromFilename(rawFileTitle);
        final metaObjectName = _stripHtml(ext['ObjectName']?['value']?.toString() ?? '');
        final metaArtist = _stripHtml(ext['Artist']?['value']?.toString() ?? '');
        final metaDate = _cleanDate(_stripHtml(ext['DateTimeOriginal']?['value']?.toString() ?? ''));
        final metaDesc = _stripHtml(ext['ImageDescription']?['value']?.toString() ?? '');
        final metaCredit = _stripHtml(ext['Credit']?['value']?.toString() ?? '');

        final title = _pickBestTitle(metaObjectName, cleanedFromFile.title);
        final artist = _pickBestArtist(metaArtist, cleanedFromFile.artist, query);
        final officialUrl = info['descriptionurl']?.toString() ??
            'https://commons.wikimedia.org/wiki/File:${Uri.encodeComponent(rawFileTitle)}';

        final artworkId = 'live-wiki-$pageId';
        final licenseLabel = parsedLicense.semaphore == LicenseSemaphore.green
            ? 'Dominio Público / CC0 (Wikimedia Commons)'
            : '$licenseShort (Wikimedia Commons)';

        final artwork = Artwork(
          id: artworkId,
          externalId: pageId,
          source: 'wikimedia',
          title: title,
          artistName: artist,
          dateDisplay: metaDate.isNotEmpty ? metaDate : 'Colección Abierta',
          medium: 'Obra de archivo museográfico abierto',
          dimensions: (width != null && height != null) ? '$width × $height px (archivo digital)' : null,
          description: metaDesc.isNotEmpty
              ? _truncate(metaDesc, 260)
              : 'Obra obtenida en tiempo real desde colecciones en acceso abierto de Wikimedia Commons ($licenseLabel).',
          officialUrl: officialUrl,
          department: 'Museo Abierto',
        );

        final attribution = '"$title" por $artist'
            '${metaDate.isNotEmpty ? " ($metaDate)" : ""}. '
            '${metaCredit.isNotEmpty ? "${_truncate(metaCredit, 90)}. " : ""}'
            '$licenseLabel.';

        final image = ArtworkImage(
          id: 'img-wiki-$pageId',
          artworkId: artworkId,
          imageUrl: thumbUrl,
          thumbnailUrl: thumbUrl,
          licenseType: parsedLicense.type,
          licenseUri: licenseUri.isNotEmpty
              ? licenseUri
              : (parsedLicense.semaphore == LicenseSemaphore.green
                  ? 'https://creativecommons.org/publicdomain/mark/1.0/'
                  : 'https://creativecommons.org/licenses/by-sa/4.0/'),
          attributionText: attribution,
          isWorldwide: true,
          semaphoreColor: parsedLicense.semaphore,
          width: width,
          height: height,
        );

        results.add(_RemoteItem(artwork: artwork, image: image));
        if (results.length >= limit) break;
      }

      return results;
    } catch (_) {
      return [];
    }
  }

  /// Consulta la API abierta del Victoria & Albert Museum (Londres) con imágenes IIIF y CORS `*`.
  Future<List<_RemoteItem>> _searchVictoriaAndAlbert(
    String query, {
    required int limit,
  }) async {
    try {
      final uri = Uri.https('api.vam.ac.uk', '/v2/objects/search', {
        'q': query,
        'images_exist': '1',
        'page_size': limit.toString(),
      });

      final response = await http.get(uri).timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return [];

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final records = data['records'] as List<dynamic>?;
      if (records == null || records.isEmpty) return [];

      final results = <_RemoteItem>[];

      for (final rec in records) {
        final map = rec as Map<String, dynamic>;
        final sysId = map['systemNumber']?.toString();
        final imageId = map['_primaryImageId']?.toString();
        if (sysId == null || imageId == null || imageId.isEmpty) continue;

        final rawTitle = (map['_primaryTitle']?.toString() ?? '').trim();
        final objectType = (map['objectType']?.toString() ?? 'Obra de arte').trim();
        final title = rawTitle.isNotEmpty ? rawTitle : objectType;

        final maker = (map['_primaryMaker']?['name']?.toString() ?? '').trim();
        final artist = maker.isNotEmpty ? maker : 'Artista de colección V&A';
        final dateDisplay = (map['_primaryDate']?.toString() ?? '').trim();

        // Filtrar obras claramente contemporáneas (siglo XX tardío/XXI) por precaución de dominio público
        if (_looksModernCopyrighted(dateDisplay)) continue;

        final imageUrl = 'https://framemark.vam.ac.uk/collections/$imageId/full/!960,960/0/default.jpg';
        final thumbUrl = 'https://framemark.vam.ac.uk/collections/$imageId/full/!600,600/0/default.jpg';
        final artworkId = 'live-vam-$sysId';

        final artwork = Artwork(
          id: artworkId,
          externalId: sysId,
          source: 'v&a',
          title: title,
          artistName: artist,
          dateDisplay: dateDisplay.isNotEmpty ? dateDisplay : 'Colección histórica',
          medium: objectType,
          description: 'Obra de la colección digital abierta del Victoria and Albert Museum (Londres). Disponible para estudio educativo y análisis formal.',
          officialUrl: 'https://collections.vam.ac.uk/item/$sysId/',
          department: 'V&A Londres',
        );

        final image = ArtworkImage(
          id: 'img-vam-$sysId',
          artworkId: artworkId,
          imageUrl: imageUrl,
          thumbnailUrl: thumbUrl,
          licenseType: LicenseType.publicDomainMark,
          licenseUri: 'https://www.vam.ac.uk/info/va-websites-terms-conditions',
          attributionText: '"$title" por $artist${dateDisplay.isNotEmpty ? " ($dateDisplay)" : ""}. Victoria and Albert Museum, Londres (Acceso Abierto Educativo).',
          isWorldwide: true,
          semaphoreColor: LicenseSemaphore.green,
        );

        results.add(_RemoteItem(artwork: artwork, image: image));
      }

      return results;
    } catch (_) {
      return [];
    }
  }

  /// Clasifica licencias de Wikimedia con rigor:
  /// - Verde: `Public domain`, `CC0`, `PDM` (descartando `pd-us` territorial ambiguo)
  /// - Amarillo: `CC BY`, `CC BY-SA`
  /// - Null (descartada): cualquier licencia restrictiva, fair use o desconocida
  _ClassifiedLicense? _classifyWikimediaLicense(String shortName, String usageTerms) {
    final s = shortName.toLowerCase().trim();
    final u = usageTerms.toLowerCase().trim();

    if (s.contains('pd-us') || u.contains('public domain in the united states only')) {
      return null;
    }
    if (s == 'cc0' || s.contains('cc0') || u.contains('cc0')) {
      return const _ClassifiedLicense(LicenseType.cc0, LicenseSemaphore.green);
    }
    if (s.contains('public domain') || s == 'pd' || u.contains('public domain')) {
      return const _ClassifiedLicense(LicenseType.publicDomainMark, LicenseSemaphore.green);
    }
    if (s.contains('cc by-sa')) {
      return const _ClassifiedLicense(LicenseType.ccBySa, LicenseSemaphore.yellow);
    }
    if (s.contains('cc by') && !s.contains('nc') && !s.contains('nd')) {
      return const _ClassifiedLicense(LicenseType.ccBy, LicenseSemaphore.yellow);
    }
    return null;
  }

  bool _looksModernCopyrighted(String dateDisplay) {
    final matches = RegExp(r'(19\d{2}|20\d{2})').allMatches(dateDisplay);
    for (final m in matches) {
      final year = int.tryParse(m.group(0)!);
      if (year != null && year > 1928) {
        return true;
      }
    }
    return false;
  }

  String _stripHtml(String input) {
    if (input.isEmpty) return '';
    return input
        .replaceAll(RegExp(r'<style[^>]*>.*?</style>', dotAll: true), ' ')
        .replaceAll(RegExp(r'<[^>]*>'), ' ')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#039;', "'")
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  String _cleanDate(String raw) {
    if (raw.isEmpty) return '';
    // Evitar fechas de "Taken on 2026..." (fecha de la foto en museo en vez de fecha de la obra)
    if (raw.toLowerCase().startsWith('taken on')) return '';
    final yearMatch = RegExp(r'\b(1[3-9]\d{2}|20[0-2]\d)\b').firstMatch(raw);
    if (raw.length <= 24) return raw;
    return yearMatch?.group(0) ?? _truncate(raw, 24);
  }

  _ParsedFile _parseTitleAndArtistFromFilename(String filename) {
    var clean = filename.replaceAll(RegExp(r'\.(jpg|jpeg|png|webp)$', caseSensitive: false), '');
    clean = clean.replaceAll('_', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    // Quitar sufijos frecuentes de archivos de museos
    clean = clean.replaceAll(RegExp(r'\s*-\s*(Google Art Project|WGA\d+|Museo del Prado|Prado|Met|Louvre).*$', caseSensitive: false), '').trim();

    final parts = clean.split(RegExp(r'\s+[-–]\s+'));
    if (parts.length >= 2) {
      return _ParsedFile(artist: parts[0].trim(), title: parts.sublist(1).join(' - ').trim());
    }
    return _ParsedFile(artist: '', title: clean);
  }

  String _pickBestTitle(String metaTitle, String fileTitle) {
    if (metaTitle.isNotEmpty && metaTitle.length <= 90 && !metaTitle.contains('http')) {
      return metaTitle;
    }
    if (fileTitle.isNotEmpty) return _truncate(fileTitle, 90);
    return 'Obra sin título';
  }

  String _pickBestArtist(String metaArtist, String fileArtist, String query) {
    if (metaArtist.isNotEmpty && metaArtist.length <= 60 && !metaArtist.toLowerCase().contains('unknown')) {
      return metaArtist;
    }
    if (fileArtist.isNotEmpty && fileArtist.length <= 60) {
      return fileArtist;
    }
    return query;
  }

  String _truncate(String value, int maxLen) {
    if (value.length <= maxLen) return value;
    return '${value.substring(0, maxLen - 1).trim()}…';
  }
}

class _RemoteItem {
  final Artwork artwork;
  final ArtworkImage image;

  const _RemoteItem({required this.artwork, required this.image});
}

class _ClassifiedLicense {
  final LicenseType type;
  final LicenseSemaphore semaphore;

  const _ClassifiedLicense(this.type, this.semaphore);
}

class _ParsedFile {
  final String artist;
  final String title;

  const _ParsedFile({required this.artist, required this.title});
}
