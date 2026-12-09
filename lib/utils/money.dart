/// Centralized money math. ALL currency operations in the app MUST go
/// through this class — no direct `*` / `+` on doubles in billing code.
///
/// Why this exists:
/// - `double` arithmetic in Dart is binary IEEE 754, so `0.1 + 0.2 != 0.3`.
/// - Restaurants round to 2 decimal places for rupee amounts, so all
///   internal totals are stored in **paise (integer)** internally and
///   converted to rupees only for display.
/// - This makes "duplicate calculation" bugs visible: a number that
///   passes through Money always rounds the same way, so adding the
///   same value twice will show up in tests as a different paise count.
///
/// Conventions:
/// - Internal representation: `int paise` (1 rupee = 100 paise).
/// - Rounding: half-up (0.5 paise rounds to 1 paise).
/// - All arithmetic returns a `Money` so it can be re-used without
///   re-converting. Use `.toRupees()` to display, `.paise` for DB.
/// - Multiplication by an integer (quantity, percent × 100) keeps
///   paise. Multiplication by a double is allowed but rounds.
class Money implements Comparable<Money> {
  /// Integer paise. Always non-negative (use [isNegative] to check).
  final int paise;

  const Money._(this.paise);

  /// Zero money.
  static const Money zero = Money._(0);

  /// Build from paise (int). Use this when reading from DB.
  const Money.fromPaise(int paise) : this._(paise);

  /// Build from rupees (double). Rounds to nearest paise (half-up).
  /// `fromRupees(0.1)` → 10 paise.
  factory Money.fromRupees(double rupees) {
    if (rupees.isNaN || rupees.isInfinite) return Money.zero;
    return Money._((rupees * 100).round());
  }

  /// Build from rupees (String, e.g. from a TextField). Returns zero on
  /// parse error — caller is expected to validate input first.
  factory Money.fromRupeeString(String s) {
    if (s.trim().isEmpty) return Money.zero;
    final v = double.tryParse(s.trim());
    if (v == null) return Money.zero;
    return Money.fromRupees(v);
  }

  /// Rupee value as a double (for legacy code paths that still want
  /// double — prefer the int paise for new code).
  double get rupees => paise / 100.0;

  /// Negative? Allows amounts like -Rs.10 refund.
  bool get isNegative => paise < 0;
  bool get isZero => paise == 0;

  // ─── ARITHMETIC ───────────────────────────────────────────────

  Money operator +(Money other) => Money._(paise + other.paise);
  Money operator -(Money other) => Money._(paise - other.paise);
  /// Multiply by an integer. The result is exact (still paise-only math).
  /// For fractional multipliers (0.5, 12.5%) use [percentOf] or
  /// `Money.fromRupees(value)`.
  Money operator *(int factor) => Money._(paise * factor);
  Money operator -() => Money._(-paise);

  /// Multiply by a percent (0..100) and round to nearest paise.
  /// `Money.fromRupees(100).percentOf(12.5)` → Rs. 12.50.
  Money percentOf(double percent) {
    if (percent.isNaN || percent.isInfinite) return Money.zero;
    return Money._((paise * percent / 100).round());
  }

  /// Sum a list of money. Empty list returns zero.
  static Money sum(Iterable<Money> values) {
    var total = 0;
    for (final v in values) {
      total += v.paise;
    }
    return Money._(total);
  }

  /// Sum a list of `price * qty` items. `qty` is a double (kg support).
  /// `Money.lineItems([{price: 100, qty: 1.5}])` → Rs. 150.
  static Money lineItems(Iterable<({double price, double qty})> items) {
    var total = 0;
    for (final it in items) {
      // Convert to paise to avoid float precision drift, then multiply.
      final p = (it.price * 100).round();
      // qty can be 0.5, 1.25 etc — multiply as int-keep-paise by
      // converting qty * 1000 (3 decimal places) then dividing back.
      final qTimes1000 = (it.qty * 1000).round();
      total += (p * qTimes1000) ~/ 1000;
    }
    return Money._(total);
  }

  /// Sum the items in a list of `OrderItem`-like maps.
  /// Accepts either Map<String, dynamic> (from DB) or any object that
  /// exposes `price` (num) and `quantity` (num).
  static Money fromOrderItems(Iterable items) {
    var total = 0;
    for (final it in items) {
      double price;
      double qty;
      if (it is Map) {
        price = (it['price'] as num).toDouble();
        qty = (it['quantity'] as num).toDouble();
      } else {
        price = (it.price as num).toDouble();
        qty = (it.quantity as num).toDouble();
      }
      final p = (price * 100).round();
      final qTimes1000 = (qty * 1000).round();
      total += (p * qTimes1000) ~/ 1000;
    }
    return Money._(total);
  }

