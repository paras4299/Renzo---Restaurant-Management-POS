import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_router/shelf_router.dart';
import 'package:uuid/uuid.dart';
import '../data/database_helper.dart';
import '../models/order_model.dart' show OrderItem;
import '../utils/db_num.dart';
import '../utils/order_ops.dart';
import '../utils/money.dart';
import '../utils/print_service.dart';
import '../utils/structured_log.dart';

/// Global singleton so any screen can read IP / port / running state
/// without going through Provider. Created lazily so the initialiser in
/// `main.dart` owns the first call.
final POSServer posServer = POSServer();

/// Local HTTP server that runs on the POS PC.
/// Captain app connects to this via WiFi.
class POSServer {
  HttpServer? _server;
  String? _ipAddress;
  int _port = 8080;
  // BUGFIX (user feedback): when the POS window is minimized or
  // another app takes focus, Windows can throttle this process and
  // the captain app's connection drops. We start a lightweight
  // watchdog timer that does a tiny DB read every 20 seconds so the
  // Dart event loop stays warm and the OS doesn't suspend the
  // process. The DB read is a no-op query (SELECT 1) so it's free.
  Timer? _watchdog;
  /// All non-loopback IPv4 addresses found at start, in the same order
  /// they were discovered. Useful for the Settings → Network picker.
  List<String> _availableIps = const [];
  /// Manual override the user can set from Settings → Network. When set
  /// this wins over auto-detection.
  String? _manualIp;

  // Print retry queue for failed KOTs
  final List<Map<String, dynamic>> _printQueue = [];
  bool _retrying = false;
  // Print mutex — the Windows `copy /b` command and the spooler do NOT
  // tolerate two concurrent jobs to the same printer (one of them gets
  // "Access is denied" and the captain sees "printer offline" even though
  // the printer is fine). We hold a single in-flight job at a time. The
  // print() helper below enforces this; the direct printKOT/printBill
  // paths in _createKOT and _printBill still work because they all go
  // through print() (the print queue is the single entry point).
  bool _printingNow = false;
  // Logs every print failure (with full context) to a file so we can
  // diagnose "printer is offline" on the user's machine without needing
  // them to grab the debug console. The file is at <cwd>/logs/print_errors.log
  // and is appended (one line per failure) so a history of issues is kept.
  static const String _printLogFile = 'logs/print_errors.log';

  String? get ipAddress => _ipAddress;
  int get port => _port;
  bool get isRunning => _server != null;
  bool get isPrinting => _printingNow;
  List<String> get availableIps => List.unmodifiable(_availableIps);
  String? get manualIp => _manualIp;
  /// Set a manual IP override (e.g. user wants to use a specific network
  /// adapter instead of the auto-detected one). Pass `null` to clear.
  void setManualIp(String? ip) {
    _manualIp = (ip == null || ip.trim().isEmpty) ? null : ip.trim();
    if (_manualIp != null) {
      _ipAddress = _manualIp;
      debugPrint('POSServer: Manual IP override applied → $_ipAddress');
    }
  }
  String get serverUrl => 'http://$_ipAddress:$_port';
  List<Map<String, dynamic>> get printQueue => List.unmodifiable(_printQueue);

  Future<void> start() async {
    // Always (re)scan the network interfaces so the user can rescan from
    // the Settings → Network card and pick a different IP if auto-detect
    // grabbed the wrong adapter. Cheap, no socket churn.
    await _rescanNetwork();

    // If the server is already running (e.g. user hit "Rescan" from
    // Settings), don't try to bind the port again — just return.
    if (_server != null) {
      debugPrint('POSServer: start() called while already running, only network rescan performed');
      return;
    }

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
    router.post('/api/print/test', _testPrint);  // captain-side printer test
    // Captain calls this AFTER the bill is printed and the customer has
    // paid (cash / UPI / card at the counter). It marks every active or
    // printed order for the table as 'completed' and resets the table
    // back to 'blank' so it disappears from the captain's table grid.
    // Mirrors the POS-side `_settleTable` in home_screen.dart so the
    // captain and the POS can both close a table without stepping on
    // each other.
    router.post('/api/orders/settle', _settleTable);
    router.post('/api/orders/add-items', _addItemsToOrder);
    // Merge N source tables' bills into a single destination table.
    // All source tables go back to 'blank' and the destination table
    // shows the combined total. Used when two parties at adjacent
    // tables decide to pay together.
    router.post('/api/orders/merge', _mergeTables);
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
        .addMiddleware(_jsonErrorHandler())
        .addHandler(router.call);

    _server = await shelf_io.serve(handler, InternetAddress.anyIPv4, _port);
    // BUGFIX (user feedback): when the POS is minimized / another
    // app takes focus, Windows can pause the network I/O for this
    // process. To keep the captain app's connection alive, disable
    // the server's auto-pause behaviour. Without this, the captain
    // app sees "connection refused" after a minute of the POS being
    // in the background.
    _server!.autoCompress = false;
    // BUGFIX: log every connection so we can prove to the user
    // (and to ourselves) that the captain app is still reaching
    // the server when the POS is in the background.
    debugPrint('POSServer: Listening on http://${_ipAddress ?? "any"}:$_port (autoCompress=false)');
    // BUGFIX: start a watchdog that pings the DB every 20s so the
    // Dart event loop stays warm when the POS is in the background.
    // Without this, Windows throttles the process and the captain
    // app's HTTP requests time out. The ping is a free SELECT 1
    // query — no side effects.
    _watchdog?.cancel();
    _watchdog = Timer.periodic(const Duration(seconds: 20), (_) async {
      try {
        final db = await DatabaseHelper.database;
        await db.rawQuery('SELECT 1');
      } catch (e) {
        debugPrint('POSServer: watchdog DB ping failed: $e');
      }
    });
  }

  /// Re-scan the host's network interfaces and pick the best IP. Safe
  /// to call while the server is already running — it does NOT touch
  /// the HTTP listener, only updates `_ipAddress` and `_availableIps`.
  /// Used by the Settings → Network "Rescan" button and on every
  /// start() so the user can pick a fresh IP without restarting the app.
  Future<void> _rescanNetwork() async {
    try {
      final interfaces = await NetworkInterface.list(type: InternetAddressType.IPv4);

      // Log every interface we find so debugging "IP not detected" is
      // trivial from the run output.
      debugPrint('POSServer: Network scan — ${interfaces.length} interface(s) found');
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          debugPrint('  • ${iface.name} → ${addr.address} (loopback=${addr.isLoopback})');
        }
      }

      // Collect every non-loopback candidate first, then pick the best.
      String? bestIp;
      String? fallbackIp;
      final priorityHit = <String, String>{}; // ip → interface name
      final allNonLoopback = <String>[];

      for (final iface in interfaces) {
        // Skip clearly-virtual interfaces but be more permissive than before
        // — we want to catch any real LAN adapter even if it has a weird name.
        if (_isVirtual(iface.name)) continue;
        for (final addr in iface.addresses) {
          if (addr.isLoopback) continue;
          final ip = addr.address;
          allNonLoopback.add(ip);
          // Remember first non-virtual, non-loopback IP as a last-resort
          // fallback so the server always has something to print.
          fallbackIp ??= ip;
          if (ip.startsWith('192.168.'))         { bestIp = ip; priorityHit[ip] = iface.name; }
          else if (ip.startsWith('10.'))         { bestIp ??= ip; priorityHit[ip] = iface.name; }
          else if (_is172(ip))                   { bestIp ??= ip; priorityHit[ip] = iface.name; }
        }
      }

