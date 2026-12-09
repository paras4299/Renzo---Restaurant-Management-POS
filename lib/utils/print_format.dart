import 'package:intl/intl.dart';
import 'package:flutter/material.dart';
import 'receipt_renderer.dart';

/// 80mm thermal printer = 48 chars per line (Font A, normal)
/// We use normal Font A at standard size for clean readable prints.
const int _lineWidth = 48;

// ─── ESC/POS COMMANDS ───
const String _init        = '\x1B\x40';           // ESC @ – full printer reset
const String _fontA       = '\x1B\x4D\x00';       // ESC M 0 – Font A (clean, not typewriter)
const String _boldOn      = '\x1B\x45\x01';
const String _boldOff     = '\x1B\x45\x00';
const String _underlineOn = '\x1B\x2D\x01';
const String _underlineOff= '\x1B\x2D\x00';
const String _alignCenter = '\x1B\x61\x01';
const String _alignLeft   = '\x1B\x61\x00';
const String _normalSize  = '\x1B\x21\x00';       // ESC ! 0 – normal size, Font A

const String _sep  = '------------------------------------------------'; // 48 dashes
const String _dsep = '================================================'; // 48 =

// ─── PUBLIC: BILL ───────────────────────────────────────────────────────────

String generateBillText({
  required String restaurantName,
  required String address,
  required String phone,
  required String orderType,
  String? tableLabel,
  String? customerName,
  String? customerMobile,
  String? cashierName,
  required int billNumber,
  required List<Map<String, dynamic>> items,
  required double subtotal,
  double discount = 0,
  double gst = 0,
  double deliveryCharge = 0,
  required double grandTotal,
  String printSize = 'normal',
}) {
  final now  = DateTime.now();
  final date = DateFormat('dd/MM/yy').format(now);
  final time = DateFormat('HH:mm').format(now);
  final totalQty = _fmtQty(items.fold<double>(0.0, (s, i) => s + (i['quantity'] as num).toDouble()));

  final buf = StringBuffer();

  // Init + Font A (prevents typewriter/condensed Font B)
  buf.write(_init);
  buf.write(_normalSize);
  buf.write(_fontA);

  // ─── HEADER ───
  buf.write(_alignCenter);
  buf.write(_boldOn);
  buf.writeln(restaurantName);
  buf.write(_boldOff);
  if (address.isNotEmpty) {
    for (final line in _wrap(address, _lineWidth)) {
      buf.writeln(line);
    }
  }
  if (phone.isNotEmpty) buf.writeln('Mo :- $phone');
  buf.write(_alignLeft);
  buf.writeln(_sep);

  // ─── CUSTOMER NAME ───
  if (customerName != null && customerName.isNotEmpty) {
    buf.write('Name: ');
    buf.write(_underlineOn);
    buf.write(customerName);
    buf.write(_underlineOff);
    if (customerMobile != null && customerMobile.isNotEmpty) {
      buf.write('  $customerMobile');
    }
    buf.writeln('');
    buf.writeln('');
    buf.writeln(_sep);
  }

  // ─── ORDER INFO ───
  final typeLabel = _typeLabel(orderType);
  final tableStr = (tableLabel != null && tableLabel.isNotEmpty) ? '$typeLabel: $tableLabel' : typeLabel;
  buf.writeln(_leftRight('Date: $date', tableStr));
  buf.writeln(time);
  if (cashierName != null && cashierName.isNotEmpty) {
    buf.writeln('Cashier: $cashierName');
  }
  buf.writeln('Bill No.: $billNumber');
  buf.writeln(_sep);

  // ─── ITEMS HEADER ───
  buf.write(_boldOn);
  buf.writeln(_billHeader());
  buf.write(_boldOff);
  buf.writeln(_sep);

  // ─── ITEMS ───
  for (final item in items) {
    final name   = item['name'] as String;
    final qty    = (item['quantity'] as num).toDouble();
    final price  = (item['price'] as num).toDouble();
    final amount = price * qty;

    final wrappedName = _wrap(name, _itemCol);
    for (int i = 0; i < wrappedName.length; i++) {
      if (i == wrappedName.length - 1) {
        buf.writeln(_billRow(wrappedName[i], _fmtQty(qty), price.toStringAsFixed(2), amount.toStringAsFixed(2)));
      } else {
        buf.writeln(wrappedName[i]);
      }
    }

    if (item['note'] != null && (item['note'] as String).isNotEmpty) {
      for (final l in _wrap('  ${item['note']}', _lineWidth)) {
        buf.writeln(l);
      }
    }
  }

  buf.writeln(_sep);

  // ─── TOTALS ───
  buf.writeln(_leftRight('Total Qty: $totalQty', 'Sub Total  ${subtotal.toStringAsFixed(2)}'));
  if (discount > 0)       buf.writeln(_leftRight('Discount', '- ${discount.toStringAsFixed(2)}'));
  if (gst > 0)            buf.writeln(_leftRight('GST', '+ ${gst.toStringAsFixed(2)}'));
  if (deliveryCharge > 0) buf.writeln(_leftRight('Delivery', '+ ${deliveryCharge.toStringAsFixed(2)}'));
  buf.writeln(_sep);

  // ─── GRAND TOTAL (bold, normal size) ───
  buf.write(_boldOn);
  buf.writeln(_leftRight('Grand Total', 'Rs.${grandTotal.toStringAsFixed(2)}'));
  buf.write(_boldOff);
  buf.writeln(_sep);

  // ─── FOOTER ───
  buf.write(_alignCenter);
  buf.writeln('Thanks You & Visit Again');
  buf.write(_alignLeft);
  buf.writeln('');
  buf.writeln('');

  return buf.toString();
}

