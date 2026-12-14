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

/// Categoría pedagógica de artistas para buscar reproducciones con licencia acreditada.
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

/// Búsqueda de reproducciones acreditadas de Wikimedia Commons.
/// La consulta directa al V&A permanece suspendida hasta verificar sus permisos.
/// El semáforo se obtiene exclusivamente de LicenseEvaluator.
class OpenMuseumSearchService {
  final Future<http.Response> Function(Uri) _get;

  OpenMuseumSearchService({Future<http.Response> Function(Uri)? get})
      : _get = get ?? ((uri) => http.get(uri));

  /// Sugerencias de artistas; la antigüedad no acredita la reproducción.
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
  /// [sourceFilter]: `'all'` o `'wikimedia'`. `'vam'` no consulta la red mientras esté suspendido.
  /// [onlyPublicDomain]: si es `true` (por defecto), solo devuelve obras Verde (PD / CC0).
  /// El motor canónico admite solo CC0/PDM acreditado para agregadores, incluso si es false.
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
        limit: limit,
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
      final dedupeKey = item.legacyDedupeKey;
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

      final response = await _get(uri).timeout(const Duration(seconds: 10));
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

        final cleanedFromFile = _parseTitleAndArtistFromFilename(rawFileTitle);
        final rawObjectName = ext['ObjectName']?['value']?.toString() ?? '';
        final metaObjectName = _stripHtml(rawObjectName);
        final metaArtist = _stripHtml(ext['Artist']?['value']?.toString() ?? '');
        final metaDate = _creationDate(ext['DateTimeOriginal']);
        final metaDesc = _stripHtml(ext['ImageDescription']?['value']?.toString() ?? '');
        final metaCredit = _stripHtml(ext['Credit']?['value']?.toString() ?? '');

        // Conservamos la clave anterior: esta fase no agrupa ni elimina obras.
        final legacyTitle = _pickBestTitle(metaObjectName, cleanedFromFile.title);
        final title = _pickBestTitle(_displayTitle(rawObjectName), cleanedFromFile.title);
        final artist = _pickBestArtist(metaArtist, cleanedFromFile.artist, query);
        final officialUrl = info['descriptionurl']?.toString() ??
            'https://commons.wikimedia.org/wiki/File:${Uri.encodeComponent(rawFileTitle)}';

        final evaluation = _evaluateWikimediaMetadata(
          ext: ext,
          licenseShort: licenseShort,
          usageTerms: usageTerms,
          licenseUri: licenseUri,
          title: title,
          artist: artist,
          officialUrl: officialUrl,
        );
        if (!evaluation.canDisplayImage ||
            (onlyPublicDomain && evaluation.semaphore != LicenseSemaphore.green)) {
          continue;
        }
        final artworkId = 'live-wiki-$pageId';
        final licenseLabel = '${evaluation.licenseType.name} (Wikimedia Commons)';

        final artwork = Artwork(
          id: artworkId,
          externalId: pageId,
          source: 'wikimedia',
          title: title,
          artistName: artist,
          dateDisplay: metaDate,
          medium: 'Obra de archivo museográfico abierto',
          dimensions: (width != null && height != null) ? '$width × $height px (archivo digital)' : null,
          description: metaDesc.isNotEmpty
              ? _truncate(metaDesc, 260)
              : 'Obra obtenida en tiempo real desde colecciones en acceso abierto de Wikimedia Commons ($licenseLabel).',
          officialUrl: officialUrl,
          department: 'Museo Abierto',
        );

        final attribution = [
          if (evaluation.attributionText != null) evaluation.attributionText!,
          if (licenseUri.trim().isEmpty &&
              evaluation.licenseType == LicenseType.publicDomainMark)
            'Marca PDM declarada en la categoría CC-PD-Mark de Wikimedia Commons.',
          if (metaCredit.isNotEmpty) 'Crédito de la fuente: $metaCredit',
        ].join(' ');

        final image = ArtworkImage(
          id: 'img-wiki-$pageId',
          artworkId: artworkId,
          imageUrl: thumbUrl,
          thumbnailUrl: thumbUrl,
          licenseType: evaluation.licenseType,
          licenseUri: evaluation.licenseType.uri,
          attributionText: attribution,
          isWorldwide: evaluation.isWorldwide,
          semaphoreColor: evaluation.semaphore,
          width: width,
          height: height,
        );

