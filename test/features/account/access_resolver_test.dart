import 'dart:async';

import 'package:art_analyst_app/core/access_policy.dart';
import 'package:art_analyst_app/features/account/data/access_resolver.dart';
import 'package:art_analyst_app/features/account/data/patron_gateway.dart';
import 'package:art_analyst_app/features/account/data/teacher_access_gateway.dart';
import 'package:flutter_test/flutter_test.dart';

class _Reader implements AccessReadGateway {
  final changes = StreamController<String?>.broadcast(sync: true);
  String? id;
  bool anonymous = false;
  bool confirmed = true;
  PatronAudience audience = PatronAudience.account;
  DateTime? studentUntil;
  DateTime? patronUntil;
  int quota = 0;
  int saved = 0;
  String? returnedId;
  bool failInit = false;
  bool failPatron = false;
  bool failStudent = false;
  bool failEmail = false;
  int audienceCalls = 0;
  int studentCalls = 0;
  int emailCalls = 0;
  int patronCalls = 0;
  Completer<PatronStatus>? pendingPatron;

  @override String? get userId => id;
  @override bool get isAnonymous => anonymous;
  @override Stream<String?> get sessionChanges => changes.stream;

  void change(String? value, {bool anon = false}) {
    id = value;
    anonymous = anon;
    changes.add(value);
  }

  @override
  Future<void> initialize() async {
    if (failInit) throw StateError('Unavailable');
  }

  @override
  Future<PatronAudience> readPatronAudience() async {
    audienceCalls++;
    return audience;
  }

  @override
  Future<bool> readConfirmedAdultEmail() async {
    emailCalls++;
    if (failEmail) throw StateError('Unavailable');
    return confirmed;
  }

  @override
  Future<PatronStatus> loadPatronStatus() async {
    patronCalls++;
    if (failPatron) throw StateError('Unavailable');
    if (pendingPatron != null) return pendingPatron!.future;
    return PatronStatus(returnedId ?? id!, patronUntil, quota, saved);
  }

  @override
  Future<StudentAccess> loadStudentAccess() async {
    studentCalls++;
    if (failStudent) throw StateError('Unavailable');
    return StudentAccess(returnedId ?? id!, null, studentUntil);
  }
}

