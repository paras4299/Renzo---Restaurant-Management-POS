import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_router/shelf_router.dart';
import 'package:uuid/uuid.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' show DatabaseExecutor;
import '../data/database_helper.dart';
import '../utils/db_num.dart';
import '../utils/print_service.dart';

/// Local HTTP server that runs on the POS PC.
/// Captain app connects to this via WiFi.
class POSServer {
  HttpServer? _server;
  String? _ipAddress;
  int _port = 8080;

  // Print retry queue for failed KOTs
  final List<Map<String, dynamic>> _printQueue = [];
  bool _retrying = false;

  String? get ipAddress => _ipAddress;
  int get port => _port;
  bool get isRunning => _server != null;
  String get serverUrl => 'http://$_ipAddress:$_port';
  List<Map<String, dynamic>> get printQueue => List.unmodifiable(_printQueue);

  Future<void> start() async {
    // Get local IP — prefer real LAN (192.168.x / 10.x / 172.16-31.x) over
    // loopback, VPN virtual adapters, Bluetooth etc.
    final interfaces = await NetworkInterface.list(type: InternetAddressType.IPv4);

    String? bestIp;

    for (final pri in [1, 2, 3, 4]) {
      for (final iface in interfaces) {
        if (_isVirtual(iface.name)) continue;
        for (final addr in iface.addresses) {
          if (addr.isLoopback) continue;
          final ip = addr.address;
          if (pri == 1 && ip.startsWith('192.168.')) { bestIp = ip; break; }
          if (pri == 2 && ip.startsWith('10.'))      { bestIp = ip; break; }
          if (pri == 3 && _is172(ip))                { bestIp = ip; break; }
          if (pri == 4)                              { bestIp = ip; break; }
        }
        if (bestIp != null) break;
      }
      if (bestIp != null) break;
    }

    _ipAddress = bestIp ?? '127.0.0.1';

    final router = Router();

    // ─── API ROUTES ───
    router.get('/api/menu', _getMenu);
    router.get('/api/tables', _getTables);
    router.get('/api/orders/active', _getActiveOrders);
    router.get('/api/orders/history', _getOrderHistory);
    router.post('/api/orders', _createOrder);
    router.post('/api/orders/update', _updateOrder);
    router.post('/api/orders/transfer', _transferTable);
    router.post('/api/orders/print-bill', _printBill);
    router.post('/api/orders/kot', _createKOT);
    router.post('/api/orders/add-items', _addItemsToOrder);
    router.get('/api/status', _getStatus);
    router.post('/api/auth/login', _login);
    router.get('/api/captains', _getCaptains);
    router.post('/api/captains', _addCaptain);
    router.get('/api/print-queue', _getPrintQueue);
    router.post('/api/print-queue/retry', _retryPrintQueue);
    router.post('/api/print-queue/clear', _clearPrintQueue);

    final handler = const Pipeline()
        .addMiddleware(_corsMiddleware())
        .addMiddleware(logRequests())
        .addHandler(router.call);

    _server = await shelf_io.serve(handler, InternetAddress.anyIPv4, _port);
  }

  Future<void> stop() async {
    await _server?.close();
    _server = null;
  }

  // CORS middleware for cross-origin requests
  Middleware _corsMiddleware() {
    return (Handler handler) {
      return (Request request) async {
        if (request.method == 'OPTIONS') {
          return Response.ok('', headers: _corsHeaders);
        }
        final response = await handler(request);
        return response.change(headers: _corsHeaders);
      };
    };
  }

  Map<String, String> get _corsHeaders => {
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Methods': 'GET, POST, PUT, DELETE, OPTIONS',
    'Access-Control-Allow-Headers': 'Content-Type',
  };

  // ─── HANDLERS ───
  Future<Response> _getStatus(Request request) async {
    return Response.ok(jsonEncode({'status': 'online', 'name': 'Renzo POS'}), headers: {'Content-Type': 'application/json'});
  }

  Future<Response> _getMenu(Request request) async {
    final db = await DatabaseHelper.database;
    final categories = await db.query('categories', orderBy: 'sort_order');
    final result = <Map<String, dynamic>>[];

    for (final cat in categories) {
      final catId = cat['id'] as String;
      final items = await db.query('menu_items', where: "category_id = ? AND is_available = 1", whereArgs: [catId]);
      final itemList = <Map<String, dynamic>>[];
      for (final item in items) {
        final itemId = item['id'] as String;
        final variants = await db.query('item_variants', where: "item_id = ?", whereArgs: [itemId]);
        itemList.add({
          'id': item['id'],
          'name': item['name'],
          'price': item['price'],
          'isVeg': item['is_veg'] == 1,
          'variants': variants.map((v) => {'name': v['variant_name'], 'price': v['price']}).toList(),
        });
      }
      result.add({'name': cat['name'], 'items': itemList});
    }
    return Response.ok(jsonEncode(result), headers: {'Content-Type': 'application/json'});
  }

