import 'dart:io';
import 'dart:ui' show Offset, Rect;
import 'package:flutter/material.dart' show TextAlign;
import 'package:intl/intl.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';
import '../models/order_model.dart';
import 'db_num.dart';
import 'receipt_renderer.dart';
import 'report_data.dart';

/// What to include when printing / exporting a report.
/// The user picks these in the "Print / PDF" dialog of the Reports screen.
class ReportPrintOptions {
  bool summary = true;
  bool payments = true;
  bool takenBy = false;
  bool dayWise = false;
  bool categories = true;
  bool items = true;
  // Item columns (item name is always printed)
  bool itemQty = true;
  bool itemRate = false;
  bool itemAmount = true;
  bool groupByCategory = true;
  bool showVariants = false;
  String sortItems = 'qty'; // qty | name | amount
  Set<String> onlyCategories = {}; // empty = all categories
  bool bills = false;

  /// Preset: just "Item name + Qty" (what the kitchen / owner usually wants).
  void presetItemQty() {
    summary = false;
    payments = false;
    takenBy = false;
    dayWise = false;
    categories = false;
    items = true;
    itemQty = true;
    itemRate = false;
    itemAmount = false;
    groupByCategory = true;
    showVariants = false;
    bills = false;
  }

  /// Preset: full day-end report.
  void presetFull() {
    summary = true;
    payments = true;
    takenBy = true;
    dayWise = true;
    categories = true;
    items = true;
    itemQty = true;
    itemRate = false;
    itemAmount = true;
    groupByCategory = true;
    showVariants = false;
    bills = false;
  }
}

/// Builds the printable versions (thermal receipt + A4 PDF) of a report.
class ReportExport {
  ReportExport._();

  static final _date = DateFormat('dd MMM yyyy');
  static final _dt = DateFormat('dd MMM yyyy, hh:mm a');
  static final _time = DateFormat('hh:mm a');

  static String rangeLabel(ReportData d) => _sameDay(d.from, d.to)
      ? _date.format(d.from)
      : '${_date.format(d.from)} - ${_date.format(d.to)}';

  static bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

