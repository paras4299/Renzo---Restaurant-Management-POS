import 'package:sqflite_common_ffi/sqflite_ffi.dart' show Database, DatabaseExecutor;
import '../models/order_model.dart';
import 'db_num.dart';
import 'money.dart';

/// Result of writing a full cart back to a table/order.
class SyncResult {
  final String orderId;
  final int billNumber;
  final List<OrderItem> added; // quantity increases (send to kitchen)
  final List<OrderItem> removed; // quantity decreases (cancel in kitchen)
  final bool wasPrinted; // the bill had been printed before this change

  const SyncResult({
    required this.orderId,
    required this.billNumber,
    this.added = const [],
    this.removed = const [],
    this.wasPrinted = false,
  });

  bool get changed => added.isNotEmpty || removed.isNotEmpty;
}

/// One order that was settled.
class SettledOrder {
  final String id;
  final int billNumber;
  final double total;
  final double grandTotal;
  const SettledOrder(this.id, this.billNumber, this.total, this.grandTotal);
}

/// Shared order / table operations used by the POS screens, the providers
/// AND the captain server, so both sides save bills, totals and settlements
/// in exactly the same way (single source of truth).
class OrderOps {
  OrderOps._();

  static const openStatuses = "('active','printed')";

  /// Next bill number for today (bill numbers reset every day).
  /// Call inside a transaction when you also insert/update the order.
  static Future<int> nextBillNumber(DatabaseExecutor db) async {
    final r = await db.rawQuery(
      "SELECT MAX(bill_number) AS m FROM orders WHERE DATE(created_at) = DATE('now','localtime')",
    );
    return asInt(r.first['m']) + 1;
  }

  static String itemKey(OrderItem i) =>
      '${i.name}|${i.price.toStringAsFixed(2)}|${i.isParcel ? 1 : 0}|${i.note.trim()}';

  static OrderItem itemFromRow(Map<String, Object?> r) => OrderItem(
        id: asStr(r['item_id']),
        name: asStr(r['item_name']),
        price: asDouble(r['price']),
        quantity: asDouble(r['quantity'], 1),
        isParcel: asInt(r['is_parcel']) == 1,
        note: asStr(r['note']),
      );

  static OrderItem copyItem(OrderItem i, {double? quantity}) => OrderItem(
        id: i.id,
        name: i.name,
        nameGu: i.nameGu,
        nameHi: i.nameHi,
        price: i.price,
        quantity: quantity ?? i.quantity,
        isParcel: i.isParcel,
        note: i.note,
      );

  /// Merges every open order of a table into the oldest one so a table
  /// always has exactly ONE bill (one bill number, one total).
  /// KOT history and item-change history are moved, never deleted.
  /// Returns the primary order id, or null if nothing is open.
  static Future<String?> consolidateTable(DatabaseExecutor txn, String tableId) async {
    final open = await txn.query('orders',
        where: 'table_id = ? AND status IN $openStatuses', whereArgs: [tableId], orderBy: 'created_at, rowid');
    if (open.isEmpty) return null;
    final primary = open.first;
    final primaryId = asStr(primary['id']);
    if (open.length == 1) return primaryId;

    int bill = asInt(primary['bill_number']);
    final now = DateTime.now().toIso8601String();
    final allPrinted = open.every((o) => asStr(o['status']) == 'printed');
    for (final o in open.skip(1)) {
      final secId = asStr(o['id']);
      if (bill == 0) bill = asInt(o['bill_number']);
      // Move children first (FK ON DELETE CASCADE would delete them).
      await txn.update('order_items', {'order_id': primaryId}, where: 'order_id = ?', whereArgs: [secId]);
      await txn.update('kots', {'order_id': primaryId}, where: 'order_id = ?', whereArgs: [secId]);
      await txn.update('order_item_changes', {'order_id': primaryId}, where: 'order_id = ?', whereArgs: [secId]);
      await txn.delete('orders', where: 'id = ?', whereArgs: [secId]);
    }
    if (bill == 0) bill = await nextBillNumber(txn);
    final items = await txn.query('order_items', columns: ['price', 'quantity'], where: 'order_id = ?', whereArgs: [primaryId]);
    await txn.update('orders', {
      'total': Money.fromOrderItems(items).rupees,
      'bill_number': bill,
      // Items from another order were added — any printed bill is outdated.
      'status': allPrinted ? 'printed' : 'active',
      'grand_total': 0,
      'updated_at': now,
    }, where: 'id = ?', whereArgs: [primaryId]);
    return primaryId;
  }