  Future<Response> _getTables(Request request) async {
    final db = await DatabaseHelper.database;
    final sections = await db.query('table_sections', orderBy: 'sort_order');
    final result = <Map<String, dynamic>>[];

    for (final sec in sections) {
      final secId = sec['id'] as String;
      final tables = await db.query('tables', where: "section_id = ?", whereArgs: [secId]);
      result.add({
        'name': sec['name'],
        'tables': tables.map((t) => {
          'id': t['id'],
          'label': t['label'],
          'status': t['status'],
          'amount': t['amount'] ?? 0,
          'itemCount': t['item_count'] ?? 0,
          'kotTime': t['kot_time'],
        }).toList(),
      });
    }
    return Response.ok(jsonEncode(result), headers: {'Content-Type': 'application/json'});
  }

  Future<Response> _getActiveOrders(Request request) async {
    final db = await DatabaseHelper.database;
    // Captain app passes ?source=captain to only see orders it created.
    final source = request.url.queryParameters['source'];
    final List<Map<String, dynamic>> orders;
    if (source != null && source.isNotEmpty) {
      orders = await db.query('orders', where: "status IN ('active','printed') AND source = ?", whereArgs: [source]);
    } else {
      orders = await db.query('orders', where: "status IN ('active','printed')");
    }

    // For each table: if there is an 'active' order AND a 'printed' order,
    // only show the 'active' one (printed = old bill, active = new order after bill).
    // Group by tableId to deduplicate.
    final tableActiveStatus = <String, bool>{}; // tableId -> hasActive
    for (final o in orders) {
      final tid = o['table_id'] as String?;
      if (tid == null) continue;
      if (o['status'] == 'active') tableActiveStatus[tid] = true;
      else tableActiveStatus.putIfAbsent(tid, () => false);
    }

    final result = <Map<String, dynamic>>[];
    for (final order in orders) {
      final tid = order['table_id'] as String?;
      // Skip 'printed' orders for tables that also have an 'active' order
      if (order['status'] == 'printed' && tid != null && tableActiveStatus[tid] == true) {
        continue;
      }
      final orderId = order['id'] as String;
      final items = await db.query('order_items', where: "order_id = ?", whereArgs: [orderId]);
      result.add({
        'id': order['id'],
        'type': order['order_type'],
        'status': order['status'],
        'tableId': order['table_id'],
        'tableLabel': order['table_label'],
        'captainName': order['captain_name'],
        'total': order['total'],
        'createdAt': order['created_at'],
        'items': items.map((i) => {'id': i['item_id'], 'name': i['item_name'], 'price': i['price'], 'quantity': i['quantity'], 'isParcel': asInt(i['is_parcel']) == 1, 'note': (i['note'] as String?) ?? ''}).toList(),
      });
    }
    return Response.ok(jsonEncode(result), headers: {'Content-Type': 'application/json'});
  }

  /// Returns recent completed orders for the captain (last 50, today only).
  Future<Response> _getOrderHistory(Request request) async {
    final db = await DatabaseHelper.database;
    final source = request.url.queryParameters['source'];
    final List<Map<String, dynamic>> orders;
    if (source != null && source.isNotEmpty) {
      orders = await db.query('orders',
        where: "status IN ('completed','printed') AND source = ?",
        whereArgs: [source],
        orderBy: 'updated_at DESC', limit: 50);
    } else {
      orders = await db.query('orders',
        where: "status IN ('completed','printed')",
        orderBy: 'updated_at DESC', limit: 50);
    }
    final result = <Map<String, dynamic>>[];
    for (final order in orders) {
      final orderId = order['id'] as String;
      final items = await db.query('order_items', where: "order_id = ?", whereArgs: [orderId]);
      result.add({
        'id': order['id'],
        'type': order['order_type'],
        'status': order['status'],
        'tableId': order['table_id'],
        'tableLabel': order['table_label'],
        'captainName': order['captain_name'],
        'total': order['total'],
        'createdAt': order['created_at'],
        'updatedAt': order['updated_at'],
        'paymentMethod': order['payment_method'],
        'items': items.map((i) => {
          'id': i['item_id'], 'name': i['item_name'],
          'price': i['price'], 'quantity': i['quantity'],
          'isParcel': asInt(i['is_parcel']) == 1,
          'note': (i['note'] as String?) ?? '',
        }).toList(),
      });
    }
    return Response.ok(jsonEncode(result), headers: {'Content-Type': 'application/json'});
  }

