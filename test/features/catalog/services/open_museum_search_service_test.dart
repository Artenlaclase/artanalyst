import 'dart:convert';
import 'dart:io';

import 'package:art_analyst_app/data/services/open_museum_search_service.dart';
import 'package:art_analyst_shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

const cc0 = 'https://creativecommons.org/publicdomain/zero/1.0/';
const pdm = 'https://creativecommons.org/publicdomain/mark/1.0/';

Map<String, dynamic> page({
  String uri = cc0,
  String label = 'CC0',
  String usage = 'Creative Commons CC0 License',
  String code = 'cc-zero',
  String copyrighted = 'False',
  String restrictions = '',
  String attributionRequired = 'false',
  String categories = '',
  String categorySource = 'commons-categories',
}) {
  return {
    'pageid': 42,
    'title': 'File:Example painting.jpg',
    'imageinfo': [
      {
        'mime': 'image/jpeg',
        'width': 1000,
        'height': 800,
        'thumburl': 'https://upload.wikimedia.org/example.jpg',
        'descriptionurl': 'https://commons.wikimedia.org/wiki/File:Example.jpg',
        'extmetadata': <String, dynamic>{
          'LicenseUrl': {'value': uri},
          'LicenseShortName': {'value': label},
          'UsageTerms': {'value': usage},
          'License': {'value': code},
          'Copyrighted': {'value': copyrighted},
          'Restrictions': {'value': restrictions},
          'AttributionRequired': {'value': attributionRequired},
          'Categories': {'value': categories, 'source': categorySource},
          'Credit': {'value': 'Colección de prueba'},
        },
      },
    ],
  };
}

OpenMuseumSearchService service(Map<String, dynamic> item) =>
    OpenMuseumSearchService(get: (uri) async {
      expect(uri.host, 'commons.wikimedia.org');
      return http.Response(jsonEncode({'query': {'pages': {'42': item}}}), 200,
          headers: {'content-type': 'application/json; charset=utf-8'});
    });

