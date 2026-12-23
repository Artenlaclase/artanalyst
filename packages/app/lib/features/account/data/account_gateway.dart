import 'dart:async';
import 'dart:convert';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/backend/backend_config.dart';
import 'teacher_access_gateway.dart';
import 'patron_gateway.dart';
import 'access_resolver.dart';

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

/// Initialize the official Flutter SDK only for the enabled local environment.
/// Supabase owns session persistence and refresh. No local token copies.
class SupabaseAccountGateway implements AccountGateway, TeacherAccessGateway, PatronGateway, AccessReadGateway {
  final BackendConfig config;
  SupabaseAccountGateway(this.config);

  // The global local-account navigation remains usable during network work.
  // Refuse concurrent identity mutations rather than replacing another session.
  bool _authMutationInFlight = false;
  Future<T> _withAuthMutation<T>(Future<T> Function() work) async {
    if (_authMutationInFlight) throw StateError('Another session operation is running');
    _authMutationInFlight = true;
    try { return await work(); }
    finally { _authMutationInFlight = false; }
  }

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
  Future<void> register(String email, String password) => _withAuthMutation(() async {
    if (userId != null) throw StateError('Sign out before changing identity');
    if (!AccountInput.email(email) || !AccountInput.newPassword(password)) {
      throw const FormatException('Invalid account input');
    }
    final result = await _ready.auth.signUp(email: email.trim(), password: password);
    if (result.session != null) {
      // In this phase confirmation is mandatory. If local Auth still uses
      // its old config, do not leave a newly unverified session active.
      await _signOutInternal();
      throw StateError('Email confirmation was not required by server');
    }
  });

  @override
  Future<void> confirm(String email, String code) => _withAuthMutation(() async {
    if (userId != null) throw StateError('Sign out before changing identity');
    if (!AccountInput.email(email) || !AccountInput.code(code)) {
      throw const FormatException('Invalid code input');
    }
    final result = await _ready.auth.verifyOTP(
      email: email.trim(), token: code.trim(), type: OtpType.email,
    );
    if (result.session == null) throw StateError('No verified session');
  });

  @override
  Future<void> signIn(String email, String password) => _withAuthMutation(() async {
    if (userId != null) throw StateError('Sign out before changing identity');
    if (!AccountInput.email(email) || password.isEmpty) {
      throw const FormatException('Invalid credentials');
    }
    final result = await _ready.auth.signInWithPassword(
      email: email.trim(), password: password,
    );
    if (result.session == null) throw StateError('No session');
  });

  @override
  Future<void> signOut() => _withAuthMutation(_signOutInternal);

  Future<void> _signOutInternal() async {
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
  Future<void> recover(String email, String code, String password) => _withAuthMutation(() async {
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
      if (userId != null) await _signOutInternal();
    }
  });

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

  @override
  bool get isAnonymous => _client?.auth.currentSession?.user.isAnonymous == true;

  String _requireAnonymous() {
    final id = _requireUser();
    if (!isAnonymous) throw StateError('Student session required');
    return id;
  }

  void _ensureSameUser(String id, {required bool anonymous}) {
    if (userId != id || isAnonymous != anonymous) {
      throw StateError('Session changed');
    }
  }

  @override
  Future<StudentAccess> loadStudentAccess() async {
    final id = _requireAnonymous();
    final profile = await loadProfile();
    _ensureSameUser(id, anonymous: true);
    final result = await _ready.rpc('student_access_until');
    _ensureSameUser(id, anonymous: true);
    final until = result == null ? null : DateTime.parse(result as String);
    return StudentAccess(id, profile.alias, until);
  }

  @override
  Future<bool> redeemCode(String input) => _withAuthMutation(() async {
    final code = AccessInput.normalizeCode(input);
    if (code == null) throw const FormatException('Invalid teacher code');
    if (userId == null) {
      // Only after explicit submission of a syntactically valid code.
      final result = await _ready.auth.signInAnonymously();
      final session = result.session;
      if (session == null || !session.user.isAnonymous || userId != session.user.id) {
        throw StateError('No anonymous session');
      }
    }
    final id = _requireAnonymous();
    final result = await _ready.rpc('redeem_teacher_code', params: {'p_code': code});
    _ensureSameUser(id, anonymous: true);
    if (result != null && result is! String) throw const FormatException('Invalid redemption');
    // Keep anonymous identity even on denial; retries cannot create another user.
    return result != null;
  });

  @override
  Future<StudentAccess> saveStudentAlias(String alias) async {
    final id = _requireAnonymous();
    await saveAlias(alias);
    _ensureSameUser(id, anonymous: true);
    return loadStudentAccess();
  }

  String _requireAdult() {
    final id = _requireUser();
    if (isAnonymous) throw StateError('Adult session required');
    return id;
  }