  Future<Response> _createOrder(Request request) async {
    final body = jsonDecode(await request.readAsString());
    final db = await DatabaseHelper.database;
    final id = const Uuid().v4();
    final now = DateTime.now().toIso8601String();
    final items = (body['items'] as List);
    final total = items.fold<double>(0, (sum, i) => sum + ((i['price'] as num) * (i['quantity'] as num)));

    // NOTE: a printed-but-unpaid bill on this table is NOT auto-settled any
    // more (that used to record unpaid bills as cash). The new items become a
    // new open order on the same table; the POS merges them into the same bill
    // (same bill number) and shows "bill changed — reprint".
    if (body['tableId'] != null) {
      await db.update('orders', {'status': 'active', 'updated_at': now},
        where: "table_id = ? AND status = 'printed'", whereArgs: [body['tableId']]);
    }
    // Pickup / delivery orders get their bill number right away; table orders
    // keep the table's existing bill number (assigned when merged / printed).
    final int billNumberForNew = body['tableId'] == null
        ? asInt((await db.rawQuery("SELECT MAX(bill_number) AS m FROM orders WHERE DATE(created_at) = DATE('now','localtime')")).first['m']) + 1
        : 0;

    await db.insert('orders', {
      'id': id,
      'order_type': body['type'] ?? 'dineIn',
      'table_id': body['tableId'],
      'table_label': body['tableLabel'],
      'customer_mobile': body['customerMobile'],
      'customer_name': body['customerName'],
      'captain_name': body['captainName'],
      'payment_method': 'cash',
      'status': 'active',
      'total': total,
      'bill_number': billNumberForNew,
      'source': 'captain',
      'created_at': now,
      'updated_at': now,
    });

    for (final item in items) {
      await db.insert('order_items', {
        'order_id': id,
        'item_id': item['id'] ?? '',
        'item_name': item['name'],
        'price': item['price'],
        'quantity': item['quantity'],
        'is_parcel': (item['isParcel'] ?? false) == true ? 1 : 0,
        'note': item['note'] ?? '',
      });
    }

    // Update table status if dine-in
    if (body['tableId'] != null) {
      // Calculate total from ALL active orders on this table (old + new)
      final allOrders = await db.query('orders', where: "table_id = ? AND status IN ('active','printed')", whereArgs: [body['tableId']]);
      double tableTotal = 0;
      double tableItemCount = 0;
      for (final o in allOrders) {
        final orderItems = await db.query('order_items', where: "order_id = ?", whereArgs: [o['id']]);
        for (final oi in orderItems) {
          tableTotal += asDouble(oi['price']) * asDouble(oi['quantity']);
          tableItemCount += asDouble(oi['quantity']);
        }
      }
      await db.update('tables', {
        'status': 'runningKOT',
        'item_count': tableItemCount.round(),
        'amount': money(tableTotal),
        // Timer starts when the table is first occupied and is never reset by
        // later orders on the same table.
        'kot_time': await _keepOrStartTimer(db, body['tableId'] as String, now),
      }, where: "id = ?", whereArgs: [body['tableId']]);
    }

    return Response.ok(jsonEncode({'success': true, 'orderId': id}), headers: {'Content-Type': 'application/json'});
  }

