/// Safe converters for values read from SQLite / JSON.
///
/// SQLite returns INTEGER columns as `int`, but REAL columns (and columns that
/// were created as REAL by a newer/older build) come back as `double`. A plain
/// `as int` cast on those crashes with
/// "type 'double' is not a subtype of type 'int'", and `as int` on NULL crashes
/// with "type 'Null' is not a subtype of type 'int'". Always read numbers
/// through these helpers.
library;

int asInt(Object? v, [int fallback = 0]) {
  if (v == null) return fallback;
  if (v is int) return v;
  if (v is num) return v.round();
  if (v is String) {
    final p = num.tryParse(v.trim());
    return p == null ? fallback : p.round();
  }
  if (v is bool) return v ? 1 : 0;
  return fallback;
}

double asDouble(Object? v, [double fallback = 0]) {
  if (v == null) return fallback;
  if (v is double) return v;
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v.trim()) ?? fallback;
  return fallback;
}

String asStr(Object? v, [String fallback = '']) {
  if (v == null) return fallback;
  return v.toString();
}

bool asBool(Object? v) {
  if (v == null) return false;
  if (v is bool) return v;
  if (v is num) return v != 0;
  if (v is String) return v == '1' || v.toLowerCase() == 'true';
  return false;
}

/// Rounds money to 2 decimals to avoid 0.1 + 0.2 style drift in totals.
double money(double v) => (v * 100).roundToDouble() / 100;

/// Formats a quantity: 2.0 -> "2", 0.5 -> "0.5".
String fmtQty(double q) {
  if (q == q.roundToDouble()) return q.toInt().toString();
  return q.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
}