        results.add(_RemoteItem(artwork: artwork, image: image,
            legacyDedupeKey: '${legacyTitle.toLowerCase()}|${artwork.source}'));
        if (results.length >= limit) break;
      }

      return results;
    } catch (_) {
      return [];
    }
  }

  /// Traduce etiquetas exactas de la API, sin inferir derechos por antigüedad.
  String _normalizeWikimediaLabel(String value) {
    switch (value.trim().toLowerCase()) {
      case 'cc-zero':
      case 'creative commons cc0 license':
      case 'creative commons zero':
      case 'creative commons zero, public domain dedication':
        return 'CC0';
      case 'creative commons public domain mark 1.0':
        return 'Public Domain Mark 1.0';
      default:
        return value.trim();
    }
  }

  LicenseEvaluationResult _evaluateWikimediaMetadata({
    required Map<String, dynamic> ext,
    required String licenseShort,
    required String usageTerms,
    required String licenseUri,
    required String title,
    required String artist,
    required String officialUrl,
  }) {
    String metadata(String key) =>
        _stripHtml(ext[key]?['value']?.toString() ?? '');

    final labels = [licenseShort, usageTerms, metadata('License')]
        .map(_normalizeWikimediaLabel)
        .where((value) => value.isNotEmpty)
        .toList();
    final copyrighted = metadata('Copyrighted').toLowerCase();
    final attributionRequired = metadata('AttributionRequired').toLowerCase();
    final restrictions = metadata('Restrictions');
    // Commons puede omitir LicenseUrl incluso cuando la página lleva la
    // marca PDM. CC-PD-Mark es la categoría oficial de dicha marca, no una
    // inferencia basada en la edad de la obra.
    final categories = metadata('Categories')
        .split('|')
        .map((value) => value.trim().toLowerCase())
        .toSet();
    final categoryDeclaresPdm =
        ext['Categories']?['source'] == 'commons-categories' &&
        categories.contains('cc-pd-mark');
    final pdLabelsAgree =
        LicenseType.fromCode(_normalizeWikimediaLabel(licenseShort)) ==
            LicenseType.publicDomainMark &&
        LicenseType.fromCode(_normalizeWikimediaLabel(usageTerms)) ==
            LicenseType.publicDomainMark &&
        metadata('License').toLowerCase() == 'pd';
    final pdmFromCategory = licenseUri.trim().isEmpty &&
        categoryDeclaresPdm &&
        pdLabelsAgree &&
        copyrighted == 'false' &&
        attributionRequired == 'false' &&
        ext['Restrictions']?['value'] is String &&
        restrictions.isEmpty;
    // URI normalizada desde la categoría oficial; nunca se reemplaza una
    // URI explícita, inválida o contradictoria. El evaluador sigue decidiendo.
    final normalizedUri = pdmFromCategory
        ? LicenseType.publicDomainMark.uri
        : licenseUri;
    final uriType = LicenseType.fromUri(normalizedUri);
    // PDM declara alcance mundial; no constituye una garantía jurídica.
    final worldwide = uriType == LicenseType.publicDomainMark
        ? copyrighted == 'false'
        : null;
    final conflicting = labels.any(
      (label) => LicenseType.fromCode(label) != uriType,
    );
    return LicenseEvaluator.evaluate(
      source: 'wikimedia',
      rawLicenseUri: normalizedUri,
      rawLicenseText: labels.isEmpty ? null : labels.first,
      isWorldwideFlag: conflicting || restrictions.isNotEmpty ||
              (copyrighted.isNotEmpty && copyrighted != 'false') ||
              (attributionRequired.isNotEmpty && attributionRequired != 'false')
          ? false
          : worldwide,
      title: title,
      artistName: artist,
      institution: 'Wikimedia Commons',
      officialSourceUrl: officialUrl,
    );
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

  // Solo para metadatos editoriales; no se utiliza para evaluar licencias.
  // Quita texto oculto de Commons, incluso si hay divs anidados.
  String _visibleMetadata(String raw) {
    final stack = <String>[];
    final hidden = <bool>[];
    final pieces = <String>[];
    final tokens = RegExp(r'<!--[\s\S]*?-->|<[^>]+>|[^<]+').allMatches(raw);
    const voidTags = {'br', 'img', 'hr', 'input', 'meta', 'link', 'wbr',
      'source', 'area', 'base', 'col', 'embed', 'param', 'track'};
    for (final token in tokens) {
      final value = token.group(0)!;
      if (!value.startsWith('<')) {
        if (!hidden.contains(true)) pieces.add(value);
        continue;
      }
      final tag = RegExp(r'^<\s*(/?)\s*([a-zA-Z][a-zA-Z0-9:-]*)').firstMatch(value);
      if (tag == null) continue;
      final name = tag.group(2)!.toLowerCase();
      if (tag.group(1) == '/') {
        final index = stack.lastIndexOf(name);
        if (index >= 0) {
          stack.removeRange(index, stack.length);
          hidden.removeRange(index, hidden.length);
        }
      } else if (!voidTags.contains(name) && !value.endsWith('/>')) {
        stack.add(name);
        hidden.add(name == 'style' || name == 'script' ||
            RegExp(r'display\s*:\s*none\b', caseSensitive: false).hasMatch(value));
      }
    }
    return _stripHtml(pieces.join(' ')).replaceAll('\u00a0', ' ').trim();
  }

  String _displayTitle(String raw) {
    // Preferir el título español declarado en Commons, no traducir a ciegas.
    final visibleSpanish = RegExp(
      r'''<(?:div|span)\b[^>]*\blang\s*=\s*["']es(?:-[a-zA-Z]+)?["'][^>]*>([\s\S]*?)</(?:div|span)>''',
      caseSensitive: false,
    ).firstMatch(raw);
    final spanish = _visibleMetadata(visibleSpanish?.group(1) ?? '');
    if (spanish.isNotEmpty && !spanish.contains('QS:')) return spanish;
    for (final pattern in [r'title QS:P1476,es:"([^"<>]+)"',
        r'label QS:Les,"([^"<>]+)"']) {
      final declared = RegExp(pattern).firstMatch(raw)?.group(1);
      if (declared != null && declared.trim().isNotEmpty) {
        return _visibleMetadata(declared);
      }
    }
    final visible = _visibleMetadata(raw);
    // Ante metadatos malformados, usar el nombre de archivo ya disponible.
    return visible.contains('QS:') ? '' : visible;
  }

  String _creationDate(dynamic field) {
    const unknown = 'Fecha de creación no verificada';
    if (field is! Map || field['source'] != 'commons-desc-page') return unknown;
    final raw = field['value']?.toString() ?? '';
    // DateTimeOriginal por sí solo no distingue la obra de la fotografía.
    // Aceptar solo la señal explícita de creación de la ficha (P571).
    final creation = RegExp(r'date QS:P571,|wikidata\.org/wiki/Q\d+#P571',
        caseSensitive: false).hasMatch(raw);
    if (!creation) return unknown;
    var value = _visibleMetadata(raw);
    value = value.replaceAllMapped(RegExp(r'between (\d{4}) and (\d{4})',
        caseSensitive: false), (m) => '${m[1]}–${m[2]}');
    value = value.replaceAll(RegExp(r'\s+or\s+', caseSensitive: false), ' o ')
        .replaceFirst(RegExp(r'^before\s+', caseSensitive: false), 'Antes de ')
        .replaceFirst(RegExp(r'^after\s+', caseSensitive: false), 'Después de ')
        .replaceFirst(RegExp(r'^(circa|c\.)\s*', caseSensitive: false), 'c. ');
    // Mantener los intervalos y alternativas; no extraer un año arbitrario.
    final year = r'\d{4}';
    final range = '$year(?:[–-]$year)?';
    if (!RegExp('^(?:(?:Antes de |Después de |c\\. ))?$range(?: o $range)?\$').hasMatch(value)) {
      return unknown;
    }
    return value;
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

  final String legacyDedupeKey;

  const _RemoteItem({required this.artwork, required this.image,
    required this.legacyDedupeKey});
}

class _ParsedFile {
  final String artist;
  final String title;

  const _ParsedFile({required this.artist, required this.title});
}
