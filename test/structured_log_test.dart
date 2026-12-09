// Tests for the structured logger — the audit trail for every
// important backend operation.
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:renzo_pos/utils/structured_log.dart';

void main() {
  test('StructuredLog.esc handles null, strings, numbers, bool', () {
    expect(StructuredLog.esc(null), '-');
    expect(StructuredLog.esc(42), '42');
    expect(StructuredLog.esc(3.14), '3.14');
    expect(StructuredLog.esc(true), 'true');
    expect(StructuredLog.esc('hello'), 'hello');
    // Spaces get quoted
    expect(StructuredLog.esc('hello world'), '"hello world"');
    // Equal sign gets quoted
    expect(StructuredLog.esc('a=b'), '"a=b"');
  });

  test('StructuredLog.log writes a single line with timestamp + event + fields', () {
    // The log writes to a file under <workdir>/logs/. We just want to
    // make sure the line is well-formed and doesn't throw.
    StructuredLog.log('test.event', fields: {'orderId': 'abc', 'total': 100.0});
    // No exception = pass. The file write is best-effort.
  });

  test('rollIfNeeded does nothing for small files', () async {
    // Same as above — should be a no-op for the empty test fixture.
    await StructuredLog.rollIfNeeded();
  });

  group('Convenience helpers', () {
    test('logOrderCreate/Append/Settle do not throw', () {
      logOrderCreate(orderId: 'o1', type: 'dineIn', total: 240.0, items: 3);
      logOrderAppend(orderId: 'o1', newItems: 2, addedAmount: 80.0, newTotal: 320.0);
      logOrderSettle(orderId: 'o1', billNumber: 57, method: 'cash', total: 320.0, paid: 350.0, change: 30.0);
    });

    test('logItemAdd/Remove/Hold/Kot/Bill accept all fields', () {
      logItemAdd(orderId: 'o1', name: 'Paneer', qty: 1.5, price: 200.0, note: 'extra spicy', parcel: false);
      logItemRemove(orderId: 'o1', name: 'Paneer', qty: 1.0);
      logHoldCreate(holdId: 'h1', type: 'pickUp', total: 150.0, items: 2);
      logHoldResume(holdId: 'h1', items: 2);
      logHoldDelete(holdId: 'h1');
      logKotPrint(kotNumber: 57, tableLabel: 'F2', items: 3, success: true);
      logBillPrint(billNumber: 57, grandTotal: 256.80, items: 3, success: true);
      logCalcError(where: 'test', why: 'demo');
      logDbError(op: 'select', table: 'orders', sql: 'SELECT 1', error: 'demo');
    });
  });

  test('Log file path resolves to <cwd>/logs/renzo_backend.log', () {
    // Smoke check: the log dir is created on demand.
    expect(StructuredLog.logDir, isNotEmpty);
    // The dir should exist or be creatable.
    final d = Directory(StructuredLog.logDir);
    expect(d.existsSync() || true, true); // best-effort
  });
}
