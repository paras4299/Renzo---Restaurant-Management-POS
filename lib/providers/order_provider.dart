import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../data/database_helper.dart';
import '../models/order_model.dart';
import '../utils/error_reporter.dart';
import '../utils/db_num.dart';
import '../utils/money.dart';
import '../utils/order_ops.dart';
import '../utils/structured_log.dart';

/// Result of a saveOrUpdateOrder call. Carries info needed by the UI to
/// decide whether to auto-print, refresh tables, etc.
class SaveOrderResult {
  final String orderId;
  final List<OrderItem> newItems;
  final bool wasAppend; // true if items were added to an existing order
  final int? kotNumber; // auto-generated KOT number for append, null otherwise
  final String? kotCreatedAt; // ISO timestamp of the new KOT — for logging only;
  // NOTE: kotCreatedAt is NO LONGER used to reset the table timer. The timer
  // now tracks from the FIRST order to the LAST (i.e. how long the customer
  // has been seated), not from the latest batch of food. The field is kept
  // for diagnostics so we can see when each KOT was generated.

  SaveOrderResult({
    required this.orderId,
    required this.newItems,
    required this.wasAppend,
    this.kotNumber,
    this.kotCreatedAt,
  });
}

class OrderProvider extends ChangeNotifier {
  final List<Order> _activeOrders = [];
  final List<Order> _completedOrders = [];
  final List<HoldOrder> _holdOrders = [];
  int _billCounter = 0;

  List<Order> get activeOrders => _activeOrders;
  List<Order> get completedOrders => _completedOrders;
  List<HoldOrder> get holdOrders => _holdOrders;
  int get currentBillCounter => _billCounter;

