import 'dart:convert';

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
          'Credit': {'value': 'Colección de prueba'},
        },
      },
    ],
  };
}

OpenMuseumSearchService service(Map<String, dynamic> item) =>
    OpenMuseumSearchService(get: (uri) async {
      expect(uri.host, 'commons.wikimedia.org');
      return http.Response(jsonEncode({'query': {'pages': {'42': item}}}), 200);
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
}