  @override
  Future<List<TeacherCode>?> listTeacherCodes() async {
    if (userId == null || isAnonymous) return null;
    final id = _requireAdult();
    try {
      final result = await _ready.rpc('list_teacher_codes_v2');
      _ensureSameUser(id, anonymous: false);
      return (result as List).map((row) =>
          TeacherCode.fromRow(Map<String, dynamic>.from(row as Map))).toList(growable: false);
    } on PostgrestException catch (error) {
      _ensureSameUser(id, anonymous: false);
      if (error.code == '42501') return null;
      rethrow;
    }
  }

  @override
  Future<String?> revealTeacherCode(String codeId) async {
    final id = _requireAdult();
    final result = await _ready.rpc('reveal_teacher_code', params: {'p_code_id': codeId});
    _ensureSameUser(id, anonymous: false);
    if (result == null) return null;
    if (result is! String || AccessInput.normalizeCode(result) != result) {
      throw const FormatException('Invalid revealed code');
    }
    return result;
  }

  @override
  Future<String> issueTeacherCode(TeacherCodeDraft draft) async {
    final id = _requireAdult();
    final result = await _ready.rpc('issue_teacher_code', params: {
      'p_course_label': draft.course,
      'p_max_uses': draft.capacity,
      'p_starts_at': draft.startsAt.toUtc().toIso8601String(),
      'p_expires_at': draft.expiresAt.toUtc().toIso8601String(),
    });
    _ensureSameUser(id, anonymous: false);
    final rows = result as List;
    final code = (rows.single as Map)['code'] as String;
    if (AccessInput.normalizeCode(code) != code) throw const FormatException('Invalid issued code');
    return code;
  }

  @override
  Future<String?> rotateTeacherCode(String codeId) async {
    final id = _requireAdult();
    final result = await _ready.rpc('rotate_teacher_code', params: {'p_code_id': codeId});
    _ensureSameUser(id, anonymous: false);
    final rows = result as List;
    if (rows.isEmpty) return null;
    final row = rows.single as Map;
    final code = row['code'] as String;
    if (row['code_id'] != codeId || AccessInput.normalizeCode(code) != code) {
      throw const FormatException('Invalid rotated code');
    }
    return code;
  }

  @override
  Future<bool> revokeTeacherCode(String codeId) async {
    final id = _requireAdult();
    final result = await _ready.rpc('revoke_teacher_code', params: {'p_code_id': codeId});
    _ensureSameUser(id, anonymous: false);
    return result as bool;
  }

  @override
  Future<bool> archiveTeacherCode(String codeId) async {
    final id = _requireAdult();
    final result = await _ready.rpc('archive_teacher_code', params: {'p_code_id': codeId});
    _ensureSameUser(id, anonymous: false);
    return result as bool;
  }

  @override
  Future<PatronAudience> readPatronAudience() async {
    final id = userId;
    if (id == null) return PatronAudience.guest;
    if (isAnonymous) return PatronAudience.student;
    // Profiles are protected by RLS. Never trust user-editable auth metadata;
    // the read is for presentation only and does not authorize any write.
    final row = await _ready.from('profiles')
        .select('id,role,is_anonymous_student').eq('id', id).maybeSingle();
    _ensureSameUser(id, anonymous: false);
    if (row == null || row['id'] != id || row['role'] is! String ||
        row['is_anonymous_student'] is! bool) {
      throw const FormatException('Patron audience unavailable');
    }
    if (row['role'] == 'student' || row['is_anonymous_student'] == true) {
      return PatronAudience.student;
    }
    if (!const {'visitor', 'patron', 'teacher', 'admin'}.contains(row['role'])) {
      throw const FormatException('Patron audience unavailable');
    }
    return PatronAudience.account;
  }

  /// Query Auth for the current adult identity rather than trusting
  /// editable metadata or merely the presence of a cached session.
  @override
  Future<bool> readConfirmedAdultEmail() async {
    final id = _requireAdult();
    final response = await _ready.auth.getUser();
    _ensureSameUser(id, anonymous: false);
    final user = response.user;
    if (user == null || user.id != id || user.isAnonymous) {
      throw StateError('Account identity unavailable');
    }
    final email = user.email;
    final confirmed = user.emailConfirmedAt;
    return email != null && email.trim().isNotEmpty &&
        confirmed != null && confirmed.trim().isNotEmpty;
  }

  @override
  Future<PatronStatus> loadPatronStatus() async {
    final id = _requireAdult();
    if (await readPatronAudience() != PatronAudience.account) {
      throw StateError('Patron account required');
    }
    _ensureSameUser(id, anonymous: false);
    final untilValue = await _ready.rpc('patron_access_until');
    _ensureSameUser(id, anonymous: false);
    final quotaValue = await _ready.rpc('patron_analysis_quota');
    _ensureSameUser(id, anonymous: false);
    final savedValue = await _ready.rpc('saved_analysis_count');
    _ensureSameUser(id, anonymous: false);
    if (await readPatronAudience() != PatronAudience.account) {
      throw StateError('Patron account required');
    }
    _ensureSameUser(id, anonymous: false);
    final until = untilValue == null ? null : DateTime.parse(untilValue as String);
    return PatronStatus(id, until,
        PatronStatus.parseCount(quotaValue), PatronStatus.parseCount(savedValue));
  }

}