void main() {
  final until = DateTime.utc(2030, 1, 1);
  late _Reader reader;
  late AccessResolver resolver;

  setUp(() {
    reader = _Reader();
    resolver = AccessResolver(reader);
  });
  tearDown(() async { await reader.changes.close(); });

  test('F2.5-A: guest resolution does not query entitlements or email', () async {
    expect((await resolver.resolve()).mode, AccessMode.guest);
    expect(reader.audienceCalls + reader.studentCalls +
        reader.patronCalls + reader.emailCalls, 0);
  });

  test('F2.5-A: initialization failure is not treated as a guest', () async {
    reader.failInit = true;
    expect((await resolver.resolve()).mode, AccessMode.unavailable);
  });

  test('F2.5-A: anonymous student uses only server student access', () async {
    reader..change('s', anon: true)..studentUntil = until;
    final access = await resolver.resolve();
    expect(access.mode, AccessMode.student);
    expect(access.activeUntil, until);
    expect(access.userId, 's');
    expect(reader.studentCalls, 1);
    expect(reader.audienceCalls + reader.emailCalls + reader.patronCalls, 0);
  });

  test('F2.5-A: revoked or expired student loses active access on next read', () async {
    reader..change('s', anon: true)..studentUntil = until;
    expect((await resolver.resolve()).mode, AccessMode.student);
    reader.studentUntil = null;
    expect((await resolver.resolve()).mode, AccessMode.inactiveStudent);
    expect(reader.studentCalls, 2);
  });

  test('F2.5-A: nonanonymous student profile does not query patron', () async {
    reader..change('student-adult')..audience = PatronAudience.student;
    final access = await resolver.resolve();
    expect(access.mode, AccessMode.inactiveStudent);
    expect(access.isAnonymous, isFalse);
    expect(reader.patronCalls + reader.emailCalls + reader.studentCalls, 0);
  });

  test('F2.5-A: account without verified email never queries patron grant', () async {
    reader..change('adult')..confirmed = false..patronUntil = until;
    expect((await resolver.resolve()).mode, AccessMode.unconfirmedAccount);
    expect(reader.emailCalls, 1);
    expect(reader.patronCalls, 0);
  });

  test('F2.5-A: verified adult without active grant is a free account', () async {
    reader..change('adult')..quota = 20..saved = 10;
    final access = await resolver.resolve();
    expect(access.mode, AccessMode.account);
    expect(access.remainingPatronSlots, 10);
    expect(access.activeUntil, isNull);
    expect(reader.patronCalls, 1);
  });

  test('F2.5-A: active patron snapshot uses confirmed server quota', () async {
    reader..change('adult')..patronUntil = until..quota = 20..saved = 4;
    final access = await resolver.resolve();
    expect(access.mode, AccessMode.patron);
    expect(access.activeUntil, until);
    expect(access.remainingPatronSlots, 16);
  });

  test('F2.5-A: server expiry removes access but retains historical counts', () async {
    reader..change('adult')..patronUntil = until..quota = 20..saved = 4;
    expect((await resolver.resolve()).mode, AccessMode.patron);
    reader.patronUntil = null;
    final expired = await resolver.resolve();
    expect(expired.mode, AccessMode.account);
    expect(expired.patronQuota, 20);
    expect(expired.savedCount, 4);
    expect(expired.activeUntil, isNull);
  });

  test('F2.5-A: verification errors after prior success do not retain benefits', () async {
    reader..change('adult')..patronUntil = until..quota = 20;
    expect((await resolver.resolve()).mode, AccessMode.patron);
    reader.failPatron = true;
    final failed = await resolver.resolve();
    expect(failed.mode, AccessMode.unavailable);
    expect(failed.patronQuota, 0);
    reader.failPatron = false;
    reader.failEmail = true;
    expect((await resolver.resolve()).mode, AccessMode.unavailable);
  });

  test('F2.5-A: malformed student and patron identity cannot grant access', () async {
    reader..change('student', anon: true)..returnedId = 'someone-else'
      ..studentUntil = until;
    expect((await resolver.resolve()).mode, AccessMode.unavailable);
    reader..change('adult')..patronUntil = until;
    expect((await resolver.resolve()).mode, AccessMode.unavailable);
    reader..returnedId = null..quota = -1;
    expect((await resolver.resolve()).mode, AccessMode.unavailable);
  });

  test('F2.5-A: contradictory guest audience and anonymous identity rejected', () async {
    reader..change('adult')..audience = PatronAudience.guest;
    expect((await resolver.resolve()).mode, AccessMode.unavailable);
    reader.change(null, anon: true);
    expect((await resolver.resolve()).mode, AccessMode.unavailable);
  });

  test('F2.5-A: anonymous student read failure is not a guest fallback', () async {
    reader..change('student', anon: true)..failStudent = true;
    expect((await resolver.resolve()).mode, AccessMode.unavailable);
    expect(reader.patronCalls, 0);
  });

  test('F2.5-A: late patron response after logout is discarded', () async {
    final pending = Completer<PatronStatus>();
    reader..change('adult')..pendingPatron = pending;
    final read = resolver.resolve();
    await Future<void>.delayed(Duration.zero);
    expect(reader.patronCalls, 1);
    reader.change(null);
    pending.complete(PatronStatus('adult', until, 100, 0));
    expect((await read).mode, AccessMode.unavailable);
    expect((await resolver.resolve()).mode, AccessMode.guest);
  });

  test('F2.5-A: A-B-A identity changes discard a stale grant', () async {
    final pending = Completer<PatronStatus>();
    reader..change('adult-a')..pendingPatron = pending;
    final read = resolver.resolve();
    await Future<void>.delayed(Duration.zero);
    expect(reader.patronCalls, 1);
    reader.change('adult-b');
    reader.change('adult-a');
    pending.complete(PatronStatus('adult-a', until, 100, 0));
    expect((await read).mode, AccessMode.unavailable);
  });

  test('F2.5-A: invalidation and newer verification discard old results', () async {
    final pending = Completer<PatronStatus>();
    reader..change('adult')..pendingPatron = pending;
    final old = resolver.resolve();
    await Future<void>.delayed(Duration.zero);
    expect(reader.patronCalls, 1);
    resolver.invalidate();
    reader..pendingPatron = null..patronUntil = null;
    expect((await resolver.resolve()).mode, AccessMode.account);
    pending.complete(PatronStatus('adult', until, 100, 0));
    expect((await old).mode, AccessMode.unavailable);
  });

  test('F2.5-A: error stream during pending verification closes access', () async {
    final pending = Completer<PatronStatus>();
    reader..change('adult')..pendingPatron = pending;
    final old = resolver.resolve();
    await Future<void>.delayed(Duration.zero);
    expect(reader.patronCalls, 1);
    reader.changes.addError(StateError('Session stream failed'));
    pending.complete(PatronStatus('adult', until, 100, 0));
    expect((await old).mode, AccessMode.unavailable);
  });
}