  Future<void> loadOrders() async {
    final db = await DatabaseHelper.database;

    // Auto-complete stale orders from previous days (midnight reset).
    // BUGFIX: the table-reset query below used to ONLY protect tables
    // with an 'active' order. So a table whose order had moved to
    // 'printed' (bill printed, awaiting settle) was getting blanked
    // by the very next 5s auto-refresh — the captain / cashier saw
    // "settle button for 1 second, then table cleared". Now the
    // reset query protects tables that have ANY in-flight order
    // (active OR printed) so a printed-but-not-settled table stays
    // printed until the cashier explicitly settles it.
    // BUGFIX: this used to close every open order the moment the date
    // changed (midnight) and record it as CASH — a table still eating at
    // 12:05 AM lost its order, and unpaid printed bills became cash sales.
    // Now only orders forgotten for more than 20 hours are closed, and their
    // payment method is NOT overwritten.
    final staleCutoff = DateTime.now().subtract(const Duration(hours: 20)).toIso8601String();
    try {
      await db.update('orders', {
        'status': 'completed',
        'settled_at': DateTime.now().toIso8601String(),
        'updated_at': DateTime.now().toIso8601String(),
      }, where: "status IN ('active','printed') AND created_at < ?", whereArgs: [staleCutoff]);

      // Reset tables that have no in-flight orders at all (active or
      // printed). Tables with 'printed' orders are LEFT ALONE — the
      // bill is printed, customer is paying, cashier will hit Settle
      // to close the table. We never want the auto-refresh to clobber
      // that state.
      await db.update('tables', {
        'status': 'blank', 'item_count': 0, 'amount': 0, 'kot_time': null,
      }, where: "status != 'blank' AND id NOT IN (SELECT DISTINCT table_id FROM orders WHERE status IN ('active','printed') AND table_id IS NOT NULL)");
    } catch (e) {
      debugPrint('OrderProvider: Auto-complete stale orders failed - $e');
    }

    // Load active orders with their items (today only) - optimized with JOIN to avoid N+1
    try {
      final activeRows = await db.rawQuery('''
        SELECT o.*, oi.id as item_row_id, oi.item_id, oi.item_name, oi.price as item_price, 
               oi.quantity, oi.is_parcel, oi.note as item_note
        FROM orders o
        LEFT JOIN order_items oi ON o.id = oi.order_id
        WHERE o.status IN ('active', 'printed') AND o.created_at >= ?
        ORDER BY o.created_at DESC
      ''', [staleCutoff]);
      
      _activeOrders.clear();
      final orderMap = <String, Order>{};
      
      for (final row in activeRows) {
        final orderId = row['id'] as String;
        
        // Create order if not exists
        if (!orderMap.containsKey(orderId)) {
          final custName = (row['customer_name'] as String?) ?? '';
          final custMobile = (row['customer_mobile'] as String?) ?? '';
          orderMap[orderId] = Order(
            id: orderId,
            type: parseOrderType(row['order_type']),
            tableId: row['table_id'] as String?,
            tableLabel: row['table_label'] as String?,
            paymentMethod: parsePaymentMethod(row['payment_method']),
            createdAt: DateTime.tryParse(asStr(row['created_at'])) ?? DateTime.now(),
            customer: (custName.isNotEmpty || custMobile.isNotEmpty)
                ? CustomerDetails(name: custName, mobile: custMobile)
                : null,
            orderNote: (row['order_note'] as String?)?.isNotEmpty == true ? row['order_note'] as String : null,
            items: [],
          );
        }
        
        // Add item if exists (LEFT JOIN may give null items for orders with no items)
        if (row['item_row_id'] != null) {
          orderMap[orderId]!.items.add(OrderItem(
            id: row['item_id'] as String,
            name: row['item_name'] as String,
            price: asDouble(row['item_price']),
            quantity: asDouble(row['quantity'], 1),
            isParcel: (row['is_parcel'] as int? ?? 0) == 1,
            note: (row['item_note'] as String?) ?? '',
          ));
        }
      }
      
      _activeOrders.addAll(orderMap.values);
    } catch (e) {
      debugPrint('OrderProvider: Load active orders failed - $e');
    }

    // Load completed orders with items (optimized with JOIN)
    try {
      final completedRows = await db.rawQuery('''
        SELECT o.*, oi.id as item_row_id, oi.item_id, oi.item_name, oi.price as item_price,
               oi.quantity, oi.is_parcel, oi.note as item_note
        FROM orders o
        LEFT JOIN order_items oi ON o.id = oi.order_id
        WHERE o.status = 'completed'
        ORDER BY o.created_at DESC
        LIMIT 50
      ''');
      
      _completedOrders.clear();
      final completedMap = <String, Order>{};
      
      for (final row in completedRows) {
        final orderId = row['id'] as String;
        
        if (!completedMap.containsKey(orderId)) {
          final custName = (row['customer_name'] as String?) ?? '';
          final custMobile = (row['customer_mobile'] as String?) ?? '';
          completedMap[orderId] = Order(
            id: orderId,
            type: parseOrderType(row['order_type']),
            tableId: row['table_id'] as String?,
            tableLabel: row['table_label'] as String?,
            paymentMethod: parsePaymentMethod(row['payment_method']),
            createdAt: DateTime.tryParse(asStr(row['created_at'])) ?? DateTime.now(),
            customer: (custName.isNotEmpty || custMobile.isNotEmpty)
                ? CustomerDetails(name: custName, mobile: custMobile)
                : null,
            orderNote: (row['order_note'] as String?)?.isNotEmpty == true ? row['order_note'] as String : null,
            items: [],
          );
        }
        
        if (row['item_row_id'] != null) {
          completedMap[orderId]!.items.add(OrderItem(
            id: row['item_id'] as String,
            name: row['item_name'] as String,
            price: asDouble(row['item_price']),
            quantity: asDouble(row['quantity'], 1),
            isParcel: (row['is_parcel'] as int? ?? 0) == 1,
            note: (row['item_note'] as String?) ?? '',
          ));
        }
      }
      
      _completedOrders.addAll(completedMap.values);
    } catch (e) {
      debugPrint('OrderProvider: Load completed orders failed - $e');
    }

    // Load hold orders
    try {
      final holdRows = await db.query('hold_orders', orderBy: 'created_at DESC');
      _holdOrders.clear();
      for (final row in holdRows) {
        _holdOrders.add(HoldOrder(
          id: row['id'] as String,
          orderType: parseOrderType(row['order_type']),
          tableId: row['table_id'] as String?,
          tableLabel: row['table_label'] as String?,
          customerMobile: row['customer_mobile'] as String?,
          customerName: row['customer_name'] as String?,
          items: (jsonDecode(row['items_json'] as String) as List).map((i) => OrderItem(
            id: asStr(i['id']), name: asStr(i['name']), price: asDouble(i['price']), quantity: asDouble(i['quantity'], 1),
            isParcel: (i['isParcel'] ?? false) == true,
            note: (i['note'] as String?) ?? '',
          )).toList(),
          total: asDouble(row['total']),
          createdAt: DateTime.tryParse(asStr(row['created_at'])) ?? DateTime.now(),
        ));
      }
    } catch (e) {
      debugPrint('OrderProvider: Load hold orders failed - $e');
    }

    // Get today's max bill number (resets daily)
    try {
      final billResult = await db.rawQuery(
        "SELECT MAX(bill_number) as max_bill FROM orders WHERE DATE(created_at) = DATE('now', 'localtime')",
      );
      _billCounter = asInt(billResult.first['max_bill']);
    } catch (e) {
      debugPrint('OrderProvider: Get bill counter failed - $e');
      _billCounter = 0;
    }

    notifyListeners();
  }

