import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:uuid/uuid.dart';
import '../data/database_helper.dart';
import '../models/order_model.dart';
import '../utils/db_num.dart';

/// Everything currently open on one table (all active + printed orders merged).
class TableCart {
  final String? orderId; // primary (oldest) open order on the table
  final List<OrderItem> items;
  final int billNumber;
  final bool isPrinted; // bill already printed for the current items
  final OrderType type;
  final CustomerDetails? customer;
  final String? orderNote;
  final String? captainName;

  const TableCart({
    this.orderId,
    this.items = const [],
    this.billNumber = 0,
    this.isPrinted = false,
    this.type = OrderType.dineIn,
    this.customer,
    this.orderNote,
    this.captainName,
  });

  bool get isEmpty => items.isEmpty;
}

/// Result of writing a cart to the DB.
class SyncResult {
  final String orderId;
  final int billNumber;
  final bool changed; // items differ from what was stored before
  final bool wasPrinted; // the order had a printed bill before this sync
  final List<OrderItem> added; // qty increases (for KOT)
  final List<OrderItem> removed; // qty decreases (for cancel KOT)

  const SyncResult({
    required this.orderId,
    required this.billNumber,
    required this.changed,
    required this.wasPrinted,
    this.added = const [],
    this.removed = const [],
  });
}

class OrderProvider extends ChangeNotifier {
  final List<Order> _activeOrders = [];
  final List<Order> _completedOrders = [];
  final List<HoldOrder> _holdOrders = [];
  int _billCounter = 0;
  bool _loading = false;

  List<Order> get activeOrders => _activeOrders;
  List<Order> get completedOrders => _completedOrders;
  List<HoldOrder> get holdOrders => _holdOrders;
  int get currentBillCounter => _billCounter;

  static String itemKey(OrderItem i) =>
      '${i.name}|${i.price.toStringAsFixed(2)}|${i.isParcel ? 1 : 0}|${i.note.trim()}';

  static OrderItem _itemFromRow(Map<String, Object?> i) => OrderItem(
        id: asStr(i['item_id']),
        name: asStr(i['item_name']),
        price: asDouble(i['price']),
        quantity: asDouble(i['quantity'], 1),
        isParcel: asInt(i['is_parcel']) == 1,
        note: asStr(i['note']),
      );

  Order _orderFromRow(Map<String, Object?> row, List<Map<String, Object?>> items) {
    final custName = asStr(row['customer_name']);
    final custMobile = asStr(row['customer_mobile']);
    final note = asStr(row['order_note']);
    return Order(
      id: asStr(row['id']),
      type: parseOrderType(row['order_type']),
      tableId: row['table_id'] as String?,
      tableLabel: row['table_label'] as String?,
      paymentMethod: parsePaymentMethod(row['payment_method']),
      createdAt: DateTime.tryParse(asStr(row['created_at'])) ?? DateTime.now(),
      customer: (custName.isNotEmpty || custMobile.isNotEmpty)
          ? CustomerDetails(
              name: custName,
              mobile: custMobile,
              address: asStr(row['customer_address']),
              locality: asStr(row['customer_locality']),
            )
          : null,
      orderNote: note.isNotEmpty ? note : null,
      items: items.map(_itemFromRow).toList(),
    );
  }

  Future<List<Order>> _ordersWithItems(DatabaseExecutor db, List<Map<String, Object?>> rows) async {
    final result = <Order>[];
    for (final row in rows) {
      try {
        final items = await db.query('order_items', where: 'order_id = ?', whereArgs: [row['id']], orderBy: 'id');
        result.add(_orderFromRow(row, items));
      } catch (e) {
        // One corrupt row must never break the whole list.
        debugPrint('OrderProvider: skipping bad order ${row['id']}: $e');
      }
    }
    return result;
  }