// ─── PUBLIC: KOT ────────────────────────────────────────────────────────────

String generateKOTText({
  required int kotNumber,
  required String orderType,
  String? tableLabel,
  String? captainName,
  required List<Map<String, dynamic>> items,
  bool isParcelKOT = false,
  bool isRepeatKOT = false,
  String? orderNote,
  String printSize = 'normal',
}) {
  final now  = DateTime.now();
  final date = DateFormat('dd/MM/yy').format(now);
  final time = DateFormat('HH:mm').format(now);
  final totalQty = _fmtQty(items.fold<double>(0.0, (s, i) => s + (i['quantity'] as num).toDouble()));

  final buf = StringBuffer();

  // Init + Font A
  buf.write(_init);
  buf.write(_normalSize);
  buf.write(_fontA);

  // ─── REPEAT indicator ───
  if (isRepeatKOT && !isParcelKOT) {
    buf.write(_alignCenter);
    buf.write(_boldOn);
    buf.writeln('RUNNING TABLE - ADD ON ORDER');
    buf.write(_boldOff);
    buf.write(_alignLeft);
  }

  // ─── KOT HEADER (bold, normal size) ───
  buf.write(_alignCenter);
  buf.write(_boldOn);
  buf.writeln(isParcelKOT ? 'PARCEL KOT' : 'KOT');
  buf.write(_boldOff);
  buf.write(_alignLeft);
  buf.writeln(_dsep);

  // ─── KOT INFO ───
  buf.write(_boldOn);
  buf.writeln('KOT No: $kotNumber');
  buf.write(_boldOff);
  buf.writeln('Date: $date  Time: $time');

  final typeLabel = _typeLabel(orderType);
  buf.write(_boldOn);
  if (isParcelKOT && tableLabel != null && tableLabel.isNotEmpty) {
    buf.writeln('PARCEL FOR $typeLabel: $tableLabel');
  } else if (tableLabel != null && tableLabel.isNotEmpty) {
    buf.writeln('$typeLabel: $tableLabel');
  } else {
    buf.writeln(typeLabel);
  }
  buf.write(_boldOff);
  if (captainName != null && captainName.isNotEmpty) {
    buf.writeln('Captain: $captainName');
  }
  buf.writeln(_dsep);

  // ─── ITEMS HEADER ───
  buf.write(_boldOn);
  buf.writeln(_kotHeader());
  buf.write(_boldOff);
  buf.writeln(_sep);

  // ─── ITEMS (large qty, bold name) ───
  for (final item in items) {
    final name = item['name'] as String;
    final qty  = (item['quantity'] as num).toDouble();

    buf.write(_boldOn);
    final wrappedName = _wrap(name, _kotItemCol);
    for (int i = 0; i < wrappedName.length; i++) {
      if (i == wrappedName.length - 1) {
        buf.writeln(_kotRow(wrappedName[i], _fmtQty(qty)));
      } else {
        buf.writeln(wrappedName[i]);
      }
    }
    buf.write(_boldOff);

    if (item['note'] != null && (item['note'] as String).isNotEmpty) {
      buf.writeln('  >> ${item['note']}');
    }
  }

  buf.writeln(_dsep);

  if (orderNote != null && orderNote.isNotEmpty) {
    for (final line in _wrap(orderNote, _lineWidth - 2)) {
      buf.write(_boldOn);
      buf.writeln(line);
      buf.write(_boldOff);
    }
    buf.writeln(_sep);
  }

  buf.write(_alignCenter);
  buf.writeln('Total Qty: $totalQty  |  Items: ${items.length}');
  buf.write(_alignLeft);
  buf.writeln('');
  buf.writeln('');

  return buf.toString();
}