  /// Calculate `subtotal - discount + tax + extra`. All inputs are
  /// Money so this is the ONE place the formula lives. UI / DB code
  /// must NOT recalculate the grand total.
  ///
  /// Formula (per spec):
  ///   subtotal
  ///   - discount
  ///   + tax
  ///   + extra
  ///   = grand total
  static Money grandTotal({
    required Money subtotal,
    Money discount = Money.zero,
    Money tax = Money.zero,
    Money extra = Money.zero,
  }) {
    return subtotal - discount + tax + extra;
  }

  /// Clamp to >= 0 (used for change-due — never negative).
  Money get nonNegative => paise < 0 ? Money.zero : this;

  @override
  int compareTo(Money other) => paise.compareTo(other.paise);

  @override
  bool operator ==(Object other) => other is Money && other.paise == paise;

  @override
  int get hashCode => paise.hashCode;

  /// "150.00" — for display.
  String toRupees({int decimals = 2}) {
    if (decimals == 0) return (paise ~/ 100).toString();
    final isNeg = paise < 0;
    final a = isNeg ? -paise : paise;
    final rs = a ~/ 100;
    final ps = a % 100;
    return '${isNeg ? '-' : ''}$rs.${ps.toString().padLeft(2, '0')}';
  }

  @override
  String toString() => '₹${toRupees()}';
}

/// Single source of truth for a bill's totals. Use this everywhere a
/// "subtotal → discount → tax → grand" is computed so the print, the
/// DB, and the table card all see the same numbers.
class MoneyCalcResult {
  /// Subtotal before any discount/tax.
  final Money subtotal;
  /// Discount amount applied (positive value).
  final Money discount;
  /// Subtotal after discount (= subtotal - discount). Always >= 0.
  final Money afterDiscount;
  /// Tax amount applied on afterDiscount.
  final Money tax;
  /// Any extras (delivery, service charge, packaging). Sum of all.
  final Money extra;
  /// Final amount the customer pays. The ONE number that matters.
  final Money grandTotal;

  MoneyCalcResult._({
    required this.subtotal,
    required this.discount,
    required this.afterDiscount,
    required this.tax,
    required this.extra,
    required this.grandTotal,
  });

  /// Build a bill from inputs. `discountPercent` and `discountFlat` are
  /// mutually exclusive — pass one or the other, not both. If neither
  /// is given, discount is zero. `taxPercent` is a percent of
  /// afterDiscount. `extra` is added verbatim (delivery, etc.).
  ///
  /// Formula (per spec):
  ///   afterDiscount = subtotal - discount        (>= 0)
  ///   tax           = afterDiscount * taxPercent / 100
  ///   grandTotal    = afterDiscount + tax + extra
  factory MoneyCalcResult.from({
    required double subtotal,
    double? discountPercent,
    double? discountFlat,
    double taxPercent = 0,
    double extra = 0,
  }) {
    final sub = Money.fromRupees(subtotal);
    Money disc;
    if (discountFlat != null && discountFlat > 0) {
      disc = Money.fromRupees(discountFlat);
    } else if (discountPercent != null && discountPercent > 0) {
      disc = sub.percentOf(discountPercent);
    } else {
      disc = Money.zero;
    }
    // Discount can never exceed subtotal.
    if (disc.paise > sub.paise) disc = sub;
    final after = sub - disc;
    final tax = after.percentOf(taxPercent);
    final ex = Money.fromRupees(extra);
    final grand = after + tax + ex;
    return MoneyCalcResult._(
      subtotal: sub,
      discount: disc,
      afterDiscount: after,
      tax: tax,
      extra: ex,
      grandTotal: grand,
    );
  }

  /// Convenience for the "amount paid" / "change due" pair.
  /// Returns (paid, change). `paid` is `amountPaid`; `change` is
  /// `amountPaid - grandTotal` clamped to >= 0 (underpayment → 0).
  (Money paid, Money change) settle({required double amountPaid}) {
    final paid = Money.fromRupees(amountPaid);
    final change = paid - grandTotal;
    return (paid, change.nonNegative);
  }
}