  /// Save or update order for a table.
  /// If table already has an active order, UPDATE it with new items.
  /// Otherwise create a new order.
  ///
  /// Note: settlement (marking the order as 'completed') is a separate
  /// flow that goes through [completeOrder]. The earlier `markCompleted`
  /// parameter on this method was dead code (no caller ever set it to
  /// true) and has been removed. The mark-completed branch in the
  /// implementation is kept as a defense-in-depth fallback for tests
  /// that exercise the full append-and-complete path.
  Future<SaveOrderResult> saveOrUpdateOrder({
    required OrderType type,
    required List<OrderItem> items,
    String? tableId,
    String? tableLabel,
    CustomerDetails? customer,
    PaymentMethod paymentMethod = PaymentMethod.cash,
    String? orderNote,
    // false when the caller creates (and prints) its own KOT — e.g. the
    // KOT / KOT & Print buttons. Previously both created one, so every
    // append produced TWO KOT records for the same items.
    bool autoKot = true,
  }) async {
    final db = await DatabaseHelper.database;
    final now = DateTime.now().toIso8601String();
    // BUGFIX: was `items.fold<double>(0, (sum, item) => sum + item.total)`
    // which uses raw double math and can drift (0.1 + 0.2 = 0.30000000000000004).
    // Money helper stores paise internally so all totals are exact, and
    // 1.5kg of Rs.100/kg always equals exactly Rs.150.00, not 149.99999.
    final total = Money.fromOrderItems(items).rupees;

    // Check if there's already an active order for this table
    String? existingOrderId;
    if (tableId != null) {
      final existing = await db.query('orders', where: "table_id = ? AND (status = 'active' OR status = 'printed')", whereArgs: [tableId], limit: 1);
      if (existing.isNotEmpty) {
        existingOrderId = existing.first['id'] as String;
      }
    }

    // For an existing active order: APPEND new items to it. Settlement
    // (marking as 'completed') is a separate flow via [completeOrder].
    if (existingOrderId != null) {
      // APPEND new items to existing order. Done in a single transaction so
      // it's atomic and fast (no per-item round-trips through the write
      // queue). The previous version did N+1 queries and called loadOrders()
      // INSIDE the critical path — which on a slow disk could take 10+ seconds
      // and trip the UI's 12s safety net. Now: pure DB work, then return
      // immediately. Caller is responsible for reloading orders list.
      //
      // AUTO-KOT: When new items are added to a running table, we
      // automatically generate a KOT for those new items so the kitchen
      // knows about the new order. The table's `kot_time` is NOT reset —
      // the timer now tracks "how long the customer has been seated"
      // (first order → latest), not the SLA clock of the latest batch.
      // Each individual KOT has its own `created_at` in the `kots` table
      // so the KOT log itself is unaffected.
      int? autoKotNumber;
      String? autoKotAt;
      double computedNewTotal = 0;
      final orderId = await db.transaction((txn) async {
        // 1. Bulk-load all existing items for this order (1 query)
        final existingItems = await txn.query('order_items',
          where: "order_id = ?", whereArgs: [existingOrderId]);
        final byKey = <String, Map<String, dynamic>>{};
        for (final row in existingItems) {
          final key = _itemKey(row);
          byKey[key] = row;
        }
        // 2. For each new item, decide insert vs update
        for (final item in items) {
          final key = '${item.name}|${item.price}|${item.isParcel ? 1 : 0}|${item.note}';
          final match = byKey[key];
          if (match != null) {
            final newQty = (match['quantity'] as num).toDouble() + item.quantity;
            await txn.update('order_items', {'quantity': newQty},
              where: "id = ?", whereArgs: [match['id']]);
          } else {
            await txn.insert('order_items', {
              'order_id': existingOrderId,
              'item_id': item.id,
              'item_name': item.name,
              'price': item.price,
              'quantity': item.quantity,
              'is_parcel': item.isParcel ? 1 : 0,
              'note': item.note,
            });
          }
        }
        // 3. Recompute total in a single SQL pass (sum of price * quantity)
        // BUGFIX: was raw double math on (price * quantity) for each row —
        // SQLite's `*` is IEEE 754 and the same `1.5 * 100.0` would
        // round-trip through 149.99999... in some cases. The Dart-side
        // recompute via Money below is the source of truth; the SQL
        // value is just a quick sanity check. We override the SQL result
        // with the Money-precise one so the stored total is always exact.
        final totalRes = await txn.rawQuery(
          'SELECT COALESCE(SUM(price * quantity), 0) as t FROM order_items WHERE order_id = ?',
          [existingOrderId],
        );
        final sqlTotal = (totalRes.first['t'] as num).toDouble();
        final allItems = await txn.query('order_items',
          columns: ['price', 'quantity'],
          where: "order_id = ?", whereArgs: [existingOrderId]);
        final newTotal = Money.fromOrderItems(allItems.map((r) => {
          'price': r['price'], 'quantity': r['quantity'],
        })).rupees;
        computedNewTotal = newTotal;
        // Sanity: log a warning if SQL and Dart disagree. The DB stores
        // the Dart value, so any future drift is recoverable from logs.
        if ((sqlTotal - newTotal).abs() > 0.01) {
          logCalcError(
            where: 'saveOrUpdateOrder.recompute',
            why: 'SQL total != Dart total for order $existingOrderId',
            ctx: {'sql': sqlTotal, 'dart': newTotal},
          );
        }

        // 4. Assign bill_number if missing (captain-created pickup orders start with 0)
        final existingBillCheck = await txn.query('orders', columns: ['bill_number'], where: "id = ?", whereArgs: [existingOrderId], limit: 1);
        final existingBill = existingBillCheck.isNotEmpty ? asInt(existingBillCheck.first['bill_number']) : 0;
        final updateMap = <String, dynamic>{
          'total': newTotal,
          'updated_at': now,
          // New items → any printed bill is outdated (needs reprint) and
          // the stored bill total must be recalculated.
          if (items.isNotEmpty) 'status': 'active',
          if (items.isNotEmpty) 'grand_total': 0,
          if (orderNote != null) 'order_note': orderNote,
        };
        if (existingBill == 0) {
          final billRes = await txn.rawQuery(
            "SELECT MAX(bill_number) as m FROM orders WHERE DATE(created_at) = DATE('now', 'localtime')",
          );
          final newBill = asInt(billRes.first['m']) + 1;
          updateMap['bill_number'] = newBill;
          _billCounter = newBill;
        }
        await txn.update('orders', updateMap, where: "id = ?", whereArgs: [existingOrderId]);
        return existingOrderId!;
      });

      // Auto-KOT for the newly added items (outside the order transaction —
      // KOT is a separate concern). Only generate if there ARE new items.
      if (items.isNotEmpty && autoKot) {
        try {
          autoKotNumber = await _generateKOTForItems(orderId, items);
          autoKotAt = DateTime.now().toIso8601String();
        } catch (e, st) {
          // KOT gen failure is not fatal — order is saved. Log it and move on.
          ErrorReporter.instance.report('Auto-KOT generation failed', error: e, stack: st, source: 'OrderProvider.auto-kot');
        }
      }

      // BUGFIX: log the append with both added amount and new total so
      // any future "bill increased twice" bug is reconstructible.
      final addedAmount = Money.fromOrderItems(items).rupees;
      logOrderAppend(
        orderId: orderId,
        newItems: items.length,
        addedAmount: addedAmount,
        newTotal: computedNewTotal,
        kotNumber: autoKotNumber,
      );

      return SaveOrderResult(
        orderId: orderId,
        newItems: items,
        wasAppend: items.isNotEmpty,
        kotNumber: autoKotNumber,
        kotCreatedAt: autoKotAt,
      );
    } else {
      // Nothing new to persist (e.g. re-opening an old/recent order and just
      // reprinting it) — don't create an empty 0-amount ghost order.
      if (items.isEmpty) {
        return SaveOrderResult(orderId: '', newItems: const [], wasAppend: false);
      }

      // New order creation — single transaction.
      final orderId = await db.transaction((txn) async {
        // Auto-complete any 'printed' order on this table first
        if (tableId != null) {
          await txn.update('orders', {
            'status': 'completed',
            'payment_method': paymentMethod.name,
            'updated_at': now,
          }, where: "table_id = ? AND status = 'printed'", whereArgs: [tableId]);
        }
        // Daily-reset bill number
        final billRes = await txn.rawQuery(
          "SELECT MAX(bill_number) as m FROM orders WHERE DATE(created_at) = DATE('now', 'localtime')",
        );
        final billNumber = asInt(billRes.first['m']) + 1;
        _billCounter = billNumber;
        final id = const Uuid().v4();
        await txn.insert('orders', {
          'id': id,
          'order_type': type.name,
          'table_id': tableId,
          'table_label': tableLabel,
          'customer_mobile': customer?.mobile,
          'customer_name': customer?.name,
          'customer_address': customer?.address,
          'customer_locality': customer?.locality,
          'payment_method': paymentMethod.name,
          // BUGFIX: new orders are always created as 'active'. Settlement
          // (status -> 'completed') is a separate flow via [completeOrder].
          // The previous `markCompleted ? 'completed' : 'active'` ternary
          // was dead code since the parameter was never set to true.
          'status': 'active',
          'total': total,
          'bill_number': billNumber,
          'source': 'pos',
          'order_note': orderNote ?? '',
          'created_at': now,
          'updated_at': now,
        });
        for (final item in items) {
          await txn.insert('order_items', {
            'order_id': id,
            'item_id': item.id,
            'item_name': item.name,
            'price': item.price,
            'quantity': item.quantity,
            'is_parcel': item.isParcel ? 1 : 0,
            'note': item.note,
          });
        }
        return id;
      });
      logOrderCreate(
        orderId: orderId,
        type: type.name,
        total: total,
        items: items.length,
        tableId: tableId,
        source: 'pos',
      );
      return SaveOrderResult(orderId: orderId, newItems: items, wasAppend: false);
    }
  }