// ─── COLUMN WIDTHS ──────────────────────────────────────────────────────────
// 48-char line: item(22) qty(4) price(10) amount(12) = 48
const int _itemCol    = 22;
const int _qtyCol     = 4;
const int _priceCol   = 10;
const int _amountCol  = 12;

// KOT: item(42) qty(6) = 48
const int _kotItemCol = 42;
const int _kotQtyCol  = 6;

// ─── HELPERS ────────────────────────────────────────────────────────────────

String _billHeader() {
  final i = 'Item'.padRight(_itemCol);
  final q = 'Qty.'.padLeft(_qtyCol);
  final p = 'Price'.padLeft(_priceCol);
  final a = 'Amount'.padLeft(_amountCol);
  return '$i$q$p$a';
}

String _billRow(String item, String qty, String price, String amount) {
  final i = item.length > _itemCol ? item.substring(0, _itemCol) : item.padRight(_itemCol);
  final q = qty.padLeft(_qtyCol);
  final p = price.padLeft(_priceCol);
  final a = amount.padLeft(_amountCol);
  return '$i$q$p$a';
}

String _kotHeader() {
  final i = 'Item'.padRight(_kotItemCol);
  final q = 'Qty'.padLeft(_kotQtyCol);
  return '$i$q';
}

String _kotRow(String item, String qty) {
  final i = item.length > _kotItemCol ? item.substring(0, _kotItemCol) : item.padRight(_kotItemCol);
  final q = qty.padLeft(_kotQtyCol);
  return '$i$q';
}

String _fmtQty(double q) => q % 1 == 0 ? q.toInt().toString() : q.toString();

String _leftRight(String left, String right) {
  final space = _lineWidth - left.length - right.length;
  return '$left${' ' * (space > 0 ? space : 1)}$right';
}

String _typeLabel(String type) {
  switch (type) {
    case 'dineIn':    return 'Dine In';
    case 'delivery':  return 'Delivery';
    case 'pickUp':    return 'Pick Up';
    default:          return type;
  }
}

List<String> _wrap(String text, int maxWidth) {
  if (text.length <= maxWidth) return [text];
  final words = text.split(' ');
  final lines = <String>[];
  String current = '';
  for (final word in words) {
    if (current.isEmpty) {
      current = word;
    } else if (current.length + 1 + word.length <= maxWidth) {
      current = '$current $word';
    } else {
      lines.add(current);
      current = word;
    }
  }
  if (current.isNotEmpty) lines.add(current);
  return lines;
}

// ─── IMAGE-BASED RECEIPTS (clean proportional font) ─────────────────────────
// These build a structured line list that the ReceiptRenderer turns into an
// ESC/POS raster image so the printout uses a normal font (not the printer's
// built-in typewriter bitmap font).

