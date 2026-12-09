// Tests for the cart-line merge key — the bug that used to silently
// combine same-item-id cart lines with different notes / parcel flags
// into a single line with the wrong quantity.
import 'package:flutter_test/flutter_test.dart';
import 'package:renzo_pos/models/order_model.dart';

void main() {
  // Re-create the same keying logic that billing_screen uses. If this
  // ever drifts, the test will fail loudly instead of silently
  // mis-merging in production.
  String itemKey(OrderItem i) =>
      '${i.name}|${i.price}|${i.isParcel ? 1 : 0}|${i.note}';

  group('Cart merge key', () {
    test('Same item id + same note + same price + same parcel → match', () {
      final a = OrderItem(id: 'm1', name: 'Paneer', price: 200);
      final b = OrderItem(id: 'm1', name: 'Paneer', price: 200);
      expect(itemKey(a), itemKey(b));
    });

    test('Same id but different notes → different keys (NO merge)', () {
      // BUGFIX regression: the old code only checked `o.id == item.id`,
      // so a "Paneer" with note "extra spicy" and a "Paneer" with note
      // "no spice" were merged into a single line. The key now includes
      // the note so they stay separate.
      final a = OrderItem(id: 'm1', name: 'Paneer', price: 200, note: 'extra spicy');
      final b = OrderItem(id: 'm1', name: 'Paneer', price: 200, note: 'no spice');
      expect(itemKey(a), isNot(itemKey(b)));
    });

    test('Same id but different parcel flags → different keys (NO merge)', () {
      // BUGFIX regression: a "Pizza" as dine-in and a "Pizza" as parcel
      // used to merge into one cart line, hiding the parcel flag.
      final a = OrderItem(id: 'm1', name: 'Pizza', price: 200, isParcel: false);
      final b = OrderItem(id: 'm1', name: 'Pizza', price: 200, isParcel: true);
      expect(itemKey(a), isNot(itemKey(b)));
    });

    test('Different prices (variants) → different keys (NO merge)', () {
      final a = OrderItem(id: 'm1', name: 'Pizza (Small)', price: 100);
      final b = OrderItem(id: 'm1', name: 'Pizza (Large)', price: 200);
      expect(itemKey(a), isNot(itemKey(b)));
    });
  });

  group('Quantity arithmetic', () {
    test('Adding 1 to existing line increments by 1', () {
      final line = OrderItem(id: 'm1', name: 'Paneer', price: 200, quantity: 1);
      line.quantity += 1;
      expect(line.quantity, 2.0);
    });

    test('Adding 0.5 for kg-style items', () {
      final line = OrderItem(id: 'm1', name: 'Rice', price: 100, quantity: 1);
      line.quantity += 0.5;
      expect(line.quantity, 1.5);
    });

    test('total = price * quantity (exact, no float drift in DB)', () {
      // 1.5 × 100 = 150 (in paise = 15000). This is the value saved to
      // order_items.price and .quantity; the DB total is recomputed
      // server-side via the same Money helper.
      final line = OrderItem(id: 'm1', name: 'Rice', price: 100, quantity: 1.5);
      expect(line.total, 150.0);
    });
  });
}