  /// Stores the final bill breakdown so reports show the real sale
  /// (after discount / tax / delivery), not just the item subtotal.
  static Future<void> saveBillTotals(
    DatabaseExecutor db,
    String orderId, {
    double discount = 0,
    double tax = 0,
    double deliveryCharge = 0,
    required double grandTotal,
    bool countPrint = false,
  }) async {
    if (orderId.isEmpty) return;
    final now = DateTime.now().toIso8601String();
    final row = await db.query('orders', columns: ['print_count'], where: 'id = ?', whereArgs: [orderId]);
    if (row.isEmpty) return;
    await db.update('orders', {
      'discount': discount,
      'tax': tax,
      'delivery_charge': deliveryCharge,
      'grand_total': grandTotal,
      if (countPrint) 'print_count': asInt(row.first['print_count']) + 1,
      if (countPrint) 'printed_at': now,
      'updated_at': now,
    }, where: 'id = ?', whereArgs: [orderId]);
  }

  /// Completes one order: assigns a bill number if it has none, stores the
  /// settled amount and time. Safe to call on an already-completed order.
  static Future<SettledOrder?> completeOrder(DatabaseExecutor txn, String orderId, String paymentMethod, {double? paidAmount}) async {
    final rows = await txn.query('orders', where: 'id = ?', whereArgs: [orderId]);
    if (rows.isEmpty) return null;
    final o = rows.first;
    final total = asDouble(o['total']);
    var grand = asDouble(o['grand_total']);
    if (grand <= 0) grand = total;
    var bill = asInt(o['bill_number']);
    if (bill == 0) bill = await nextBillNumber(txn);
    final now = DateTime.now().toIso8601String();
    await txn.update('orders', {
      'status': 'completed',
      'payment_method': paymentMethod,
      'bill_number': bill,
      'grand_total': grand,
      'paid_amount': paidAmount ?? grand,
      'settled_at': now,
      'updated_at': now,
    }, where: 'id = ?', whereArgs: [orderId]);
    return SettledOrder(orderId, bill, total, grand);
  }

  /// Settles everything open on a table as ONE bill.
  static Future<List<SettledOrder>> completeTable(DatabaseExecutor txn, String tableId, String paymentMethod, {double? paidAmount}) async {
    final primary = await consolidateTable(txn, tableId);
    if (primary == null) return const [];
    final s = await completeOrder(txn, primary, paymentMethod, paidAmount: paidAmount);
    return s == null ? const [] : [s];
  }

  /// Puts a table back to blank after settling. If the captain had created
  /// a duplicate table with the same label (new party on a printed table),
  /// one of the two is removed so only one remains.
  /// Returns true if a duplicate table was deleted.
  static Future<bool> resetTableAfterSettle(DatabaseExecutor txn, String tableId) async {
    // NOTE: rowid must be selected explicitly — `SELECT *` does not return
    // it for tables with a TEXT primary key. Reading it without selecting
    // it was the "Null is not a subtype of int" settle crash.
    final me = await txn.query('tables', columns: ['rowid', 'id', 'label', 'section_id'], where: 'id = ?', whereArgs: [tableId]);
    const blank = {'status': 'blank', 'item_count': 0, 'amount': 0, 'kot_time': null};
    if (me.isEmpty) return false;
    final label = asStr(me.first['label']);
    final section = asStr(me.first['section_id']);
    final myRowid = asInt(me.first['rowid']);
    final dups = await txn.query('tables',
        columns: ['rowid', 'id', 'status'],
        where: 'id != ? AND label = ? AND section_id = ?',
        whereArgs: [tableId, label, section],
        orderBy: 'rowid ASC');
    if (dups.isEmpty) {
      await txn.update('tables', blank, where: 'id = ?', whereArgs: [tableId]);
      return false;
    }
    final other = dups.first;
    final otherId = asStr(other['id']);
    final otherBusy = asStr(other['status'], 'blank') != 'blank';
    final otherHasOpen = (await txn.query('orders',
            columns: ['id'], where: 'table_id = ? AND status IN $openStatuses', whereArgs: [otherId], limit: 1))
        .isNotEmpty;
    if (myRowid > asInt(other['rowid'])) {
      // I am the newer (temporary) copy.
      if (otherBusy || otherHasOpen) {
        // Original still has a customer → remove this temporary copy.
        await txn.delete('tables', where: 'id = ?', whereArgs: [tableId]);
      } else {
        // Original is free → keep the original, remove the copy.
        await txn.delete('tables', where: 'id = ?', whereArgs: [tableId]);
        await txn.update('tables', blank, where: 'id = ?', whereArgs: [otherId]);
      }
      return true;
    }
    // I am the original; the other is a newer temporary copy.
    if (otherBusy || otherHasOpen) {
      // New party is still sitting on the copy → keep the copy running,
      // remove the original (now settled) so only one tile remains.
      await txn.delete('tables', where: 'id = ?', whereArgs: [tableId]);
      return true;
    }
    // Copy is empty → remove it, keep the original blank.
    await txn.delete('tables', where: 'id = ?', whereArgs: [otherId]);
    await txn.update('tables', blank, where: 'id = ?', whereArgs: [tableId]);
    return true;
  }

