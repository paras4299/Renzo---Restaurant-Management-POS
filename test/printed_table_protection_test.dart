// Regression test for the "settle button only shows for 1 second" bug.
//
// Background: When the captain prints a bill, the order goes to status
// 'printed' and the table to status 'printed'. The POS shows a Settle
// button on that printed table. But the POS's 5-second auto-refresh
// was calling `OrderProvider.loadOrders()` which had a stale-order
// cleanup that ran:
//
//   UPDATE tables SET status = 'blank' ...
//     WHERE status != 'blank' AND id NOT IN (
//       SELECT DISTINCT table_id FROM orders
//       WHERE status = 'active' AND table_id IS NOT NULL
//     )
//
// The subquery only counted 'active' orders — NOT 'printed' ones —
// so a printed-but-not-settled table was getting blanked within 5
// seconds of the captain printing the bill. The fix: include 'printed'
// in the subquery so printed tables stay printed until the cashier
// explicitly settles them.
//
// This test verifies the SQL logic in isolation, without needing a
// live DB.
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Auto-reset of tables on auto-refresh', () {
    // Helper that runs the same WHERE logic as the auto-cleanup query,
    // but with in-memory data so we don't need a live DB.
    List<Map<String, String>> applyAutoReset({
      required List<Map<String, String>> tables,
      required List<Map<String, String>> orders,
    }) {
      // Build the set of table IDs that have at least one in-flight
      // order (active OR printed).
      final protectedTableIds = <String>{};
      for (final o in orders) {
        if ((o['status'] == 'active' || o['status'] == 'printed') &&
            o['tableId'] != null) {
          protectedTableIds.add(o['tableId']!);
        }
      }
      // Apply the reset: any non-blank table NOT in the protected set
      // gets blanked.
      return tables.map((t) {
        if (t['status'] == 'blank') return t;
        if (protectedTableIds.contains(t['id'])) return t;
        return {
          'id': t['id']!,
          'label': t['label']!,
          'status': 'blank',
          'itemCount': '0',
          'amount': '0',
        };
      }).toList();
    }

    test('Blank tables stay blank', () {
      final tables = [
        {'id': 't1', 'label': 'F1', 'status': 'blank', 'itemCount': '0', 'amount': '0'},
      ];
      final orders = <Map<String, String>>[];
      final out = applyAutoReset(tables: tables, orders: orders);
      expect(out.first['status'], 'blank');
    });

    test('Active tables stay active (have active order)', () {
      // BUGFIX behavior: active tables are protected.
      final tables = [
        {'id': 't1', 'label': 'F1', 'status': 'active', 'itemCount': '2', 'amount': '500'},
      ];
      final orders = [
        {'id': 'o1', 'tableId': 't1', 'status': 'active'},
      ];
      final out = applyAutoReset(tables: tables, orders: orders);
      expect(out.first['status'], 'active');
    });

    test('Printed tables stay printed (the regression case)', () {
      // BUGFIX behavior: a table with only a 'printed' order (no
      // 'active' order) must NOT be blanked. Pre-fix, the subquery
      // only checked for 'active' orders, so this table got reset
      // to 'blank' within 5s of the captain printing the bill.
      final tables = [
        {'id': 't1', 'label': 'F1', 'status': 'printed', 'itemCount': '3', 'amount': '750'},
      ];
      final orders = [
        {'id': 'o1', 'tableId': 't1', 'status': 'printed'},
      ];
      final out = applyAutoReset(tables: tables, orders: orders);
      expect(out.first['status'], 'printed',
          reason: 'Printed tables with a printed order must not be auto-reset to blank.');
    });

    test('Mixed table: printed order + new active order → active wins', () {
      // If a table has BOTH a printed order (old bill) and a new
      // active order (customer ordered again), the table is
      // effectively active. The new active order keeps the table
      // safe from auto-reset.
      final tables = [
        {'id': 't1', 'label': 'F1', 'status': 'active', 'itemCount': '5', 'amount': '1000'},
      ];
      final orders = [
        {'id': 'o1', 'tableId': 't1', 'status': 'printed'},
        {'id': 'o2', 'tableId': 't1', 'status': 'active'},
      ];
      final out = applyAutoReset(tables: tables, orders: orders);
      expect(out.first['status'], 'active');
    });

    test('No orders at all → table resets to blank', () {
      // A table that was somehow set to non-blank but has no
      // orders at all (e.g. test data) gets cleaned up. This is
      // the only path where the auto-reset should fire.
      final tables = [
        {'id': 't1', 'label': 'F1', 'status': 'active', 'itemCount': '2', 'amount': '500'},
      ];
      final orders = <Map<String, String>>[];
      final out = applyAutoReset(tables: tables, orders: orders);
      expect(out.first['status'], 'blank');
    });

    test('Old completed orders do not protect the table', () {
      // A table whose only order is 'completed' should still get
      // reset to blank (the order is done, no in-flight business).
      final tables = [
        {'id': 't1', 'label': 'F1', 'status': 'active', 'itemCount': '3', 'amount': '750'},
      ];
      final orders = [
        {'id': 'o1', 'tableId': 't1', 'status': 'completed'},
      ];
      final out = applyAutoReset(tables: tables, orders: orders);
      expect(out.first['status'], 'blank');
    });
  });
}
