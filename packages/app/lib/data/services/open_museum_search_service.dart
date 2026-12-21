import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:art_analyst_shared/shared.dart';
import '../repositories/artwork_repository.dart';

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

    // Agrupar únicamente familias de reproducciones documentadas. No inferir
    // identidad de obra por título, fecha desconocida o similitud del nombre.
    final grouped = <String, List<_RemoteItem>>{};
    for (final item in combined) {
      final key = item.workKey;
      if (key != null) grouped.putIfAbsent(key, () => []).add(item);
    }
    final representatives = <String, _RemoteItem>{};
    for (final entry in grouped.entries) {
      final members = entry.value;
      members.sort((a, b) {
        final rank = a.curatorialRank.compareTo(b.curatorialRank);
        if (rank != 0) return rank;
        return a.artwork.id.compareTo(b.artwork.id);
      });
      representatives[entry.key] = members.first;
    }
    // La obra ya fue curada y su JPEG verificado en UX-06. Reutilizar su
    // propia ficha, licencia y crédito; nunca adjudicar su JPEG a otra fuente.
    Artwork? localStarry;
    ArtworkImage? localStarryImage;
    if (grouped.containsKey('moma-79802')) {
      final repository = ArtworkRepository(enableRemoteBackend: false);
      const id = 'a1100000-0000-0000-0000-000000000011';
      final localImages = await repository.fetchPrimaryImages();
      final image = localImages[id];
      if (image != null && image.canDisplayDirectly &&
          image.semaphoreColor == LicenseSemaphore.green &&
          image.imageUrl == 'assets/images/starry_night.jpg') {
        for (final artwork in await repository.fetchArtworks()) {
          if (artwork.id == id) {
            localStarry = artwork;
            localStarryImage = image;
            break;
          }
        }
      }
    }
    final artworks = <Artwork>[];
    final images = <String, ArtworkImage>{};
    final seenIds = <String>{};
    final seenFiles = <String>{};
    final seenWorks = <String>{};
    final variants = <String, Set<String>>{};
    for (final item in combined) {
      final key = item.variantKey;
      if (key != null) {
        variants.putIfAbsent(key, () => <String>{}).add(
            item.exactFileKey ?? item.artwork.id);
      }
    }
    int pdCount = 0;
    int ccCount = 0;

    for (final originalItem in combined) {
      if (artworks.length >= limit) break;
      final workKey = originalItem.workKey;
      if (workKey != null && !seenWorks.add(workKey)) continue;
      if (workKey == 'moma-79802' && localStarry != null && localStarryImage != null) {
        artworks.add(localStarry.copyWith(
          department: 'Catálogo · imagen local',
          description: '${localStarry.description ?? ""} '
              'Reproducción local del catálogo; se conserva su propia atribución.',
        ));
        images[localStarry.id] = localStarryImage;
        seenIds.add(localStarry.id);
        pdCount++;
        continue;
      }
      final item = representatives[workKey] ?? originalItem;
      if (!seenIds.add(item.artwork.id)) continue;
      // Un hash idéntico acredita coincidencia de archivo, no de obra.
      // Si hay discrepancias editoriales o de crédito, conservar ambos registros.
      final fileKey = item.exactFileKey;
      if (fileKey != null && !seenFiles.add(fileKey)) continue;
      final possibleVariant = (variants[item.variantKey]?.length ?? 0) > 1;
      final memberCount = grouped[workKey]?.length ?? 0;
      final artwork = memberCount > 1
          ? item.artwork.copyWith(
              department: 'Reproducciones agrupadas',
              description: '$memberCount reproducciones identificadas de la misma '
                  'obra en esta búsqueda; se muestra una ficha representativa. '
                  '${item.artwork.description ?? ""}',
            )
          : possibleVariant && !item.isDetail
          ? item.artwork.copyWith(
              department: 'Posible variante',
              description: 'Coinciden título, autor declarado y fecha con otro '
                  'registro. No se ha confirmado que sea la misma pintura. '
                  '${item.artwork.description ?? ""}',
            )
          : item.artwork;
      artworks.add(artwork);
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

  /// Rehidrata un archivo exacto mediante su pageid, sin buscar por título
  /// ni reutilizar licencias de otro archivo. El mismo evaluador de búsqueda
  /// vuelve a comprobar sus derechos; nunca reactiva fuentes suspendidas.
  Future<OpenMuseumSearchResult> fetchWikimediaById(String pageId) async {
    const empty = OpenMuseumSearchResult(
      artworks: [], images: {}, publicDomainCount: 0, creativeCommonsCount: 0,
    );
    if (!RegExp(r'^[1-9][0-9]{0,14}$').hasMatch(pageId)) return empty;
    final items = await _searchWikimediaCommons(
      '', onlyPublicDomain: false, limit: 1, exactPageId: pageId,
    );
    for (final item in items) {
      if (item.artwork.id != 'live-wiki-$pageId') continue;
      return OpenMuseumSearchResult(
        artworks: [item.artwork], images: {item.artwork.id: item.image},
        publicDomainCount: item.image.semaphoreColor == LicenseSemaphore.green ? 1 : 0,
        creativeCommonsCount: item.image.semaphoreColor == LicenseSemaphore.yellow ? 1 : 0,
      );
    }
    return empty;
  }

  /// Consulta la API oficial de Wikimedia Commons (CORS `*` en JSON e imágenes).
  Future<List<_RemoteItem>> _searchWikimediaCommons(
    String query, {
    required bool onlyPublicDomain,
    required int limit,
    String? exactPageId,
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
        if (exactPageId != null)
          'pageids': exactPageId
        else ...{
          'generator': 'search',
          'gsrnamespace': '6',
          'gsrlimit': (limit + 8).toString(),
          'gsrsearch': searchTerms,
        },
        'prop': 'imageinfo',
        'iiprop': 'url|extmetadata|size|mime|sha1',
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
        if (exactPageId != null &&
            (pageId != exactPageId || page['ns'] != 6)) continue;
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

        final fileTitle = _titleFromFilename(rawFileTitle);
        final rawObjectName = ext['ObjectName']?['value']?.toString() ?? '';
        final rawArtist = ext['Artist']?['value']?.toString() ?? '';
        final metaArtist = _visibleMetadata(rawArtist);
        final sourceDate = _creationDate(ext['DateTimeOriginal']);
        final metaDesc = _stripHtml(ext['ImageDescription']?['value']?.toString() ?? '');
        final metaCredit = _stripHtml(ext['Credit']?['value']?.toString() ?? '');

        final sourceTitle = _pickBestTitle(_displayTitle(rawObjectName), fileTitle);
        final artist = _declaredArtist(metaArtist, ext['Artist']);
        final isDetail = _isDeclaredDetail(sourceTitle, rawFileTitle);
        final authorNote = artist == 'Autoría no verificada'
            ? 'Autoría no verificada en los metadatos de la ficha. '
            : 'Autoría según la ficha de Wikimedia; no constituye una verificación museográfica independiente. ';
        final detailNote = isDetail
            ? 'Detalle o recorte declarado en el título o nombre de archivo; no representa necesariamente la composición completa. '
            : '';
        final hash = _validSha1(info['sha1']);
        final family = isDetail ? null : _documentedFamily(rawFileTitle, artist, sourceDate);
        const unknownDate = 'Fecha de creación no verificada';
        final isGettyIrises = family?.key == 'getty-90.pa.20';
        final isYellowVase = !isDetail && artist.toLowerCase() == 'vincent van gogh' &&
            rawFileTitle.replaceAll('_', ' ').trim().toLowerCase() == 'vangogh-irises 3.jpg' &&
            (sourceDate == '1890' || sourceDate == unknownDate || sourceDate.endsWith(' de 1890'));
        final title = isGettyIrises ? 'Lirios' :
            isYellowVase ? 'Lirios en jarrón (fondo amarillo)' : sourceTitle;
        final metaDate = sourceDate == unknownDate && isGettyIrises ? '1889' :
            sourceDate == unknownDate && isYellowVase ? '1890' : sourceDate;
        final dateNote = sourceDate == unknownDate && isGettyIrises
            ? 'Fecha documentada por J. Paul Getty Museum, inventario 90.PA.20. '
            : sourceDate == unknownDate && isYellowVase
                ? 'Fecha documentada por Van Gogh Museum, s0050V1962. ' : '';
        // La tarjeta puede reintentar el original del mismo archivo. Limitar
        // memoria y tráfico: no descargar originales gigantes como respaldo.
        final originalUrl = info['url']?.toString();
        final originalUri = Uri.tryParse(originalUrl ?? '');
        final bytes = (info['size'] as num?)?.toInt();
        final safeOriginal = originalUri != null &&
            originalUri.scheme == 'https' && originalUri.host == 'upload.wikimedia.org' &&
            bytes != null && bytes > 0 && bytes <= 8 * 1024 * 1024 &&
            width != null && height != null && width * height <= 16000000 &&
            (mime == 'image/jpeg' || mime == 'image/png' || mime == 'image/webp');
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
          description: '$detailNote$authorNote$dateNote${metaDesc.isNotEmpty
              ? _truncate(metaDesc, 260)
              : 'Obra obtenida en tiempo real desde colecciones en acceso abierto de Wikimedia Commons ($licenseLabel).'}',
          officialUrl: officialUrl,
          department: isDetail ? 'Detalle declarado' : 'Museo Abierto',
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
          imageUrl: safeOriginal ? originalUrl : thumbUrl,
          thumbnailUrl: thumbUrl,
          licenseType: evaluation.licenseType,
          licenseUri: evaluation.licenseType.uri,
          attributionText: attribution,
          isWorldwide: evaluation.isWorldwide,
          semaphoreColor: evaluation.semaphore,
          width: width,
          height: height,
        );

        results.add(_RemoteItem(
          artwork: artwork,
          image: image,
          sha1: hash,
          isDetail: isDetail,
          credit: metaCredit,
          declaredTitle: _displayTitle(rawObjectName).isNotEmpty,
          workKey: family?.key,
          curatorialRank: family?.rank ?? 0,
        ));
        // Aplicar el límite después de deduplicar, aprovechando el margen de la consulta.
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
    // P571 acredita creación: conservar también mes y día explícitos.
    // Nunca convertir una fecha EXIF ni extraer un año de texto libre.
    const months = <String, String>{
      'january': 'enero', 'february': 'febrero', 'march': 'marzo',
      'april': 'abril', 'may': 'mayo', 'june': 'junio',
      'july': 'julio', 'august': 'agosto', 'september': 'septiembre',
      'october': 'octubre', 'november': 'noviembre', 'december': 'diciembre',
    };
    final precise = RegExp(r'^(c\. )?(?:(\d{1,2}) )?([a-z]+) (\d{4})$',
        caseSensitive: false).firstMatch(value);
    if (precise != null) {
      final month = months[precise[3]!.toLowerCase()];
      final dayText = precise[2];
      final day = dayText == null ? null : int.tryParse(dayText);
      if (month != null && (dayText == null || (day != null && day >= 1 && day <= 31))) {
        return '${precise[1] ?? ""}${dayText == null ? "" : "$day de "}$month de ${precise[4]}';
      }
    }
    // Mantener los intervalos y alternativas; no extraer un año arbitrario.
    final year = r'\d{4}';
    final range = '$year(?:[–-]$year)?';
    if (!RegExp('^(?:(?:Antes de |Después de |c\\. ))?$range(?: o $range)?\$').hasMatch(value)) {
      return unknown;
    }
    return value;
  }

  String _titleFromFilename(String filename) {
    var clean = filename.replaceAll(RegExp(r'\.(jpg|jpeg|png|webp)$', caseSensitive: false), '');
    clean = clean.replaceAll('_', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    // Quitar sufijos frecuentes de archivos de museos
    clean = clean.replaceAll(RegExp(r'\s*-\s*(Google Art Project|WGA\d+|Museo del Prado|Prado|Met|Louvre).*$', caseSensitive: false), '').trim();

    final parts = clean.split(RegExp(r'\s+[-–]\s+'));
    if (parts.length >= 2) {
      return parts.sublist(1).join(' - ').trim();
    }
    return clean;
  }

  String _pickBestTitle(String metaTitle, String fileTitle) {
    if (metaTitle.isNotEmpty && metaTitle.length <= 90 && !metaTitle.contains('http')) {
      return metaTitle;
    }
    if (fileTitle.isNotEmpty) return _truncate(fileTitle, 90);
    return 'Obra sin título';
  }

  String _declaredArtist(String value, dynamic field) {
    // La consulta, el nombre de archivo y el fotógrafo no prueban la autoría.
    if (field is! Map || field['source'] != 'commons-desc-page' ||
        value.isEmpty || value.length > 160 ||
        RegExp(r'\b(unknown|desconocid[oa]|unidentified|unbekannt|inconnu|anonymous|anónim[oa])\b',
            caseSensitive: false).hasMatch(value)) {
      return 'Autoría no verificada';
    }
    // No borrar calificadores como «atribuido a», «taller de» o «after».
    return value;
  }

  bool _isDeclaredDetail(String title, String filename) {
    final explicit = RegExp(
      r'(?:^|[\s,(:_–-])(?:detalle|detail|détail|ausschnitt|recorte|cropped)(?:[\s,):_–.-]|$)',
      caseSensitive: false,
    );
    return explicit.hasMatch(title) || explicit.hasMatch(filename);
  }

  // Registro curatorial de familias comprobadas por nombre EXACTO de archivo,
  // autor declarado y referencia de inventario/colección. No es una regla
  // global de equivalencia de títulos. Los detalles quedan fuera.
  _DocumentedFamily? _documentedFamily(String filename, String artist, String date) {
    final file = filename.replaceAll('_', ' ').replaceAll(RegExp(r'\s+'), ' ').trim().toLowerCase();
    final name = artist.trim().toLowerCase();
    if (name == 'alberto valenzuela llanos') {
      const marina = 'valenzuela llanos, alberto - marina de valparaiso -ost mmbav frf ';
      if (file == '${marina}02.jpg') return const _DocumentedFamily('surdoc-51-151', 0);
      if (file == '${marina}01.jpg') return const _DocumentedFamily('surdoc-51-151', 1);
      if (file == '${marina}c-marco2.jpg') return const _DocumentedFamily('surdoc-51-151', 2);
      const paisaje = 'valenzuela llanos, alberto - paisaje -ost mmbav frf ';
      if (file == '${paisaje}02.jpg') return const _DocumentedFamily('mmbav-paisaje-frf', 0);
      if (file == '${paisaje}01.jpg') return const _DocumentedFamily('mmbav-paisaje-frf', 1);
      // Marina de 1903, Mac Kellar, 26.5 × 35 cm: no es SURDOC 51-151.
      const macMarina = 'valenzuela llanos a - marina 1903 oleo s carton 26.5x35 mk ';
      if (date == '1903' || date == 'Fecha de creación no verificada') {
        if (file == '${macMarina}f1.3.jpg') return const _DocumentedFamily('mac-kellar-marina-1903', 0);
        if (file == '${macMarina}f1.1 framed fc.jpg') return const _DocumentedFamily('mac-kellar-marina-1903', 1);
      }
      const mac = 'valenzuela llanos a - paisaje ost 28x37 mk';
      if (file == '$mac.jpg') return const _DocumentedFamily('mac-kellar-paisaje-28x37', 0);
      if (file == '$mac framed.jpg') return const _DocumentedFamily('mac-kellar-paisaje-28x37', 1);
    }
    if (name != 'vincent van gogh' ||
        (date != '1889' && date != 'Fecha de creación no verificada' &&
            !date.endsWith(' de 1889'))) return null;
    const irises = <String, int>{
      'irises by vincent van gogh in gettycenter.jpg': 0,
      'vincent van gogh - irises (1889).jpg': 1,
      'irises-vincent van gogh.jpg': 2,
      'vincent van gogh irises 1889.jpg': 3,
      'vincent van gogh - irissen (1889).jpg': 4,
      'vangoghirises2.jpg': 5,
      'vangoghirises.jpg': 6,
      'vangogh-irises 1.jpg': 7,
      'vincent van gogh – irises.jpg': 8,
      'vincent willem van gogh 126.jpg': 9,
      'van gogh - iris (schwertlilien).jpeg': 10,
    };
    final rank = irises[file];
    if (rank != null) return _DocumentedFamily('getty-90.pa.20', rank);
    const starry = <String>{
      'vincent van gogh starry night.jpg',
      'van gogh - starry night - google art project.jpg',
      'the starry night.jpg',
      'thestarrynightbyvincentvangogh.jpg',
      'vangogh-starry night ballance1.jpg',
    };
    if (starry.contains(file)) return const _DocumentedFamily('moma-79802', 0);
    return null;
  }

  String? _validSha1(dynamic raw) {
    final hash = raw?.toString().trim().toLowerCase() ?? '';
    return RegExp(r'^[0-9a-f]{40}$').hasMatch(hash) ? hash : null;
  }

  String _truncate(String value, int maxLen) {
    if (value.length <= maxLen) return value;
    return '${value.substring(0, maxLen - 1).trim()}…';
  }
}

class _DocumentedFamily {
  final String key;
  final int rank;
  const _DocumentedFamily(this.key, this.rank);
}

class _RemoteItem {
  final Artwork artwork;
  final ArtworkImage image;

  final String? sha1;
  final bool isDetail;
  final String credit;
  final bool declaredTitle;
  final String? workKey;
  final int curatorialRank;

  const _RemoteItem({required this.artwork, required this.image,
    required this.sha1, required this.isDetail, required this.credit,
    required this.declaredTitle, required this.workKey,
    required this.curatorialRank});

  String? get exactFileKey => sha1 == null ? null : jsonEncode([
    sha1, artwork.title, artwork.artistName, artwork.dateDisplay,
    isDetail, credit, image.licenseType.name, image.licenseUri,
  ]);

  String? get variantKey {
    if (isDetail || !declaredTitle || artwork.artistName == null ||
        artwork.artistName == 'Autoría no verificada' ||
        artwork.dateDisplay == null ||
        artwork.dateDisplay == 'Fecha de creación no verificada') {
      return null;
    }
    return jsonEncode([artwork.title.toLowerCase(),
      artwork.artistName!.toLowerCase(), artwork.dateDisplay]);
  }
}