/// Build ESC/POS raster bytes for a BILL using a clean proportional font.
Future<List<int>> generateBillImage({
  required String restaurantName,
  required String address,
  required String phone,
  required String orderType,
  String? tableLabel,
  String? customerName,
  String? customerMobile,
  String? cashierName,
  required int billNumber,
  required List<Map<String, dynamic>> items,
  required double subtotal,
  double discount = 0,
  double gst = 0,
  double deliveryCharge = 0,
  required double grandTotal,
  int dotsWide = 576,
  String printLanguage = 'en', // 'en' (default) | 'gu' | 'both'
}) async {
  final now = DateTime.now();
  final date = DateFormat('dd/MM/yy').format(now);
  final time = DateFormat('HH:mm').format(now);
  final totalQty = _fmtQty(items.fold<double>(0.0, (s, i) => s + (i['quantity'] as num).toDouble()));

  final lines = <RLine>[];

  // ─── Header (centered) — matches demo layout ───
  // Demo: "Ram Restaurant" (bold, large) / address / phone
  lines.add(RLine.text(restaurantName, fontSize: 38, bold: true, align: TextAlign.center, botPad: 2));
  if (address.isNotEmpty) {
    lines.add(RLine.text(address, fontSize: 24, align: TextAlign.center, botPad: 1));
  }
  if (phone.isNotEmpty) {
    lines.add(RLine.text('Mo :- $phone', fontSize: 24, align: TextAlign.center, botPad: 3));
  }
  lines.add(const RLine.line());

  // ─── Customer name (optional) — demo shows it underlined / handwritten style ───
  if (customerName != null && customerName.isNotEmpty) {
    final mob = (customerMobile != null && customerMobile.isNotEmpty) ? '   $customerMobile' : '';
    lines.add(RLine.text('Name: $customerName$mob', fontSize: 26, bold: true, botPad: 3));
    lines.add(const RLine.line());
  }

  // ─── Order info — date left, order type right; time left, Bill No right ───
  final typeLabel = _typeLabel(orderType);
  final tableStr = (tableLabel != null && tableLabel.isNotEmpty) ? '$typeLabel: $tableLabel' : typeLabel;
  lines.add(RLine.row([
    RCell('Date: $date', 0.50, TextAlign.left),
    RCell(tableStr, 0.50, TextAlign.right, true),
  ], fontSize: 24, botPad: 1));
  lines.add(RLine.row([
    RCell(time, 0.50, TextAlign.left),
    RCell('Bill No.: $billNumber', 0.50, TextAlign.right),
  ], fontSize: 24, botPad: 1));
  if (cashierName != null && cashierName.isNotEmpty) {
    lines.add(RLine.text('Cashier: $cashierName', fontSize: 22, botPad: 1));
  }
  lines.add(const RLine.line());

  // ─── Items header ───
  lines.add(RLine.row(const [
    RCell('Item', 0.46, TextAlign.left),
    RCell('Qty.', 0.14, TextAlign.right),
    RCell('Price', 0.20, TextAlign.right),
    RCell('Amount', 0.20, TextAlign.right),
  ], fontSize: 26, bold: true));
  lines.add(const RLine.line());

  // ─── Items ───
  // Print-language handling mirrors the KOT:
  //   'en'   → English only (default)
  //   'gu'   → Gujarati only
  //   'both' → English on top, Gujarati on the next line in a smaller font
  for (final item in items) {
    final enName = (item['name'] as String?) ?? '';
    final guName = (item['nameLocal'] as String?)?.trim() ?? '';
    final qty = (item['quantity'] as num).toDouble();
    final price = (item['price'] as num).toDouble();
    final amount = price * qty;

    final displayName = switch (printLanguage) {
      'gu' when guName.isNotEmpty => guName,
      'gu' => enName,
      _ => enName, // 'en' and 'both' both render the English name as the primary line
    };

    lines.add(RLine.row([
      RCell(displayName, 0.46, TextAlign.left),
      RCell(_fmtQty(qty), 0.14, TextAlign.right),
      RCell(price.toStringAsFixed(2), 0.20, TextAlign.right),
      RCell(amount.toStringAsFixed(2), 0.20, TextAlign.right),
    ], fontSize: 24));
    // In 'both' mode, add the Gujarati line directly under the English.
    if (printLanguage == 'both' && guName.isNotEmpty && guName != enName) {
      lines.add(RLine.row([
        RCell(guName, 0.46, TextAlign.left),
        RCell('', 0.14, TextAlign.right),
        RCell('', 0.20, TextAlign.right),
        RCell('', 0.20, TextAlign.right),
      ], fontSize: 20, botPad: 1));
    }
    if (item['note'] != null && (item['note'] as String).isNotEmpty) {
      lines.add(RLine.text('   Note: ${item['note']}', fontSize: 20, botPad: 0));
    }
  }
  lines.add(const RLine.line());

  // ─── Totals ───
  lines.add(RLine.row([
    RCell('Total Qty: $totalQty', 0.45, TextAlign.left),
    RCell('Sub Total', 0.30, TextAlign.right),
    RCell(subtotal.toStringAsFixed(2), 0.25, TextAlign.right),
  ], fontSize: 24));
  if (discount > 0) {
    lines.add(RLine.row([
      RCell('', 0.45, TextAlign.left),
      RCell('Discount', 0.30, TextAlign.right),
      RCell('- ${discount.toStringAsFixed(2)}', 0.25, TextAlign.right),
    ], fontSize: 24));
  }
  if (gst > 0) {
    lines.add(RLine.row([
      RCell('', 0.45, TextAlign.left),
      RCell('GST', 0.30, TextAlign.right),
      RCell('+ ${gst.toStringAsFixed(2)}', 0.25, TextAlign.right),
    ], fontSize: 24));
  }
  if (deliveryCharge > 0) {
    lines.add(RLine.row([
      RCell('', 0.45, TextAlign.left),
      RCell('Delivery', 0.30, TextAlign.right),
      RCell('+ ${deliveryCharge.toStringAsFixed(2)}', 0.25, TextAlign.right),
    ], fontSize: 24));
  }
  lines.add(const RLine.line());

  // ─── Grand total (bold, larger) — demo shows it as the most prominent row ───
  lines.add(RLine.row([
    RCell('Grand Total', 0.5, TextAlign.left),
    RCell('Rs.${grandTotal.toStringAsFixed(2)}', 0.5, TextAlign.right),
  ], fontSize: 36, bold: true, topPad: 3, botPad: 3));
  lines.add(const RLine.line());

  // ─── Footer — centered ───
  lines.add(RLine.text('Thanks You & Visit Again', fontSize: 24, align: TextAlign.center, topPad: 6, botPad: 4));
  lines.add(const RLine.gap());

  return ReceiptRenderer.renderToEscPos(lines, dotsWide: dotsWide);
}

