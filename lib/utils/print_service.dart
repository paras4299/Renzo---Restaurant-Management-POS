import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import '../data/database_helper.dart';
import 'print_format.dart';
import 'receipt_renderer.dart';
import 'structured_log.dart';

/// Service to handle actual printing to thermal printers.
/// Supports:
/// - Network printers via TCP socket (IP:port format, e.g. 192.168.1.50:9100)
/// - Windows shared printers via raw print command
class PrintService {
  static final PrintService _instance = PrintService._();
  factory PrintService() => _instance;
  PrintService._();

  String _billPrinter = '';
  String _kotPrinter = '';
  String _restaurantName = '';
  String _restaurantPhone = '';
  String _restaurantAddress = '';
  String _printSize = 'normal'; // compact | normal | large
  int _dotsWide = 576; // 80mm = 576, 58mm = 384
  bool _autoPrintKOT = true;
  bool _autoPrintBill = false;
  int _kotCopies = 2; // default 2 for dine-in (kitchen + captain/runner)
  // KOT/Bill print language: 'en' (English only, default), 'gu' (Gujarati
  // only), 'both' (English on top, Gujarati under each item). Read from
  // the `print_language` setting and re-loaded on cache invalidation.
  String _printLanguage = 'en';
  // Print font for KOT and Bill. Keys:
  //   'cascadia'     — Cascadia Mono (bundled as ReceiptMono, default)
  //   'jetbrains'    — JetBrains Mono (bundled as ReceiptJetBrains)
  //   'source_code'  — Source Code Pro (bundled as ReceiptSourceCode)
  //   'ibm_plex'     — IBM Plex Mono (bundled as ReceiptIBMPlexMono)
  //   'fira_code'    — Fira Code (bundled as ReceiptFiraCode)
  //   'inconsolata'  — Inconsolata (bundled, classic mono)
  //   'ubuntu_mono'  — Ubuntu Mono (bundled, modern mono)
  //   'consolas'     — Windows built-in Consolas
  //   'courier'      — Courier New (universal)
  //   'courier_bold' — Courier New bold (system)
  //   'franklin'     — Franklin Gothic (system, classic heavy sans)
  //   'inter'        — Inter (bundled as ReceiptInter, sans-serif)
  //   'roboto'       — Roboto (bundled as ReceiptRoboto, sans-serif)
  //   'montserrat'   — Montserrat (bundled as ReceiptMontserrat, geometric sans)
  //   'manrope'      — Manrope (bundled as ReceiptManrope, geometric sans)
  //   'dm_sans'      — DM Sans (bundled as ReceiptDMSans, clean modern)
  //   'poppins'      — Poppins (bundled as ReceiptPoppins, rounded sans)
  //   'bebas_neue'   — Bebas Neue (bundled, very bold display)
  //   'anton'        — Anton (bundled, super bold display)
  //   'archivo_black'— Archivo Black (bundled, all-black display)
  // Mapped to (fontFamily, [fallbacks], isMonospace) in [printFontSpec].
  String _printFont = 'cascadia';
  // Cache: settings are loaded from DB once per process and re-read on demand
  // when invalidateSettingsCache() is called (e.g. after Settings screen saves).
  // Without this, every printKOT/printBill fired a SELECT * FROM settings.
  bool _settingsLoaded = false;
  // Last error from the most recent print attempt, so the UI can surface
  // it in the snackbar / print queue panel. Cleared on the next success.
  String _lastError = '';
  String get lastError => _lastError;

  /// Append a one-line failure entry to `logs/print_errors.log`. We write
  /// here (not via debugPrint) so the user can grab the file after a
  /// "printer is offline" complaint and we can see exactly what failed.
  /// Safe to call from any print failure path. Errors in logging are
  /// swallowed — never crash the print path.
  static const String _logFile = 'logs/print_errors.log';
  void _logPrintError(String type, Map<String, dynamic> ctx, String error) {
    _logPrintErrorStatic(type, ctx, error);
  }

  /// Static version of [_logPrintError] so we can log from anywhere
  /// (including the print-language guard at the top of printKOT /
  /// printBill, where we want to log BEFORE the instance fields are
  /// even read). Same file, same format, same never-throw guarantee.
  static void _logPrintErrorStatic(String type, Map<String, dynamic> ctx, String error) {
    try {
      final logDir = Directory('logs');
      if (!logDir.existsSync()) logDir.createSync(recursive: true);
      final f = File(_logFile);
      final ts = DateTime.now().toIso8601String();
      final ctxStr = ctx.entries.map((e) => '${e.key}=${e.value}').join(' ');
      f.writeAsStringSync(
        '[$ts] [$type] $ctxStr error="$error"\n',
        mode: FileMode.append,
        flush: true,
      );
    } catch (_) {
      // Never crash the print path
    }
  }