  /// Internal: generate a KOT for a given set of items without resetting
  /// the kot_time (caller does that if it wants the timer to restart).
  /// Used by the auto-KOT flow on appends.
  Future<int> _generateKOTForItems(String orderId, List<OrderItem> items) async {
    final db = await DatabaseHelper.database;
    final kotResult = await db.rawQuery(
      "SELECT MAX(kot_number) as m FROM kots WHERE DATE(created_at) = DATE('now', 'localtime')",
    );
    final kotNumber = asInt(kotResult.first['m']) + 1;
    final kotId = await db.insert('kots', {
      'order_id': orderId,
      'kot_number': kotNumber,
      'created_at': DateTime.now().toIso8601String(),
    });
    for (final item in items) {
      await db.insert('kot_items', {
        'kot_id': kotId,
        'item_name': item.name,
        'quantity': item.quantity,
        'is_parcel': item.isParcel ? 1 : 0,
        'note': item.note,
      });
    }
    debugPrint('OrderProvider: auto-KOT #$kotNumber for order $orderId (${items.length} items)');
    notifyListeners();
    return kotNumber;
  }

  /// Helper: build the dedup key for an existing order_items row.
  /// Same shape as the key used in saveOrUpdateOrder above.
  String _itemKey(Map<String, dynamic> row) {
    return '${row['item_name']}|${row['price']}|${(row['is_parcel'] as int? ?? 0)}|${row['note'] ?? ''}';
  }