  Future<void> loadOrders() async {
    if (_loading) return; // home screen refreshes every 3s; don't stack loads
    _loading = true;
    try {
      final db = await DatabaseHelper.database;

      final activeRows = await db.query('orders', where: "status IN ('active','printed')", orderBy: 'created_at');
      final active = await _ordersWithItems(db, activeRows);

      final completedRows = await db.query('orders', where: "status = 'completed'", orderBy: 'created_at DESC', limit: 50);
      final completed = await _ordersWithItems(db, completedRows);

      final holdRows = await db.query('hold_orders', orderBy: 'created_at DESC');
      final holds = <HoldOrder>[];
      for (final row in holdRows) {
        try {
          final list = jsonDecode(asStr(row['items_json'], '[]')) as List;
          holds.add(HoldOrder(
            id: asStr(row['id']),
            orderType: parseOrderType(row['order_type']),
            tableId: row['table_id'] as String?,
            tableLabel: row['table_label'] as String?,
            customerMobile: row['customer_mobile'] as String?,
            customerName: row['customer_name'] as String?,
            items: list.map((i) => OrderItem(
                  id: asStr(i['id']),
                  name: asStr(i['name']),
                  price: asDouble(i['price']),
                  quantity: asDouble(i['quantity'], 1),
                  isParcel: i['isParcel'] == true,
                  note: asStr(i['note']),
                )).toList(),
            total: asDouble(row['total']),
            createdAt: DateTime.tryParse(asStr(row['created_at'])) ?? DateTime.now(),
          ));
        } catch (e) {
          debugPrint('OrderProvider: skipping bad hold order ${row['id']}: $e');
        }
      }

      _billCounter = await _todayMaxBill(db);

      _activeOrders
        ..clear()
        ..addAll(active);
      _completedOrders
        ..clear()
        ..addAll(completed);
      _holdOrders
        ..clear()
        ..addAll(holds);
      notifyListeners();
    } catch (e) {
      debugPrint('OrderProvider.loadOrders failed: $e');
    } finally {
      _loading = false;
    }
  }

  static Future<int> _todayMaxBill(DatabaseExecutor db) async {
    final r = await db.rawQuery(
      "SELECT MAX(bill_number) AS m FROM orders WHERE DATE(created_at) = DATE('now','localtime')",
    );
    return asInt(r.first['m']);
  }

  /// Next bill number for today. Call inside a transaction so two tills /
  /// captain requests can never get the same number.
  static Future<int> nextBillNumber(DatabaseExecutor db) async => (await _todayMaxBill(db)) + 1;

  // ─────────────────────────────────────────────────────────────────────────
  // TABLE ORDERS — single source of truth.
  // The billing screen always edits the FULL list of items on a table and
  // writes it back with [syncOrder]. That makes add / remove / qty change work
  // the same way before KOT, after KOT and after the bill is printed.
  // ─────────────────────────────────────────────────────────────────────────

  /// Loads everything open on a table (merging multiple captain/POS orders).
  Future<TableCart> loadTableCart(String tableId) async {
    final db = await DatabaseHelper.database;
    final orders = await db.query('orders',
        where: "table_id = ? AND status IN ('active','printed')", whereArgs: [tableId], orderBy: 'created_at');
    if (orders.isEmpty) return const TableCart();
    return _cartFromOrders(db, orders);
  }

  /// Loads a single open (non-table) order, e.g. pickup / delivery from Recent.
  Future<TableCart> loadOrderCart(String orderId) async {
    final db = await DatabaseHelper.database;
    final orders = await db.query('orders', where: "id = ? AND status IN ('active','printed')", whereArgs: [orderId]);
    if (orders.isEmpty) return const TableCart();
    return _cartFromOrders(db, orders);
  }