  bool get autoPrintKOT => _autoPrintKOT;
  bool get autoPrintBill => _autoPrintBill;
  int get kotCopies => _kotCopies;
  String get billPrinter => _billPrinter;
  String get kotPrinter => _kotPrinter;
  String get restaurantName => _restaurantName;
  String get restaurantPhone => _restaurantPhone;
  String get restaurantAddress => _restaurantAddress;
  String get printLanguage => _printLanguage;
  String get printFont => _printFont;
  String get printSize => _printSize;
  int get dotsWide => _dotsWide;

  /// The font spec the receipt renderer needs to lay out the KOT/Bill.
  /// Returns a record `(family, fallbacks, isMonospace)`. The default
  /// when the user hasn't picked anything (or the saved key is unknown)
  /// is Cascadia Mono, the bundled modern monospace.
  ({String family, List<String> fallbacks, bool monospace}) get printFontSpec {
    switch (_printFont) {
      // ── Monospace ─────────────────────────────────────────────
      case 'jetbrains':
        return (family: 'ReceiptJetBrains', fallbacks: const ['JetBrains Mono', 'Consolas', 'Courier New', 'monospace'], monospace: true);
      case 'source_code':
        return (family: 'ReceiptSourceCode', fallbacks: const ['Source Code Pro', 'Consolas', 'Courier New', 'monospace'], monospace: true);
      case 'ibm_plex':
        return (family: 'ReceiptIBMPlexMono', fallbacks: const ['IBM Plex Mono', 'Consolas', 'Courier New', 'monospace'], monospace: true);
      case 'fira_code':
        return (family: 'ReceiptFiraCode', fallbacks: const ['Fira Code', 'Consolas', 'Courier New', 'monospace'], monospace: true);
      case 'inconsolata':
        return (family: 'ReceiptInconsolata', fallbacks: const ['Inconsolata', 'Consolas', 'Courier New', 'monospace'], monospace: true);
      case 'ubuntu_mono':
        return (family: 'ReceiptUbuntuMono', fallbacks: const ['Ubuntu Mono', 'Consolas', 'Courier New', 'monospace'], monospace: true);
      case 'consolas':
        return (family: 'Consolas', fallbacks: const ['Courier New', 'monospace'], monospace: true);
      case 'courier':
        return (family: 'Courier New', fallbacks: const ['monospace'], monospace: true);
      case 'courier_bold':
        // System Courier New bold. Receipt renderer applies FontWeight.w700
        // so the bundled font is used; this is just the family name.
        return (family: 'Courier New', fallbacks: const ['monospace'], monospace: true);

      // ── Sans-serif / Display ──────────────────────────────────
      case 'inter':
        return (family: 'ReceiptInter', fallbacks: const ['Inter', 'Roboto', 'Arial', 'sans-serif'], monospace: false);
      case 'roboto':
        return (family: 'ReceiptRoboto', fallbacks: const ['Roboto', 'Arial', 'sans-serif'], monospace: false);
      case 'montserrat':
        return (family: 'ReceiptMontserrat', fallbacks: const ['Montserrat', 'Roboto', 'Arial', 'sans-serif'], monospace: false);
      case 'manrope':
        return (family: 'ReceiptManrope', fallbacks: const ['Manrope', 'Roboto', 'Arial', 'sans-serif'], monospace: false);
      case 'dm_sans':
        return (family: 'ReceiptDMSans', fallbacks: const ['DM Sans', 'Roboto', 'Arial', 'sans-serif'], monospace: false);
      case 'poppins':
        return (family: 'ReceiptPoppins', fallbacks: const ['Poppins', 'Roboto', 'Arial', 'sans-serif'], monospace: false);
      case 'bebas_neue':
        return (family: 'ReceiptBebasNeue', fallbacks: const ['Bebas Neue', 'Arial Narrow', 'Impact', 'sans-serif'], monospace: false);
      case 'anton':
        return (family: 'ReceiptAnton', fallbacks: const ['Anton', 'Impact', 'Arial Black', 'sans-serif'], monospace: false);
      case 'archivo_black':
        return (family: 'ReceiptArchivoBlack', fallbacks: const ['Archivo Black', 'Arial Black', 'Impact', 'sans-serif'], monospace: false);
      case 'franklin':
        // System font on Windows. Falls back to bundled Montserrat if
        // the user is on a Mac/Linux where Franklin Gothic isn't installed.
        return (family: 'Franklin Gothic Medium', fallbacks: const ['Franklin Gothic', 'Montserrat', 'Arial', 'sans-serif'], monospace: false);

      case 'cascadia':
      default:
        return (family: 'ReceiptMono', fallbacks: const ['Cascadia Mono', 'Cascadia Code', 'Consolas', 'Courier New', 'monospace'], monospace: true);
    }
  }

