import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../data/database_helper.dart';
import '../models/order_model.dart';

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

    // Load active orders with their items
    final activeRows = await db.query('orders', where: "status = 'active'");
    _activeOrders.clear();
    for (final row in activeRows) {
      final items = await db.query('order_items', where: "order_id = '${row['id']}'");
      final custName = (row['customer_name'] as String?) ?? '';
      final custMobile = (row['customer_mobile'] as String?) ?? '';
      _activeOrders.add(Order(
        id: row['id'] as String,
        type: OrderType.values.firstWhere((e) => e.name == row['order_type']),
        tableId: row['table_id'] as String?,
        tableLabel: row['table_label'] as String?,
        paymentMethod: PaymentMethod.values.firstWhere((e) => e.name == (row['payment_method'] ?? 'cash')),
        createdAt: DateTime.parse(row['created_at'] as String),
        customer: (custName.isNotEmpty || custMobile.isNotEmpty)
            ? CustomerDetails(name: custName, mobile: custMobile)
            : null,
        orderNote: (row['order_note'] as String?)?.isNotEmpty == true ? row['order_note'] as String : null,
        items: items.map((i) => OrderItem(
          id: i['item_id'] as String,
          name: i['item_name'] as String,
          price: (i['price'] as num).toDouble(),
          quantity: (i['quantity'] as num).toDouble(),
          isParcel: (i['is_parcel'] as int? ?? 0) == 1,
          note: (i['note'] as String?) ?? '',
        )).toList(),
      ));
    }

    // Load completed orders with items
    final completedRows = await db.query('orders', where: "status = 'completed'", orderBy: 'created_at DESC', limit: 50);
    _completedOrders.clear();
    for (final row in completedRows) {
      final items = await db.query('order_items', where: "order_id = '${row['id']}'");
      final custName = (row['customer_name'] as String?) ?? '';
      final custMobile = (row['customer_mobile'] as String?) ?? '';
      _completedOrders.add(Order(
        id: row['id'] as String,
        type: OrderType.values.firstWhere((e) => e.name == row['order_type']),
        tableId: row['table_id'] as String?,
        tableLabel: row['table_label'] as String?,
        paymentMethod: PaymentMethod.values.firstWhere((e) => e.name == (row['payment_method'] ?? 'cash')),
        createdAt: DateTime.parse(row['created_at'] as String),
        customer: (custName.isNotEmpty || custMobile.isNotEmpty)
            ? CustomerDetails(name: custName, mobile: custMobile)
            : null,
        orderNote: (row['order_note'] as String?)?.isNotEmpty == true ? row['order_note'] as String : null,
        items: items.map((i) => OrderItem(
          id: i['item_id'] as String,
          name: i['item_name'] as String,
          price: (i['price'] as num).toDouble(),
          quantity: (i['quantity'] as num).toDouble(),
          isParcel: (i['is_parcel'] as int? ?? 0) == 1,
          note: (i['note'] as String?) ?? '',
        )).toList(),
      ));
    }

    // Load hold orders
    final holdRows = await db.query('hold_orders', orderBy: 'created_at DESC');
    _holdOrders.clear();
    for (final row in holdRows) {
      _holdOrders.add(HoldOrder(
        id: row['id'] as String,
        orderType: OrderType.values.firstWhere((e) => e.name == row['order_type']),
        tableId: row['table_id'] as String?,
        tableLabel: row['table_label'] as String?,
        customerMobile: row['customer_mobile'] as String?,
        customerName: row['customer_name'] as String?,
        items: (jsonDecode(row['items_json'] as String) as List).map((i) => OrderItem(
          id: i['id'], name: i['name'], price: (i['price'] as num).toDouble(), quantity: i['quantity'],
          isParcel: (i['isParcel'] ?? false) == true,
          note: (i['note'] as String?) ?? '',
        )).toList(),
        total: (row['total'] as num).toDouble(),
        createdAt: DateTime.parse(row['created_at'] as String),
      ));
    }

    // Get today's max bill number (resets daily)
    final billResult = await db.rawQuery(
      "SELECT MAX(bill_number) as max_bill FROM orders WHERE DATE(created_at) = DATE('now', 'localtime')",
    );
    _billCounter = (billResult.first['max_bill'] as int?) ?? 0;

    notifyListeners();
  }

  /// Save or update order for a table.
  /// If table already has an active order, UPDATE it with new items.
  /// Otherwise create a new order.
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
    final db = await DatabaseHelper.database;
    final now = DateTime.now().toIso8601String();
    final total = items.fold<double>(0, (sum, item) => sum + item.total);

    // Check if there's already an active order for this table
    String? existingOrderId;
    if (tableId != null) {
      final existing = await db.query('orders', where: "table_id = ? AND status = 'active'", whereArgs: [tableId]);
      if (existing.isNotEmpty) {
        existingOrderId = existing.first['id'] as String;
      }
    }

    if (existingOrderId != null && !markCompleted) {
      // APPEND new items to existing order (don't delete old items)
      for (final item in items) {
        // Check if same item+price+note exists, then merge quantities
        final existingItem = await db.query('order_items',
          where: "order_id = ? AND item_name = ? AND price = ? AND is_parcel = ? AND note = ?",
          whereArgs: [existingOrderId, item.name, item.price, item.isParcel ? 1 : 0, item.note],
        );
        if (existingItem.isNotEmpty) {
          final newQty = (existingItem.first['quantity'] as num).toDouble() + item.quantity;
          await db.update('order_items', {'quantity': newQty},
            where: "id = ?", whereArgs: [existingItem.first['id']]);
        } else {
          await db.insert('order_items', {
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
      // Recalculate total from ALL items in this order
      final allItems = await db.query('order_items', where: "order_id = ?", whereArgs: [existingOrderId]);
      final newTotal = allItems.fold<double>(0, (s, i) => s + ((i['price'] as num).toDouble() * (i['quantity'] as num).toDouble()));

      // Assign bill_number if this existing order doesn't have one yet (e.g. captain-created pickup)
      final existingBillCheck = await db.query('orders', columns: ['bill_number'], where: "id = ?", whereArgs: [existingOrderId]);
      final existingBill = (existingBillCheck.isNotEmpty ? (existingBillCheck.first['bill_number'] as int?) : null) ?? 0;
      Map<String, dynamic> updateMap = {'total': newTotal, 'updated_at': now, if (orderNote != null) 'order_note': orderNote};
      if (existingBill == 0) {
        final billRes = await db.rawQuery("SELECT MAX(bill_number) as m FROM orders WHERE DATE(created_at) = DATE('now', 'localtime')");
        final newBill = ((billRes.first['m'] as int?) ?? 0) + 1;
        updateMap['bill_number'] = newBill;
        _billCounter = newBill;
      }
      await db.update('orders', updateMap, where: "id = ?", whereArgs: [existingOrderId]);
      await loadOrders();
      return existingOrderId;
    } else if (existingOrderId != null && markCompleted) {
      // Complete existing order — also append, then mark complete
      for (final item in items) {
        final existingItem = await db.query('order_items',
          where: "order_id = ? AND item_name = ? AND price = ? AND is_parcel = ? AND note = ?",
          whereArgs: [existingOrderId, item.name, item.price, item.isParcel ? 1 : 0, item.note],
        );
        if (existingItem.isNotEmpty) {
          final newQty = (existingItem.first['quantity'] as num).toDouble() + item.quantity;
          await db.update('order_items', {'quantity': newQty},
            where: "id = ?", whereArgs: [existingItem.first['id']]);
        } else {
          await db.insert('order_items', {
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
      final allItems = await db.query('order_items', where: "order_id = ?", whereArgs: [existingOrderId]);
      final newTotal = allItems.fold<double>(0, (s, i) => s + ((i['price'] as num).toDouble() * (i['quantity'] as num).toDouble()));
      await db.update('orders', {
        'total': newTotal,
        'status': 'completed',
        'payment_method': paymentMethod.name,
        'updated_at': now,
        if (orderNote != null) 'order_note': orderNote,
      }, where: "id = ?", whereArgs: [existingOrderId]);
      await loadOrders();
      return existingOrderId;
    } else {
      // Nothing new to persist (e.g. re-opening an old/recent order and just
      // reprinting it) — don't create an empty 0-amount ghost order.
      if (items.isEmpty) {
        return '';
      }
      // Auto-complete any 'printed' order on this table before creating new one
      if (tableId != null) {
        await db.update('orders', {
          'status': 'completed',
          'payment_method': paymentMethod.name,
          'updated_at': now,
        }, where: "table_id = ? AND status = 'printed'", whereArgs: [tableId]);
      }
      // Create new order with daily-reset bill number (computed from DB so it
      // always resets at midnight, even if the app stays open across days)
      final billRes = await db.rawQuery(
        "SELECT MAX(bill_number) as m FROM orders WHERE DATE(created_at) = DATE('now', 'localtime')",
      );
      final billNumber = ((billRes.first['m'] as int?) ?? 0) + 1;
      _billCounter = billNumber;
      final id = const Uuid().v4();
      await db.insert('orders', {
        'id': id,
        'order_type': type.name,
        'table_id': tableId,
        'table_label': tableLabel,
        'customer_mobile': customer?.mobile,
        'customer_name': customer?.name,
        'customer_address': customer?.address,
        'customer_locality': customer?.locality,
        'payment_method': paymentMethod.name,
        'status': markCompleted ? 'completed' : 'active',
        'total': total,
        'bill_number': billNumber,
        'source': 'pos',
        'order_note': orderNote ?? '',
        'created_at': now,
        'updated_at': now,
      });
      for (final item in items) {
        await db.insert('order_items', {
          'order_id': id,
          'item_id': item.id,
          'item_name': item.name,
          'price': item.price,
          'quantity': item.quantity,
          'is_parcel': item.isParcel ? 1 : 0,
          'note': item.note,
        });
      }
      await loadOrders();
      return id;
    }
  }

  Future<int> generateKOT({
    required String orderId,
    required List<OrderItem> items,
  }) async {
    final db = await DatabaseHelper.database;
    // Daily-reset KOT numbering (same scheme as captain app / pos_server)
    final kotResult = await db.rawQuery(
      "SELECT MAX(kot_number) as m FROM kots WHERE DATE(created_at) = DATE('now', 'localtime')",
    );
    final kotNumber = ((kotResult.first['m'] as int?) ?? 0) + 1;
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
    notifyListeners();
    return kotNumber;
  }

  Future<int> getBillNumber(String orderId) async {
    final db = await DatabaseHelper.database;
    final rows = await db.query('orders', columns: ['bill_number'], where: "id = ?", whereArgs: [orderId]);
    if (rows.isEmpty) return _billCounter;
    return (rows.first['bill_number'] as int?) ?? _billCounter;
  }

  Future<int> getBillNumberForTable(String tableId) async {
    final db = await DatabaseHelper.database;
    final rows = await db.query('orders', columns: ['bill_number'],
        where: "table_id = ? AND (status = 'active' OR status = 'printed')",
        whereArgs: [tableId], orderBy: 'created_at DESC', limit: 1);
    if (rows.isEmpty) return _billCounter;
    return (rows.first['bill_number'] as int?) ?? _billCounter;
  }

  Future<void> completeOrder(String orderId, PaymentMethod method) async {
    final db = await DatabaseHelper.database;
    await db.update('orders', {
      'status': 'completed',
      'payment_method': method.name,
      'updated_at': DateTime.now().toIso8601String(),
    }, where: "id = ?", whereArgs: [orderId]);
    await loadOrders();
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
    await db.delete('hold_orders', where: "id = ?", whereArgs: [holdId]);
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