  static String _amt(double v) => v.toStringAsFixed(2);
  static String _amt0(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

  /// Categories (sorted) filtered by the options.
  static List<CategoryStat> _cats(ReportData d, ReportPrintOptions o) {
    final list = o.onlyCategories.isEmpty
        ? d.categories
        : d.categories.where((c) => o.onlyCategories.contains(c.name)).toList();
    return list;
  }

  static List<ItemStat> _sortItems(Iterable<ItemStat> items, ReportPrintOptions o) {
    final l = items.toList();
    switch (o.sortItems) {
      case 'name':
        l.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        break;
      case 'amount':
        l.sort((a, b) => b.amount.compareTo(a.amount));
        break;
      default:
        l.sort((a, b) {
          final c = b.qty.compareTo(a.qty);
          return c != 0 ? c : a.name.toLowerCase().compareTo(b.name.toLowerCase());
        });
    }
    return l;
  }

  // ───────────────────────────────────────────── thermal (receipt printer)

  static List<RLine> thermalLines(ReportData d, ReportPrintOptions o, {required String restaurant, int dotsWide = 576}) {
    final f = dotsWide < 500 ? 0.82 : 1.0; // 58 mm paper → smaller text
    double fs(double v) => (v * f).roundToDouble();
    final lines = <RLine>[];

    lines.add(RLine.text(restaurant.isEmpty ? 'RESTAURANT' : restaurant, fontSize: fs(32), bold: true, align: TextAlign.center, botPad: 2));
    lines.add(RLine.text(o.items && !o.summary && !o.payments && !o.categories ? 'ITEM SALES REPORT' : 'SALES REPORT',
        fontSize: fs(26), bold: true, align: TextAlign.center, botPad: 2));
    lines.add(RLine.text(rangeLabel(d), fontSize: fs(22), align: TextAlign.center, botPad: 1));
    lines.add(RLine.text('Printed: ${_dt.format(DateTime.now())}', fontSize: fs(20), align: TextAlign.center, botPad: 2));
    lines.add(const RLine.line());

    void kv(String k, String v, {bool bold = false}) {
      lines.add(RLine.row([RCell(k, 0.6), RCell(v, 0.4, TextAlign.right)], fontSize: fs(23), bold: bold, botPad: 1));
    }

    void heading(String t) {
      lines.add(RLine.text(t, fontSize: fs(24), bold: true, topPad: 6, botPad: 2));
      lines.add(const RLine.sep(botPad: 2));
    }

    if (o.summary) {
      heading('SUMMARY');
      kv('Bills', '${d.bills.length}');
      kv('Items sold', fmtQty(d.itemsSold));
      kv('Gross (items)', _amt(d.grossSales));
      if (d.totalDiscount > 0) kv('Discount', '-${_amt(d.totalDiscount)}');
      if (d.totalTax > 0) kv('Tax / GST', _amt(d.totalTax));
      kv('NET SALES', _amt(d.netSales), bold: true);
      kv('Average bill', _amt(d.avgBill));
      if (d.cancelledOrders > 0) kv('Cancelled orders', '${d.cancelledOrders}');
    }

    if (o.payments && d.byPayment.isNotEmpty) {
      heading('PAYMENT MODE');
      final e = d.byPayment.entries.toList()..sort((a, b) => b.value.amount.compareTo(a.value.amount));
      for (final p in e) {
        kv('${paymentLabel(p.key)} (${p.value.count})', _amt(p.value.amount));
      }
    }

    if (o.takenBy && d.byTakenBy.isNotEmpty) {
      heading('ORDER TAKEN BY');
      final e = d.byTakenBy.entries.toList()..sort((a, b) => b.value.amount.compareTo(a.value.amount));
      for (final p in e) {
        kv('${p.key} (${p.value.count})', _amt(p.value.amount));
      }
    }

    if (o.dayWise && d.byDay.length > 1) {
      heading('DAY-WISE');
      final keys = d.byDay.keys.toList()..sort();
      for (final k in keys) {
        final dt = DateTime.tryParse(k);
        kv('${dt == null ? k : DateFormat('dd MMM, EEE').format(dt)} (${d.byDay[k]!.count})', _amt(d.byDay[k]!.amount));
      }
    }

    final cats = _cats(d, o);
    if (o.categories && cats.isNotEmpty) {
      heading('CATEGORY-WISE');
      lines.add(RLine.row([
        const RCell('Category', 0.52, TextAlign.left, true),
        const RCell('Qty', 0.18, TextAlign.right, true),
        const RCell('Amount', 0.30, TextAlign.right, true),
      ], fontSize: fs(22), botPad: 2));
      for (final c in cats) {
        lines.add(RLine.row([
          RCell(c.name, 0.52),
          RCell(fmtQty(c.qty), 0.18, TextAlign.right),
          RCell(_amt0(c.amount), 0.30, TextAlign.right),
        ], fontSize: fs(22), botPad: 1));
      }
    }

    if (o.items && cats.isNotEmpty) {
      heading('ITEM-WISE');
      // Column widths depend on the chosen columns. Item name takes the rest.
      final cols = <(String, double, String Function(ItemStat), String Function(VariantStat))>[
        if (o.itemQty) ('Qty', 0.16, (ItemStat i) => fmtQty(i.qty), (VariantStat v) => fmtQty(v.qty)),
        if (o.itemRate) ('Rate', 0.20, (ItemStat i) => i.qty > 0 ? _amt0(i.amount / i.qty) : '-', (VariantStat v) => v.qty > 0 ? _amt0(v.amount / v.qty) : '-'),
        if (o.itemAmount) ('Amount', 0.24, (ItemStat i) => _amt0(i.amount), (VariantStat v) => _amt0(v.amount)),
      ];
      final nameW = 1.0 - cols.fold<double>(0, (s, c) => s + c.$2);
      lines.add(RLine.row([
        RCell('Item', nameW, TextAlign.left, true),
        for (final c in cols) RCell(c.$1, c.$2, TextAlign.right, true),
      ], fontSize: fs(22), botPad: 2));

      void itemRow(ItemStat it) {
        lines.add(RLine.row([
          RCell(it.name, nameW),
          for (final c in cols) RCell(c.$3(it), c.$2, TextAlign.right),
        ], fontSize: fs(23), botPad: 1));
        if (o.showVariants && (it.variants.length > 1 || (it.variants.length == 1 && it.variants.keys.first != 'regular'))) {
          for (final v in it.sortedVariants) {
            lines.add(RLine.row([
              RCell('   - ${v.name}', nameW),
              for (final c in cols) RCell(c.$4(v), c.$2, TextAlign.right),
            ], fontSize: fs(20), botPad: 1));
          }
        }
      }

      if (o.groupByCategory) {
        for (final c in cats) {
          lines.add(RLine.row([
            RCell(c.name.toUpperCase(), nameW, TextAlign.left, true),
            for (final col in cols)
              RCell(col.$1 == 'Qty' ? fmtQty(c.qty) : (col.$1 == 'Amount' ? _amt0(c.amount) : ''), col.$2, TextAlign.right, true),
          ], fontSize: fs(23), topPad: 6, botPad: 2));
          for (final it in _sortItems(c.items.values, o)) {
            itemRow(it);
          }
        }
      } else {
        for (final it in _sortItems(cats.expand((c) => c.items.values), o)) {
          itemRow(it);
        }
      }
      lines.add(const RLine.sep(botPad: 2));
      final totalQty = cats.fold<double>(0, (s, c) => s + c.qty);
      final totalAmt = cats.fold<double>(0, (s, c) => s + c.amount);
      lines.add(RLine.row([
        RCell('TOTAL', nameW, TextAlign.left, true),
        for (final c in cols)
          RCell(c.$1 == 'Qty' ? fmtQty(totalQty) : (c.$1 == 'Amount' ? _amt0(totalAmt) : ''), c.$2, TextAlign.right, true),
      ], fontSize: fs(24), botPad: 2));
    }

    if (o.bills && d.bills.isNotEmpty) {
      heading('BILLS');
      for (final b in d.bills.reversed) {
        lines.add(RLine.row([
          RCell('#${b.billNumber}', 0.18),
          RCell('${_time.format(b.createdAt)} ${b.placeLabel}', 0.52),
          RCell(_amt0(b.grandTotal), 0.30, TextAlign.right),
        ], fontSize: fs(21), botPad: 1));
      }
    }

    lines.add(const RLine.line());
    lines.add(RLine.text('*** End of report ***', fontSize: fs(20), align: TextAlign.center, topPad: 2, botPad: 4));
    lines.add(const RLine.gap());
    return lines;
  }

  // ───────────────────────────────────────────── PDF (A4)

  static Future<List<int>> pdfBytes(ReportData d, ReportPrintOptions o, {required String restaurant}) async {
    final doc = PdfDocument();
    doc.pageSettings.size = PdfPageSize.a4;
    doc.pageSettings.margins.all = 36;
    final titleFont = PdfStandardFont(PdfFontFamily.helvetica, 18, style: PdfFontStyle.bold);
    final subFont = PdfStandardFont(PdfFontFamily.helvetica, 10);
    final hFont = PdfStandardFont(PdfFontFamily.helvetica, 12, style: PdfFontStyle.bold);
    final cellFont = PdfStandardFont(PdfFontFamily.helvetica, 10);
    final boldCell = PdfStandardFont(PdfFontFamily.helvetica, 10, style: PdfFontStyle.bold);
    final grey = PdfSolidBrush(PdfColor(110, 110, 120));
    final headBrush = PdfSolidBrush(PdfColor(229, 57, 53));
    final catBrush = PdfSolidBrush(PdfColor(243, 244, 248));
    final right = PdfStringFormat(alignment: PdfTextAlignment.right, lineAlignment: PdfVerticalAlignment.middle);

    PdfPage page = doc.pages.add();
    final width = page.getClientSize().width;
    double y = 0;

    page.graphics.drawString(restaurant.isEmpty ? 'Restaurant' : restaurant, titleFont, bounds: Rect.fromLTWH(0, y, width, 24));
    y += 24;
    page.graphics.drawString('Sales Report  |  ${rangeLabel(d)}', subFont, brush: grey, bounds: Rect.fromLTWH(0, y, width, 14));
    page.graphics.drawString('Printed ${_dt.format(DateTime.now())}', subFont, brush: grey, bounds: Rect.fromLTWH(0, y, width, 14), format: PdfStringFormat(alignment: PdfTextAlignment.right));
    y += 22;
    page.graphics.drawLine(PdfPen(PdfColor(220, 222, 230)), Offset(0, y), Offset(width, y));
    y += 10;

    void section(String title) {
      if (y > page.getClientSize().height - 60) {
        page = doc.pages.add();
        y = 0;
      }
      page.graphics.drawString(title, hFont, bounds: Rect.fromLTWH(0, y, width, 18));
      y += 20;
    }

    /// Draws a table; [rows] are lists of strings; [bold] marks header-like rows.
    void table(List<String> headers, List<double> widths, List<List<String>> rows, {Set<int> boldRows = const {}, Set<int> rightCols = const {}}) {
      final grid = PdfGrid();
      grid.columns.add(count: headers.length);
      final total = widths.fold<double>(0, (s, w) => s + w);
      for (var i = 0; i < headers.length; i++) {
        grid.columns[i].width = width * widths[i] / total;
        if (rightCols.contains(i)) grid.columns[i].format = right;
      }
      grid.headers.add(1);
      final h = grid.headers[0];
      for (var i = 0; i < headers.length; i++) {
        h.cells[i].value = headers[i];
        h.cells[i].style = PdfGridCellStyle(font: boldCell, backgroundBrush: headBrush, textBrush: PdfBrushes.white);
        if (rightCols.contains(i)) h.cells[i].stringFormat = right;
      }
      for (var r = 0; r < rows.length; r++) {
        final row = grid.rows.add();
        for (var i = 0; i < headers.length; i++) {
          row.cells[i].value = i < rows[r].length ? rows[r][i] : '';
          if (rightCols.contains(i)) row.cells[i].stringFormat = right;
        }
        if (boldRows.contains(r)) {
          row.style = PdfGridRowStyle(font: boldCell, backgroundBrush: catBrush);
        }
      }
      grid.style = PdfGridStyle(font: cellFont, cellPadding: PdfPaddings(left: 5, right: 5, top: 3, bottom: 3));
      final res = grid.draw(page: page, bounds: Rect.fromLTWH(0, y, width, 0));
      if (res != null) {
        page = res.page;
        y = res.bounds.bottom + 14;
      }
    }

    if (o.summary) {
      section('Summary');
      table(['Particular', 'Value'], [3, 2], [
        ['Bills', '${d.bills.length}'],
        ['Items sold', fmtQty(d.itemsSold)],
        ['Gross sales (items)', 'Rs. ${_amt(d.grossSales)}'],
        if (d.totalDiscount > 0) ['Discount', '- Rs. ${_amt(d.totalDiscount)}'],
        if (d.totalTax > 0) ['Tax / GST', 'Rs. ${_amt(d.totalTax)}'],
        ['Net sales', 'Rs. ${_amt(d.netSales)}'],
        ['Average bill', 'Rs. ${_amt(d.avgBill)}'],
        if (d.cancelledOrders > 0) ['Cancelled orders', '${d.cancelledOrders}'],
      ], rightCols: {1});
    }

    if (o.payments && d.byPayment.isNotEmpty) {
      section('Payment mode');
      final e = d.byPayment.entries.toList()..sort((a, b) => b.value.amount.compareTo(a.value.amount));
      table(['Mode', 'Bills', 'Amount'], [3, 1, 2],
          [for (final p in e) [paymentLabel(p.key), '${p.value.count}', _amt(p.value.amount)]], rightCols: {1, 2});
    }

    if (o.takenBy && d.byTakenBy.isNotEmpty) {
      section('Order taken by');
      final e = d.byTakenBy.entries.toList()..sort((a, b) => b.value.amount.compareTo(a.value.amount));
      table(['Taken by', 'Bills', 'Amount'], [3, 1, 2],
          [for (final p in e) [p.key, '${p.value.count}', _amt(p.value.amount)]], rightCols: {1, 2});
    }

    if (o.dayWise && d.byDay.length > 1) {
      section('Day-wise sales');
      final keys = d.byDay.keys.toList()..sort();
      table(['Date', 'Bills', 'Amount'], [3, 1, 2], [
        for (final k in keys)
          [DateTime.tryParse(k) == null ? k : DateFormat('dd MMM yyyy, EEE').format(DateTime.parse(k)), '${d.byDay[k]!.count}', _amt(d.byDay[k]!.amount)],
      ], rightCols: {1, 2});
    }

    final cats = _cats(d, o);
    if (o.categories && cats.isNotEmpty) {
      section('Category-wise sales');
      final grand = d.categories.fold<double>(0, (s, c) => s + c.amount);
      table(['Category', 'Qty', 'Bills', 'Amount', 'Share'], [4, 1.2, 1.2, 2, 1.2], [
        for (final c in cats)
          [c.name, fmtQty(c.qty), '${c.bills.length}', _amt(c.amount), grand > 0 ? '${(c.amount / grand * 100).toStringAsFixed(1)}%' : '-'],
      ], rightCols: {1, 2, 3, 4});
    }

    if (o.items && cats.isNotEmpty) {
      section('Item-wise sales');
      final headers = <String>['Item', if (o.itemQty) 'Qty', if (o.itemRate) 'Avg rate', if (o.itemAmount) 'Amount'];
      final widths = <double>[5, if (o.itemQty) 1.3, if (o.itemRate) 1.6, if (o.itemAmount) 2];
      final rows = <List<String>>[];
      final bold = <int>{};
      List<String> cellsFor(String name, double qty, double amount) => [
            name,
            if (o.itemQty) fmtQty(qty),
            if (o.itemRate) qty > 0 ? _amt(amount / qty) : '-',
            if (o.itemAmount) _amt(amount),
          ];
      void addItem(ItemStat it) {
        rows.add(cellsFor(it.name, it.qty, it.amount));
        if (o.showVariants && (it.variants.length > 1 || (it.variants.length == 1 && it.variants.keys.first != 'regular'))) {
          for (final v in it.sortedVariants) {
            rows.add(cellsFor('      ${v.name}', v.qty, v.amount));
          }
        }
      }

      if (o.groupByCategory) {
        for (final c in cats) {
          bold.add(rows.length);
          rows.add(cellsFor(c.name.toUpperCase(), c.qty, c.amount));
          for (final it in _sortItems(c.items.values, o)) {
            addItem(it);
          }
        }
      } else {
        for (final it in _sortItems(cats.expand((c) => c.items.values), o)) {
          addItem(it);
        }
      }
      bold.add(rows.length);
      rows.add(cellsFor('TOTAL', cats.fold<double>(0, (s, c) => s + c.qty), cats.fold<double>(0, (s, c) => s + c.amount)));
      table(headers, widths, rows, boldRows: bold, rightCols: {for (var i = 1; i < headers.length; i++) i});
    }

    if (o.bills && d.bills.isNotEmpty) {
      section('Bills');
      table(['Bill', 'Time', 'Order', 'Payment', 'Amount'], [1, 2, 2.5, 1.5, 1.6], [
        for (final b in d.bills.reversed)
          ['#${b.billNumber}', _dt.format(b.createdAt), b.placeLabel, paymentLabel(b.payment), _amt(b.grandTotal)],
      ], rightCols: {4});
    }

    final bytes = await doc.save();
    doc.dispose();
    return bytes;
  }

  /// Writes the PDF to [path] (adds .pdf if missing) and opens it.
  static Future<String> savePdf(List<int> bytes, String path, {bool open = true}) async {
    final p = path.toLowerCase().endsWith('.pdf') ? path : '$path.pdf';
    await File(p).writeAsBytes(bytes, flush: true);
    if (open && Platform.isWindows) {
      try {
        await Process.run('cmd', ['/c', 'start', '', p], runInShell: false);
      } catch (_) {}
    }
    return p;
  }
}