  /// Load printer settings from database (cached — only hits DB once per
  /// process, or when [invalidateSettingsCache] is called).
  Future<void> loadSettings({bool force = false}) async {
    if (_settingsLoaded && !force) return;
    final db = await DatabaseHelper.database;
    try {
      final rows = await db.query('settings');
      for (final row in rows) {
        final key = row['key'] as String;
        final value = row['value'] as String? ?? '';
        switch (key) {
          case 'bill_printer': _billPrinter = value; break;
          case 'kot_printer': _kotPrinter = value; break;
          case 'auto_print_kot': _autoPrintKOT = value == '1'; break;
          case 'auto_print_bill': _autoPrintBill = value == '1'; break;
          case 'kot_copies': _kotCopies = int.tryParse(value) ?? 2; break;
          case 'print_language':
            // BUGFIX: KOT and Bill always print in English regardless of
            // the menu display language toggle. The cashier can still see
            // Gujarati / Hindi names in the menu and order panel (driven
            // by `show_gujarati` / `show_hindi`), but the kitchen and the
            // printed bill for the customer use English. We still read
            // the setting so old DBs don't lose data, but we force 'en'
            // for the actual print render.
            _printLanguage = 'en';
            break;
          case 'restaurant_name': _restaurantName = value; break;
          case 'restaurant_phone': _restaurantPhone = value; break;
          case 'phone_number': if (value.isNotEmpty) _restaurantPhone = value; break;
          case 'restaurant_address': _restaurantAddress = value; break;
          case 'address': if (value.isNotEmpty) _restaurantAddress = value; break;
          case 'print_size': if (value.isNotEmpty) _printSize = value; break;
          case 'paper_width': if (value == '58') { _dotsWide = 384; } else { _dotsWide = 576; } break;
          case 'print_font': if (value.isNotEmpty) _printFont = value; break;
        }
      }
      _settingsLoaded = true;
      debugPrint('PrintService: Settings loaded - KOT: $_kotPrinter, Bill: $_billPrinter, Copies: $_kotCopies');
    } catch (e) {
      debugPrint('PrintService: Failed to load settings - $e');
    }
  }

  /// Force a re-read on the next print. Call this after the Settings screen
  /// updates printer URLs or restaurant info.
  void invalidateSettingsCache() {
    _settingsLoaded = false;
  }

  /// Augment items with their Gujarati (or Hindi) translation from
  /// `menu_items.name_gu` / `name_hi`. Used by the print pipeline so the
  /// KOT and bill can show the translated name when `print_language` is
  /// 'gu' or 'both'.
  ///
  /// Returns a NEW list — never mutates the caller's. Each output map
  /// gains a `nameLocal` field when a translation is available.
  ///
  /// We always run the lookup (cheap — one batch SELECT) so the print
  /// generator has the data ready and can switch languages on the next
  /// print without an extra DB hit.
  Future<List<Map<String, dynamic>>> _enrichWithTranslations(
      List<Map<String, dynamic>> items) async {
    if (items.isEmpty) return items;
    try {
      // Collect item_ids that look like menu IDs (UUID-like) — only those
      // have a row in menu_items. Custom order items (e.g. ad-hoc adds)
      // won't be enriched.
      final ids = <String>{};
      for (final i in items) {
        final id = i['id'] as String?;
        if (id != null && id.isNotEmpty) ids.add(id);
      }
      if (ids.isEmpty) return items;

      final db = await DatabaseHelper.database;
      // Build placeholder list for IN clause
      final placeholders = List.filled(ids.length, '?').join(',');
      final rows = await db.query(
        'menu_items',
        columns: ['id', 'name_gu', 'name_hi'],
        where: 'id IN ($placeholders)',
        whereArgs: ids.toList(),
      );
      final guById = <String, String>{};
      final hiById = <String, String>{};
      for (final r in rows) {
        final id = r['id'] as String;
        final gu = (r['name_gu'] as String?) ?? '';
        final hi = (r['name_hi'] as String?) ?? '';
        if (gu.isNotEmpty) guById[id] = gu;
        if (hi.isNotEmpty) hiById[id] = hi;
      }

      return items.map((i) {
        final id = i['id'] as String?;
        if (id == null) return i;
        // Gujarati wins if available; fall back to Hindi
        final local = guById[id] ?? hiById[id] ?? '';
        if (local.isEmpty) return i;
        return {...i, 'nameLocal': local};
      }).toList();
    } catch (e) {
      // Non-fatal — if the DB lookup fails, print English-only.
      debugPrint('PrintService: _enrichWithTranslations failed - $e');
      return items;
    }
  }