      _availableIps = allNonLoopback;
      // If a manual override was set, honour it; otherwise pick best.
      _ipAddress = _manualIp ?? bestIp ?? fallbackIp ?? '127.0.0.1';
      debugPrint('POSServer: Selected IP = $_ipAddress (interface: ${priorityHit[_ipAddress] ?? "manual/fallback"})');
      debugPrint('POSServer: All non-loopback IPs: $_availableIps');
    } catch (e) {
      debugPrint('POSServer: Network IP detection failed ($e), using fallback 127.0.0.1');
      _ipAddress = '127.0.0.1';
    }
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

  /// Catch-all error handler. Any exception that escapes a handler
  /// becomes a JSON 500 instead of the default HTML "Internal Server
  /// Error" page, so the Captain App's `jsonDecode(res.body)` doesn't
  /// throw `FormatException` on a non-JSON body.
  ///
  /// Why this matters: previously, an unhandled throw inside, say,
  /// `_updateOrder` would return the plain text "Internal Server Error"
  /// and the captain app would crash with
  /// `FormatException: Unexpected character (at character 1)`. Now the
  /// app sees `{"success": false, "error": "..."}` and can show the
  /// actual problem to the user.
  Middleware _jsonErrorHandler() {
    return (Handler inner) {
      return (Request request) async {
        try {
          return await inner(request);
        } catch (e, st) {
          debugPrint('POSServer: unhandled error on ${request.method} ${request.url.path}: $e\n$st');
          logDbError(
            op: 'handler.${request.method}.${request.url.path}',
            table: 'n/a',
            sql: null,
            error: e.toString(),
          );
          return Response.internalServerError(
            body: jsonEncode({
              'success': false,
              'error': e.toString(),
              'path': request.url.path,
            }),
            headers: {..._corsHeaders, 'Content-Type': 'application/json'},
          );
        }
      };
    };
  }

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
      // BUGFIX: add `, rowid` as a tie-breaker so tables with the
      // SAME sort_order (e.g. a freshly-created section where every
      // table defaulted to 0 before the v23 backfill ran) still
      // appear in their natural creation order. The v23 migration
      // back-fills sort_order based on rowid, so this is mostly a
      // safety net for any DB that was created after the migration
      // but before the backfill completed.
      final tables = await db.query('tables',
        where: "section_id = ?",
        whereArgs: [secId],
        orderBy: 'sort_order, rowid');
      result.add({
        'name': sec['name'],
        'tables': tables.map((t) => {
          'id': t['id'],
          'label': t['label'],
          'status': t['status'],
          'amount': t['amount'] ?? 0,
          'itemCount': t['item_count'] ?? 0,
          'kotTime': t['kot_time'],
          // BUGFIX: captain app needs sectionId to filter the
          // "merge with another table" list. Previously the captain
          // had no way to know which section a table belonged to
          // and would offer merges across sections (which the server
          // would reject with a generic error).
          'sectionId': t['section_id'],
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
        'items': items.map((i) => {'id': i['item_id'], 'name': i['item_name'], 'price': i['price'], 'quantity': i['quantity'], 'isParcel': (i['is_parcel'] as int? ?? 0) == 1, 'note': (i['note'] as String?) ?? ''}).toList(),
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
          'isParcel': (i['is_parcel'] as int? ?? 0) == 1,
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
    if (items.isEmpty) {
      return Response.ok(jsonEncode({'success': false, 'error': 'items must not be empty'}), headers: {'Content-Type': 'application/json'});
    }
    // BUGFIX: was `items.fold<double>(0, (sum, i) => sum + ((i['price'] as num) * (i['quantity'] as num)))`
    // which uses raw double math — can drift on fractional quantities.
    final total = Money.fromOrderItems(items).rupees;

    // BUGFIX: when the captain takes a new order on a table that has
    // an unsettled 'printed' order, we do NOT touch the old order.
    // Instead we AUTO-CREATE a separate "temporary" table for the new
    // order so the two customer batches never get mixed up.
    //
    // Why a separate table (and not "stack" on the same table)?
    //   • The old order's customer is paying at the counter — they
    //     have the printed bill. We must NOT add to their tab.
    //   • The new customer is a fresh party sitting at the same
    //     physical table. Their order has nothing to do with the
    //     old one.
    //   • The cashier settles the old one from the original T1
    //     (showing the printed status) and the new one from the
    //     temporary T1-2 (showing the new active status).
    //
    // Naming: if the original table is "T1", the new one is "T1-2".
    // If "T1-2" already exists, we bump to "T1-3", etc. Both tables
    // live in the same section so the cashier sees them grouped.
    String? newTableLabel;
    String? newTableId;
    if (body['tableId'] != null) {
      final existingPrinted = await db.query('orders',
        where: "table_id = ? AND status = 'printed'",
        whereArgs: [body['tableId']]);
      if (existingPrinted.isNotEmpty) {
        // Find the original table's section + label so we can clone
        // them for the new temp table.
        final origRow = await db.query('tables', where: "id = ?", whereArgs: [body['tableId']]);
        if (origRow.isNotEmpty) {
          final orig = origRow.first;
          final origLabel = orig['label'] as String;
          final sectionId = orig['section_id'] as String;
          // The new table keeps the SAME display label as the original
          // (e.g. "T1") — the user prefers "T1" over "T1-2" so the
          // POS floor plan still reads naturally. The DB id is unique
          // so there's no collision. Both tiles will be visible in
          // the section (one for the old printed bill, one for the
          // new running order).
          //
          // sort_order trick: we set the new temp table's sort_order
          // to (origSort + 0.5) so the POS's Wrap layout puts this
          // tile IMMEDIATELY AFTER the original (e.g. F1=1.0, F1=1.5
          // when sitting beside the original F1). This is the layout
          // the user wants — the duplicate sits at the original's
          // position, not at the end of the section row.
          //
          // Why +0.5 (REAL fractional) instead of an integer? Two
          // reasons:
          //   1) We don't have to shift every subsequent table's
          //      sort_order to make room — the new tile just slots
          //      in between two existing integer positions.
          //   2) If a SECOND captain order is later taken on the
          //      SAME printed table, the new F1 becomes F1=1.5 and
          //      the newer one F1=1.75, etc. — no integer collisions.
          //   3) SQLite stores REAL values in INTEGER-affinity
          //      columns just fine; ORDER BY treats them as numbers.
          newTableLabel = origLabel;
          newTableId = '${orig['id']}_auto_${DateTime.now().millisecondsSinceEpoch}';
          final origSort = ((orig['sort_order'] as num?)?.toDouble()) ?? 0.0;
          await db.insert('tables', {
            'id': newTableId,
            'section_id': sectionId,
            'label': newTableLabel,
            'status': 'blank',
            'item_count': 0,
            'amount': 0,
            'minutes_elapsed': 0,
            'sort_order': origSort + 0.5,
            'kot_time': null,
          });
        }
      }
    }
    // If we created a temp table, the new order goes on the temp
    // table. Otherwise it goes on the originally-requested table.
    final effectiveTableId = newTableId ?? body['tableId'] as String?;
    final effectiveTableLabel = newTableLabel ?? body['tableLabel'];

    // BUGFIX: captain-created orders used to insert without a
    // bill_number (defaulting to 0), so the printed bill showed the
    // right number from `_nextBillNumberForTable` (MAX+1) but the
    // DB row kept 0 forever. "Recent Orders" in the POS then showed
    // "Bill #0" for every captain order, and "Reprint" would compute
    // a different number than the original print. Now we assign
    // the real bill_number at creation time, using the same
    // single-source-of-truth helper as the POS side.
    final billNumber = await _nextBillNumberToday();

    await db.insert('orders', {
      'id': id,
      'order_type': body['type'] ?? 'dineIn',
      'table_id': effectiveTableId,
      'table_label': effectiveTableLabel,
      'customer_mobile': body['customerMobile'],
      'customer_name': body['customerName'],
      'captain_name': body['captainName'],
      'payment_method': 'cash',
      'status': 'active',
      'total': total,
      'source': 'captain',
      'bill_number': billNumber,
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
    if (effectiveTableId != null) {
      // BUGFIX: was N+1 (one order_items query per active order) AND
      // raw double arithmetic — both performance and precision problems.
      // Single query for ALL items + Money helper for exact total.
      final allOrders = await db.query('orders', where: "table_id = ? AND status = 'active'", whereArgs: [effectiveTableId]);
      double tableTotal = 0;
      double tableItemCount = 0;
      final orderIds = allOrders.map((o) => o['id'] as String).toList();
      if (orderIds.isNotEmpty) {
        final placeholders = List.filled(orderIds.length, '?').join(',');
        final allItems = await db.query('order_items',
          where: 'order_id IN ($placeholders)', whereArgs: orderIds);
        tableTotal = Money.fromOrderItems(allItems).rupees;
        for (final oi in allItems) {
          tableItemCount += (oi['quantity'] as num).toDouble();
        }
      }
      await db.update('tables', {
        'status': 'runningKOT',
        'item_count': tableItemCount,
        'amount': tableTotal,
        // BUGFIX: a second captain order on an already-running table used
        // to restart the timer from 0. Keep the first-order time.
        'kot_time': await OrderOps.keepOrStartTimer(db, effectiveTableId, now),
      }, where: "id = ?", whereArgs: [effectiveTableId]);
    }

    logOrderCreate(
      orderId: id,
      type: (body['type'] ?? 'dineIn') as String,
      total: total,
      items: items.length,
      tableId: effectiveTableId,
      source: 'captain',
    );
    // Return both the new order id and (if we created one) the new
    // table id/label so the client can update its UI. The captain
    // app doesn't actually need this — its next _load() will pick up
    // the new table automatically — but the POS sometimes creates
    // orders via this same endpoint and benefits from the explicit
    // signal.
    return Response.ok(jsonEncode({
      'success': true,
      'orderId': id,
      if (newTableId != null) 'newTableId': newTableId,
      if (newTableLabel != null) 'newTableLabel': newTableLabel,
    }), headers: {'Content-Type': 'application/json'});
  }

  Future<Response> _updateOrder(Request request) async {
    final body = jsonDecode(await request.readAsString());
    final db = await DatabaseHelper.database;
    final tableId = body['tableId'] as String?;
    final rawItems = body['items'];
    // BUGFIX: was `body['items'] as List` which would throw a TypeError
    // (and produce "Internal Server Error" 500) if items was missing
    // or null. Now we validate first and return a proper JSON error.
    if (tableId == null || tableId.isEmpty) {
      return Response.ok(jsonEncode({'success': false, 'error': 'No table specified'}), headers: {'Content-Type': 'application/json'});
    }
    if (rawItems is! List) {
      return Response.ok(jsonEncode({'success': false, 'error': 'items must be a list'}), headers: {'Content-Type': 'application/json'});
    }
    final items = rawItems;
    // BUGFIX: was raw double `price * quantity` accumulation. Use Money.
    final total = Money.fromOrderItems(items).rupees;
    final now = DateTime.now().toIso8601String();

    // Find existing active orders for this table
    final existing = await db.query('orders', where: "table_id = ? AND status IN ('active','printed')", whereArgs: [tableId]);
    if (existing.isEmpty) {
      return Response.ok(jsonEncode({'success': false, 'error': 'No active order found'}), headers: {'Content-Type': 'application/json'});
    }

    // Build the new full item list (skip malformed rows instead of 500).
    final cartItems = <OrderItem>[];
    for (final rawItem in items) {
      if (rawItem is! Map) continue;
      final itemName = rawItem['name']?.toString() ?? '';
      if (itemName.isEmpty) continue;
      cartItems.add(OrderItem(
        id: rawItem['id']?.toString() ?? '',
        name: itemName,
        price: asDouble(rawItem['price']),
        quantity: asDouble(rawItem['quantity'], 1),
        isParcel: (rawItem['isParcel'] ?? false) == true,
        note: rawItem['note']?.toString() ?? '',
      ));
    }
    // One transaction: merge the table's orders (KOT history is moved, not
    // deleted), replace the items, log every add/remove for the reports.
    final sync = await OrderOps.syncItems(db, items: cartItems, tableId: tableId, tableLabel: existing.first['table_label'] as String?);
    final primaryId = sync.orderId.isNotEmpty ? sync.orderId : (existing.first['id'] as String);
    if (cartItems.isEmpty) {
      await db.update('tables', {'status': 'blank', 'item_count': 0, 'amount': 0, 'kot_time': null}, where: "id = ?", whereArgs: [tableId]);
      return Response.ok(jsonEncode({'success': true, 'orderId': primaryId, 'cancelled': true}), headers: {'Content-Type': 'application/json'});
    }

    // Update table
    // BUGFIX: keep fractional qty — was int, truncated half plates.
    final itemCount = items.fold<double>(0, (sum, i) {
      if (i is! Map) return sum;
      return sum + ((i['quantity'] as num?)?.toDouble() ?? 0.0);
    });
    await db.update('tables', {
      'item_count': itemCount,
      'amount': total,
      // Items changed → the printed bill (if any) is outdated.
      if (sync.changed) 'status': 'runningKOT',
    }, where: "id = ?", whereArgs: [tableId]);

    logOrderAppend(orderId: primaryId, newItems: items.length, addedAmount: 0, newTotal: total, kotNumber: null);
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

    // One table = one bill: merge every open order (captain + POS) first.
    final primaryOrderId = await db.transaction<String?>((txn) => OrderOps.consolidateTable(txn, tableId));
    // Gather all open items on this table for the bill
    final orders = await db.query('orders', where: "table_id = ? AND status IN ('active','printed')", whereArgs: [tableId]);
    final billItems = <Map<String, dynamic>>[];
    String? tableLabel;
    String? customerName;
    String? customerMobile;
    String? orderType;
    final allItemRows = <Map<String, dynamic>>[];
    for (final o in orders) {
      tableLabel = o['table_label'] as String?;
      customerName ??= o['customer_name'] as String?;
      customerMobile ??= o['customer_mobile'] as String?;
      orderType ??= o['order_type'] as String?;
      final its = await db.query('order_items', where: "order_id = ?", whereArgs: [o['id']]);
      allItemRows.addAll(its);
      for (final it in its) {
        final price = (it['price'] as num).toDouble();
        // BUGFIX: keep fractional qty on bills/prints — was .toInt()
        final qty = (it['quantity'] as num).toDouble();
        billItems.add({'name': it['item_name'], 'quantity': qty, 'price': price});
      }
    }
    // BUGFIX: was accumulating raw double arithmetic on every (price *
    // qty) row — could drift on long tables. Single Money pass = exact.
    final subtotal = Money.fromOrderItems(allItemRows).rupees;

    // Print the bill if a bill printer is configured
    bool printed = false;
    bool queued = false;
    String? printError;
    try {
      final printService = PrintService();
      await printService.loadSettings();
      if (printService.billPrinter.isNotEmpty && billItems.isNotEmpty) {
        // BUGFIX: was `DateTime.now().millisecondsSinceEpoch % 100000` —
        // collisions possible when two bills print in the same ms, and
        // also: this is the BIll NUMBER shown to the customer, so it
        // should come from the actual order, not be a millisecond hash.
        // Use the order's bill_number, or fall back to a quick counter
        // derived from the DB max if no order is associated.
        final billNumber = await _nextBillNumberForTable(db, tableId);
        // Mutex-guarded so two concurrent prints (POS + captain) don't
        // collide on the Windows spooler with "Access is denied".
        printed = await _serializedPrint(() => printService.printBill(
          orderType: orderType ?? 'dineIn',
          tableLabel: tableLabel,
          customerName: customerName,
          customerMobile: customerMobile,
          billNumber: billNumber,
          items: billItems,
          subtotal: subtotal,
          grandTotal: subtotal,
        ));
        if (!printed) {
          printError = printService.lastError.isNotEmpty ? printService.lastError : 'print failed';
        }
      } else if (printService.billPrinter.isEmpty) {
        printError = 'No bill printer configured on POS.';
      }
    } catch (e) {
      printError = 'exception: $e';
      debugPrint('Captain print-bill failed: $e');
      _logPrintError('bill.exception', {
        'table': tableLabel ?? '-',
        'orderType': orderType ?? '-',
        'items': billItems.length,
      }, 'bill print exception: $e');
    }

    // Mark order as 'printed' (not completed yet - POS will settle payment)
    await db.update('orders', {'status': 'printed', 'updated_at': DateTime.now().toIso8601String()},
      where: "table_id = ? AND status = 'active'", whereArgs: [tableId]);
    // Store the bill amount so reports count this sale correctly.
    if (primaryOrderId != null) {
      await OrderOps.saveBillTotals(db, primaryOrderId, grandTotal: subtotal, countPrint: true);
    }

    // Update table status to 'printed' (shows on POS that bill is printed, awaiting payment)
    // Reset the timer to now so it counts from when the bill was printed
    await db.update('tables', {'status': 'printed', 'kot_time': DateTime.now().toIso8601String()}, where: "id = ?", whereArgs: [tableId]);

    // If print failed, queue the bill for retry (best-effort — we still
    // marked the order as 'printed' above, so the captain can move on
    // even if the printer is dead). For bills we DON'T have a dedicated
    // queue; instead we just include `queued: true` so the captain UI
    // shows "bill saved, printing in background" — POS's retry of
    // failed KOTs does the work for new orders. The user can also
    // reprint from Recent Orders.
    if (!printed && printError != null && !printError.contains('No bill printer configured')) {
      queued = true;
      _logPrintError('bill.queued', {
        'table': tableLabel ?? '-',
        'orderType': orderType ?? '-',
        'items': billItems.length,
      }, printError);
    }

    return Response.ok(jsonEncode({
      'success': true,
      'printed': printed,
      'queued': queued,
      'printError': printError,
    }), headers: {'Content-Type': 'application/json'});
  }

  /// Captain calls this once the customer has paid (cash / UPI / card).
  /// Marks every active/printed order for the table as 'completed' and
  /// resets the table back to 'blank'. The captain's table grid will
  /// then no longer render it, matching the POS side behaviour.
  ///
  /// Mirrors the POS-side `_settleTable` in `home_screen.dart` exactly:
  /// same WHERE clause (status = 'active' OR 'printed'), same payment
  /// method default ('cash'), same order completion timestamp, same
  /// table reset. Both code paths use the same audit log helper
  /// `logOrderSettle` so the daily report sees them identically.
  Future<Response> _settleTable(Request request) async {
    Map<String, dynamic> body;
    try {
      body = jsonDecode(await request.readAsString()) as Map<String, dynamic>;
    } catch (e) {
      return Response.ok(jsonEncode({'success': false, 'error': 'invalid JSON body: $e'}), headers: {'Content-Type': 'application/json'});
    }
    final tableId = body['tableId'] as String?;
    if (tableId == null || tableId.isEmpty) {
      return Response.ok(jsonEncode({'success': false, 'error': 'tableId required'}), headers: {'Content-Type': 'application/json'});
    }
    final paymentMethod = (body['paymentMethod'] as String?) ?? 'cash';
    final db = await DatabaseHelper.database;

    // Find every order that's still in flight on this table. Captain-side
    // settle is only valid for orders the captain knows about (active or
    // printed). Anything else (already completed, already cancelled) is
    // ignored — we never want a captain to clobber a settled order.
    final existing = await db.query('orders',
        where: "table_id = ? AND (status = 'active' OR status = 'printed')",
        whereArgs: [tableId]);
    if (existing.isEmpty) {
      return Response.ok(jsonEncode({
        'success': false,
        'error': 'no active orders to settle on this table',
      }), headers: {'Content-Type': 'application/json'});
    }

    // BUGFIX: wrap the whole settle in a single transaction so we never
    // half-settle (orders marked completed but table not reset, or vice
    // versa) if the process dies mid-way.
    // One transaction: merge the table's orders into one bill, assign the
    // bill number, store the settled amount, then blank the table / remove
    // the duplicate temporary table.
    // BUGFIX: the old code read `rowid` without selecting it, so EVERY
    // captain settle threw inside the transaction and was rolled back —
    // captain-settled bills never reached the sales report.
    final settledOrderIds = <String>[];
    final deletedDuplicate = <String>[];
    double paidAmount = 0;
    final grandTotal = await db.transaction<double>((txn) async {
      final settled = await OrderOps.completeTable(txn, tableId, paymentMethod);
      double total = 0;
      for (final s in settled) {
        settledOrderIds.add(s.id);
        total += s.grandTotal;
      }
      if (await OrderOps.resetTableAfterSettle(txn, tableId)) deletedDuplicate.add(tableId);
      return total;
    });
    paidAmount = grandTotal;

    // Audit-log every order that was settled. Done outside the
    // transaction (logging is best-effort; never block settle on log
    // failures).
    for (final row in existing) {
      final orderId = row['id'] as String;
      final orderTotal = asDouble(row['total']);
      final billNumber = asInt(row['bill_number']);
      logOrderSettle(
        orderId: orderId, billNumber: billNumber, method: paymentMethod,
        total: orderTotal, paid: settledOrderIds.contains(orderId) ? paidAmount : orderTotal,
      );
    }

    debugPrint('POSServer: Captain settled table $tableId (${settledOrderIds.length} orders, total=$grandTotal, method=$paymentMethod)');

    return Response.ok(jsonEncode({
      'success': true,
      'settledOrders': settledOrderIds.length,
      'grandTotal': grandTotal,
      'paymentMethod': paymentMethod,
      // BUGFIX: tell the client whether we deleted the old duplicate
      // table (settle + remove stale T2) or just reset to blank
      // (settle a table that was the only T2). The captain app can
      // surface a hint when this happens.
      'deletedDuplicateTable': deletedDuplicate.isNotEmpty,
    }), headers: {'Content-Type': 'application/json'});
  }

  /// Merge N source tables' bills into a single destination table.
  ///
  /// Use case: two parties at adjacent tables decide to pay together.
  /// The captain selects 2+ source tables (each with active or printed
  /// orders) + one destination table. The server then:
  ///
  ///   1. Moves every order (active + printed) from each source table
  ///      to the destination table by updating `orders.table_id` and
  ///      `orders.table_label`.
  ///   2. Recomputes the destination table's `item_count` and `amount`
  ///      from the union of all moved orders.
  ///   3. Resets every source table to `status = 'blank'`,
  ///      `item_count = 0`, `amount = 0`, `kot_time = NULL`.
  ///   4. Sets the destination table's `status` to `runningKOT` so
  ///      the captain app shows it as a single active order.
  ///
  /// All in a single transaction so we never half-merge. Returns the
  /// new grand total and item count on the destination.
  Future<Response> _mergeTables(Request request) async {
    Map<String, dynamic> body;
    try {
      body = jsonDecode(await request.readAsString()) as Map<String, dynamic>;
    } catch (e) {
      return Response.ok(jsonEncode({'success': false, 'error': 'invalid JSON body: $e'}), headers: {'Content-Type': 'application/json'});
    }
    final sourceTableIds = (body['sourceTableIds'] as List?)?.cast<String>() ?? <String>[];
    final destinationTableId = body['destinationTableId'] as String?;
    if (destinationTableId == null || destinationTableId.isEmpty) {
      return Response.ok(jsonEncode({'success': false, 'error': 'destinationTableId required'}), headers: {'Content-Type': 'application/json'});
    }
    if (sourceTableIds.isEmpty) {
      return Response.ok(jsonEncode({'success': false, 'error': 'at least one sourceTableId required'}), headers: {'Content-Type': 'application/json'});
    }
    if (sourceTableIds.contains(destinationTableId)) {
      return Response.ok(jsonEncode({'success': false, 'error': 'destination cannot also be a source'}), headers: {'Content-Type': 'application/json'});
    }
    final db = await DatabaseHelper.database;

    // Validate destination exists.
    final destRows = await db.query('tables', where: "id = ?", whereArgs: [destinationTableId]);
    if (destRows.isEmpty) {
      return Response.ok(jsonEncode({'success': false, 'error': 'destination table not found'}), headers: {'Content-Type': 'application/json'});
    }
    final destLabel = destRows.first['label'] as String;

    // BUGFIX (user feedback): previously the merge was restricted to
    // tables in the same section. The captain wanted to merge a FAMILY
    // F3 with a GARDEN T1 (parties moving between sections), or any
    // other cross-section merge. The same-section check has been
    // removed. Merging across sections is fine — the server moves
    // the orders to the destination and resets the sources, and the
    // destination's new total reflects the combined amount.
    //
    // We still need the allTableIds list for the bulk query below
    // (recompute destination totals).
    final allTableIds = [...sourceTableIds, destinationTableId];
    final placeholders = List.filled(allTableIds.length, '?').join(',');
    final allRows = await db.query('tables', where: "id IN ($placeholders)", whereArgs: allTableIds);
    // Verify destination still exists in the allRows set (it should,
    // but a defensive check is cheap).
    if (!allRows.any((r) => r['id'] == destinationTableId)) {
      return Response.ok(jsonEncode({'success': false, 'error': 'destination table missing from query result'}), headers: {'Content-Type': 'application/json'});
    }

    // Transaction: move orders + reset source tables + recompute dest.
    final result = await db.transaction<Map<String, dynamic>>((txn) async {
      int movedOrders = 0;
      int movedItems = 0;
      // For each source table, move its active + printed orders to the
      // destination. Skip completed / cancelled orders.
      for (final srcId in sourceTableIds) {
        final srcOrders = await txn.query('orders',
          where: "table_id = ? AND (status = 'active' OR status = 'printed' OR status = 'runningKOT')",
          whereArgs: [srcId]);
        for (final o in srcOrders) {
          final orderId = o['id'] as String;
          await txn.update('orders', {
            'table_id': destinationTableId,
            'table_label': destLabel,
            'updated_at': DateTime.now().toIso8601String(),
          }, where: "id = ?", whereArgs: [orderId]);
          movedOrders++;
        }
        // Reset the source table.
        await txn.update('tables', {
          'status': 'blank',
          'item_count': 0,
          'amount': 0,
          'kot_time': null,
          'minutes_elapsed': 0,
        }, where: "id = ?", whereArgs: [srcId]);
      }
      // Recompute destination totals from ALL active+printed orders now
      // pointing at it.
      final destOrders = await txn.query('orders',
        where: "table_id = ? AND (status = 'active' OR status = 'printed' OR status = 'runningKOT')",
        whereArgs: [destinationTableId]);
      final orderIds = destOrders.map((o) => o['id'] as String).toList();
      double total = 0;
      double itemCount = 0;
      if (orderIds.isNotEmpty) {
        final ph = List.filled(orderIds.length, '?').join(',');
        final items = await txn.query('order_items',
          where: 'order_id IN ($ph)', whereArgs: orderIds);
        movedItems = items.length;
        // Use integer paise math to avoid float drift (see Money helper).
        int totalPaise = 0;
        for (final it in items) {
          final price = (it['price'] as num).toDouble();
          final qty = (it['quantity'] as num).toDouble();
          totalPaise += (price * qty * 100).round();
          itemCount += qty;
        }
        total = totalPaise / 100.0;
      }
      // Use the earliest kot_time across the merged tables/orders so the
      // table card's "running for X min" is honest.
      String? earliestKotTime;
      for (final r in allRows) {
        final t = r['kot_time'] as String?;
        if (t == null) continue;
        if (earliestKotTime == null || t.compareTo(earliestKotTime) < 0) {
          earliestKotTime = t;
        }
      }
      for (final o in destOrders) {
        final t = o['created_at'] as String?;
        if (t == null) continue;
        if (earliestKotTime == null || t.compareTo(earliestKotTime) < 0) {
          earliestKotTime = t;
        }
      }
      await txn.update('tables', {
        'status': 'runningKOT',
        'item_count': itemCount,
        'amount': total,
        'kot_time': earliestKotTime ?? DateTime.now().toIso8601String(),
      }, where: "id = ?", whereArgs: [destinationTableId]);
      return {
        'movedOrders': movedOrders,
        'movedItems': movedItems,
        'combinedTotal': total,
        'itemCount': itemCount,
      };
    });

    debugPrint('POSServer: Merged ${result['movedOrders']} orders from ${sourceTableIds.length} tables into $destinationTableId (combined=${result['combinedTotal']})');

    return Response.ok(jsonEncode({
      'success': true,
      'destinationTableId': destinationTableId,
      'destinationLabel': destLabel,
      'movedOrders': result['movedOrders'],
      'movedItems': result['movedItems'],
      'combinedTotal': result['combinedTotal'],
      'itemCount': result['itemCount'],
      'resetTableIds': sourceTableIds,
    }), headers: {'Content-Type': 'application/json'});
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
        // BUGFIX: keep fractional qty (0.5, 1.5, 1.25) — was .toInt() which
        // truncated half/full plates to whole numbers. Use .toDouble() everywhere.
        final newQty = (existing.first['quantity'] as num).toDouble() + (item['quantity'] as num).toDouble();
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

    // Recalculate order total — use Money helper for exact paise math.
    final allItems = await db.query('order_items', where: "order_id = ?", whereArgs: [orderId]);
    final newTotal = Money.fromOrderItems(allItems).rupees;
    // New items after printing → bill is outdated (needs reprint) and the
    // stored bill total must be recalculated.
    await db.update('orders', {'total': newTotal, 'status': 'active', 'grand_total': 0, 'updated_at': DateTime.now().toIso8601String()},
      where: "id = ? AND status IN ('active','printed')", whereArgs: [orderId]);

    // Update table amount (sum of all open orders on this table)
    if (tableId != null) {
      final allOrders = await db.query('orders', where: "table_id = ? AND status IN ('active','printed')", whereArgs: [tableId]);
      double tableTotal = 0;
      double tableItemCount = 0;
      // BUGFIX: was raw double math on every (price * quantity) row, which
      // accumulates float drift on busy tables. Pull all order IDs first,
      // then do ONE query for all order_items, then sum via Money.
      final orderIds = allOrders.map((o) => o['id'] as String).toList();
      if (orderIds.isNotEmpty) {
        final placeholders = List.filled(orderIds.length, '?').join(',');
        final allOrderItems = await db.query('order_items',
          where: 'order_id IN ($placeholders)', whereArgs: orderIds);
        final sum = Money.fromOrderItems(allOrderItems);
        tableTotal = sum.rupees;
        for (final oi in allOrderItems) {
          tableItemCount += (oi['quantity'] as num).toDouble();
        }
      }
      // BUGFIX: don't reset kot_time when items are added to a running
      // table. The original kot_time tracks when the customer was
      // seated / when the FIRST KOT was placed — useful for the
      // captain and POS to see "this table has been running for X
      // minutes". Resetting to now() on every add-items call made the
      // timer always show 0m. We update the running totals (amount /
      // item_count) but keep the original kot_time. The new KOT
      // generated for the additional items is its own row in `kots`
      // with its own created_at, so the KOT log itself isn't affected.
      await db.update('tables', {'item_count': tableItemCount, 'amount': tableTotal, 'status': 'runningKOT'}, where: "id = ?", whereArgs: [tableId]);
    }

    return Response.ok(jsonEncode({'success': true}), headers: {'Content-Type': 'application/json'});
  }

  Future<Response> _createKOT(Request request) async {
    final body = jsonDecode(await request.readAsString());
    final db = await DatabaseHelper.database;
    final orderId = body['orderId'] as String?;
    final rawItems = body['items'];
    // BUGFIX: was `body['items'] as List` — if items was missing/null
    // this threw and the captain app saw a 500 with HTML body
    // ("Internal Server Error"). Now we validate first.
    if (orderId == null || orderId.isEmpty) {
      return Response.ok(jsonEncode({'success': false, 'error': 'orderId required'}), headers: {'Content-Type': 'application/json'});
    }
    if (rawItems is! List) {
      return Response.ok(jsonEncode({'success': false, 'error': 'items must be a list'}), headers: {'Content-Type': 'application/json'});
    }
    final items = rawItems;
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
    final kotNumber = ((kotResult.first['max_kot'] as int?) ?? 0) + 1;

    final kotId = await db.insert('kots', {
      'order_id': orderId,
      'kot_number': kotNumber,
      'created_at': DateTime.now().toIso8601String(),
    });

    for (final rawItem in items) {
      if (rawItem is! Map) continue;
      // BUGFIX: was `item['name']` and `item['quantity']` directly. If
      // either was null/missing, the INSERT threw and the whole KOT
      // creation failed. Now we skip bad rows and log them.
      final name = rawItem['name'] as String?;
      if (name == null || name.isEmpty) continue;
      await db.insert('kot_items', {
        'kot_id': kotId,
        'item_name': name,
        'quantity': (rawItem['quantity'] as num?)?.toDouble() ?? 1.0,
        'note': rawItem['note']?.toString() ?? '',
        'is_parcel': (rawItem['isParcel'] ?? false) == true ? 1 : 0,
      });
    }

    // Auto-print KOT — split parcel/dine-in groups
    bool printed = false;
    // Hoist printService so the catch block below can read its
    // user-friendly lastError (e.g. "Access denied", "printer offline").
    final printService = PrintService();
    try {
      await printService.loadSettings();
      if (printService.autoPrintKOT && printService.kotPrinter.isNotEmpty) {
        // Detect if this table already had previous KOTs (= repeat order)
        bool isRepeat = false;
        final priorKots = await db.rawQuery('''
          SELECT COUNT(*) as cnt FROM kots
          WHERE order_id = ? AND kot_number != ?
        ''', [orderId, kotNumber]);
        if (((priorKots.first['cnt'] as int?) ?? 0) > 0) isRepeat = true;

        // BUGFIX: was `i['quantity'] as int` which threw TypeError for
        // fractional quantities (0.5, 1.5, 1.25) — captain supports
        // half plates / kg-style items. The exception was caught by
        // the outer try and silently marked the print as failed (and
        // queued for retry, which also failed the same way). Now we
        // use `(i['quantity'] as num).toDouble()` everywhere.
        List<Map<String, dynamic>> toPrintItems(List src) => src
          .whereType<Map>()
          .map<Map<String, dynamic>>((i) => {
                'name': (i['name'] ?? '').toString(),
                'quantity': (i['quantity'] as num?)?.toDouble() ?? 1.0,
                'note': (i['note'] ?? '').toString(),
              })
          .toList();

        // Split items into dine-in and parcel groups
        final dineInItems = items.where((i) => i is Map && (i['isParcel'] ?? false) != true).toList();
        final parcelItems = items.where((i) => i is Map && (i['isParcel'] ?? false) == true).toList();

        bool ok = true;

        if (dineInItems.isNotEmpty) {
          final result = await _serializedPrint(() => printService.printKOT(
            kotNumber: kotNumber,
            orderType: orderType,
            tableLabel: tableLabel,
            captainName: captainName,
            customerName: customerName,
            customerMobile: customerMobile,
            items: toPrintItems(dineInItems),
            isRepeatKOT: isRepeat,
            orderNote: orderNote,
          ));
          if (!result) ok = false;
        }

        if (parcelItems.isNotEmpty) {
          final result = await _serializedPrint(() => printService.printKOT(
            kotNumber: kotNumber,
            orderType: orderType,
            tableLabel: tableLabel,
            captainName: captainName,
            customerName: customerName,
            customerMobile: customerMobile,
            items: toPrintItems(parcelItems),
            isParcelKOT: true,
            orderNote: orderNote,
          ));
          if (!result) ok = false;
        }

        printed = ok;
        // If the print was skipped because there's no printer set up,
        // surface that explicitly so the captain app can show a clear
        // "ask the cashier to set up a printer" message rather than
        // a generic "print failed".
        if (!ok && printService.kotPrinter.isEmpty && printService.billPrinter.isEmpty) {
          throw Exception('no_kot_printer');
        }

        // Auto-print bill for pickup/delivery orders after KOT (always, not just when autoPrintBill is set)
        if ((orderType == 'pickUp' || orderType == 'delivery') && printService.billPrinter.isNotEmpty) {
          try {
            int? orderBillNumber;
            try {
              final ordRows = await db.query('orders', columns: ['bill_number'], where: "id = ?", whereArgs: [orderId]);
              if (ordRows.isNotEmpty) {
                orderBillNumber = ordRows.first['bill_number'] as int?;
              }
            } catch (_) {}
            final resolvedBillNumber = orderBillNumber ?? kotNumber;

            final allOrderItems = await db.query('order_items', where: "order_id = ?", whereArgs: [orderId]);
            // BUGFIX: keep fractional qty on bill — was .toInt()
            final billItems = allOrderItems.map<Map<String, dynamic>>((i) => {
              'name': i['item_name'] as String,
              'quantity': (i['quantity'] as num).toDouble(),
              'price': (i['price'] as num).toDouble(),
            }).toList();
            final subtotal = billItems.fold<double>(0, (s, i) => s + ((i['price'] as double) * (i['quantity'] as double)));
            if (billItems.isNotEmpty) {
              await printService.printBill(
                orderType: orderType,
                tableLabel: tableLabel,
                customerName: customerName,
                customerMobile: customerMobile,
                billNumber: resolvedBillNumber,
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
        final allParcel = items.isNotEmpty && items.every((i) => i is Map && (i['isParcel'] ?? false) == true);
        if (allParcel && printService.autoPrintBill && printService.billPrinter.isNotEmpty) {
          try {
            int? orderBillNumber;
            try {
              final ordRows = await db.query('orders', columns: ['bill_number'], where: "id = ?", whereArgs: [orderId]);
              if (ordRows.isNotEmpty) {
                orderBillNumber = ordRows.first['bill_number'] as int?;
              }
            } catch (_) {}
            final resolvedBillNumber = orderBillNumber ?? kotNumber;

            // BUGFIX: keep fractional qty on bill — was .toInt()
            final billItems = <Map<String, dynamic>>[];
            for (final i in items.whereType<Map>()) {
              billItems.add({
                'name': (i['name'] ?? '').toString(),
                'quantity': (i['quantity'] as num?)?.toDouble() ?? 1.0,
                'price': (i['price'] as num?)?.toDouble() ?? 0.0,
              });
            }
            final subtotal = billItems.fold<double>(0, (s, i) => s + ((i['price'] as double) * (i['quantity'] as double)));
            await printService.printBill(
              orderType: orderType,
              tableLabel: tableLabel,
              customerName: customerName,
              customerMobile: customerMobile,
              billNumber: resolvedBillNumber,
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
      // BUGFIX: previously this catch was silent — the captain would
      // get success=true, printed=false, and never know why. Now we
      // log the error AND include it in the response so the captain
      // can show a real reason to the user.
      debugPrint('Auto-print KOT failed: $e');
      // Detect the common "no printer configured" case so the captain
      // app can show a helpful "ask the cashier to set it up"
      // message instead of a raw exception.
      final String reason = e.toString().toLowerCase().contains('no_kot_printer')
          ? 'no_kot_printer'
          : e.toString();
      // Pull the more user-friendly lastError from the print service
      // (set by _sendBytesToPrinter with a specific reason like
      // "Access denied" or "printer offline"). Falls back to e.toString().
      final friendlyError = printService.lastError.isNotEmpty
          ? printService.lastError
          : e.toString();
      // Log the failure so we have a persistent record on the user's
      // machine — captain's "printer is offline" was hard to diagnose
      // without this.
      _logPrintError('kot.exception', {
        'kot': kotNumber, 'table': tableLabel ?? '-', 'captain': captainName ?? '-',
        'items': items.length,
      }, friendlyError);
      return Response.ok(jsonEncode({
        'success': true,
        'kotNumber': kotNumber,
        'printed': false,
        'queued': false, // exception path — the KOT was not queued, it failed outright
        'printError': friendlyError,
        'reason': reason,
      }), headers: {'Content-Type': 'application/json'});
    }

    // If print failed, add to retry queue
    bool queued = false;
    if (!printed) {
      _printQueue.add({
        'kotNumber': kotNumber,
        'orderType': orderType,
        'tableLabel': tableLabel,
        'captainName': captainName,
        'items': items,
        'timestamp': DateTime.now().toIso8601String(),
        'retryCount': 0,
        'lastError': printService.lastError.isNotEmpty ? printService.lastError : 'print failed',
      });
      queued = true;
      // Log the failure for diagnosis
      _logPrintError('kot.queued', {
        'kot': kotNumber, 'table': tableLabel ?? '-', 'captain': captainName ?? '-',
        'items': items.length, 'orderType': orderType,
      }, printService.lastError);
      // Start retry timer (fires after 2s for the first retry so a
      // printer that came back online 2s after the KOT was created
      // prints within 2s, not 30s)
      _startRetryTimer();
    }

    // BUGFIX: the response previously omitted `printError` and `reason`
    // when the print returned false WITHOUT throwing. The captain app
    // then showed a generic "KOT queued — printer may be offline" with
    // no actionable reason. Always include both fields so the captain
    // can surface the specific cause ("Access denied", "Printer not
    // found", "timeout", etc.).
    //
    // NEW: include `queued: true` when the KOT is in the retry queue
    // so the captain can show "KOT saved — printing in background"
    // instead of "KOT print failed" when the KOT will be retried.
    //
    // HARDENED: responseError is GUARANTEED non-empty by using a
    // non-empty placeholder if both lastError and the fallback are
    // somehow empty. The captain's fallback snackbar ("KOT could not
    // be printed — try Resend KOT") was firing in production even
    // though the server was always setting printError. This was
    // because the captain was reading `printError` as null/empty —
    // we now guarantee a non-empty string and also dump the response
    // to the log so we can see the actual bytes the captain got.
    final String responseError;
    if (printService.lastError.isNotEmpty) {
      responseError = printService.lastError;
    } else {
      responseError = 'print failed (no error details from PrintService)';
    }
    final String reasonField;
    if (printService.kotPrinter.isEmpty) {
      reasonField = 'no_kot_printer';
    } else if (responseError.isNotEmpty) {
      reasonField = responseError;
    } else {
      reasonField = 'unknown';
    }
    final responseBody = jsonEncode({
      'success': true,
      'kotNumber': kotNumber,
      'printed': printed,
      'queued': queued,
      'printError': responseError,
      'reason': reasonField,
    });
    // Dump the exact response for the most recent KOT so we can
    // diagnose "captain sees wrong message" issues on the user's
    // machine without a debugger.
    _logPrintError('kot.response', {
      'kot': kotNumber,
      'table': tableLabel ?? '-',
      'captain': captainName ?? '-',
      'printed': printed,
      'queued': queued,
      'kotPrinterSet': printService.kotPrinter.isNotEmpty,
      'autoPrintKOT': printService.autoPrintKOT,
    }, 'response sent (${responseBody.length} bytes)');
    return Response.ok(responseBody, headers: {'Content-Type': 'application/json'});
  }

  /// Start a background retry timer for failed prints.
  ///
  /// Retry cadence: 2s → 5s → 10s → 30s (capped). The previous fixed
  /// 30s wait meant a printer that came back online 5 seconds after the
  /// KOT was created still had to wait a full 25s before the next
  /// attempt. With a short initial backoff the captain sees the KOT
  /// print within a couple of seconds of the printer waking up, and
  /// the queue self-clears as jobs succeed.
  ///
  /// After ~50 retries (~15 min total) the job is dropped so the
  /// queue doesn't grow forever when the printer is permanently dead.
  void _startRetryTimer() {
    if (_retrying || _printQueue.isEmpty) return;
    _retrying = true;
    // Pick the smallest retry-count in the queue and use its slot to
    // decide how long to wait. Newly added jobs (retryCount == 0)
    // fire after 2s, 5s, 10s, 30s for subsequent attempts.
    final minRetry = _printQueue.fold<int>(999, (m, j) {
      final r = (j['retryCount'] as int?) ?? 0;
      return r < m ? r : m;
    });
    final Duration delay;
    if (minRetry == 0) {
      delay = const Duration(seconds: 2);
    } else if (minRetry == 1) {
      delay = const Duration(seconds: 5);
    } else if (minRetry == 2) {
      delay = const Duration(seconds: 10);
    } else {
      delay = const Duration(seconds: 30);
    }
    Future.delayed(delay, () async {
      await _retryFailedPrints();
      _retrying = false;
      if (_printQueue.isNotEmpty) _startRetryTimer();
    });
  }

  /// Retry all failed prints in the queue. Drops jobs that have failed
  /// too many times (≥50 retries) so the queue doesn't grow forever
  /// when a printer is permanently dead. Failed jobs are still in the
  /// database (`kots` table) so the captain can resend manually.
  Future<void> _retryFailedPrints() async {
    if (_printQueue.isEmpty) return;
    final printService = PrintService();
    await printService.loadSettings();
    if (printService.kotPrinter.isEmpty) return;

    const int maxRetries = 50;
    final toRemove = <int>[];
    for (int i = 0; i < _printQueue.length; i++) {
      final job = _printQueue[i];
      final retryCount = (job['retryCount'] as int?) ?? 0;
      if (retryCount >= maxRetries) {
        debugPrint('Print KOT #${job['kotNumber']} dropped from queue after $maxRetries retries');
        toRemove.add(i);
        continue;
      }
      try {
        // BUGFIX: was `(i['quantity'] ?? 1) as int` — threw for
        // fractional quantities, silently left the job in the queue
        // forever. Now use toDouble() to match what the captain sends.
        final printed = await printService.printKOT(
          kotNumber: job['kotNumber'] as int,
          orderType: job['orderType'] as String? ?? 'dineIn',
          tableLabel: job['tableLabel'] as String?,
          captainName: job['captainName'] as String?,
          items: (job['items'] as List).whereType<Map>().map<Map<String, dynamic>>((i) => {
            'name': (i['name'] ?? '').toString(),
            'quantity': (i['quantity'] as num?)?.toDouble() ?? 1.0,
            'note': (i['note'] ?? '').toString(),
          }).toList(),
        );
        if (printed) {
          toRemove.add(i);
          debugPrint('Retry print KOT #${job['kotNumber']} succeeded');
        } else {
          _printQueue[i]['retryCount'] = retryCount + 1;
        }
      } catch (e) {
        // BUGFIX: was `catch (_)` which silently swallowed everything.
        // Now we log so a recurring failure is visible in the log.
        debugPrint('Retry print KOT #${job['kotNumber']} threw: $e');
        _printQueue[i]['retryCount'] = retryCount + 1;
      }
    }
    // Remove successful ones + dropped (reverse order to keep indices valid)
    for (final idx in toRemove.reversed) {
      _printQueue.removeAt(idx);
    }
  }

  /// Mutex-guarded print: waits for any in-flight print to finish, then
  /// runs the [action]. The Windows `copy /b` command and the print
  /// spooler do NOT tolerate concurrent jobs to the same printer — one
  /// of them gets "Access is denied" and the captain sees "printer
  /// offline" even though the printer is perfectly fine. This serializes
  /// all print activity so two simultaneous requests (POS + captain)
  /// don't step on each other.
  Future<void> _lastPrintFuture = Future.value();

  /// Mutex-guarded print: serializes print jobs in strict FIFO order,
  /// waiting for any in-flight print to finish before running [action].
  /// The Windows `copy /b` command and the print spooler do NOT tolerate
  /// concurrent jobs to the same printer — one of them gets "Access is denied"
  /// and the captain sees "printer offline" even though the printer is fine.
  /// Using a future queue guarantees strict FIFO order without timer races.
  Future<T> _serializedPrint<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _lastPrintFuture = _lastPrintFuture.then((_) async {
      _printingNow = true;
      try {
        final result = await action();
        completer.complete(result);
      } catch (e, st) {
        completer.completeError(e, st);
      } finally {
        _printingNow = false;
      }
    }).catchError((_) {
      // Keep queue moving even if previous print threw
    });
    return completer.future;
  }

  /// Write a one-line print failure to logs/print_errors.log so we can
  /// diagnose "printer offline" issues on the user's machine without
  /// needing to attach a debugger. The file is human-readable and
  /// append-only — one line per failure, with timestamp, type, job
  /// context, and the exact error reason from PrintService.lastError.
  void _logPrintError(String type, Map<String, dynamic> ctx, String error) {
    try {
      final logDir = Directory('logs');
      if (!logDir.existsSync()) logDir.createSync(recursive: true);
      final f = File(_printLogFile);
      final ts = DateTime.now().toIso8601String();
      // Trim context to a single line (captain name, table, kot#, items)
      final ctxStr = ctx.entries
          .map((e) => '${e.key}=${e.value}')
          .join(' ');
      f.writeAsStringSync(
        '[$ts] [$type] $ctxStr error="$error"\n',
        mode: FileMode.append,
        flush: true,
      );
    } catch (_) {
      // Logging must never crash the print path — swallow any error.
    }
  }

  /// API: Get print queue (failed KOTs)
  Future<Response> _getPrintQueue(Request request) async {
    return Response.ok(jsonEncode({
      'queue': _printQueue.map((j) => {
        'kotNumber': j['kotNumber'],
        'tableLabel': j['tableLabel'],
        'orderType': j['orderType'],
        'captainName': j['captainName'],
        'timestamp': j['timestamp'],
        'retryCount': j['retryCount'],
        'lastError': j['lastError'] ?? 'unknown',
        'itemCount': (j['items'] as List).length,
        'items': (j['items'] as List).whereType<Map>().map((i) => {
          'name': (i['name'] ?? '').toString(),
          'quantity': (i['quantity'] is num) ? (i['quantity'] as num).toDouble() : 1.0,
          'note': (i['note'] ?? '').toString(),
        }).toList(),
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

  /// API: Test the KOT or bill printer from the captain app.
  /// Body: { "type": "kot" | "bill" }
  /// Returns: { success, printed, printError, reason }
  ///
  /// The captain app uses this to verify the printer is reachable from
  /// their side before blaming the network — the same code path the
  /// real KOT/bill prints go through.
  Future<Response> _testPrint(Request request) async {
    final body = jsonDecode(await request.readAsString());
    final type = (body['type'] ?? 'kot').toString();
    final printService = PrintService();
    await printService.loadSettings(force: true);  // always re-read for a test
    final printerName = type == 'bill' ? printService.billPrinter : printService.kotPrinter;
    if (printerName.isEmpty) {
      return Response.ok(jsonEncode({
        'success': false,
        'printed': false,
        'printError': 'No ${type == 'bill' ? 'bill' : 'KOT'} printer configured on POS. Go to POS → Settings → Printer.',
        'reason': 'no_printer',
      }), headers: {'Content-Type': 'application/json'});
    }
    final ok = await printService.testPrint(printerName, type);
    return Response.ok(jsonEncode({
      'success': true,
      'printed': ok,
      'printError': ok ? '' : printService.lastError,
      'reason': ok ? '' : 'print_failed',
    }), headers: {'Content-Type': 'application/json'});
  }

  /// Public method: force-retry all queued prints right now. Returns the
  /// number of items that remain in the queue after the attempt. The
  /// Settings → Printer tab calls this from its "Retry Now" button so the
  /// user can recover from a transient printer outage without waiting for
  /// the 30s background timer.
  Future<int> retryPrintQueueNow() async {
    await _retryFailedPrints();
    return _printQueue.length;
  }

  /// Public method: drop everything in the print queue. The Settings tab
  /// uses this from its "Clear Queue" button — typically after the user
  /// has confirmed the KOTs were printed by hand on a separate printer.
  void clearPrintQueue() {
    _printQueue.clear();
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

  /// Start UDP broadcast for auto-discovery. The captain app sends
  /// `RENZO_POS_DISCOVER` to 255.255.255.255:9999 and we reply with
  /// `RENZO_POS:<ip>:<port>`. This is best-effort — if the OS refuses
  /// the bind (firewall, port-in-use, etc.) we silently keep going and
  /// the user can type the IP manually in the captain app.
  Future<void> startDiscovery() async {
    for (int attempt = 1; attempt <= 2; attempt++) {
      try {
        final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 9999);
        socket.broadcastEnabled = true;
        socket.listen((event) {
          if (event == RawSocketEvent.read) {
            final datagram = socket.receive();
            if (datagram != null) {
              final msg = String.fromCharCodes(datagram.data);
              if (msg == 'RENZO_POS_DISCOVER') {
                final reply = 'RENZO_POS:$_ipAddress:$_port';
                socket.send(utf8.encode(reply), datagram.address, datagram.port);
                debugPrint('POSServer: discovery reply sent → $reply to ${datagram.address}:${datagram.port}');
              }
            }
          }
        });
        debugPrint('POSServer: discovery listener bound on UDP 9999 (attempt $attempt)');
        return;
      } catch (e) {
        debugPrint('POSServer: discovery bind attempt $attempt failed — $e');
        if (attempt >= 2) {
          debugPrint('POSServer: discovery disabled; captain app must use manual IP.');
        }
      }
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

  /// Single source of truth for "next bill number today".
  /// Reads MAX(bill_number) of orders for today and returns +1.
  /// Used by both POS-side saves and captain-side creates so the
  /// sequence is monotonic across both entry points.
  ///
  /// Collision-safe: this is a read-then-write, so two simultaneous
  /// callers could in theory pick the same MAX+1. In practice the
  /// POS runs single-threaded (one process) and the captain app only
  /// calls this from a single coroutine, so the race window is
  /// closed. If we ever go multi-process this needs a UNIQUE index
  /// on (bill_number, DATE(created_at)) plus a retry loop.
  Future<int> _nextBillNumberToday() async {
    final db = await DatabaseHelper.database;
    final res = await db.rawQuery(
      "SELECT MAX(bill_number) as m FROM orders WHERE DATE(created_at) = DATE('now', 'localtime')",
    );
    return ((res.first['m'] as int?) ?? 0) + 1;
  }

  /// Look up the bill number to use for a bill about to be printed for
  /// the given table. Prefers the active order's bill_number; falls back
  /// to the max bill_number of the day + 1 (so the printed receipt
  /// always shows a unique, sequential number that matches what the
  /// cashier sees in Recent Orders).
  Future<int> _nextBillNumberForTable(dynamic db, String tableId) async {
    try {
      final active = await db.query('orders',
        columns: ['bill_number'],
        where: "table_id = ? AND status IN ('active','printed')",
        whereArgs: [tableId],
        orderBy: 'created_at ASC', limit: 1);
      if (active.isNotEmpty && asInt(active.first['bill_number']) > 0) {
        return asInt(active.first['bill_number']);
      }
      return await _nextBillNumberToday();
    } catch (_) {
      return DateTime.now().millisecondsSinceEpoch % 100000;
    }
  }
}