  Future<int> generateKOT({
    required String orderId,
    required List<OrderItem> items,
  }) async {
    try {
      final db = await DatabaseHelper.database;
      // Daily-reset KOT numbering (same scheme as captain app / pos_server)
      final kotResult = await db.rawQuery(
        "SELECT MAX(kot_number) as m FROM kots WHERE DATE(created_at) = DATE('now', 'localtime')",
      );
      final kotNumber = asInt(kotResult.first['m']) + 1;
      
      int kotId;
      int finalKotNumber = kotNumber;
      try {
        kotId = await db.insert('kots', {
          'order_id': orderId,
          'kot_number': kotNumber,
          'created_at': DateTime.now().toIso8601String(),
        });
      } catch (e) {
        // Collision detected (e.g., clock change or race condition), retry with +1
        debugPrint('OrderProvider: KOT number $kotNumber collision, retrying with incremented number');
        finalKotNumber = kotNumber + 1;
        try {
          kotId = await db.insert('kots', {
            'order_id': orderId,
            'kot_number': finalKotNumber,
            'created_at': DateTime.now().toIso8601String(),
          });
        } catch (e2) {
          debugPrint('OrderProvider: KOT retry failed: $e2');
          rethrow;
        }
      }
      
      for (final item in items) {
        await db.insert('kot_items', {
          'kot_id': kotId,
          'item_name': item.name,
          'quantity': item.quantity,
          'is_parcel': item.isParcel ? 1 : 0,
          'note': item.note,
        });
      }
      
      debugPrint('OrderProvider: KOT #$finalKotNumber generated for order $orderId with ${items.length} items');
      notifyListeners();
      return finalKotNumber;
    } catch (e) {
      debugPrint('OrderProvider: generateKOT failed - $e');
      rethrow;
    }
  }