  /// Print bill to the configured bill printer
  Future<bool> printBill({
    required String orderType,
    String? tableLabel,
    String? customerName,
    String? customerMobile,
    required int billNumber,
    required List<Map<String, dynamic>> items,
    required double subtotal,
    double discount = 0,
    double gst = 0,
    double deliveryCharge = 0,
    required double grandTotal,
  }) async {
    try {
      await loadSettings();
      // BUGFIX: hard guard — KOTs and Bills ALWAYS print in English
      // regardless of the menu display language toggle. Even if the DB
      // somehow has 'gu' or 'both' for `print_language`, we force 'en'
      // here at the print-entry-point so the kitchen always sees
      // English and the customer always gets a clear English receipt.
      // The Gujarati / Hindi display in the menu and order panel is for
      // the cashier and captain only.
      if (_printLanguage != 'en') {
        _logPrintErrorStatic('bill.lang_override', {
          'bill': billNumber, 'from': _printLanguage, 'to': 'en',
        }, 'forcing en for bill print (was $_printLanguage)');
        _printLanguage = 'en';
      }
      if (_billPrinter.isEmpty) {
        final msg = 'No bill printer configured. Go to POS → Settings → Printer and set the bill printer.';
        _lastError = msg;
        debugPrint('PrintService: ⚠️ Bill #$billNumber - $msg');
        return false;
      }

      debugPrint('PrintService: Attempting Bill #$billNumber print to $_billPrinter (${items.length} items, Total: ₹$grandTotal, lang=$_printLanguage)');
      _logPrintErrorStatic('bill.start', {
        'bill': billNumber, 'printer': _billPrinter, 'lang': _printLanguage,
        'items': items.length, 'total': grandTotal, 'orderType': orderType,
        'table': tableLabel ?? '-',
      }, 'starting bill print (lang forced to en)');

      // BUGFIX: enrich items with the Gujarati translation so the print
      // generator can switch between English-only, Gujarati-only, or both
      // without an extra DB hit. Always run (cheap batch SELECT).
      final enrichedItems = await _enrichWithTranslations(items);

      final imageBytes = await generateBillImage(
        restaurantName: _restaurantName.isNotEmpty ? _restaurantName : 'RENZO RESTAURANT',
        address: _restaurantAddress,
        phone: _restaurantPhone,
        orderType: orderType,
        tableLabel: tableLabel,
        customerName: customerName,
        customerMobile: customerMobile,
        billNumber: billNumber,
        items: enrichedItems,
        subtotal: subtotal,
        discount: discount,
        gst: gst,
        deliveryCharge: deliveryCharge,
        grandTotal: grandTotal,
        dotsWide: _dotsWide,
        printLanguage: _printLanguage,
      );

      final result = await _sendBytesToPrinter(_billPrinter, imageBytes);

      if (result) {
        _lastError = '';
        debugPrint('PrintService: ✅ Bill #$billNumber printed successfully');
        logBillPrint(billNumber: billNumber, grandTotal: grandTotal, items: items.length, success: true);
      } else {
        debugPrint('PrintService: ✗ Bill #$billNumber print failed: $_lastError');
        logBillPrint(billNumber: billNumber, grandTotal: grandTotal, items: items.length, success: false, error: _lastError.isEmpty ? 'print_bytes_failed' : _lastError);
        _logPrintError('bill.failed', {
          'bill': billNumber, 'printer': _billPrinter,
          'items': items.length, 'total': grandTotal,
        }, _lastError.isEmpty ? 'print_bytes_failed' : _lastError);
      }

      return result;
    } catch (e) {
      _lastError = 'exception: $e';
      debugPrint('PrintService: ❌ Bill print exception - $e');
      logBillPrint(billNumber: billNumber, grandTotal: grandTotal, items: items.length, success: false, error: e.toString());
      _logPrintError('bill.exception', {'bill': billNumber, 'printer': _billPrinter}, e.toString());
      return false;
    }
  }