  Future<TableCart> _cartFromOrders(DatabaseExecutor db, List<Map<String, Object?>> orders) async {
    final merged = <String, OrderItem>{};
    final order = <String>[];
    String? custName, custMobile, custAddress, custLocality, note, captain;
    int bill = 0;
    bool printed = false;
    for (final o in orders) {
      custName ??= _nonEmpty(o['customer_name']);
      custMobile ??= _nonEmpty(o['customer_mobile']);
      custAddress ??= _nonEmpty(o['customer_address']);
      custLocality ??= _nonEmpty(o['customer_locality']);
      note ??= _nonEmpty(o['order_note']);
      captain ??= _nonEmpty(o['captain_name']);
      if (bill == 0) bill = asInt(o['bill_number']);
      if (asStr(o['status']) == 'printed') printed = true;
      final rows = await db.query('order_items', where: 'order_id = ?', whereArgs: [o['id']], orderBy: 'id');
      for (final r in rows) {
        final it = _itemFromRow(r);
        if (it.quantity <= 0) continue;
        final k = itemKey(it);
        if (merged.containsKey(k)) {
          merged[k]!.quantity += it.quantity;
        } else {
          merged[k] = it;
          order.add(k);
        }
      }
    }
    // If any order on the table is still 'active' (items added after print),
    // the printed bill is outdated.
    if (orders.any((o) => asStr(o['status']) == 'active')) printed = false;
    final hasCustomer = custName != null || custMobile != null;
    return TableCart(
      orderId: asStr(orders.first['id']),
      items: order.map((k) => merged[k]!).toList(),
      billNumber: bill,
      isPrinted: printed,
      type: parseOrderType(orders.first['order_type']),
      customer: hasCustomer
          ? CustomerDetails(name: custName ?? '', mobile: custMobile ?? '', address: custAddress ?? '', locality: custLocality ?? '')
          : null,
      orderNote: note,
      captainName: captain,
    );
  }

  static String? _nonEmpty(Object? v) {
    final s = asStr(v).trim();
    return s.isEmpty ? null : s;
  }

  static Map<String, double> _qtyMap(Iterable<OrderItem> items) {
    final m = <String, double>{};
    for (final i in items) {
      m[itemKey(i)] = (m[itemKey(i)] ?? 0) + i.quantity;
    }
    return m;
  }

