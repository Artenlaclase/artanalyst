import 'dart:async';
import 'dart:convert';

import 'package:art_analyst_app/core/backend/backend_config.dart';
import 'package:art_analyst_app/core/backend/backend_probe.dart';
import 'package:art_analyst_app/data/repositories/artwork_repository.dart';
import 'package:flutter_test/flutter_test.dart';

const validConfig = BackendConfig(
  url: 'http://127.0.0.1:54321',
  publicKey: 'sb_publishable_synthetic_test_only',
);

List<Map<String, dynamic>> registryFixture = [];

String testJwt(String role) {
  String segment(Object value) =>
      base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
  return '${segment({'alg': 'HS256', 'typ': 'JWT'})}.'
      '${segment({'role': role})}.syntheticSignature';
}

void main() {
  setUpAll(() async {
    final artworks =
        await ArtworkRepository(enableRemoteBackend: false).fetchArtworks();
    registryFixture = artworks
        .map((a) => <String, dynamic>{
              'app_id': a.id,
              'slug': a.effectiveSlug,
              'is_demo_featured': a.id == 'sp01-durero-1500',
              'analysis_enabled': false,
            })
        .toList();
    expect(registryFixture.length, expectedIdentityCount);
  });

  test('F2.1: disabled configuration with both defines absent', () {
    expect(const BackendConfig.disabled().status, BackendConfigStatus.disabled);
  });

  test('F2.1: only local endpoint and public key are accepted', () {
    expect(validConfig.status, BackendConfigStatus.ready);
    expect(
      const BackendConfig(
        url: 'http://localhost:54321/',
        publicKey: 'sb_publishable_synthetic_test_only',
      ).status,
      BackendConfigStatus.ready,
    );
    for (final url in [
      'https://other-project.supabase.co',
      'http://127.0.0.1:54322',
      'http://localhost:54321/other',
      'http://localhost:54321@other.example',
      ''
    ]) {
      expect(
        BackendConfig(url: url, publicKey: validConfig.publicKey).status,
        BackendConfigStatus.invalid,
      );
    }
  });

  test('F2.1: incomplete, malformed and privileged keys are rejected', () {
    for (final key in ['', 'abc', 'sb_secret_synthetic_test', testJwt('service_role')]) {
      expect(
        BackendConfig(url: validConfig.url, publicKey: key).status,
        BackendConfigStatus.invalid,
      );
    }
    expect(
      BackendConfig(url: validConfig.url, publicKey: testJwt('anon')).status,
      BackendConfigStatus.ready,
    );
  });

  test('F2.1: 35 exact DEC-13 identities and demo pass in any order', () {
    final result = validateIdentityRows(registryFixture.reversed.toList());
    expect(result.status, BackendProbeStatus.verified);
    expect(result.matched, 35);
    expect(result.received, 35);
  });

  test('F2.1: missing or extra identity is not success', () {
    expect(validateIdentityRows(registryFixture.take(34).toList()).status,
        BackendProbeStatus.inconsistent);
    expect(validateIdentityRows([...registryFixture, registryFixture.first]).status,
        BackendProbeStatus.inconsistent);
    expect(validateIdentityRows([]).status, BackendProbeStatus.inconsistent);
  });

  test('F2.1: duplicate or wrong slug cannot be accepted by count alone', () {
    final duplicate = [...registryFixture.skip(1), registryFixture[1]];
    expect(validateIdentityRows(duplicate).status, BackendProbeStatus.inconsistent);
    final wrongSlug = [
      {...registryFixture.first, 'slug': 'wrong-slug'},
      ...registryFixture.skip(1),
    ];
    expect(validateIdentityRows(wrongSlug).matched, 34);
    expect(validateIdentityRows(wrongSlug).status, BackendProbeStatus.inconsistent);
  });

  test('F2.1: invalid types, demo flag and enabled writes are detected', () {
    for (final patch in [
      {'app_id': 0},
      {'is_demo_featured': 'false'},
      {'is_demo_featured': !(registryFixture.first['is_demo_featured'] as bool)},
      {'analysis_enabled': true},
    ]) {
      final changed = [
        {...registryFixture.first, ...patch},
        ...registryFixture.skip(1),
      ];
      expect(validateIdentityRows(changed).status, BackendProbeStatus.inconsistent);
    }
  });

  test('F2.1: disabled or invalid configuration never sends requests', () async {
    var calls = 0;
    Future<List<Map<String, dynamic>>> reader(BackendConfig _) async {
      calls++;
      return registryFixture;
    }
    for (final config in [
      const BackendConfig.disabled(),
      const BackendConfig(url: 'invalid', publicKey: 'x'),
    ]) {
      expect((await checkBackend(config, reader: reader)).status,
          BackendProbeStatus.invalid);
    }
    expect(calls, 0);
  });

  test('F2.1: real reader boundary verifies only successful responses', () async {
    final result =
        await checkBackend(validConfig, reader: (_) async => registryFixture);
    expect(result.status, BackendProbeStatus.verified);
  });

  test('F2.1: inaccessible database fails without propagating details', () async {
    final result = await checkBackend(
      validConfig,
      reader: (_) async => throw StateError('synthetic request failure'),
    );
    expect(result.status, BackendProbeStatus.unavailable);
  });

  test('F2.1: connection timeout leaves the local catalogue independent', () async {
    final pending = Completer<List<Map<String, dynamic>>>();
    final result = await checkBackend(
      validConfig,
      reader: (_) => pending.future,
      timeout: const Duration(milliseconds: 10),
    );
    expect(result.status, BackendProbeStatus.unavailable);
    pending.complete(registryFixture);
  });
}