  /// Prints any custom receipt (e.g. a sales report) on the bill printer
  /// (or the KOT printer). Uses the same raster renderer as bills, so the
  /// paper width and font match. Returns false (and sets [lastError]) on
  /// failure — never throws.
  Future<bool> printLines(List<RLine> lines, {bool useKotPrinter = false}) async {
    try {
      await loadSettings(force: true);
      final printer = useKotPrinter ? _kotPrinter : _billPrinter;
      if (printer.isEmpty) {
        _lastError = 'No ${useKotPrinter ? 'KOT' : 'bill'} printer configured. Go to Settings → Printers.';
        return false;
      }
      final bytes = await ReceiptRenderer.renderToEscPos(lines, dotsWide: _dotsWide);
      final ok = await _sendBytesToPrinter(printer, bytes);
      if (ok) _lastError = '';
      return ok;
    } catch (e) {
      _lastError = 'exception: $e';
      return false;
    }
  }

  /// Print KOT to the configured KOT printer
  Future<bool> printKOT({
    required int kotNumber,
    required String orderType,
    String? tableLabel,
    String? captainName,
    String? customerName,
    String? customerMobile,
    required List<Map<String, dynamic>> items,
    bool isParcelKOT = false,
    bool isRepeatKOT = false,
    String? orderNote,
  }) async {
    try {
      await loadSettings();
      // BUGFIX: hard guard — KOTs ALWAYS print in English regardless of
      // the menu display language toggle. Even if the DB somehow has
      // 'gu' or 'both' for `print_language`, we force 'en' here at the
      // print-entry-point so the kitchen always sees English. The
      // Gujarati / Hindi display in the menu and order panel is for the
      // cashier and captain only.
      if (_printLanguage != 'en') {
        _logPrintErrorStatic('kot.lang_override', {
          'kot': kotNumber, 'from': _printLanguage, 'to': 'en',
        }, 'forcing en for KOT print (was $_printLanguage)');
        _printLanguage = 'en';
      }
      if (_kotPrinter.isEmpty) {
        final msg = 'No KOT printer configured. Go to POS → Settings → Printer and set the KOT printer.';
        _lastError = msg;
        debugPrint('PrintService: ⚠️ KOT #$kotNumber - $msg');
        return false;
      }

      debugPrint('PrintService: Attempting KOT #$kotNumber print to $_kotPrinter (${items.length} items, lang=$_printLanguage)');

      // BUGFIX: enrich items with Gujarati translation. Print language
      // can be 'en', 'gu', or 'both' — handled inside the print format.
      final enrichedItems = await _enrichWithTranslations(items);

      final imageBytes = await generateKOTImage(
        kotNumber: kotNumber,
        orderType: orderType,
        tableLabel: tableLabel,
        captainName: captainName,
        customerName: customerName,
        customerMobile: customerMobile,
        items: enrichedItems,
        isParcelKOT: isParcelKOT,
        isRepeatKOT: isRepeatKOT,
        orderNote: orderNote,
        dotsWide: _dotsWide,
        printLanguage: _printLanguage,
      );

      bool result = false;
      // Copy policy:
      //   • Dine-in  → N copies (default 2: one for kitchen, one for captain/runner)
      //   • Pickup   → 1 copy (kitchen only — order goes straight to the customer)
      //   • Delivery → 1 copy (kitchen only — bag is handed to the rider, not the floor)
      // The N is configurable in Settings → Printers → KOT Copies.
      final copies = (orderType == 'dineIn') ? _kotCopies : 1;
      debugPrint('PrintService: KOT #$kotNumber ($orderType) - Printing $copies ${copies > 1 ? 'copies' : 'copy'}');

      for (int i = 0; i < copies; i++) {
        result = await _sendBytesToPrinter(_kotPrinter, imageBytes);
        if (!result) {
          final copyErr = 'print failed on copy ${i + 1}/$copies: $_lastError';
          _lastError = copyErr;
          debugPrint('PrintService: ✗ KOT #$kotNumber $copyErr');
          logKotPrint(kotNumber: kotNumber, tableLabel: tableLabel, items: items.length, success: false, error: copyErr);
          break;
        }
        debugPrint('PrintService: ✓ KOT #$kotNumber copy ${i + 1}/$copies sent');
        if (i < copies - 1) {
          await Future.delayed(const Duration(milliseconds: 300));
        }
      }

      if (result) {
        _lastError = '';
        debugPrint('PrintService: ✅ KOT #$kotNumber printed successfully');
        logKotPrint(kotNumber: kotNumber, tableLabel: tableLabel, items: items.length, success: true);
      }
      return result;
    } catch (e) {
      _lastError = 'exception: $e';
      debugPrint('PrintService: ❌ KOT print exception - $e');
      logKotPrint(kotNumber: kotNumber, tableLabel: tableLabel, items: items.length, success: false, error: e.toString());
      return false;
    }
  }