  Future<int> getBillNumber(String orderId) async {
    final db = await DatabaseHelper.database;
    final rows = await db.query('orders', columns: ['bill_number'], where: "id = ?", whereArgs: [orderId]);
    if (rows.isEmpty) return _billCounter;
    final b = asInt(rows.first['bill_number']);
    if (b > 0) return b;
    // Old row without a number: assign one now so bill and report match.
    final n = await db.transaction<int>((txn) async {
      final next = await OrderOps.nextBillNumber(txn);
      await txn.update('orders', {'bill_number': next}, where: 'id = ?', whereArgs: [orderId]);
      return next;
    });
    _billCounter = n;
    return n;
  }

  Future<int> getBillNumberForTable(String tableId) async {
    final db = await DatabaseHelper.database;
    final rows = await db.query('orders', columns: ['bill_number'],
        where: "table_id = ? AND (status = 'active' OR status = 'printed')",
        whereArgs: [tableId], orderBy: 'created_at DESC', limit: 1);
    if (rows.isEmpty) return _billCounter;
    final b = asInt(rows.first['bill_number']);
    return b > 0 ? b : _billCounter;
  }

  Future<void> completeOrder(String orderId, PaymentMethod method, {double? paidAmount}) =>
      completeOrderWith(orderId, method.name, paidAmount: paidAmount);