/// Build ESC/POS raster bytes for a KOT using a clean monospace font.
/// Layout matches the reference KOT slip:
///   centered date/time, "KOT - number", order type, "Table No: label",
///   dashed separator, Captain, dashed separator,
///   "Qty. Item" / "Special Note" columns, then items (bold names).
Future<List<int>> generateKOTImage({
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
  int dotsWide = 576,
  String printLanguage = 'en', // 'en' (default) | 'gu' | 'both'
}) async {
  final now = DateTime.now();
  final date = DateFormat('dd/MM/yy').format(now);
  final time = DateFormat('HH:mm').format(now);

  final lines = <RLine>[];

  // Repeat / parcel indicator at very top
  if (isRepeatKOT && !isParcelKOT) {
    lines.add(RLine.text('RUNNING TABLE - ADD ON ORDER', fontSize: 26, bold: true, align: TextAlign.center, botPad: 2));
  }
  if (isParcelKOT) {
    lines.add(RLine.text('** PARCEL **', fontSize: 30, bold: true, align: TextAlign.center, botPad: 2));
  }

  // ─── Centered header block — matches demo layout ───
  // Demo: "22/06/26 20:15" / "KOT - 57" / "Dine In" / "Table No: F2"
  lines.add(RLine.text('$date $time', fontSize: 24, align: TextAlign.center, botPad: 1));
  lines.add(RLine.text('KOT - $kotNumber', fontSize: 32, bold: true, align: TextAlign.center, botPad: 1));
  lines.add(RLine.text(_typeLabel(orderType), fontSize: 28, bold: true, align: TextAlign.center, botPad: 1));
  if (tableLabel != null && tableLabel.isNotEmpty) {
    lines.add(RLine.text('Table No: $tableLabel', fontSize: 30, bold: true, align: TextAlign.center, botPad: 2));
  }
  lines.add(const RLine.sep());

  // Captain (left-aligned, smaller — matches demo)
  if (captainName != null && captainName.isNotEmpty) {
    lines.add(RLine.text('Captain: $captainName', fontSize: 24, botPad: 1));
    lines.add(const RLine.sep());
  }

  // Customer details (if provided — takeaway / delivery orders)
  if (customerName != null && customerName.isNotEmpty) {
    final mobStr = (customerMobile != null && customerMobile.isNotEmpty) ? '  |  $customerMobile' : '';
    lines.add(RLine.text('Customer: $customerName$mobStr', fontSize: 24, bold: true, botPad: 1));
    lines.add(const RLine.sep());
  }

  // ─── Items header: "Qty. Item" (left) ... "Special Note" (right) ───
  // Demo: "Qty. Item" on the left, "Special Note" on the right (small caps look).
  // NOT bold — matches demo.
  lines.add(RLine.row(const [
    RCell('Qty. Item', 0.70, TextAlign.left),
    RCell('Special Note', 0.30, TextAlign.left),
  ], fontSize: 24, botPad: 3));

  // Item rows: qty (normal) | item name (BOLD) | note (normal, -- when none)
  // Print-language handling:
  //   'en'   → English only (default)
  //   'gu'   → Gujarati only (when the item has a translation; falls back to English)
  //   'both' → English on top, Gujarati on the next line in a smaller font
  for (final item in items) {
    final enName = (item['name'] as String?) ?? '';
    final guName = (item['nameLocal'] as String?)?.trim() ?? '';
    final qty = (item['quantity'] as num).toDouble();
    final note = (item['note'] as String?)?.trim();
    final noteText = (note != null && note.isNotEmpty) ? note : '--';

    final displayName = switch (printLanguage) {
      'gu' when guName.isNotEmpty => guName,
      'gu' => enName,
      'both' when guName.isNotEmpty => enName,
      'both' => enName,
      _ => enName,
    };

    lines.add(RLine.row([
      RCell(_fmtQty(qty), 0.08, TextAlign.left, false),
      RCell(displayName, 0.62, TextAlign.left, true),
      RCell(noteText, 0.30, TextAlign.left, false),
    ], fontSize: 28, botPad: 4));

    // In 'gu' or 'both' mode, add the second line.
    if (printLanguage == 'both' && guName.isNotEmpty && guName != enName) {
      lines.add(RLine.row([
        RCell('', 0.08, TextAlign.left, false),
        RCell(guName, 0.62, TextAlign.left, false),
        RCell('', 0.30, TextAlign.left, false),
      ], fontSize: 22, botPad: 4));
    } else if (printLanguage == 'gu' && guName.isEmpty) {
      // No Gujarati available — silently fell back to English; nothing to add.
    }
  }

  // Order-level note at the bottom
  if (orderNote != null && orderNote.isNotEmpty) {
    lines.add(const RLine.sep());
    lines.add(RLine.text('Note: $orderNote', fontSize: 28, bold: true, align: TextAlign.center, topPad: 4, botPad: 4));
  }

  lines.add(const RLine.gap());

  return ReceiptRenderer.renderToEscPos(lines, dotsWide: dotsWide);
}