  /// Send raw bytes (e.g. ESC/POS raster image) to printer
  /// Hard timeout of 15s so the UI never hangs on an offline printer.
  /// Returns false on any failure (no exception, no hang).
  /// On failure, sets [lastError] to a human-readable reason (e.g.
  /// "printer offline", "timeout", "Access is denied") so the UI can
  /// show the user what's actually wrong.
  Future<bool> _sendBytesToPrinter(String printer, List<int> bytes) async {
    if (bytes.isEmpty) {
      _lastError = 'no data to print';
      debugPrint('PrintService: Empty bytes, nothing to print');
      return false;
    }
    if (printer.isEmpty) {
      _lastError = 'no printer configured';
      debugPrint('PrintService: No printer configured');
      return false;
    }

    try {
      final payload = <int>[
        0x1B, 0x40,       // ESC @ - reset
        0x1B, 0x61, 0x01, // center align the raster image
        ...bytes,
        0x1B, 0x61, 0x00, // back to left
        0x0A, 0x0A, 0x0A, 0x0A, // feed
        0x1D, 0x56, 0x00, // full cut
      ];

      Future<bool> send() async {
        if (printer.contains(':') && !printer.startsWith('COM')) {
          return await _sendRawNetwork(printer, payload);
        }
        return await _sendRawWindows(printer, payload);
      }

      // 30s hard cap (was 15s — still too tight for the captain's slow
      // thermal printer over busy WiFi. The Windows `copy /b` has 6s per
      // attempt × 3 attempts + 1s gaps = up to 20s, plus raster image
      // generation. The 30s outer cap gives a generous safety net for
      // slow printers while still protecting the UI from a truly dead
      // printer.)
      return await send().timeout(
        const Duration(seconds: 30),
        onTimeout: () {
          final msg = 'printer did not respond within 30s (slow or offline)';
          _lastError = msg;
          _logPrintError('timeout', {'printer': printer, 'bytes': bytes.length}, msg);
          debugPrint('PrintService: ⏱️ Timeout sending to $printer (30s)');
          return false;
        },
      );
    } catch (e) {
      _lastError = 'send failed: $e';
      debugPrint('PrintService: Failed to send bytes to printer - $e');
      return false;
    }
  }

  Future<bool> _sendRawNetwork(String address, List<int> bytes) async {
    Socket? socket;
    try {
      final parts = address.split(':');
      if (parts.length != 2) {
        _lastError = 'invalid printer address "$address" (expected IP:PORT like 192.168.1.50:9100)';
        debugPrint('PrintService: ${_lastError}');
        return false;
      }
      final ip = parts[0].trim();
      final port = int.tryParse(parts[1].trim());
      if (ip.isEmpty || port == null) {
        _lastError = 'invalid IP or port in "$address"';
        return false;
      }

      socket = await Socket.connect(ip, port, timeout: const Duration(seconds: 4));
      socket.add(bytes);
      await socket.flush();
      await Future.delayed(const Duration(milliseconds: 300));
      await socket.close();
      _lastError = '';
      debugPrint('PrintService: ✓ Sent image to network printer $address');
      return true;
    } on SocketException catch (e) {
      _lastError = 'cannot reach $address: ${e.message}';
      debugPrint('PrintService: ✗ ${_lastError}');
      _logPrintError('network.socket', {'address': address, 'bytes': bytes.length}, _lastError);
      try { socket?.destroy(); } catch (_) {}
      return false;
    } on TimeoutException catch (e) {
      _lastError = 'timeout connecting to $address (${e.message ?? 'no response'})';
      debugPrint('PrintService: ✗ ${_lastError}');
      _logPrintError('network.timeout', {'address': address, 'bytes': bytes.length}, _lastError);
      try { socket?.destroy(); } catch (_) {}
      return false;
    } catch (e) {
      _lastError = 'network error: $e';
      debugPrint('PrintService: ✗ Error for $address: $e');
      _logPrintError('network.error', {'address': address, 'bytes': bytes.length}, _lastError);
      try { socket?.destroy(); } catch (_) {}
      return false;
    }
  }

