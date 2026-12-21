import 'dart:async';
import 'dart:convert';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/backend/backend_config.dart';

class AccountProfile {
  final String id;
  final String? alias;
  const AccountProfile(this.id, this.alias);
}

/// This interface intentionally exposes neither tokens nor roles/entitlements.
abstract class AccountGateway {
  Future<void> initialize();
  String? get userId;
  Stream<String?> get sessionChanges;
  Future<void> register(String email, String password);
  Future<void> confirm(String email, String code);
  Future<void> signIn(String email, String password);
  Future<void> signOut();
  Future<void> requestRecovery(String email);
  Future<void> recover(String email, String code, String password);
  Future<AccountProfile> loadProfile();
  Future<AccountProfile> saveAlias(String? alias);
}

class AccountInput {
  static bool email(String value) {
    final s = value.trim();
    return s.length <= 254 &&
        RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(s);
  }

  static bool newPassword(String value) =>
      value.runes.length >= 10 && utf8.encode(value).length <= 72;
  static bool code(String value) => RegExp(r'^\d{6}$').hasMatch(value.trim());
  static bool alias(String value) => value.trim().runes.length <= 40;
}

/// Lazily initialize the official Flutter SDK only when opening /cuenta.
/// Supabase owns session persistence and refresh. No local token copies.
class SupabaseAccountGateway implements AccountGateway {
  final BackendConfig config;
  SupabaseAccountGateway(this.config);

  Future<void>? _initializing;
  SupabaseClient? _client;
  SupabaseClient get _ready => _client ?? (throw StateError('Account unavailable'));

  @override
  Future<void> initialize() async {
    if (_client != null) return;
    if (config.status != BackendConfigStatus.ready) {
      throw StateError('Local account unavailable');
    }
    final operation = _initializing ??= _initialize();
    try {
      await operation;
    } catch (_) {
      if (identical(_initializing, operation)) _initializing = null;
      rethrow;
    }
  }

  Future<void> _initialize() async {
    await Supabase.initialize(
      url: config.normalizedUrl,
      publishableKey: config.publicKey,
      debug: false,
      authOptions: const FlutterAuthClientOptions(
        autoRefreshToken: true,
        detectSessionInUri: false,
      ),
    );
    _client = Supabase.instance.client;
  }

  @override
  String? get userId => _client?.auth.currentSession?.user.id;

  @override
  Stream<String?> get sessionChanges => _ready.auth.onAuthStateChange
      .map((event) => event.session?.user.id)
      .distinct();

  @override
  Future<void> register(String email, String password) async {
    if (!AccountInput.email(email) || !AccountInput.newPassword(password)) {
      throw const FormatException('Invalid account input');
    }
    final result = await _ready.auth.signUp(email: email.trim(), password: password);
    if (result.session != null) {
      // In this phase confirmation is mandatory. If local Auth still uses
      // its old config, do not leave a newly unverified session active.
      await signOut();
      throw StateError('Email confirmation was not required by server');
    }
  }

  @override
  Future<void> confirm(String email, String code) async {
    if (!AccountInput.email(email) || !AccountInput.code(code)) {
      throw const FormatException('Invalid code input');
    }
    final result = await _ready.auth.verifyOTP(
      email: email.trim(), token: code.trim(), type: OtpType.email,
    );
    if (result.session == null) throw StateError('No verified session');
  }

  @override
  Future<void> signIn(String email, String password) async {
    if (!AccountInput.email(email) || password.isEmpty) {
      throw const FormatException('Invalid credentials');
    }
    final result = await _ready.auth.signInWithPassword(
      email: email.trim(), password: password,
    );
    if (result.session == null) throw StateError('No session');
  }

  @override
  Future<void> signOut() async {
    if (userId != null) await _ready.auth.signOut(scope: SignOutScope.local);
    if (userId != null) throw StateError('Session not closed');
  }

  @override
  Future<void> requestRecovery(String email) async {
    if (!AccountInput.email(email)) throw const FormatException('Invalid email');
    if (userId != null) throw StateError('Sign out before recovery');
    await _ready.auth.resetPasswordForEmail(email.trim());
  }

  @override
  Future<void> recover(String email, String code, String password) async {
    if (!AccountInput.email(email) || !AccountInput.code(code) ||
        !AccountInput.newPassword(password) || userId != null) {
      throw const FormatException('Invalid recovery input');
    }
    try {
      final result = await _ready.auth.verifyOTP(
        email: email.trim(), token: code.trim(), type: OtpType.recovery,
      );
      if (result.session == null || userId != result.session!.user.id) {
        throw StateError('No verified recovery session');
      }
      await _ready.auth.updateUser(UserAttributes(password: password));
    } finally {
      // The verified recovery session is not a permanent login. Close it,
      // including when updateUser fails. Never report success if close fails.
      if (userId != null) await signOut();
    }
  }

  AccountProfile _parse(Map<String, dynamic>? row, String expected) {
    if (row == null || row['id'] != expected || userId != expected) {
      throw StateError('Profile unavailable or session changed');
    }
    final alias = row['display_name'];
    if (alias != null && alias is! String) throw const FormatException('Invalid profile');
    return AccountProfile(expected, alias as String?);
  }

  String _requireUser() => userId ?? (throw StateError('Session required'));

  @override
  Future<AccountProfile> loadProfile() async {
    final id = _requireUser();
    final row = await _ready.from('profiles')
        .select('id,display_name').eq('id', id).maybeSingle();
    return _parse(row, id);
  }

  @override
  Future<AccountProfile> saveAlias(String? alias) async {
    if (alias != null && !AccountInput.alias(alias)) {
      throw const FormatException('Invalid alias');
    }
    final id = _requireUser();
    final trimmed = alias?.trim();
    final row = await _ready.from('profiles')
        .update({'display_name': trimmed == null || trimmed.isEmpty ? null : trimmed})
        .eq('id', id).select('id,display_name').maybeSingle();
    return _parse(row, id);
  }
}