  /// Writes the FULL cart for a table (or a single non-table order) to the DB.
  ///
  /// * Merges every open order of the table into one (keeps the oldest order's
  ///   bill number, moves its KOTs) so there is exactly one bill per table.
  /// * Replaces the item list with [items] — additions, removals and quantity
  ///   changes all work, also after the bill was printed.
  /// * Records every change in `order_item_changes` (audit, shown in reports).
  /// * If items changed after the bill was printed, the order goes back to
  ///   'active' so the table shows "bill needs reprint".
  /// * Everything happens in one transaction: either all of it is saved or none.
  Future<SyncResult> syncOrder({
    required OrderType type,
    required List<OrderItem> items,
    String? orderId,
    String? tableId,
    String? tableLabel,
    CustomerDetails? customer,
    String? orderNote,
    String? captainName,
    PaymentMethod paymentMethod = PaymentMethod.cash,
  }) async {
    final db = await DatabaseHelper.database;
    final cleanItems = items.where((i) => i.quantity > 0).toList();

    final result = await db.transaction<SyncResult>((txn) async {
      final now = DateTime.now().toIso8601String();

      // 1. Find the open orders this cart replaces.
      List<Map<String, Object?>> open = [];
      if (tableId != null) {
        open = await txn.query('orders',
            where: "table_id = ? AND status IN ('active','printed')", whereArgs: [tableId], orderBy: 'created_at');
      }
      if (open.isEmpty && orderId != null && orderId.isNotEmpty) {
        open = await txn.query('orders', where: "id = ? AND status IN ('active','printed')", whereArgs: [orderId]);
      }

      // 2. Nothing open yet → create a fresh order.
      if (open.isEmpty) {
        if (cleanItems.isEmpty) {
          return const SyncResult(orderId: '', billNumber: 0, changed: false, wasPrinted: false);
        }
        final bill = await nextBillNumber(txn);
        final id = const Uuid().v4();
        final total = money(cleanItems.fold<double>(0, (s, i) => s + i.total));
        await txn.insert('orders', {
          'id': id,
          'order_type': type.name,
          'table_id': tableId,
          'table_label': tableLabel,
          'customer_mobile': customer?.mobile,
          'customer_name': customer?.name,
          'customer_address': customer?.address,
          'customer_locality': customer?.locality,
          'captain_name': captainName,
          'payment_method': paymentMethod.name,
          'status': 'active',
          'total': total,
          'grand_total': total,
          'bill_number': bill,
          'source': 'pos',
          'order_note': orderNote ?? '',
          'created_at': now,
          'updated_at': now,
        });
        for (final it in cleanItems) {
          await _insertItem(txn, id, it);
        }
        return SyncResult(
          orderId: id,
          billNumber: bill,
          changed: true,
          wasPrinted: false,
          added: cleanItems.map(_copy).toList(),
        );
      }

      // 3. Merge all open orders into the oldest one.
      final primary = open.first;
      final primaryId = asStr(primary['id']);
      // Bill counts as printed only if EVERY open order was on it. If the
      // captain added items after printing, the printed bill is already stale.
      final anyPrinted = open.any((o) => asStr(o['status']) == 'printed');
      final wasPrinted = open.every((o) => asStr(o['status']) == 'printed');
      final oldItems = <OrderItem>[];
      for (final o in open) {
        final rows = await txn.query('order_items', where: 'order_id = ?', whereArgs: [o['id']]);
        oldItems.addAll(rows.map(_itemFromRow));
      }
      int bill = 0;
      for (final o in open) {
        if (asInt(o['bill_number']) > 0) { bill = asInt(o['bill_number']); break; }
      }
      if (bill == 0) bill = await nextBillNumber(txn);

      for (final o in open.skip(1)) {
        final secId = asStr(o['id']);
        await txn.update('kots', {'order_id': primaryId}, where: 'order_id = ?', whereArgs: [secId]);
        await txn.update('order_item_changes', {'order_id': primaryId}, where: 'order_id = ?', whereArgs: [secId]);
        await txn.delete('order_items', where: 'order_id = ?', whereArgs: [secId]);
        await txn.delete('orders', where: 'id = ?', whereArgs: [secId]);
      }

      // 4. Diff old vs new (for KOT + audit).
      final oldQ = _qtyMap(oldItems);
      final newQ = _qtyMap(cleanItems);
      final byKey = <String, OrderItem>{};
      for (final i in [...oldItems, ...cleanItems]) {
        byKey.putIfAbsent(itemKey(i), () => i);
      }
      final added = <OrderItem>[];
      final removed = <OrderItem>[];
      for (final k in {...oldQ.keys, ...newQ.keys}) {
        final diff = (newQ[k] ?? 0) - (oldQ[k] ?? 0);
        if (diff.abs() < 0.0001) continue;
        final src = byKey[k]!;
        final copy = _copy(src)..quantity = diff.abs();
        (diff > 0 ? added : removed).add(copy);
        await txn.insert('order_item_changes', {
          'order_id': primaryId,
          'table_label': tableLabel ?? primary['table_label'],
          'item_name': src.name,
          'price': src.price,
          'qty_change': diff,
          'after_print': anyPrinted ? 1 : 0,
          'created_at': now,
        });
      }
      final changed = added.isNotEmpty || removed.isNotEmpty || open.length > 1;

      // 5. Replace items on the primary order.
      await txn.delete('order_items', where: 'order_id = ?', whereArgs: [primaryId]);
      for (final it in cleanItems) {
        await _insertItem(txn, primaryId, it);
      }
      final total = money(cleanItems.fold<double>(0, (s, i) => s + i.total));
      final itemsChanged = added.isNotEmpty || removed.isNotEmpty;
      await txn.update('orders', {
        'order_type': type.name,
        'total': total,
        'bill_number': bill,
        'updated_at': now,
        if (tableLabel != null) 'table_label': tableLabel,
        if (customer != null && (customer.name.isNotEmpty || customer.mobile.isNotEmpty)) ...{
          'customer_name': customer.name,
          'customer_mobile': customer.mobile,
          'customer_address': customer.address,
          'customer_locality': customer.locality,
        },
        if (orderNote != null) 'order_note': orderNote,
        if (captainName != null && captainName.isNotEmpty) 'captain_name': captainName,
        // Items changed after print → printed bill is outdated.
        'status': (wasPrinted && !itemsChanged) ? 'printed' : 'active',
        if (anyPrinted && (itemsChanged || !wasPrinted)) 'grand_total': total,
      }, where: 'id = ?', whereArgs: [primaryId]);

      return SyncResult(
        orderId: primaryId,
        billNumber: bill,
        changed: changed,
        wasPrinted: anyPrinted,
        added: added,
        removed: removed,
      );
    });

    if (result.orderId.isNotEmpty && cleanItems.isEmpty) {
      // Every item removed → cancel the order instead of leaving a ₹0 bill.
      await cancelOrder(result.orderId);
    }
    _billCounter = result.billNumber > _billCounter ? result.billNumber : _billCounter;
    await loadOrders();
    return result;
  }