  Future<bool> _sendRawWindows(String printerName, List<int> bytes) async {
    try {
      // COM port: write directly
      if (printerName.startsWith('COM')) {
        try {
          final comFile = File('\\\\.\\$printerName');
          await comFile.writeAsBytes(bytes);
          _lastError = '';
          debugPrint('PrintService: Sent image to $printerName');
          return true;
        } catch (e) {
          _lastError = 'COM port $printerName not accessible: $e';
          return false;
        }
      }

      final tempDir = Directory.systemTemp;
      final tempFile = File('${tempDir.path}\\renzo_print_${DateTime.now().millisecondsSinceEpoch}.bin');
      await tempFile.writeAsBytes(bytes);

      // BUGFIX: was 2 attempts × 2s — captain's slow thermal printer
      // (network-attached, ~3-4s per copy on busy WiFi) was timing out
      // every time. Now: 3 attempts × 6s each, with a 1s gap so the
      // printer has time to recover between attempts. The outer
      // _sendBytesToPrinter 15s cap still protects the UI from a
      // truly dead printer.
      bool sent = false;
      String lastError = 'printer offline or unreachable';
      for (int attempt = 0; attempt < 3 && !sent; attempt++) {
        if (attempt > 0) await Future.delayed(const Duration(seconds: 1));

        final procFuture = Process.run(
          'cmd',
          ['/c', 'copy', '/b', tempFile.path, '\\\\localhost\\$printerName'],
          runInShell: true,
        );
        try {
          final result = await procFuture.timeout(
            const Duration(seconds: 6),
            onTimeout: () {
              debugPrint('PrintService: ⏱️ copy attempt ${attempt + 1} timed out (6s) for $printerName');
              // Non-zero exit so the caller sees a failure and surfaces
              // the printer-not-connected error to the user.
              return ProcessResult(-1, -1, 'TIMEOUT', 'print timeout');
            },
          );
          if (result.exitCode == 0) {
            sent = true;
            break;
          }
          // Parse stderr to a clean, human-friendly reason.
          final stderr = (result.stderr ?? '').toString().trim();
          if (stderr.contains('Access is denied')) {
            lastError = 'Access denied — the printer is being used by another program or the print spooler is stuck. Restart the print spooler service.';
          } else if (stderr.contains('The network path was not found') || stderr.contains('The specified network name is no longer available')) {
            lastError = 'Printer "$printerName" not found on this PC. Check the exact name in Windows Settings → Printers & scanners.';
          } else if (stderr.contains('The system cannot find the file specified') || stderr.contains('cannot find')) {
            lastError = 'Cannot find temp file to print. Try again.';
          } else if (stderr.isNotEmpty) {
            lastError = stderr.length > 200 ? stderr.substring(0, 200) : stderr;
          } else {
            lastError = 'Windows print command failed (exit ${result.exitCode})';
          }
          debugPrint('PrintService: copy attempt ${attempt + 1} failed (exit ${result.exitCode}): $lastError');
        } catch (e) {
          lastError = 'print command failed: $e';
          debugPrint('PrintService: copy attempt ${attempt + 1} threw: $e');
        }
      }

      // Give spooler time to read the file before deleting
      await Future.delayed(const Duration(milliseconds: 800));
      try { await tempFile.delete(); } catch (_) {}

      if (sent) {
        _lastError = '';
        debugPrint('PrintService: ✓ Sent image to Windows printer $printerName');
      } else {
        _lastError = 'printer "$printerName" — $lastError';
        debugPrint('PrintService: ✗ All attempts failed for $printerName: $_lastError');
        _logPrintError('windows.failed', {
          'printer': printerName,
          'attempts': 3,
          'bytes': bytes.length,
        }, _lastError);
      }
      return sent;
    } catch (e) {
      _lastError = 'Windows print error: $e';
      debugPrint('PrintService: Windows printer error ($printerName): $e');
      _logPrintError('windows.exception', {'printer': printerName}, e.toString());
      return false;
    }
  }

  /// Send raw text to printer
  Future<bool> _sendToPrinter(String printer, String text) async {
    try {
      // Check if it's a network printer (IP:port format)
      if (printer.contains(':') && !printer.startsWith('COM')) {
        return await _sendToNetworkPrinter(printer, text);
      }
      // Otherwise use Windows raw print
      return await _sendToWindowsPrinter(printer, text);
    } catch (e) {
      debugPrint('PrintService error: $e');
      return false;
    }
  }

