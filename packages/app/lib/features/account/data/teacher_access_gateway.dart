import 'dart:async';

/// Local F2.3-B. No bearer tokens, service keys or editable roles in this API.
abstract class TeacherAccessGateway {
  Future<void> initialize();
  String? get userId;
  bool get isAnonymous;
  Stream<String?> get sessionChanges;
  Future<void> signOut();
  Future<StudentAccess> loadStudentAccess();
  Future<bool> redeemCode(String code);
  Future<StudentAccess> saveStudentAlias(String alias);
  /// Null means not authorized. An empty list is an authorized owner.
  Future<List<TeacherCode>?> listTeacherCodes();
  Future<String?> revealTeacherCode(String id);
  Future<String> issueTeacherCode(TeacherCodeDraft draft);
  /// Null: course missing, expired or revoked. Server keeps existing grants.
  Future<String?> rotateTeacherCode(String id);
  Future<bool> revokeTeacherCode(String id);
  /// Permanently removes the code from the active list, revokes only its
  /// grants and retains redemption history. Owner authorization is server-side.
  Future<bool> archiveTeacherCode(String id);
}

class StudentAccess {
  final String userId;
  final String? alias;
  /// Server-computed maximum expiry of currently valid student entitlements.
  final DateTime? activeUntil;
  const StudentAccess(this.userId, this.alias, this.activeUntil);
}

class TeacherCode {
  final String id;
  final String course;
  final int capacity;
  final int used;
  final DateTime startsAt;
  final DateTime expiresAt;
  final DateTime? revokedAt;
  final bool canReveal;
  final bool canRotate;
  const TeacherCode({
    required this.id, required this.course, required this.capacity,
    required this.used, required this.startsAt, required this.expiresAt,
    this.revokedAt, this.canReveal = false, this.canRotate = true,
  });

  factory TeacherCode.fromRow(Map<String, dynamic> row) {
    final capacity = row['max_uses'] as int;
    final used = row['current_uses'] as int;
    final starts = DateTime.parse(row['starts_at'] as String);
    final expires = DateTime.parse(row['expires_at'] as String);
    if (capacity < 1 || used < 0 || used > capacity || !expires.isAfter(starts)) {
      throw const FormatException('Invalid teacher code');
    }
    return TeacherCode(
      id: row['code_id'] as String, course: row['course_label'] as String,
      capacity: capacity, used: used, startsAt: starts, expiresAt: expires,
      canReveal: row['can_reveal'] as bool, canRotate: row['can_rotate'] as bool,
      revokedAt: row['revoked_at'] == null ? null : DateTime.parse(row['revoked_at'] as String),
    );
  }
}

class TeacherCodeDraft {
  final String course;
  final int capacity;
  final DateTime startsAt;
  final DateTime expiresAt;
  const TeacherCodeDraft._(this.course, this.capacity, this.startsAt, this.expiresAt);

  /// Local calendar dates; last day is inclusive. Convert to UTC for RPC.
  static TeacherCodeDraft? parse(String course, String capacity, String start, String end) {
    final label = course.trim();
    final seats = int.tryParse(capacity.trim());
    final first = AccessInput.calendarDate(start);
    final last = AccessInput.calendarDate(end);
    if (label.isEmpty || label.runes.length > 80 ||
        seats == null || seats < 1 || seats > 2147483647 ||
        first == null || last == null || last.isBefore(first)) return null;
    final until = DateTime(last.year, last.month, last.day + 1);
    return TeacherCodeDraft._(label, seats, first, until);
  }
}

class AccessInput {
  static String? normalizeCode(String input) {
    if (input.length > 64) return null;
    final code = input.trim().replaceAll('-', '').toUpperCase();
    return RegExp(r'^[0-9A-F]{20}$').hasMatch(code) ? code : null;
  }

  static DateTime? calendarDate(String input) {
    final value = input.trim();
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) return null;
    final pieces = value.split('-').map(int.parse).toList();
    if (pieces[0] < 1 || pieces[0] > 9998) return null;
    final date = DateTime(pieces[0], pieces[1], pieces[2]);
    if (date.year != pieces[0] || date.month != pieces[1] || date.day != pieces[2]) return null;
    return date;
  }

  static String dateLabel(DateTime value) {
    final local = value.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${local.year.toString().padLeft(4, '0')}-${two(local.month)}-${two(local.day)}';
  }

  static String dateTimeLabel(DateTime value) {
    final local = value.toLocal();
    return '${dateLabel(local)} ${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  }
}
