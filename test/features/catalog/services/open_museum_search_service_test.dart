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
        'extmetadata': {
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

}