  /// Send to network printer via TCP socket (most thermal printers use port 9100)
  Future<bool> _sendToNetworkPrinter(String address, String text) async {
    Socket? socket;
    try {
      final parts = address.split(':');
      if (parts.length != 2) {
        debugPrint('PrintService: Invalid printer address format: $address (expected IP:PORT)');
        return false;
      }
      final ip = parts[0].trim();
      final port = int.tryParse(parts[1].trim());
      if (ip.isEmpty || port == null) {
        debugPrint('PrintService: Invalid IP or port in address: $address');
        return false;
      }

      // Connect with timeout
      socket = await Socket.connect(ip, port, timeout: const Duration(seconds: 4));

      // ESC/POS initialization: reset printer, select Font A, normal size
      socket.add([
        0x1B, 0x40,       // ESC @ - Initialize/reset printer
        0x1B, 0x4D, 0x00, // ESC M 0 - Select Font A (normal 12x24)
        0x1B, 0x21, 0x00, // ESC ! 0 - Normal character size (no double height/width)
        0x1B, 0x61, 0x00, // ESC a 0 - Left align
      ]);

      // Send ESC/POS commands + text (UTF-8 for ₹ and special chars)
      socket.add(utf8.encode(text));
      socket.add([0x0A, 0x0A, 0x0A, 0x0A]); // Feed 4 lines for tear-off
      socket.add([0x1D, 0x56, 0x00]); // GS V 0 - Full cut

      // Flush and wait for data to be sent
      await socket.flush();
      await Future.delayed(const Duration(milliseconds: 200));
      await socket.close();

      debugPrint('PrintService: ✓ Sent to network printer $address');
      return true;
    } on SocketException catch (e) {
      debugPrint('PrintService: ✗ Network error for $address: ${e.message}');
      try { socket?.destroy(); } catch (_) {}
      return false;
    } on TimeoutException catch (e) {
      debugPrint('PrintService: ✗ Timeout connecting to $address: $e');
      try { socket?.destroy(); } catch (_) {}
      return false;
    } catch (e) {
      debugPrint('PrintService: ✗ Unknown error sending to $address: $e');
      try { socket?.destroy(); } catch (_) {}
      return false;
    }
  }

  /// Send to Windows printer using raw print via temp file
  Future<bool> _sendToWindowsPrinter(String printerName, String text) async {
    try {
      // ESC/POS initialization bytes: reset, Font A, normal size
      final initBytes = [
        0x1B, 0x40,       // ESC @ - Initialize/reset printer
        0x1B, 0x4D, 0x00, // ESC M 0 - Select Font A
        0x1B, 0x21, 0x00, // ESC ! 0 - Normal size
        0x1B, 0x61, 0x00, // ESC a 0 - Left align
      ];
      final textBytes = utf8.encode(text);
      final fullBytes = [...initBytes, ...textBytes, 0x0A, 0x0A, 0x0A, 0x0A, 0x1D, 0x56, 0x00];

      // Write to temp file
      final tempDir = Directory.systemTemp;
      final tempFile = File('${tempDir.path}\\renzo_print_${DateTime.now().millisecondsSinceEpoch}.bin');
      await tempFile.writeAsBytes(fullBytes);

      // Use Windows print command
      // For COM ports, write directly
      if (printerName.startsWith('COM')) {
        final comFile = File('\\\\.\\$printerName');
        await comFile.writeAsBytes(fullBytes);
        await tempFile.delete();
        debugPrint('PrintService: Sent to $printerName');
        return true;
      }

      // For named printers, use 'copy' to printer share
      final result = await Process.run('cmd', ['/c', 'copy', '/b', tempFile.path, '\\\\localhost\\$printerName'], runInShell: true);

      if (result.exitCode != 0) {
        // Try alternative: use 'print' command
        final result2 = await Process.run('print', ['/D:$printerName', tempFile.path], runInShell: true);
        if (result2.exitCode != 0) {
          // Last resort: use PowerShell Out-Printer
          await Process.run('powershell', ['-Command', 'Get-Content "${tempFile.path}" | Out-Printer -Name "$printerName"'], runInShell: true);
        }
      }

      // Clean up temp file
      try { await tempFile.delete(); } catch (_) {}
      debugPrint('PrintService: Sent to Windows printer $printerName');
      return true;
    } catch (e) {
      debugPrint('PrintService: Windows printer error ($printerName): $e');
      return false;
    }
  }

  /// Test print - sends a test page to verify printer connection
  Future<bool> testPrint(String printerAddress, String type) async {
    final text = StringBuffer();
    text.writeln('================================');
    text.writeln('       RENZO POS TEST PRINT     ');
    text.writeln('================================');
    text.writeln('');
    text.writeln('Printer: $printerAddress');
    text.writeln('Type: ${type == 'bill' ? 'Bill Printer' : 'KOT Printer'}');
    text.writeln('Time: ${DateTime.now()}');
    text.writeln('');
    text.writeln('If you can read this, your');
    text.writeln('printer is working correctly!');
    text.writeln('');
    text.writeln('================================');
    text.writeln('');

    return await _sendToPrinter(printerAddress, text.toString());
  }
}