  /// Writes the FULL cart of a table (or a single order) to the DB:
  /// additions, quantity changes AND removals — also after the bill was
  /// printed. Every change is recorded in `order_item_changes`.
  /// If items change after printing, the order goes back to 'active'
  /// (the printed bill is outdated) and the stored grand total is reset.
  static Future<SyncResult> syncItems(
    Database db, {
    required List<OrderItem> items,
    String? tableId,
    String? orderId,
    String? tableLabel,
  }) async {
    final clean = items.where((i) => i.quantity > 0).toList();
    return db.transaction<SyncResult>((txn) async {
      String? primaryId;
      if (tableId != null) primaryId = await consolidateTable(txn, tableId);
      if (primaryId == null && orderId != null && orderId.isNotEmpty) {
        final r = await txn.query('orders', columns: ['id'], where: 'id = ? AND status IN $openStatuses', whereArgs: [orderId]);
        if (r.isNotEmpty) primaryId = asStr(r.first['id']);
      }
      if (primaryId == null) return const SyncResult(orderId: '', billNumber: 0);

      final row = (await txn.query('orders', where: 'id = ?', whereArgs: [primaryId])).first;
      final wasPrinted = asStr(row['status']) == 'printed';
      final oldRows = await txn.query('order_items', where: 'order_id = ?', whereArgs: [primaryId]);
      final oldItems = oldRows.map(itemFromRow).toList();

      Map<String, double> qty(List<OrderItem> l) {
        final m = <String, double>{};
        for (final i in l) {
          m[itemKey(i)] = (m[itemKey(i)] ?? 0) + i.quantity;
        }
        return m;
      }

      final oldQ = qty(oldItems);
      final newQ = qty(clean);
      final byKey = <String, OrderItem>{};
      for (final i in [...oldItems, ...clean]) {
        byKey.putIfAbsent(itemKey(i), () => i);
      }
      final added = <OrderItem>[];
      final removed = <OrderItem>[];
      final now = DateTime.now().toIso8601String();
      for (final k in {...oldQ.keys, ...newQ.keys}) {
        final diff = (newQ[k] ?? 0) - (oldQ[k] ?? 0);
        if (diff.abs() < 0.0001) continue;
        final src = byKey[k]!;
        (diff > 0 ? added : removed).add(copyItem(src, quantity: diff.abs()));
        await txn.insert('order_item_changes', {
          'order_id': primaryId,
          'table_label': tableLabel ?? row['table_label'],
          'item_name': src.name,
          'price': src.price,
          'qty_change': diff,
          'after_print': wasPrinted ? 1 : 0,
          'created_at': now,
        });
      }

      var bill = asInt(row['bill_number']);
      if (bill == 0) bill = await nextBillNumber(txn);
      if (added.isEmpty && removed.isEmpty) {
        if (asInt(row['bill_number']) == 0) {
          await txn.update('orders', {'bill_number': bill}, where: 'id = ?', whereArgs: [primaryId]);
        }
        return SyncResult(orderId: primaryId, billNumber: bill, wasPrinted: wasPrinted);
      }

      await txn.delete('order_items', where: 'order_id = ?', whereArgs: [primaryId]);
      for (final it in clean) {
        await txn.insert('order_items', {
          'order_id': primaryId,
          'item_id': it.id,
          'item_name': it.name,
          'price': it.price,
          'quantity': it.quantity,
          'is_parcel': it.isParcel ? 1 : 0,
          'note': it.note,
        });
      }
      await txn.update('orders', {
        'total': Money.fromOrderItems(clean).rupees,
        'bill_number': bill,
        'status': clean.isEmpty ? 'cancelled' : 'active',
        'grand_total': 0,
        'updated_at': now,
      }, where: 'id = ?', whereArgs: [primaryId]);
      return SyncResult(orderId: primaryId, billNumber: bill, added: added, removed: removed, wasPrinted: wasPrinted);
    });
  }

  /// Current amount / item count of a table from its open orders.
  static Future<(double amount, double count)> tableTotals(DatabaseExecutor db, String tableId) async {
    final rows = await db.rawQuery(
      'SELECT oi.price, oi.quantity FROM order_items oi JOIN orders o ON o.id = oi.order_id '
      'WHERE o.table_id = ? AND o.status IN $openStatuses',
      [tableId],
    );
    double count = 0;
    for (final r in rows) {
      count += asDouble(r['quantity']);
    }
    return (Money.fromOrderItems(rows).rupees, count);
  }

  /// Keeps the table timer running from the first order: returns the
  /// existing start time if the table is already occupied, else [now].
  static Future<String> keepOrStartTimer(DatabaseExecutor db, String tableId, String now) async {
    final t = await db.query('tables', columns: ['status', 'kot_time'], where: 'id = ?', whereArgs: [tableId]);
    if (t.isEmpty) return now;
    final existing = t.first['kot_time'] as String?;
    if (asStr(t.first['status'], 'blank') != 'blank' && existing != null && DateTime.tryParse(existing) != null) {
      return existing;
    }
    return now;
  }
}