void main() {
  test('CC0 acreditado usa resultado canónico y conserva crédito', () async {
    final result = await service(page()).search(query: 'Arte');
    final image = result.images['live-wiki-42']!;
    expect(result.artworks, hasLength(1));
    expect(result.publicDomainCount, 1);
    expect(image.licenseType, LicenseType.cc0);
    expect(image.licenseUri, cc0);
    expect(image.semaphoreColor, LicenseSemaphore.green);
    expect(image.attributionText, contains('Colección de prueba'));
  });

  test('PDM universal con Copyrighted false se admite', () async {
    final result = await service(page(uri: pdm, label: 'Public domain',
      usage: 'Public domain', code: 'pd')).search(query: 'Arte');
    expect(result.images['live-wiki-42']?.licenseType, LicenseType.publicDomainMark);
  });

  final rejected = <String, Map<String, dynamic>>{
    'sin URI': page(uri: ''),
    'URI impostora': page(uri: 'https://creativecommons.org.example.com/publicdomain/zero/1.0/'),
    'CC BY-SA en agregador': page(uri: 'https://creativecommons.org/licenses/by-sa/4.0/',
      label: 'CC BY-SA 4.0', usage: 'CC BY-SA 4.0', code: 'CC_BY_SA'),
    'uso contradictorio': page(usage: 'CC BY-NC 4.0'),
    'código territorial': page(code: 'pd-us'),
    'copyright declarado': page(copyrighted: 'True'),
    'restricción explícita': page(restrictions: 'restriction-personality'),
    'atribución contradictoria': page(attributionRequired: 'true'),
    'PDM sin declaración de copyright': page(uri: pdm, label: 'Public domain',
      usage: 'Public domain', code: 'pd', copyrighted: ''),
  };
  for (final entry in rejected.entries) {
    test('No publica ${entry.key}', () async {
      final result = await service(entry.value).search(query: 'Arte', onlyPublicDomain: false);
      expect(result.artworks, isEmpty);
      expect(result.images, isEmpty);
      expect(result.publicDomainCount, 0);
    });
  }

  // Regresión B2.1: respuestas reales obtenidas por el titular el 13/12/2026.
  test('Los 24 registros reales con CC-PD-Mark y sin LicenseUrl son elegibles', () async {
    final raw = await File('test/features/catalog/services/fixtures/'
        'wikimedia_valenzuela_puelma.json').readAsString();
    final data = jsonDecode(raw) as Map<String, dynamic>;
    final pages = data['query']['pages'] as Map<String, dynamic>;
    expect(pages, hasLength(24));
    // Verificar cada registro antes del límite y la deduplicación por título.
    for (final entry in pages.entries) {
      final item = entry.value as Map<String, dynamic>;
      final result = await service(item).search(query: 'Alfredo Valenzuela Puelma');
      expect(result.artworks, hasLength(1), reason: entry.key);
      final image = result.images['live-wiki-${entry.key}']!;
      expect(image.licenseType, LicenseType.publicDomainMark);
      expect(image.licenseUri, pdm);
      expect(image.semaphoreColor, LicenseSemaphore.green);
      expect(image.attributionText, contains('CC-PD-Mark'));
    }
    // La respuesta agrupada conserva el funcionamiento habitual del buscador.
    final sut = OpenMuseumSearchService(get: (_) async => http.Response(
      raw, 200, headers: {'content-type': 'application/json; charset=utf-8'}));
    final result = await sut.search(query: 'Alfredo Valenzuela Puelma', limit: 24);
    expect(result.artworks, isNotEmpty);
    expect(result.images, contains('live-wiki-10660429'));
    expect(result.images, contains('live-wiki-14670166'));
    expect(result.publicDomainCount, result.artworks.length);
  });

  test('PDM con nombre completo de Creative Commons se reconoce', () async {
    final result = await service(page(uri: pdm,
      label: 'Creative Commons Public Domain Mark 1.0',
      usage: 'Public domain', code: 'pd')).search(query: 'Arte');
    expect(result.images['live-wiki-42']?.licenseType, LicenseType.publicDomainMark);
  });

  Map<String, dynamic> categoryPage({String uri = '', String label = 'Public domain',
    String usage = 'Public domain', String code = 'pd', String copyrighted = 'False',
    String attribution = 'false', String restrictions = '', String categories = 'CC-PD-Mark',
    String categorySource = 'commons-categories'}) => page(uri: uri, label: label,
      usage: usage, code: code, copyrighted: copyrighted, attributionRequired: attribution,
      restrictions: restrictions, categories: categories, categorySource: categorySource);

  final categoryRejected = <String, Map<String, dynamic>>{
    'sin marca PDM': categoryPage(categories: 'PD-old-100-expired'),
    'categoría parecida pero no exacta': categoryPage(categories: 'Not-CC-PD-Mark'),
    'procedencia de categoría no acreditada': categoryPage(categorySource: 'other'),
    'código territorial junto a PDM': categoryPage(code: 'pd-us'),
    'uso contradictorio junto a PDM': categoryPage(usage: 'CC BY-NC 4.0'),
    'copyright desconocido junto a PDM': categoryPage(copyrighted: ''),
    'copyright declarado junto a PDM': categoryPage(copyrighted: 'True'),
    'atribución requerida junto a PDM': categoryPage(attribution: 'true'),
    'restricción junto a PDM': categoryPage(restrictions: 'restriction-personality'),
    'URI explícita impostora junto a PDM': categoryPage(uri: 'https://example.org/pdm'),
  };
  for (final entry in categoryRejected.entries) {
    test('La marca no permite publicar ${entry.key}', () async {
      final result = await service(entry.value).search(query: 'Arte');
      expect(result.artworks, isEmpty);
      expect(result.images, isEmpty);
    });
  }

  test('V&A suspendido: sin llamada HTTP', () async {
    var calls = 0;
    final sut = OpenMuseumSearchService(get: (_) async {
      calls++;
      return http.Response('{}', 200);
    });
    final result = await sut.search(query: 'Durero', sourceFilter: 'vam');
    expect(calls, 0);
    expect(result.artworks, isEmpty);
  });

  test('B2.3A: títulos españoles y fechas de creación de registros reales', () async {
    final raw = await File('test/features/catalog/services/fixtures/'
        'wikimedia_valenzuela_puelma.json').readAsString();
    final pages = (jsonDecode(raw)['query']['pages'] as Map<String, dynamic>);
    Future<Artwork> artwork(String id) async => (await service(
        pages[id] as Map<String, dynamic>).search(query: 'Alfredo Valenzuela Puelma')).artworks.single;
    final son = await artwork('14670166');
    expect(son.title, 'Mi hijo Rafael');
    expect(son.dateDisplay, '1899');
    final lesson = await artwork('47645657');
    expect(lesson.title, 'Lección de geografía');
    expect(lesson.dateDisplay, '1883');
    expect((await artwork('19500249')).title, 'Bandolero');
    expect((await artwork('14670134')).title, 'Paisaje');
    expect((await artwork('14670176')).title, 'Sevillana');
  });

  test('B2.3A: fecha fotográfica y fecha desconocida no se muestran como creación', () async {
    final raw = await File('test/features/catalog/services/fixtures/'
        'wikimedia_valenzuela_puelma.json').readAsString();
    final pages = jsonDecode(raw)['query']['pages'] as Map<String, dynamic>;
    for (final id in ['14670157', '14670134', '10660429', '11048299']) {
      final result = await service(pages[id] as Map<String, dynamic>).search(query: 'Arte');
      expect(result.artworks.single.dateDisplay, 'Fecha de creación no verificada');
    }
    final item = page();
    final ext = item['imageinfo'][0]['extmetadata'] as Map<String, dynamic>;
    ext['DateTimeOriginal'] = {'value': '2020:01:01 10:20:30', 'source': 'exif'};
    expect((await service(item).search(query: 'Arte')).artworks.single.dateDisplay,
        'Fecha de creación no verificada');
  });

  test('B2.3A: conserva intervalos y alternativas de fecha', () async {
    final raw = await File('test/features/catalog/services/fixtures/'
        'wikimedia_valenzuela_puelma.json').readAsString();
    final pages = jsonDecode(raw)['query']['pages'] as Map<String, dynamic>;
    final result = await service(pages['71824149'] as Map<String, dynamic>).search(query: 'Arte');
    expect(result.artworks.single.dateDisplay, '1885–1887 o 1895–1898');
  });

  test('B2.3A: título visible sin etiquetas ocultas; no inventa traducciones', () async {
    final item = page();
    final ext = item['imageinfo'][0]['extmetadata'] as Map<String, dynamic>;
    ext['ObjectName'] = {'value': '<div><i>Landscape</i><div style="display: none;">'
        'label QS:Lfr,"Paysage"<div style="display:none">interno</div></div></div>'};
    final result = await service(item).search(query: 'Arte');
    expect(result.artworks.single.title, 'Landscape');
  });

  test('B2.3A: normalizar título no elimina obras con claves previas distintas', () async {
    final a = page();
    final b = page()..['pageid'] = 43;
    final aExt = a['imageinfo'][0]['extmetadata'] as Map<String, dynamic>;
    final bExt = b['imageinfo'][0]['extmetadata'] as Map<String, dynamic>;
    aExt['ObjectName'] = {'value': '<div lang="es">Paisaje</div><div style="display:none">label QS:Len,"Landscape A"</div>'};
    bExt['ObjectName'] = {'value': '<div lang="es">Paisaje</div><div style="display:none">label QS:Len,"Landscape B"</div>'};
    final sut = OpenMuseumSearchService(get: (_) async => http.Response(
        jsonEncode({'query': {'pages': {'42': a, '43': b}}}), 200,
        headers: {'content-type': 'application/json; charset=utf-8'}));
    final result = await sut.search(query: 'Arte');
    expect(result.artworks, hasLength(2));
    expect(result.artworks.map((a) => a.title), everyElement('Paisaje'));
  });


  Map<String, dynamic> candidate(int id, {String title = 'Paisaje',
      String? artist = 'Artista de prueba', String? artistSource = 'commons-desc-page',
      String? hash, String? fileTitle, String credit = 'Colección de prueba'}) {
    final item = page()..['pageid'] = id;
    item['title'] = fileTitle ?? 'File:Example $id.jpg';
    final info = item['imageinfo'][0] as Map<String, dynamic>;
    final ext = info['extmetadata'] as Map<String, dynamic>;
    info['descriptionurl'] = 'https://commons.wikimedia.org/wiki/File:Example_$id.jpg';
    info['thumburl'] = 'https://upload.wikimedia.org/example_$id.jpg';
    if (hash != null) info['sha1'] = hash;
    ext['ObjectName'] = {'value': title, 'source': 'commons-desc-page'};
    if (artist != null) ext['Artist'] = {'value': artist, 'source': artistSource};
    ext['Credit'] = {'value': credit};
    ext['DateTimeOriginal'] = {'value': '1890<div style="display:none">date QS:P571,+1890-00-00T00:00:00Z/9</div>', 'source': 'commons-desc-page'};
    return item;
  }

  OpenMuseumSearchService collection(List<Map<String, dynamic>> items) =>
      OpenMuseumSearchService(get: (uri) async {
        expect(uri.queryParameters['iiprop'], contains('sha1'));
        return http.Response(jsonEncode({'query': {'pages': {
          for (var i = 0; i < items.length; i++) '$i': items[i],
        }}}), 200, headers: {'content-type': 'application/json; charset=utf-8'});
      });

  test('B2.3B: mismo título no elimina registros con archivos diferentes', () async {
    final result = await collection([candidate(42), candidate(43),
      candidate(44, artist: 'Otro artista')]).search(query: 'Paisajes');
    expect(result.artworks, hasLength(3));
    expect(result.images, hasLength(3));
    expect(result.artworks.where((a) => a.department == 'Posible variante'), hasLength(2));
    expect(result.artworks.singleWhere((a) => a.externalId == '44').department, 'Museo Abierto');
  });

  test('B2.3B: SHA-1 idéntico y datos compatibles deduplica antes del límite', () async {
    final hash = List.filled(40, 'a').join();
    final result = await collection([candidate(42, hash: hash),
      candidate(43, hash: hash), candidate(44, title: 'Otro paisaje')])
        .search(query: 'Paisajes', limit: 2);
    expect(result.artworks, hasLength(2));
    expect(result.artworks.map((a) => a.title), containsAll(['Paisaje', 'Otro paisaje']));
    expect(result.publicDomainCount, 2);
    expect(result.images, hasLength(2));
  });

  test('B2.3B: hash idéntico con discrepancias de autor o crédito no se fusiona', () async {
    final hash = List.filled(40, 'b').join();
    final result = await collection([candidate(42, hash: hash),
      candidate(43, hash: hash, artist: 'Otro artista'),
      candidate(44, hash: hash, credit: 'Otro crédito')]).search(query: 'Paisajes');
    expect(result.artworks, hasLength(3));
  });

  test('B2.3B: no inventa autor a partir de consulta, EXIF o nombre de archivo', () async {
    final result = await collection([
      candidate(42, artist: null, fileTitle: 'File:Van Gogh - Paisaje.jpg'),
      candidate(43, artist: 'Fotógrafo', artistSource: 'exif'),
      candidate(44, artist: 'Unknown artist'),
    ]).search(query: 'Van Gogh');
    expect(result.artworks, hasLength(3));
    expect(result.artworks.map((a) => a.artistName), everyElement('Autoría no verificada'));
  });

  test('B2.3B: conserva atribución explícita y señala detalles sin fusionarlos', () async {
    final result = await collection([
      candidate(42, artist: 'Atribuido a Pedro Lira'),
      candidate(43, artist: 'Atribuido a Pedro Lira', fileTitle: 'File:Paisaje -detalle.jpg'),
    ]).search(query: 'Pedro Lira');
    expect(result.artworks, hasLength(2));
    expect(result.artworks.map((a) => a.artistName), everyElement('Atribuido a Pedro Lira'));
    expect(result.artworks.singleWhere((a) => a.externalId == '43').department, 'Detalle declarado');
    expect(result.artworks.singleWhere((a) => a.externalId == '42').department, 'Museo Abierto');
  });

  test('B2.3B: fixture real conserva 24 registros y reconoce detalles y posibles variantes', () async {
    final raw = await File('test/features/catalog/services/fixtures/'
        'wikimedia_valenzuela_puelma.json').readAsString();
    final pages = jsonDecode(raw)['query']['pages'] as Map<String, dynamic>;
    final result = await collection(pages.values.cast<Map<String, dynamic>>().toList())
        .search(query: 'Alfredo Valenzuela Puelma', limit: 24);
    expect(result.artworks, hasLength(24));
    expect(result.images, hasLength(24));
    expect(result.publicDomainCount, 24);
    Artwork byId(String id) => result.artworks.singleWhere((a) => a.externalId == id);
    expect(byId('33392119').department, 'Detalle declarado');
    expect(byId('33391556').department, 'Detalle declarado');
    expect(byId('71824149').department, 'Posible variante');
    expect(byId('71824153').department, 'Posible variante');
    expect(byId('14670134').artistName, 'Alfredo Valenzuela Puelma');
  });

  test('B2.3B: una copia con licencia rechazada no se incorpora aunque comparta hash', () async {
    final hash = List.filled(40, 'c').join();
    final invalid = candidate(43, hash: hash);
    final ext = invalid['imageinfo'][0]['extmetadata'] as Map<String, dynamic>;
    ext['Restrictions'] = {'value': 'restriction-personality'};
    final result = await collection([invalid, candidate(42, hash: hash)]).search(query: 'Arte');
    expect(result.artworks.single.externalId, '42');
    expect(result.images, hasLength(1));
  });

  Map<String, dynamic> visualCase(int id, String file, String title,
      String artist, {String? date}) {
    final item = candidate(id, fileTitle: 'File:$file', title: title, artist: artist);
    final info = item['imageinfo'][0] as Map<String, dynamic>;
    final ext = info['extmetadata'] as Map<String, dynamic>;
    if (date == null) {
      ext.remove('DateTimeOriginal');
    } else {
      ext['DateTimeOriginal'] = {
        'value': '$date<div style="display:none">date QS:P571,+$date-00-00T00:00:00Z/9</div>',
        'source': 'commons-desc-page',
      };
    }
    return item;
  }

  const llanos = 'Alberto Valenzuela Llanos';
  const vanGogh = 'Vincent van Gogh';
  const marina = 'Valenzuela Llanos, Alberto - Marina de Valparaiso -ost MMBAV fRF ';
  const paisaje = 'Valenzuela LLanos, Alberto - Paisaje -ost MMBAV fRF ';

  test('B2.3B.2: marina agrupa inventario 51-151 y prioriza sin marco', () async {
    final result = await collection([
      visualCase(42, '${marina}c-marco2.jpg', 'Marina de Valparaíso', llanos),
      visualCase(43, '${marina}02.jpg', 'Marina de Valparaíso', llanos),
      visualCase(44, '${marina}01.jpg', 'Marina de Valparaíso', llanos),
    ]).search(query: llanos);
    expect(result.artworks.single.externalId, '43');
    expect(result.artworks.single.department, 'Reproducciones agrupadas');
    expect(result.images.keys, ['live-wiki-43']);
  });

  test('B2.3B.2: paisaje sin fecha agrupa fotos registradas, no otros paisajes', () async {
    final result = await collection([
      visualCase(42, '${paisaje}01.jpg', 'Paisaje', llanos),
      visualCase(43, '${paisaje}02.jpg', 'Paisaje', llanos),
      visualCase(44, 'Otro paisaje.jpg', 'Paisaje', llanos),
      visualCase(45, 'Valenzuela Llanos A - Paisaje ost 28x37 MK framed.jpg', 'Paisaje', llanos),
      visualCase(46, 'Valenzuela Llanos A - Paisaje ost 28x37 MK.jpg', 'Paisaje', llanos),
    ]).search(query: llanos);
    expect(result.artworks.map((a) => a.externalId), unorderedEquals(['43','44','46']));
  });

  test('B2.3B.2: Irises y Lirios del Getty se agrupan sin fusionar jarrón de 1890', () async {
    final result = await collection([
      visualCase(42, 'Irises-Vincent van Gogh.jpg', 'Irises', vanGogh, date: '1889'),
      visualCase(43, 'Irises by Vincent Van Gogh in GettyCenter.jpg', 'Lirios', vanGogh),
      visualCase(44, 'Irises in vase 1890.jpg', 'Irises', vanGogh, date: '1890'),
    ]).search(query: vanGogh);
    expect(result.artworks.map((a) => a.externalId), unorderedEquals(['43','44']));
    expect(result.publicDomainCount, 2);
  });

  test('B2.3B.2: noche estrellada utiliza ficha local propia aun sin archivo exacto remoto', () async {
    final result = await collection([
      visualCase(42, 'The Starry Night.jpg', 'The Starry Night', vanGogh, date: '1889'),
      visualCase(43, 'Van Gogh - Starry Night - Google Art Project.jpg', 'The Starry Night', vanGogh),
      visualCase(44, 'Starry Night Over the Rhone.jpg', 'Starry Night Over the Rhone', vanGogh),
    ]).search(query: vanGogh);
    const id = 'a1100000-0000-0000-0000-000000000011';
    expect(result.artworks.map((a) => a.id), unorderedEquals([id,'live-wiki-44']));
    expect(result.images[id]!.imageUrl, 'assets/images/starry_night.jpg');
    expect(result.images[id]!.licenseType, LicenseType.publicDomainMark);
    expect(result.images[id]!.attributionText, contains('Amandajm'));
    expect(result.publicDomainCount, 2);
  });

  test('B2.3B.2: familia rechazada no activa sustitución local ni altera licencia', () async {
    final item = visualCase(42, 'The Starry Night.jpg', 'The Starry Night', vanGogh, date: '1889');
    final ext = item['imageinfo'][0]['extmetadata'] as Map<String, dynamic>;
    ext['Restrictions'] = {'value': 'restriction-personality'};
    final result = await collection([item]).search(query: vanGogh);
    expect(result.artworks, isEmpty);
  });

  test('B2.3B.2: miniatura y original del mismo archivo tienen respaldo acotado', () async {
    final item = candidate(42);
    final info = item['imageinfo'][0] as Map<String, dynamic>;
    info['url'] = 'https://upload.wikimedia.org/original.jpg';
    info['size'] = 1000000;
    final result = await collection([item]).search(query: 'Arte');
    expect(result.images['live-wiki-42']!.imageUrl, info['url']);
    expect(result.images['live-wiki-42']!.thumbnailUrl, info['thumburl']);
    info['size'] = 100000000;
    final large = await collection([item]).search(query: 'Arte');
    expect(large.images['live-wiki-42']!.imageUrl, info['thumburl']);
  });

  // B2.3-B.3: payload real entregado por el titular el 14/12/2026.
  Future<Map<String, dynamic>> vanGoghPages() async {
    final raw = await File('test/features/catalog/services/fixtures/'
        'wikimedia_van_gogh.json').readAsString();
    return jsonDecode(raw)['query']['pages'] as Map<String, dynamic>;
  }

  test('B2.3B.3: fecha real con mes P571 conserva precisión en español', () async {
    final pages = await vanGoghPages();
    final result = await service(pages['23905070'] as Map<String, dynamic>)
        .search(query: vanGogh);
    expect(result.artworks.single.dateDisplay, 'mayo de 1889');
    expect(result.artworks.single.title, 'Lirios');
  });

  test('B2.3B.3: dos reproducciones reales Getty y jarrón 1890 permanecen como dos obras', () async {
    final pages = await vanGoghPages();
    final result = await collection([
      for (final id in ['22175016', '23905070', '10038'])
        pages[id] as Map<String, dynamic>,
    ]).search(query: vanGogh);
    expect(result.artworks.map((a) => a.externalId), unorderedEquals(['23905070', '10038']));
    final garden = result.artworks.singleWhere((a) => a.externalId == '23905070');
    final vase = result.artworks.singleWhere((a) => a.externalId == '10038');
    expect(garden.department, 'Reproducciones agrupadas');
    expect(garden.dateDisplay, 'mayo de 1889');
    expect(vase.dateDisplay, '1890');
    expect(vase.title, 'Lirios en jarrón (fondo amarillo)');
    expect(result.images['live-wiki-23905070']!.attributionText, contains('Getty'));
    expect(result.publicDomainCount, 2);
  });

  test('B2.3B.3: fecha del Getty documentada cuando falta fecha de un miembro identificado', () async {
    final item = visualCase(42, 'Irises by Vincent Van Gogh in GettyCenter.jpg', 'Lirios', vanGogh);
    final result = await collection([item]).search(query: vanGogh);
    expect(result.artworks.single.dateDisplay, '1889');
    expect(result.artworks.single.description, contains('90.PA.20'));
    final unrelated = visualCase(43, 'Other Irises.jpg', 'Irises', vanGogh);
    final unknown = await collection([unrelated]).search(query: vanGogh);
    expect(unknown.artworks.single.dateDisplay, 'Fecha de creación no verificada');
  });

  test('B2.3B.3: Marina Mac Kellar sin marco no se fusiona con Marina de Valparaíso', () async {
    const mac = 'Valenzuela Llanos A - Marina 1903 oleo s carton 26.5x35 MK ';
    final result = await collection([
      visualCase(42, '${mac}f1.1 framed fc.jpg', 'Marina', llanos, date: '1903'),
      visualCase(43, '${mac}f1.3.jpg', 'Marina', llanos, date: '1903'),
      visualCase(44, '${marina}02.jpg', 'Marina de Valparaíso', llanos),
      visualCase(45, 'Otra marina.jpg', 'Marina', llanos, date: '1903'),
    ]).search(query: llanos);
    expect(result.artworks.map((a) => a.externalId), unorderedEquals(['43','44','45']));
    expect(result.artworks.singleWhere((a) => a.externalId == '43').department, 'Reproducciones agrupadas');
  });

  test('B2.3B.3: una versión sin marco rechazada no reemplaza la elegible', () async {
    const mac = 'Valenzuela Llanos A - Marina 1903 oleo s carton 26.5x35 MK ';
    final invalid = visualCase(43, '${mac}f1.3.jpg', 'Marina', llanos, date: '1903');
    final ext = invalid['imageinfo'][0]['extmetadata'] as Map<String, dynamic>;
    ext['Restrictions'] = {'value': 'restriction-personality'};
    final result = await collection([
      visualCase(42, '${mac}f1.1 framed fc.jpg', 'Marina', llanos, date: '1903'),
      invalid,
    ]).search(query: llanos);
    expect(result.artworks.single.externalId, '42');
  });

  test('B2.3B.3: fecha con mes sin P571 o EXIF no se acepta', () async {
    final item = candidate(42);
    final ext = item['imageinfo'][0]['extmetadata'] as Map<String, dynamic>;
    ext['DateTimeOriginal'] = {'value': 'May 1889', 'source': 'commons-desc-page'};
    expect((await service(item).search(query: 'Arte')).artworks.single.dateDisplay,
        'Fecha de creación no verificada');
    ext['DateTimeOriginal'] = {'value': 'May 1889 date QS:P571,+1889-05-00T00:00:00Z/10', 'source': 'exif'};
    expect((await service(item).search(query: 'Arte')).artworks.single.dateDisplay,
        'Fecha de creación no verificada');
  });

  test('B2.3B.3: dos archivos reales de noche estrellada usan JPEG local y Ródano sigue separado', () async {
    final pages = await vanGoghPages();
    final result = await collection([
      for (final id in ['4603625', '25498286', '21856227'])
        pages[id] as Map<String, dynamic>,
    ]).search(query: vanGogh);
    const local = 'a1100000-0000-0000-0000-000000000011';
    expect(result.artworks.map((a) => a.id), unorderedEquals([local,'live-wiki-21856227']));
    expect(result.images[local]!.imageUrl, 'assets/images/starry_night.jpg');
    expect(result.images[local]!.attributionText, contains('Amandajm'));
  });
}