  Future<Response> _updateOrder(Request request) async {
    final body = jsonDecode(await request.readAsString());
    final db = await DatabaseHelper.database;
    final tableId = body['tableId'] as String?;
    final items = (body['items'] as List);
    final total = items.fold<double>(0, (sum, i) => sum + ((i['price'] as num) * (i['quantity'] as num)));
    final now = DateTime.now().toIso8601String();

    // Find existing active orders for this table
    if (tableId == null) {
      return Response.ok(jsonEncode({'success': false, 'error': 'No table specified'}), headers: {'Content-Type': 'application/json'});
    }

    final existing = await db.query('orders', where: "table_id = ? AND status IN ('active','printed')", whereArgs: [tableId]);
    if (existing.isEmpty) {
      return Response.ok(jsonEncode({'success': false, 'error': 'No active order found'}), headers: {'Content-Type': 'application/json'});
    }

    // Keep the first order, delete all secondary orders (from add-on KOTs)
    final primaryId = existing.first['id'] as String;
    for (int i = 1; i < existing.length; i++) {
      final secId = existing[i]['id'] as String;
      await db.delete('order_items', where: "order_id = ?", whereArgs: [secId]);
      // Keep KOT history: move the KOTs to the primary order.
      await db.update('kots', {'order_id': primaryId}, where: "order_id = ?", whereArgs: [secId]);
      await db.delete('orders', where: "id = ?", whereArgs: [secId]);
    }

    // Replace items on primary order
    await db.delete('order_items', where: "order_id = ?", whereArgs: [primaryId]);
    for (final item in items) {
      await db.insert('order_items', {
        'order_id': primaryId,
        'item_id': item['id'] ?? '',
        'item_name': item['name'],
        'price': item['price'],
        'quantity': item['quantity'],
        'is_parcel': (item['isParcel'] ?? false) == true ? 1 : 0,
        'note': item['note'] ?? '',
      });
    }

    // Update order total. Items changed → a printed bill is outdated.
    await db.update('orders', {'total': money(total), 'status': 'active', 'updated_at': now}, where: "id = ?", whereArgs: [primaryId]);

    // Update table (timer untouched)
    await db.update('tables', {
      'status': items.isEmpty ? 'blank' : 'runningKOT',
      'item_count': items.fold<double>(0, (sum, i) => sum + asDouble(i['quantity'])).round(),
      'amount': money(total),
      if (items.isEmpty) 'kot_time': null,
    }, where: "id = ?", whereArgs: [tableId]);
    if (items.isEmpty) {
      await db.update('orders', {'status': 'cancelled', 'updated_at': now}, where: "id = ?", whereArgs: [primaryId]);
    }

    return Response.ok(jsonEncode({'success': true, 'orderId': primaryId}), headers: {'Content-Type': 'application/json'});
  }

  Future<Response> _transferTable(Request request) async {
    final body = jsonDecode(await request.readAsString());
    final db = await DatabaseHelper.database;
    final fromTableId = body['fromTableId'] as String;
    final toTableId = body['toTableId'] as String;
    final toTableLabel = body['toTableLabel'] as String;

    // Get from table data
    final fromTable = await db.query('tables', where: "id = ?", whereArgs: [fromTableId]);
    if (fromTable.isEmpty) {
      return Response.ok(jsonEncode({'success': false, 'error': 'Source table not found'}), headers: {'Content-Type': 'application/json'});
    }

    // Move order to new table
    await db.update('orders', {'table_id': toTableId, 'table_label': toTableLabel, 'updated_at': DateTime.now().toIso8601String()},
      where: "table_id = ? AND status IN ('active','printed')", whereArgs: [fromTableId]);

    // Copy table status to destination
    final from = fromTable.first;
    await db.update('tables', {
      'status': from['status'], 'item_count': from['item_count'], 'amount': from['amount'], 'kot_time': from['kot_time'],
    }, where: "id = ?", whereArgs: [toTableId]);

    // Clear source table
    await db.update('tables', {
      'status': 'blank', 'item_count': 0, 'amount': 0, 'kot_time': null,
    }, where: "id = ?", whereArgs: [fromTableId]);

    return Response.ok(jsonEncode({'success': true}), headers: {'Content-Type': 'application/json'});
  }

