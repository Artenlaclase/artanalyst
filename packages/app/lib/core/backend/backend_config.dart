import 'dart:convert';

enum BackendConfigStatus { disabled, invalid, ready }

/// Local-only development configuration. A public API key is not a secret;
/// this guard is a convenience, not authentication or authorization.
class BackendConfig {
  final String url;
  final String publicKey;

  const BackendConfig({required this.url, required this.publicKey});

  const BackendConfig.disabled() : url = '', publicKey = '';

  factory BackendConfig.fromEnvironment() => const BackendConfig(
        url: String.fromEnvironment('ANALIZA_SUPABASE_URL'),
        publicKey: String.fromEnvironment('ANALIZA_SUPABASE_PUBLIC_KEY'),
      );

  String get normalizedUrl => url.trim().replaceFirst(RegExp(r'/$'), '');

  BackendConfigStatus get status {
    if (url.trim().isEmpty && publicKey.trim().isEmpty) {
      return BackendConfigStatus.disabled;
    }
    if (!const {
          'http://127.0.0.1:54321',
          'http://localhost:54321',
        }.contains(normalizedUrl) ||
        !_isPublicKey(publicKey)) {
      return BackendConfigStatus.invalid;
    }
    return BackendConfigStatus.ready;
  }

  static bool _isPublicKey(String key) {
    if (RegExp(r'^sb_publishable_[A-Za-z0-9_-]{12,}$').hasMatch(key)) {
      return true;
    }
    // Older local stacks may expose an anon JWT. Never accept service_role.
    // The API still verifies the actual token; decoding alone proves nothing.
    final parts = key.split('.');
    if (parts.length != 3 ||
        parts.any((p) => !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(p))) {
      return false;
    }
    try {
      final payload = jsonDecode(utf8.decode(
        base64Url.decode(base64Url.normalize(parts[1])),
      ));
      return payload is Map<String, dynamic> && payload['role'] == 'anon';
    } catch (_) {
      return false;
    }
  }
}