  static OrderItem _copy(OrderItem i) => OrderItem(
        id: i.id, name: i.name, price: i.price, quantity: i.quantity, isParcel: i.isParcel, note: i.note);

  static Future<void> _insertItem(DatabaseExecutor txn, String orderId, OrderItem it) async {
    await txn.insert('order_items', {
      'order_id': orderId,
      'item_id': it.id,
      'item_name': it.name,
      'price': it.price,
      'quantity': it.quantity,
      'is_parcel': it.isParcel ? 1 : 0,
      'note': it.note,
    });
  }

  /// Marks an order's bill as printed and stores the final bill breakdown.
  Future<void> markBillPrinted(
    String orderId, {
    double discount = 0,
    double tax = 0,
    double deliveryCharge = 0,
    double? grandTotal,
    bool keepActive = false,
  }) async {
    if (orderId.isEmpty) return;
    final db = await DatabaseHelper.database;
    final now = DateTime.now().toIso8601String();
    final row = await db.query('orders', columns: ['total', 'print_count'], where: 'id = ?', whereArgs: [orderId]);
    if (row.isEmpty) return;
    final total = asDouble(row.first['total']);
    await db.update('orders', {
      if (!keepActive) 'status': 'printed',
      'discount': money(discount),
      'tax': money(tax),
      'delivery_charge': money(deliveryCharge),
      'grand_total': money(grandTotal ?? total),
      'print_count': asInt(row.first['print_count']) + 1,
      'printed_at': now,
      'updated_at': now,
    }, where: "id = ? AND status IN ('active','printed')", whereArgs: [orderId]);
    await loadOrders();
  }

  /// Stores the bill breakdown (discount / tax / grand total) without marking
  /// the bill as printed. Used when settling.
  Future<void> saveBillTotals(String orderId, {double discount = 0, double tax = 0, double deliveryCharge = 0, required double grandTotal}) async {
    if (orderId.isEmpty) return;
    final db = await DatabaseHelper.database;
    await db.update('orders', {
      'discount': money(discount),
      'tax': money(tax),
      'delivery_charge': money(deliveryCharge),
      'grand_total': money(grandTotal),
      'updated_at': DateTime.now().toIso8601String(),
    }, where: 'id = ?', whereArgs: [orderId]);
  }

  /// Settles (completes) every open order on a table.
  Future<void> settleTable(String tableId, String paymentMethod, {double? paidAmount}) async {
    final db = await DatabaseHelper.database;
    final now = DateTime.now().toIso8601String();
    await db.transaction((txn) async {
      final open = await txn.query('orders',
          where: "table_id = ? AND status IN ('active','printed')", whereArgs: [tableId]);
      for (final o in open) {
        await _complete(txn, o, paymentMethod, now, paidAmount: open.length == 1 ? paidAmount : null);
      }
    });
    await loadOrders();
  }