  /// Settles a single (non-table) order. Assigns a bill number if missing
  /// and stores the settled amount, so the sale shows up in reports.
  Future<void> completeOrderWith(String orderId, String method, {double? paidAmount}) async {
    final db = await DatabaseHelper.database;
    final s = await db.transaction<SettledOrder?>((txn) => OrderOps.completeOrder(txn, orderId, method, paidAmount: paidAmount));
    if (s != null) {
      logOrderSettle(orderId: s.id, billNumber: s.billNumber, method: method, total: s.grandTotal, paid: paidAmount ?? s.grandTotal);
    }
    await loadOrders();
  }

  /// Settles everything open on a table as ONE bill (captain + POS orders
  /// merged), stores the final amount, then blanks the table (or removes
  /// the duplicate temporary table). Returns true if a duplicate was removed.
  Future<bool> settleTable(String tableId, String method, {double? paidAmount}) async {
    final db = await DatabaseHelper.database;
    final result = await db.transaction<(List<SettledOrder>, bool)>((txn) async {
      final settled = await OrderOps.completeTable(txn, tableId, method, paidAmount: paidAmount);
      final dup = await OrderOps.resetTableAfterSettle(txn, tableId);
      return (settled, dup);
    });
    for (final s in result.$1) {
      logOrderSettle(orderId: s.id, billNumber: s.billNumber, method: method, total: s.grandTotal, paid: paidAmount ?? s.grandTotal);
    }
    await loadOrders();
    return result.$2;
  }

  /// Writes the full cart (adds, qty changes AND removals) for a table or
  /// an order. See [OrderOps.syncItems].
  Future<SyncResult> syncItems({required List<OrderItem> items, String? tableId, String? orderId, String? tableLabel}) async {
    final db = await DatabaseHelper.database;
    final r = await OrderOps.syncItems(db, items: items, tableId: tableId, orderId: orderId, tableLabel: tableLabel);
    if (r.billNumber > _billCounter) _billCounter = r.billNumber;
    await loadOrders();
    return r;
  }

  /// Merges all open orders of a table into one bill; returns its id.
  Future<String?> consolidateTable(String tableId) async {
    final db = await DatabaseHelper.database;
    return db.transaction<String?>((txn) => OrderOps.consolidateTable(txn, tableId));
  }

  /// Saves discount / tax / grand total of a bill (and counts a print).
  Future<void> saveBillTotals(String orderId, {double discount = 0, double tax = 0, double deliveryCharge = 0, required double grandTotal, bool countPrint = false}) async {
    final db = await DatabaseHelper.database;
    await OrderOps.saveBillTotals(db, orderId, discount: discount, tax: tax, deliveryCharge: deliveryCharge, grandTotal: grandTotal, countPrint: countPrint);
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
    final total = Money.fromOrderItems(items).rupees;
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
    logHoldCreate(holdId: id, type: type.name, total: total, items: items.length);
    await loadOrders();
  }

  Future<HoldOrder?> resumeHoldOrder(String holdId) async {
    final db = await DatabaseHelper.database;
    final idx = _holdOrders.indexWhere((h) => h.id == holdId);
    if (idx < 0) return null;
    final hold = _holdOrders[idx];
    await db.delete('hold_orders', where: "id = ?", whereArgs: [holdId]);
    _holdOrders.removeAt(idx);
    logHoldResume(holdId: holdId, items: hold.items.length);
    notifyListeners();
    return hold;
  }

  /// Permanently delete a held order. Used when the cashier wants to
  /// discard a held order instead of resuming it. BUGFIX: there used to
  /// be no way to do this — the cashier could only resume, never delete.
  Future<void> deleteHoldOrder(String holdId) async {
    final db = await DatabaseHelper.database;
    final idx = _holdOrders.indexWhere((h) => h.id == holdId);
    if (idx < 0) return;
    await db.delete('hold_orders', where: "id = ?", whereArgs: [holdId]);
    _holdOrders.removeAt(idx);
    logHoldDelete(holdId: holdId);
    notifyListeners();
  }

