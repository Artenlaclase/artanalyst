import 'dart:convert';
import 'dart:io';
import 'package:art_analyst_app/data/services/open_museum_search_service.dart';
import 'package:art_analyst_shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

const pageId = '75999961';
Map<String, dynamic> fixture() => jsonDecode(File(
    'test/features/catalog/services/fixtures/wikimedia_van_gogh.json'
).readAsStringSync()) as Map<String, dynamic>;
http.Response response(Map<String, dynamic> data) => http.Response(
    jsonEncode(data), 200, headers: {'content-type': 'application/json; charset=utf-8'});

void main() {
  test('DEC-13: consulta directa Wikimedia por pageid, con atribución', () async {
    Uri? request;
    final service = OpenMuseumSearchService(get: (uri) async {
      request = uri;
      return response(fixture());
    });
    final result = await service.fetchWikimediaById(pageId);
    expect(request?.host, 'commons.wikimedia.org');
    expect(request?.queryParameters['pageids'], pageId);
    expect(request?.queryParameters.containsKey('generator'), isFalse);
    expect(result.artworks.single.id, 'live-wiki-$pageId');
    expect(Artwork.wikiPageIdForRoute(result.artworks.single.effectiveSlug), pageId);
    final image = result.images['live-wiki-$pageId']!;
    expect(image.canDisplayDirectly, isTrue);
    expect(image.semaphoreColor, LicenseSemaphore.green);
    expect(image.attributionText, isNotEmpty);
  });

  test('DEC-13: no sustituye una obra por otro resultado ni consulta IDs inválidos', () async {
    var requests = 0;
    final service = OpenMuseumSearchService(get: (_) async {
      requests++;
      return response(fixture());
    });
    expect((await service.fetchWikimediaById('9')).artworks, isEmpty);
    expect((await service.fetchWikimediaById('0')).artworks, isEmpty);
    expect((await service.fetchWikimediaById('abc')).artworks, isEmpty);
    expect(requests, 1);
  });

  test('DEC-13: una reproducción con derechos no acreditados no se abre', () async {
    final data = fixture();
    final page = data['query']['pages'][pageId];
    final ext = page['imageinfo'][0]['extmetadata'] as Map<String, dynamic>;
    ext['LicenseShortName'] = {'value': 'All rights reserved'};
    ext['UsageTerms'] = {'value': 'All rights reserved'};
    ext['License'] = {'value': 'copyrighted'};
    ext['Copyrighted'] = {'value': 'true'};
    ext['LicenseUrl'] = {'value': 'https://example.invalid/restricted'};
    final service = OpenMuseumSearchService(get: (_) async => response(data));
    final result = await service.fetchWikimediaById(pageId);
    expect(result.artworks, isEmpty);
    expect(result.images, isEmpty);
  });
}