  Future<Response> _printBill(Request request) async {
    final body = jsonDecode(await request.readAsString());
    final db = await DatabaseHelper.database;
    final tableId = body['tableId'] as String;

    // Gather all active items on this table for the bill
    final orders = await db.query('orders', where: "table_id = ? AND status IN ('active','printed')", whereArgs: [tableId], orderBy: 'created_at');
    final billItems = <Map<String, dynamic>>[];
    double subtotal = 0;
    String? tableLabel;
    String? customerName;
    String? customerMobile;
    String? orderType;
    for (final o in orders) {
      tableLabel = o['table_label'] as String?;
      customerName ??= o['customer_name'] as String?;
      customerMobile ??= o['customer_mobile'] as String?;
      orderType ??= o['order_type'] as String?;
      final its = await db.query('order_items', where: "order_id = ?", whereArgs: [o['id']]);
      for (final it in its) {
        final price = asDouble(it['price']);
        final qty = asDouble(it['quantity'], 1);
        subtotal += price * qty;
        billItems.add({'name': it['item_name'], 'quantity': qty, 'price': price});
      }
    }
    subtotal = money(subtotal);
    // Real bill number: the table's existing one (oldest open order), or the next of today.
    int billNumber = 0;
    for (final o in orders) {
      if (asInt(o['bill_number']) > 0) { billNumber = asInt(o['bill_number']); break; }
    }
    if (billNumber == 0 && orders.isNotEmpty) {
      billNumber = asInt((await db.rawQuery("SELECT MAX(bill_number) AS m FROM orders WHERE DATE(created_at) = DATE('now','localtime')")).first['m']) + 1;
      await db.update('orders', {'bill_number': billNumber}, where: "id = ?", whereArgs: [orders.first['id']]);
    }

    // Print the bill if a bill printer is configured
    bool printed = false;
    try {
      final printService = PrintService();
      await printService.loadSettings();
      if (printService.billPrinter.isNotEmpty && billItems.isNotEmpty) {
        printed = await printService.printBill(
          orderType: orderType ?? 'dineIn',
          tableLabel: tableLabel,
          customerName: customerName,
          customerMobile: customerMobile,
          billNumber: billNumber,
          items: billItems,
          subtotal: subtotal,
          grandTotal: subtotal,
        );
      }
    } catch (e) {
      debugPrint('Captain print-bill failed: $e');
    }

    // Mark order as 'printed' (not completed yet - POS will settle payment)
    final printedAt = DateTime.now().toIso8601String();
    await db.update('orders', {'status': 'printed', 'grand_total': subtotal, 'printed_at': printedAt, 'updated_at': printedAt},
      where: "table_id = ? AND status IN ('active','printed')", whereArgs: [tableId]);

    // Table shows "printed" (awaiting payment). The running timer is NOT reset.
    await db.update('tables', {'status': 'printed', 'amount': subtotal}, where: "id = ?", whereArgs: [tableId]);

    return Response.ok(jsonEncode({'success': true, 'printed': printed}), headers: {'Content-Type': 'application/json'});
  }

  /// Add items to an existing order (without creating a new order)
  Future<Response> _addItemsToOrder(Request request) async {
    final body = jsonDecode(await request.readAsString());
    final db = await DatabaseHelper.database;
    final orderId = body['orderId'] as String;
    final tableId = body['tableId'] as String?;
    final items = (body['items'] as List);

    // Add new items to existing order
    for (final item in items) {
      final isParcel = (item['isParcel'] ?? false) == true ? 1 : 0;
      final note = (item['note'] ?? '') as String;
      // Match on name + price + parcel + note so noted/parcel items stay distinct
      final existing = await db.query('order_items',
        where: "order_id = ? AND item_name = ? AND price = ? AND is_parcel = ? AND note = ?",
        whereArgs: [orderId, item['name'], item['price'], isParcel, note]);
      if (existing.isNotEmpty) {
        final newQty = asDouble(existing.first['quantity']) + asDouble(item['quantity'], 1);
        await db.update('order_items', {'quantity': newQty},
          where: "id = ?", whereArgs: [existing.first['id']]);
      } else {
        await db.insert('order_items', {
          'order_id': orderId,
          'item_id': item['id'] ?? '',
          'item_name': item['name'],
          'price': item['price'],
          'quantity': item['quantity'],
          'is_parcel': isParcel,
          'note': note,
        });
      }
    }

    // Recalculate order total
    final allItems = await db.query('order_items', where: "order_id = ?", whereArgs: [orderId]);
    final newTotal = allItems.fold<double>(0, (sum, i) => sum + asDouble(i['price']) * asDouble(i['quantity']));
    // Items added after the bill was printed → bill must be reprinted.
    await db.update('orders', {'total': money(newTotal), 'status': 'active', 'updated_at': DateTime.now().toIso8601String()},
      where: "id = ? AND status IN ('active','printed')", whereArgs: [orderId]);

    // Update table amount (sum of all active orders on this table)
    if (tableId != null) {
      final allOrders = await db.query('orders', where: "table_id = ? AND status IN ('active','printed')", whereArgs: [tableId]);
      double tableTotal = 0;
      double tableItemCount = 0;
      for (final o in allOrders) {
        final orderItems = await db.query('order_items', where: "order_id = ?", whereArgs: [o['id']]);
        for (final oi in orderItems) {
          tableTotal += asDouble(oi['price']) * asDouble(oi['quantity']);
          tableItemCount += asDouble(oi['quantity']);
        }
      }
      await db.update('tables', {
        'status': 'runningKOT',
        'item_count': tableItemCount.round(),
        'amount': money(tableTotal),
        'kot_time': await _keepOrStartTimer(db, tableId, DateTime.now().toIso8601String()),
      }, where: "id = ?", whereArgs: [tableId]);
    }

    return Response.ok(jsonEncode({'success': true}), headers: {'Content-Type': 'application/json'});
  }

