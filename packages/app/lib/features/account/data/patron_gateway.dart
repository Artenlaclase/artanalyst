import 'dart:async';

/// Read-only local patron interface. No payment, secret or grant mutation.
enum PatronAudience { guest, account, student }

abstract class PatronGateway {
  Future<void> initialize();
  String? get userId;
  bool get isAnonymous;
  Stream<String?> get sessionChanges;
  Future<PatronAudience> readPatronAudience();
  Future<PatronStatus> loadPatronStatus();
}

class PatronStatus {
  final String userId;
  /// The server returns null when there is no continuous active grant.
  final DateTime? activeUntil;
  final int quota;
  final int savedCount;

  const PatronStatus(this.userId, this.activeUntil, this.quota, this.savedCount);

  int get remaining => savedCount >= quota ? 0 : quota - savedCount;

  /// Avoid accepting a malformed or rounded bigint from a JSON response.
  static int parseCount(Object? value) {
    final int? n = switch (value) {
      int v => v,
      String v when RegExp(r'^\d+$').hasMatch(v) => int.tryParse(v),
      _ => null,
    };
    if (n == null || n < 0 || n > 9007199254740991) {
      throw const FormatException('Invalid patron count');
    }
    return n;
  }
}

/// Informational estimate for an activation or a voluntary contribution (F2.4-B.3).
class PatronQuote {
  static const coffeeClp = 3000;
  static const maxAmountClp = 2147483647;
  final int amountClp;

  final bool voluntary;

  const PatronQuote._(this.amountClp, this.voluntary);

  static PatronQuote? parse(String text, {bool voluntary = false}) {
    final value = text.trim();
    if (!RegExp(r'^\d{1,10}$').hasMatch(value)) return null;
    final amount = int.tryParse(value);
    if (amount == null || amount < coffeeClp || amount > maxAmountClp) {
      return null;
    }
    return PatronQuote._(amount, voluntary);
  }

  int get days => voluntary ? 0 : 30;
  int get slots => voluntary ? 0 : amountClp * 10 ~/ coffeeClp;

  static String formatClp(int amount) {
    final digits = amount.toString();
    final result = StringBuffer(r'$');
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) result.write('.');
      result.write(digits[i]);
    }
    return result.toString();
  }
}