  Future<void> completeOrder(String orderId, PaymentMethod method, {double? paidAmount}) =>
      completeOrderWith(orderId, method.name, paidAmount: paidAmount);

  Future<void> completeOrderWith(String orderId, String paymentMethod, {double? paidAmount}) async {
    final db = await DatabaseHelper.database;
    final now = DateTime.now().toIso8601String();
    await db.transaction((txn) async {
      final rows = await txn.query('orders', where: 'id = ?', whereArgs: [orderId]);
      if (rows.isEmpty) return;
      await _complete(txn, rows.first, paymentMethod, now, paidAmount: paidAmount);
    });
    await loadOrders();
  }

  static Future<void> _complete(DatabaseExecutor txn, Map<String, Object?> o, String payment, String now, {double? paidAmount}) async {
    final total = asDouble(o['total']);
    var grand = asDouble(o['grand_total']);
    if (grand <= 0) grand = total;
    var bill = asInt(o['bill_number']);
    if (bill == 0) bill = await nextBillNumber(txn);
    await txn.update('orders', {
      'status': 'completed',
      'payment_method': payment,
      'bill_number': bill,
      'grand_total': money(grand),
      'paid_amount': money(paidAmount ?? grand),
      'settled_at': now,
      'updated_at': now,
    }, where: 'id = ?', whereArgs: [o['id']]);
  }