  Future<Response> _createKOT(Request request) async {
    final body = jsonDecode(await request.readAsString());
    final db = await DatabaseHelper.database;
    final orderId = body['orderId'] as String;
    final items = (body['items'] as List);
    final tableLabel = body['tableLabel'] as String?;
    final orderType = body['orderType'] as String? ?? 'dineIn';
    final captainName = body['captainName'] as String?;

    // Fetch customer details saved on the order
    final orderRow = await db.query('orders', where: "id = ?", whereArgs: [orderId]);
    final customerName = orderRow.isNotEmpty ? (orderRow.first['customer_name'] as String?) : null;
    final customerMobile = orderRow.isNotEmpty ? (orderRow.first['customer_mobile'] as String?) : null;
    final orderNote = orderRow.isNotEmpty ? (orderRow.first['order_note'] as String?) : null;

    // Get next KOT number (resets daily)
    final kotResult = await db.rawQuery(
      "SELECT MAX(kot_number) as max_kot FROM kots WHERE DATE(created_at) = DATE('now', 'localtime')",
    );
    final kotNumber = asInt(kotResult.first['max_kot']) + 1;

    final kotId = await db.insert('kots', {
      'order_id': orderId,
      'kot_number': kotNumber,
      'created_at': DateTime.now().toIso8601String(),
    });

    for (final item in items) {
      await db.insert('kot_items', {
        'kot_id': kotId,
        'item_name': item['name'],
        'quantity': item['quantity'],
        'note': item['note'] ?? '',
        'is_parcel': (item['isParcel'] ?? false) == true ? 1 : 0,
      });
    }

    // Auto-print KOT — split parcel/dine-in groups
    bool printed = false;
    try {
      final printService = PrintService();
      await printService.loadSettings();
      if (printService.autoPrintKOT && printService.kotPrinter.isNotEmpty) {
        // Detect if this table already had previous KOTs (= repeat order)
        bool isRepeat = false;
        final priorKots = await db.rawQuery('''
          SELECT COUNT(*) as cnt FROM kots
          WHERE order_id = ? AND kot_number != ?
        ''', [orderId, kotNumber]);
        if (asInt(priorKots.first['cnt']) > 0) isRepeat = true;

        // Split items into dine-in and parcel groups
        final dineInItems = items.where((i) => (i['isParcel'] ?? false) != true).toList();
        final parcelItems = items.where((i) => (i['isParcel'] ?? false) == true).toList();

        bool ok = true;

        if (dineInItems.isNotEmpty) {
          final result = await printService.printKOT(
            kotNumber: kotNumber,
            orderType: orderType,
            tableLabel: tableLabel,
            captainName: captainName,
            customerName: customerName,
            customerMobile: customerMobile,
            items: dineInItems.map<Map<String, dynamic>>((i) => {
              'name': asStr(i['name']),
              'quantity': asDouble(i['quantity'], 1),
              'note': asStr(i['note']),
            }).toList(),
            isRepeatKOT: isRepeat,
            orderNote: orderNote,
          );
          if (!result) ok = false;
        }

        if (parcelItems.isNotEmpty) {
          final result = await printService.printKOT(
            kotNumber: kotNumber,
            orderType: orderType,
            tableLabel: tableLabel,
            captainName: captainName,
            customerName: customerName,
            customerMobile: customerMobile,
            items: parcelItems.map<Map<String, dynamic>>((i) => {
              'name': asStr(i['name']),
              'quantity': asDouble(i['quantity'], 1),
              'note': asStr(i['note']),
            }).toList(),
            isParcelKOT: true,
            orderNote: orderNote,
          );
          if (!result) ok = false;
        }

        printed = ok;

        // Auto-print bill for pickup/delivery orders after KOT (always, not just when autoPrintBill is set)
        if ((orderType == 'pickUp' || orderType == 'delivery') && printService.billPrinter.isNotEmpty) {
          try {
            final allOrderItems = await db.query('order_items', where: "order_id = ?", whereArgs: [orderId]);
            final billItems = allOrderItems.map<Map<String, dynamic>>((i) => {
              'name': asStr(i['item_name']),
              'quantity': asDouble(i['quantity'], 1),
              'price': asDouble(i['price']),
            }).toList();
            final subtotal = money(billItems.fold<double>(0, (s, i) => s + (i['price'] as double) * (i['quantity'] as double)));
            final orderBill = await db.query('orders', columns: ['bill_number'], where: 'id = ?', whereArgs: [orderId]);
            final pickupBillNo = orderBill.isNotEmpty && asInt(orderBill.first['bill_number']) > 0 ? asInt(orderBill.first['bill_number']) : kotNumber;
            if (billItems.isNotEmpty) {
              await printService.printBill(
                orderType: orderType,
                tableLabel: tableLabel,
                customerName: customerName,
                customerMobile: customerMobile,
                billNumber: pickupBillNo,
                items: billItems,
                subtotal: subtotal,
                grandTotal: subtotal,
              );
            }
          } catch (e) {
            debugPrint('Pickup auto-print bill failed: $e');
          }
        }

        // Captain parcel auto-print bill: if ALL items are parcel AND autoPrintBill is enabled
        final allParcel = items.isNotEmpty && items.every((i) => (i['isParcel'] ?? false) == true);
        if (allParcel && printService.autoPrintBill && printService.billPrinter.isNotEmpty) {
          try {
            final billItems = items.map<Map<String, dynamic>>((i) => {
              'name': asStr(i['name']),
              'quantity': asDouble(i['quantity'], 1),
              'price': asDouble(i['price']),
            }).toList();
            final subtotal = money(billItems.fold<double>(0, (s, i) => s + (i['price'] as double) * (i['quantity'] as double)));
            final ob = await db.query('orders', columns: ['bill_number'], where: 'id = ?', whereArgs: [orderId]);
            final billNumber = ob.isNotEmpty && asInt(ob.first['bill_number']) > 0 ? asInt(ob.first['bill_number']) : kotNumber;
            await printService.printBill(
              orderType: orderType,
              tableLabel: tableLabel,
              customerName: customerName,
              customerMobile: customerMobile,
              billNumber: billNumber,
              items: billItems,
              subtotal: subtotal,
              grandTotal: subtotal,
            );
          } catch (e) {
            debugPrint('Captain parcel auto-print bill failed: $e');
          }
        }
      }
    } catch (e) {
      debugPrint('Auto-print KOT failed: $e');
    }

    // If print failed, add to retry queue
    if (!printed) {
      _printQueue.add({
        'kotNumber': kotNumber,
        'orderType': orderType,
        'tableLabel': tableLabel,
        'captainName': captainName,
        'items': items,
        'timestamp': DateTime.now().toIso8601String(),
        'retryCount': 0,
      });
      // Start retry timer
      _startRetryTimer();
    }

    return Response.ok(jsonEncode({'success': true, 'kotNumber': kotNumber, 'printed': printed}), headers: {'Content-Type': 'application/json'});
  }