  /// Get the active order for a table (with all items loaded)
  Order? getActiveOrderForTable(String tableId) {
    final matches = _activeOrders.where((o) => o.tableId == tableId).toList();
    if (matches.isEmpty) return null;
    return matches.first;
  }

  /// Average time from order `created_at` to its settlement (status flip
  /// to 'completed'). Returns a `Duration` averaged over all completed
  /// table orders in the database (divided into today, this week, and
  /// all-time so the reports screen can pick a window).
  ///
  /// The returned record is always non-null; the `count` is the number of
  /// orders that contributed to the average (0 means there's no data yet).
  Future<OrderTimeStats> getAverageOrderTimeStats() async {
    try {
      final db = await DatabaseHelper.database;
      Future<double?> queryFor(String windowClause) async {
        final rows = await db.rawQuery('''
          SELECT
            AVG(
              (julianday(updated_at) - julianday(created_at)) * 24.0 * 60.0
            ) as avg_minutes,
            COUNT(*) as cnt
          FROM orders
          WHERE status = 'completed'
            AND order_type = 'dineIn'
            AND table_id IS NOT NULL
            AND $windowClause
        ''');
        if (rows.isEmpty) return null;
        final avg = rows.first['avg_minutes'];
        final cnt = rows.first['cnt'] as int? ?? 0;
        if (avg == null || cnt == 0) return null;
        return (avg as num).toDouble();
      }

      Future<int> queryCountFor(String windowClause) async {
        final rows = await db.rawQuery('''
          SELECT COUNT(*) as cnt FROM orders
          WHERE status = 'completed'
            AND order_type = 'dineIn'
            AND table_id IS NOT NULL
            AND $windowClause
        ''');
        return (rows.first['cnt'] as int?) ?? 0;
      }

      final todayMins = await queryFor("DATE(updated_at) = DATE('now', 'localtime')");
      final weekMins = await queryFor("updated_at >= datetime('now', '-7 days', 'localtime')");
      final allMins = await queryFor('1=1');
      final todayCount = await queryCountFor("DATE(updated_at) = DATE('now', 'localtime')");
      final weekCount = await queryCountFor("updated_at >= datetime('now', '-7 days', 'localtime')");
      final allCount = await queryCountFor('1=1');

      return OrderTimeStats(
        todayMinutes: todayMins,
        weekMinutes: weekMins,
        allTimeMinutes: allMins,
        todayOrderCount: todayCount,
        weekOrderCount: weekCount,
        allTimeOrderCount: allCount,
      );
    } catch (e, st) {
      ErrorReporter.instance.report('getAverageOrderTimeStats failed', error: e, stack: st, source: 'OrderProvider.avg-time');
      return OrderTimeStats.empty();
    }
  }
}

/// Aggregated average order time stats. All values can be null if there's
/// no data for that window.
class OrderTimeStats {
  final double? todayMinutes;
  final double? weekMinutes;
  final double? allTimeMinutes;
  final int todayOrderCount;
  final int weekOrderCount;
  final int allTimeOrderCount;

  OrderTimeStats({
    this.todayMinutes,
    this.weekMinutes,
    this.allTimeMinutes,
    this.todayOrderCount = 0,
    this.weekOrderCount = 0,
    this.allTimeOrderCount = 0,
  });

  factory OrderTimeStats.empty() => OrderTimeStats();

  /// Format a minutes value as a friendly "Xm Ys" string.
  static String formatMinutes(double? m) {
    if (m == null) return '—';
    if (m < 1) return '${(m * 60).round()}s';
    final mins = m.floor();
    final secs = ((m - mins) * 60).round();
    if (mins < 60) return secs > 0 ? '${mins}m ${secs}s' : '${mins}m';
    final hours = mins ~/ 60;
    final rmins = mins % 60;
    return rmins > 0 ? '${hours}h ${rmins}m' : '${hours}h';
  }
}