  /// Cancels an open order (all items removed). Kept in DB as 'cancelled'
  /// so the audit trail stays, but never counted in sales.
  Future<void> cancelOrder(String orderId) async {
    final db = await DatabaseHelper.database;
    await db.update('orders', {
      'status': 'cancelled',
      'total': 0,
      'grand_total': 0,
      'updated_at': DateTime.now().toIso8601String(),
    }, where: 'id = ?', whereArgs: [orderId]);
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Legacy API (pickup / delivery quick orders, older call sites)
  // ─────────────────────────────────────────────────────────────────────────

  /// Appends [items] to the open order of a table, or creates a new order.
  /// For tables prefer [syncOrder] with the full cart.
  Future<String> saveOrUpdateOrder({
    required OrderType type,
    required List<OrderItem> items,
    String? tableId,
    String? tableLabel,
    CustomerDetails? customer,
    PaymentMethod paymentMethod = PaymentMethod.cash,
    bool markCompleted = false,
    String? orderNote,
  }) async {
    if (tableId != null) {
      // Append to whatever is open on the table, then write the full cart.
      final current = await loadTableCart(tableId);
      final merged = <OrderItem>[...current.items.map(_copy)];
      for (final it in items) {
        final idx = merged.indexWhere((m) => itemKey(m) == itemKey(it));
        if (idx >= 0) {
          merged[idx].quantity += it.quantity;
        } else {
          merged.add(_copy(it));
        }
      }
      final res = await syncOrder(
        type: type, items: merged, tableId: tableId, tableLabel: tableLabel,
        customer: customer, orderNote: orderNote, paymentMethod: paymentMethod,
      );
      if (markCompleted && res.orderId.isNotEmpty) {
        await completeOrder(res.orderId, paymentMethod);
      }
      return res.orderId;
    }

    if (items.isEmpty) return '';
    final res = await syncOrder(
      type: type, items: items, customer: customer, orderNote: orderNote, paymentMethod: paymentMethod,
    );
    if (markCompleted && res.orderId.isNotEmpty) {
      await completeOrder(res.orderId, paymentMethod);
    }
    return res.orderId;
  }

  Future<int> generateKOT({
    required String orderId,
    required List<OrderItem> items,
    String status = 'active',
  }) async {
    final db = await DatabaseHelper.database;
    final kotNumber = await db.transaction<int>((txn) async {
      final kotResult = await txn.rawQuery(
        "SELECT MAX(kot_number) as m FROM kots WHERE DATE(created_at) = DATE('now', 'localtime')",
      );
      final number = asInt(kotResult.first['m']) + 1;
      final kotId = await txn.insert('kots', {
        'order_id': orderId,
        'kot_number': number,
        'status': status,
        'created_at': DateTime.now().toIso8601String(),
      });
      for (final item in items) {
        await txn.insert('kot_items', {
          'kot_id': kotId,
          'item_name': item.name,
          'quantity': item.quantity,
          'is_parcel': item.isParcel ? 1 : 0,
          'note': item.note,
        });
      }
      return number;
    });
    notifyListeners();
    return kotNumber;
  }

  /// Marks today's KOT [kotNumber] of an order as printed (removes it from
  /// the "pending KOT" panel).
  Future<void> markKotPrinted(String orderId, int kotNumber) async {
    final db = await DatabaseHelper.database;
    await db.update('kots', {'status': 'printed'},
        where: "order_id = ? AND kot_number = ? AND DATE(created_at) = DATE('now','localtime') AND (status IS NULL OR status != 'cancelled')",
        whereArgs: [orderId, kotNumber]);
  }

  Future<int> getBillNumber(String orderId) async {
    if (orderId.isEmpty) return _billCounter;
    final db = await DatabaseHelper.database;
    final rows = await db.query('orders', columns: ['bill_number'], where: 'id = ?', whereArgs: [orderId]);
    if (rows.isEmpty) return _billCounter;
    final b = asInt(rows.first['bill_number']);
    if (b > 0) return b;
    // Older rows without a number: assign one now so the bill and the report match.
    final next = await db.transaction<int>((txn) async {
      final n = await nextBillNumber(txn);
      await txn.update('orders', {'bill_number': n}, where: 'id = ?', whereArgs: [orderId]);
      return n;
    });
    _billCounter = next;
    return next;
  }

  Future<int> getBillNumberForTable(String tableId) async {
    final db = await DatabaseHelper.database;
    final rows = await db.query('orders', columns: ['id'],
        where: "table_id = ? AND status IN ('active','printed')", whereArgs: [tableId], orderBy: 'created_at', limit: 1);
    if (rows.isEmpty) return _billCounter;
    return getBillNumber(asStr(rows.first['id']));
  }

  Future<void> holdOrder({
    required OrderType type,
    required List<OrderItem> items,
    String? tableId,
    String? tableLabel,
    CustomerDetails? customer,
  }) async {
    final db = await DatabaseHelper.database;
    final id = const Uuid().v4();
    final total = items.fold<double>(0, (sum, item) => sum + item.total);
    final itemsJson = jsonEncode(items.map((i) => {'id': i.id, 'name': i.name, 'price': i.price, 'quantity': i.quantity, 'isParcel': i.isParcel, 'note': i.note}).toList());
    await db.insert('hold_orders', {
      'id': id,
      'order_type': type.name,
      'table_id': tableId,
      'table_label': tableLabel,
      'customer_mobile': customer?.mobile,
      'customer_name': customer?.name,
      'items_json': itemsJson,
      'total': total,
      'created_at': DateTime.now().toIso8601String(),
    });
    await loadOrders();
  }

  Future<HoldOrder?> resumeHoldOrder(String holdId) async {
    final db = await DatabaseHelper.database;
    final idx = _holdOrders.indexWhere((h) => h.id == holdId);
    if (idx < 0) return null;
    final hold = _holdOrders[idx];
    await db.delete('hold_orders', where: 'id = ?', whereArgs: [holdId]);
    _holdOrders.removeAt(idx);
    notifyListeners();
    return hold;
  }

  /// Get the active order for a table (with all items loaded)
  Order? getActiveOrderForTable(String tableId) {
    final matches = _activeOrders.where((o) => o.tableId == tableId).toList();
    if (matches.isEmpty) return null;
    return matches.first;
  }
}