  /// Returns the table's existing timer start if the table is already
  /// occupied, otherwise [now]. Adding items never restarts the timer.
  Future<String> _keepOrStartTimer(DatabaseExecutor db, String tableId, String now) async {
    final t = await db.query('tables', columns: ['status', 'kot_time'], where: 'id = ?', whereArgs: [tableId]);
    if (t.isEmpty) return now;
    final status = asStr(t.first['status'], 'blank');
    final existing = t.first['kot_time'] as String?;
    if (status != 'blank' && existing != null && DateTime.tryParse(existing) != null) return existing;
    return now;
  }

  /// Start a background retry timer for failed prints
  void _startRetryTimer() {
    if (_retrying || _printQueue.isEmpty) return;
    _retrying = true;
    Future.delayed(const Duration(seconds: 30), () async {
      await _retryFailedPrints();
      _retrying = false;
      if (_printQueue.isNotEmpty) _startRetryTimer();
    });
  }

  /// Retry all failed prints in the queue
  Future<void> _retryFailedPrints() async {
    if (_printQueue.isEmpty) return;
    final printService = PrintService();
    await printService.loadSettings();
    if (printService.kotPrinter.isEmpty) return;

    final toRemove = <int>[];
    for (int i = 0; i < _printQueue.length; i++) {
      final job = _printQueue[i];
      try {
        final printed = await printService.printKOT(
          kotNumber: job['kotNumber'] as int,
          orderType: job['orderType'] as String? ?? 'dineIn',
          tableLabel: job['tableLabel'] as String?,
          captainName: job['captainName'] as String?,
          items: (job['items'] as List).map<Map<String, dynamic>>((i) => {
            'name': asStr(i['name']),
            'quantity': asDouble(i['quantity'], 1),
            'note': asStr(i['note']),
          }).toList(),
        );
        if (printed) {
          toRemove.add(i);
          debugPrint('Retry print KOT #${job['kotNumber']} succeeded');
        } else {
          _printQueue[i]['retryCount'] = (job['retryCount'] as int) + 1;
        }
      } catch (_) {
        _printQueue[i]['retryCount'] = (job['retryCount'] as int) + 1;
      }
    }
    // Remove successful ones (reverse order to keep indices valid)
    for (final idx in toRemove.reversed) {
      _printQueue.removeAt(idx);
    }
  }

