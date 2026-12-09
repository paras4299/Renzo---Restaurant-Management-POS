// Tests for the money helper — the single source of truth for all
// bill math. These cover the bug fixes for float-drift, fractional
// quantity totals, and the grand-total formula.
import 'package:flutter_test/flutter_test.dart';
import 'package:renzo_pos/utils/money.dart';

void main() {
  group('Money construction', () {
    test('fromRupees rounds half-up to nearest paise', () {
      expect(Money.fromRupees(0.1).paise, 10);
      expect(Money.fromRupees(0.2).paise, 20);
      expect(Money.fromRupees(0.05).paise, 5);
      expect(Money.fromRupees(0.06).paise, 6);
      // 0.005 should round to 1 paise (half-up)
      expect(Money.fromRupees(0.005).paise, 1);
    });

    test('fromRupees is immune to double-precision noise', () {
      // 0.1 + 0.2 in raw double is 0.30000000000000004 — Money must
      // give exactly 30 paise, not 30.0000000004.
      final sum = Money.fromRupees(0.1) + Money.fromRupees(0.2);
      expect(sum.paise, 30);
      expect(sum.toRupees(), '0.30');
    });

    test('fromRupeeString parses and falls back to zero on garbage', () {
      expect(Money.fromRupeeString('100.50').paise, 10050);
      expect(Money.fromRupeeString('').paise, 0);
      expect(Money.fromRupeeString('abc').paise, 0);
    });

    test('fromRupees returns zero on NaN/Inf', () {
      expect(Money.fromRupees(double.nan).paise, 0);
      expect(Money.fromRupees(double.infinity).paise, 0);
    });
  });

  group('Arithmetic', () {
    test('+ and - stay in paise', () {
      final a = Money.fromRupees(100);
      final b = Money.fromRupees(50.50);
      expect((a + b).paise, 15050);
      expect((a - b).paise, 4950);
    });

    test('percentOf rounds half-up', () {
      final hundred = Money.fromRupees(100);
      // 100 * 12.5 / 100 = 12.50
      expect(hundred.percentOf(12.5).paise, 1250);
      // 100 * 12.345 = 12.345, rounds to 1235 paise
      expect(hundred.percentOf(12.345).paise, 1235);
    });

    test('nonNegative clamps to zero', () {
      expect((-Money.fromRupees(5)).nonNegative.paise, 0);
      expect(Money.fromRupees(5).nonNegative.paise, 500);
    });
  });

  group('lineItems — fractional qty bug regression', () {
    test('1.5 plates of Rs.100 = Rs.150 (NOT 150.00000000000003)', () {
      final total = Money.lineItems([(price: 100.0, qty: 1.5)]);
      expect(total.paise, 15000);
      expect(total.toRupees(), '150.00');
    });

    test('0.5 kg of Rs.99 = Rs.49.50 (NOT Rs.49.49999)', () {
      final total = Money.lineItems([(price: 99.0, qty: 0.5)]);
      expect(total.paise, 4950);
      expect(total.toRupees(), '49.50');
    });

    test('1.25 plates of Rs.80 = Rs.100.00', () {
      final total = Money.lineItems([(price: 80.0, qty: 1.25)]);
      expect(total.paise, 10000);
      expect(total.toRupees(), '100.00');
    });

    test('Multiple items sum exactly', () {
      final total = Money.lineItems([
        (price: 100.0, qty: 1.5),
        (price: 80.0, qty: 0.5),
        (price: 50.0, qty: 2.0),
      ]);
      // 150 + 40 + 100 = 290
      expect(total.paise, 29000);
      expect(total.toRupees(), '290.00');
    });
  });

  group('fromOrderItems (DB rows)', () {
    test('Accepts Map<String, dynamic> rows from SQLite', () {
      final rows = [
        {'price': 100.0, 'quantity': 1.5},
        {'price': 80.0, 'quantity': 0.5},
      ];
      final total = Money.fromOrderItems(rows);
      expect(total.paise, 19000);
    });

    test('Accepts object rows with price/quantity getters', () {
      final items = [
        _MockItem(price: 100.0, quantity: 1.5),
      ];
      final total = Money.fromOrderItems(items);
      expect(total.paise, 15000);
    });
  });

  group('MoneyCalcResult — single source of truth formula', () {
    test('Subtotal only', () {
      final r = MoneyCalcResult.from(subtotal: 240.0);
      expect(r.subtotal.rupees, 240.0);
      expect(r.discount.rupees, 0.0);
      expect(r.tax.rupees, 0.0);
      expect(r.extra.rupees, 0.0);
      expect(r.grandTotal.rupees, 240.0);
    });

    test('Percent discount', () {
      // 100 - 10% + 5% GST + 20 delivery
      // = 90 + 4.50 + 20 = 114.50
      final r = MoneyCalcResult.from(
        subtotal: 100.0,
        discountPercent: 10,
        taxPercent: 5,
        extra: 20.0,
      );
      expect(r.discount.rupees, 10.0);
      expect(r.afterDiscount.rupees, 90.0);
      expect(r.tax.rupees, 4.5);
      expect(r.grandTotal.rupees, 114.5);
    });

    test('Flat discount', () {
      // 500 - 50 flat + 18% GST + 30 delivery
      // = 450 + 81 + 30 = 561
      final r = MoneyCalcResult.from(
        subtotal: 500.0,
        discountFlat: 50.0,
        taxPercent: 18,
        extra: 30.0,
      );
      expect(r.discount.rupees, 50.0);
      expect(r.afterDiscount.rupees, 450.0);
      expect(r.tax.rupees, 81.0);
      expect(r.grandTotal.rupees, 561.0);
    });

    test('Discount cannot exceed subtotal', () {
      // 100 - 999% would be -899, but we clamp to 100.
      final r = MoneyCalcResult.from(
        subtotal: 100.0,
        discountPercent: 999,
      );
      expect(r.discount.rupees, 100.0);
      expect(r.afterDiscount.rupees, 0.0);
      expect(r.grandTotal.rupees, 0.0);
    });

    test('Fractional subtotal stays exact', () {
      // 1.5 plates × Rs.100 = Rs.150 — discount 10% = Rs.15
      // GST 5% on Rs.135 = Rs.6.75
      // Grand total = Rs.141.75
      final r = MoneyCalcResult.from(
        subtotal: 150.0,
        discountPercent: 10,
        taxPercent: 5,
      );
      expect(r.discount.rupees, 15.0);
      expect(r.afterDiscount.rupees, 135.0);
      expect(r.tax.rupees, 6.75);
      expect(r.grandTotal.rupees, 141.75);
    });

    test('settle() returns paid + change, change never negative', () {
      final r = MoneyCalcResult.from(
        subtotal: 240.0,
        discountPercent: 10,
        taxPercent: 5,
        extra: 30.0,
      );
      // 240 - 24 + 10.80 + 30 = 256.80
      expect(r.grandTotal.rupees, 256.80);

      // Overpay
      final (paid, change) = r.settle(amountPaid: 300.0);
      expect(paid.rupees, 300.0);
      expect(change.rupees, 43.20);

      // Exact
      final (paid2, change2) = r.settle(amountPaid: 256.80);
      expect(paid2.rupees, 256.80);
      expect(change2.rupees, 0.0);

      // Underpay — change is clamped to 0
      final (paid3, change3) = r.settle(amountPaid: 100.0);
      expect(paid3.rupees, 100.0);
      expect(change3.rupees, 0.0);
    });
  });

  group('Regression — the bugs that triggered this helper', () {
    test('1.5 × 240.0 produces exactly 360.00 (not 360.00000000000006)', () {
      // The line that used to use raw double in Save & Print:
      //   billSubtotal += price * qty  // drifted
      // Now:
      final total = Money.lineItems([(price: 240.0, qty: 1.5)]);
      expect(total.paise, 36000);
    });

    test('0.5 × 100.0 produces exactly 50.00 (not 49.99999)', () {
      final total = Money.lineItems([(price: 100.0, qty: 0.5)]);
      expect(total.paise, 5000);
    });
  });
}

class _MockItem {
  final double price;
  final double quantity;
  _MockItem({required this.price, required this.quantity});
}
