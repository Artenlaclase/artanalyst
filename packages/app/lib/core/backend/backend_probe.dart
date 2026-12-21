import 'dart:async';

import 'package:art_analyst_shared/shared.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'backend_config.dart';

typedef IdentityReader = Future<List<Map<String, dynamic>>> Function(
  BackendConfig config,
);

const expectedIdentityCount = 35;

enum BackendProbeStatus { verified, inconsistent, unavailable, invalid }

class BackendProbeResult {
  final BackendProbeStatus status;
  final int matched;
  final int received;

  const BackendProbeResult(this.status, {this.matched = 0, this.received = 0});
}

/// No writes, no session persistence, no token refresh, no auth UI.
Future<List<Map<String, dynamic>>> readSupabaseIdentities(
  BackendConfig config,
) async {
  if (config.status != BackendConfigStatus.ready) {
    throw const FormatException('Invalid local backend configuration');
  }
  final transport = http.Client();
  SupabaseClient? client;
  try {
    client = SupabaseClient(
      config.normalizedUrl,
      config.publicKey,
      httpClient: transport,
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    return await client
        .from('artwork_identities')
        .select('app_id,slug,is_demo_featured,analysis_enabled')
        .limit(expectedIdentityCount + 1)
        .timeout(const Duration(seconds: 5));
  } finally {
    transport.close();
    // Release the per-probe SDK resources, without delaying the UI indefinitely.
    if (client != null) {
      try {
        await client.dispose().timeout(const Duration(seconds: 1));
      } catch (_) {
        // Do not expose exception payloads containing request metadata.
      }
    }
  }
}

/// Verify the complete current DEC-13 registry, including the unique demo
/// and the closed-by-default persistence state from F2.0.
BackendProbeResult validateIdentityRows(List<Map<String, dynamic>> rows) {
  final ids = <String>{};
  var matched = 0;
  for (final row in rows) {
    final id = row['app_id'];
    final slug = row['slug'];
    if (id is! String || slug is! String || !ids.add(id)) {
      continue;
    }
    if (Artwork.curatedSlugForId(id) == slug &&
        row['is_demo_featured'] == (id == 'sp01-durero-1500') &&
        row['analysis_enabled'] == false) {
      matched++;
    }
  }
  final verified =
      rows.length == expectedIdentityCount && matched == expectedIdentityCount;
  return BackendProbeResult(
    verified ? BackendProbeStatus.verified : BackendProbeStatus.inconsistent,
    matched: matched,
    received: rows.length,
  );
}

Future<BackendProbeResult> checkBackend(
  BackendConfig config, {
  IdentityReader reader = readSupabaseIdentities,
  Duration timeout = const Duration(seconds: 7),
}) async {
  if (config.status != BackendConfigStatus.ready) {
    return const BackendProbeResult(BackendProbeStatus.invalid);
  }
  try {
    final rows = await reader(config).timeout(timeout);
    return validateIdentityRows(rows);
  } catch (_) {
    // A failed or denied request does not disable the educational catalogue.
    // Never print raw SDK errors, tokens, headers or URLs.
    return const BackendProbeResult(BackendProbeStatus.unavailable);
  }
}