  /// API: Get print queue (failed KOTs)
  Future<Response> _getPrintQueue(Request request) async {
    return Response.ok(jsonEncode({
      'queue': _printQueue.map((j) => {
        'kotNumber': j['kotNumber'],
        'tableLabel': j['tableLabel'],
        'orderType': j['orderType'],
        'timestamp': j['timestamp'],
        'retryCount': j['retryCount'],
        'itemCount': (j['items'] as List).length,
      }).toList(),
    }), headers: {'Content-Type': 'application/json'});
  }

  /// API: Force retry all failed prints now
  Future<Response> _retryPrintQueue(Request request) async {
    await _retryFailedPrints();
    return Response.ok(jsonEncode({'success': true, 'remaining': _printQueue.length}), headers: {'Content-Type': 'application/json'});
  }

  /// API: Clear the print queue
  Future<Response> _clearPrintQueue(Request request) async {
    _printQueue.clear();
    return Response.ok(jsonEncode({'success': true}), headers: {'Content-Type': 'application/json'});
  }

  Future<Response> _login(Request request) async {
    final body = jsonDecode(await request.readAsString());
    final db = await DatabaseHelper.database;
    final username = body['username'] as String? ?? '';
    final password = body['password'] as String? ?? '';
    final rows = await db.query('captain_users', where: "username = ? AND password = ? AND is_active = 1", whereArgs: [username, password]);
    if (rows.isEmpty) {
      return Response.ok(jsonEncode({'success': false, 'error': 'Invalid credentials'}), headers: {'Content-Type': 'application/json'});
    }
    return Response.ok(jsonEncode({'success': true, 'name': rows.first['name'], 'id': rows.first['id']}), headers: {'Content-Type': 'application/json'});
  }

  Future<Response> _getCaptains(Request request) async {
    final db = await DatabaseHelper.database;
    final rows = await db.query('captain_users');
    return Response.ok(jsonEncode(rows.map((r) => {'id': r['id'], 'username': r['username'], 'name': r['name'], 'isActive': r['is_active'] == 1}).toList()), headers: {'Content-Type': 'application/json'});
  }

  Future<Response> _addCaptain(Request request) async {
    final body = jsonDecode(await request.readAsString());
    final db = await DatabaseHelper.database;
    final id = const Uuid().v4();
    await db.insert('captain_users', {'id': id, 'username': body['username'], 'password': body['password'], 'name': body['name'], 'is_active': 1});
    return Response.ok(jsonEncode({'success': true, 'id': id}), headers: {'Content-Type': 'application/json'});
  }

  /// Start UDP broadcast for auto-discovery
  Future<void> startDiscovery() async {
    try {
      final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 9999);
      socket.broadcastEnabled = true;
      socket.listen((event) {
        if (event == RawSocketEvent.read) {
          final datagram = socket.receive();
          if (datagram != null) {
            final msg = String.fromCharCodes(datagram.data);
            if (msg == 'RENZO_POS_DISCOVER') {
              socket.send(utf8.encode('RENZO_POS:$_ipAddress:$_port'), datagram.address, datagram.port);
            }
          }
        }
      });
    } catch (e) {
      // Discovery optional, don't crash
    }
  }

  /// Returns true if the interface name suggests a VPN, virtual, or Bluetooth adapter.
  bool _isVirtual(String name) {
    final n = name.toLowerCase();
    return n.contains('vpn') || n.contains('virtual') || n.contains('vmware') ||
           n.contains('hyper-v') || n.contains('loopback') || n.contains('bluetooth') ||
           n.contains('teredo') || n.contains('isatap') || n.contains('tunnel') ||
           n.contains('pseudo') || n.contains('miniport');
  }

  /// Returns true for 172.16.0.0 – 172.31.255.255 (private range).
  bool _is172(String ip) {
    final parts = ip.split('.');
    if (parts.length < 2) return false;
    if (parts[0] != '172') return false;
    final second = int.tryParse(parts[1]) ?? 0;
    return second >= 16 && second <= 31;
  }
}
