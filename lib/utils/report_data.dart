import '../data/database_helper.dart';
import '../models/order_model.dart';
import 'db_num.dart';

/// Sales of one variant (e.g. "Full", "Half", "9 inch") of an item.
class VariantStat {
  final String name;
  double qty = 0;
  double amount = 0;
  VariantStat(this.name);
}

/// Sales of one menu item (all its variants together).
class ItemStat {
  final String name;
  final String category;
  double qty = 0;
  double amount = 0;
  final Map<String, VariantStat> variants = {};
  final Set<String> bills = {};
  ItemStat(this.name, this.category);

  List<VariantStat> get sortedVariants =>
      variants.values.toList()..sort((a, b) => b.qty.compareTo(a.qty));
}

/// Sales of one category (e.g. Pizza) with its items.
class CategoryStat {
  final String name;
  final int sort;
  double qty = 0;
  double amount = 0;
  final Map<String, ItemStat> items = {};
  final Set<String> bills = {};
  CategoryStat(this.name, this.sort);

  List<ItemStat> get sortedItems => items.values.toList()
    ..sort((a, b) {
      final c = b.qty.compareTo(a.qty);
      return c != 0 ? c : b.amount.compareTo(a.amount);
    });
}

class BillLine {
  final String name;
  final double qty;
  final double price;
  final bool isParcel;
  final String note;
  const BillLine(this.name, this.qty, this.price, this.isParcel, this.note);
  double get amount => qty * price;
}

class BillRow {
  final String id;
  final int billNumber;
  final DateTime createdAt;
  final DateTime? settledAt;
  final OrderType type;
  final String? tableLabel;
  final String payment;
  final double subtotal;
  final double discount;
  final double tax;
  final double delivery;
  final double grandTotal;
  final String customerName;
  final String customerMobile;
  final String captainName;
  final String source;
  final int printCount;
  final double paidAmount;
  final List<BillLine> lines;
  int editsAfterPrint = 0;

  BillRow({
    required this.id,
    required this.billNumber,
    required this.createdAt,
    required this.settledAt,
    required this.type,
    required this.tableLabel,
    required this.payment,
    required this.subtotal,
    required this.discount,
    required this.tax,
    required this.delivery,
    required this.grandTotal,
    required this.customerName,
    required this.customerMobile,
    required this.captainName,
    required this.source,
    required this.printCount,
    required this.lines,
    this.paidAmount = 0,
  });

  /// "POS" for counter orders, otherwise the captain's name.
  String get takenBy {
    if (source == 'captain') return captainName.isNotEmpty ? captainName : 'Captain app';
    return captainName.isNotEmpty ? captainName : 'POS (counter)';
  }

  double get itemCount => lines.fold(0, (s, l) => s + l.qty);

  String get placeLabel => switch (type) {
        OrderType.dineIn => (tableLabel?.isNotEmpty ?? false) ? 'Table $tableLabel' : 'Dine In',
        OrderType.pickUp => 'Pick Up',
        OrderType.delivery => 'Delivery',
      };
}

class SummaryStat {
  int count = 0;
  double amount = 0;
}

class ItemChange {
  final String itemName;
  final double qtyChange;
  final double price;
  final bool afterPrint;
  final DateTime at;
  const ItemChange(this.itemName, this.qtyChange, this.price, this.afterPrint, this.at);
}

class ReportData {
  final DateTime from;
  final DateTime to;
  final List<BillRow> bills;
  final List<CategoryStat> categories; // sorted by amount desc
  final Map<String, SummaryStat> byPayment;
  final Map<OrderType, SummaryStat> byType;
  final List<double> byHour; // 24 buckets, net sales
  final Map<String, SummaryStat> byTakenBy; // POS / each captain
  final Map<String, SummaryStat> byDay; // yyyy-MM-dd → sales
  final int kotCount;
  final int cancelledOrders;
  final int billsEditedAfterPrint;
  final double removedAfterPrintAmount;

  ReportData({
    required this.from,
    required this.to,
    required this.bills,
    required this.categories,
    required this.byPayment,
    required this.byType,
    required this.byHour,
    required this.byTakenBy,
    required this.byDay,
    required this.kotCount,
    required this.cancelledOrders,
    required this.billsEditedAfterPrint,
    required this.removedAfterPrintAmount,
  });

  double get netSales => bills.fold(0, (s, b) => s + b.grandTotal);
  double get grossSales => bills.fold(0, (s, b) => s + b.subtotal);
  double get totalDiscount => bills.fold(0, (s, b) => s + b.discount);
  double get totalTax => bills.fold(0, (s, b) => s + b.tax);
  double get itemsSold => bills.fold(0, (s, b) => s + b.itemCount);
  double get avgBill => bills.isEmpty ? 0 : netSales / bills.length;

  List<ItemStat> get allItems {
    final list = <ItemStat>[];
    for (final c in categories) {
      list.addAll(c.items.values);
    }
    list.sort((a, b) {
      final c = b.qty.compareTo(a.qty);
      return c != 0 ? c : b.amount.compareTo(a.amount);
    });
    return list;
  }
}

/// Maps whatever is stored in order_items (item_id + item_name) back to the
/// current menu item and its category.
///
/// Why this is needed: variant lines are saved with ids like
/// `<itemId>_full` or `<itemId>_9_inch`, and items that were deleted /
/// re-imported get new ids. A plain JOIN on menu_items.id therefore puts
/// thousands of lines into "Uncategorized". This resolver tries, in order:
/// exact id → id prefix (variant) → exact name → name without "(variant)".
class MenuResolver {
  final Map<String, ({String name, String categoryId})> _items = {};
  final Map<String, String> _byName = {}; // lower name -> item id
  final Map<String, ({String name, int sort})> _cats = {};

  static const otherCategory = 'Other / Deleted items';

  static Future<MenuResolver> load() async {
    final db = await DatabaseHelper.database;
    final r = MenuResolver();
    for (final c in await db.query('categories')) {
      r._cats[asStr(c['id'])] = (name: asStr(c['name']), sort: asInt(c['sort_order']));
    }
    for (final m in await db.query('menu_items', columns: ['id', 'name', 'category_id'])) {
      final id = asStr(m['id']);
      final name = asStr(m['name']).trim();
      r._items[id] = (name: name, categoryId: asStr(m['category_id']));
      r._byName.putIfAbsent(name.toLowerCase(), () => id);
    }
    return r;
  }

  static final _variantRe = RegExp(r'^(.*?)\s*\(([^()]*)\)\s*$');

  /// Returns (category name, category sort, base item name, variant name or '').
  ({String category, int sort, String item, String variant}) resolve(String itemId, String itemName) {
    final cleanName = itemName.trim();
    final m = _variantRe.firstMatch(cleanName);
    final baseFromName = m != null ? m.group(1)!.trim() : cleanName;
    final variantFromName = m != null ? m.group(2)!.trim() : '';

    String? id;
    String variant = variantFromName;
    if (_items.containsKey(itemId)) {
      id = itemId;
    } else if (itemId.contains('_')) {
      // Variant ids: "<menuId>_<variant_name>". Try longest matching prefix.
      final parts = itemId.split('_');
      for (var k = parts.length - 1; k >= 1; k--) {
        final prefix = parts.sublist(0, k).join('_');
        if (_items.containsKey(prefix)) {
          id = prefix;
          if (variant.isEmpty) {
            variant = parts.sublist(k).join(' ').trim();
            if (variant.isNotEmpty) variant = variant[0].toUpperCase() + variant.substring(1);
          }
          break;
        }
      }
    }
    id ??= _byName[cleanName.toLowerCase()];
    if (id == null && baseFromName != cleanName) id = _byName[baseFromName.toLowerCase()];

    if (id == null) {
      return (category: otherCategory, sort: 1 << 30, item: baseFromName, variant: variantFromName);
    }
    final item = _items[id]!;
    final cat = _cats[item.categoryId];
    // If the stored name had no "(variant)" but equals the full menu name, it's the base item.
    if (variantFromName.isEmpty && cleanName.toLowerCase() == item.name.toLowerCase()) variant = '';
    return (
      category: cat?.name ?? otherCategory,
      sort: cat?.sort ?? (1 << 30),
      item: item.name,
      variant: variant,
    );
  }
}

class ReportLoader {
  static String _d(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// Loads all settled bills whose bill date is between [from] and [to] (both inclusive days).
  static Future<ReportData> load(DateTime from, DateTime to) async {
    final db = await DatabaseHelper.database;
    final fromS = _d(from);
    final toS = _d(to.add(const Duration(days: 1)));
    final resolver = await MenuResolver.load();

    final orderRows = await db.query('orders',
        where: "status = 'completed' AND created_at >= ? AND created_at < ?",
        whereArgs: [fromS, toS],
        orderBy: 'created_at DESC');

    final itemRows = await db.rawQuery('''
      SELECT oi.order_id, oi.item_id, oi.item_name, oi.price, oi.quantity, oi.is_parcel, oi.note
      FROM order_items oi JOIN orders o ON o.id = oi.order_id
      WHERE o.status = 'completed' AND o.created_at >= ? AND o.created_at < ?
      ORDER BY oi.id
    ''', [fromS, toS]);

    final linesByOrder = <String, List<Map<String, Object?>>>{};
    for (final r in itemRows) {
      linesByOrder.putIfAbsent(asStr(r['order_id']), () => []).add(r);
    }

    final bills = <BillRow>[];
    final cats = <String, CategoryStat>{};
    final byPayment = <String, SummaryStat>{};
    final byType = <OrderType, SummaryStat>{};
    final byHour = List<double>.filled(24, 0);
    final byTakenBy = <String, SummaryStat>{};
    final byDay = <String, SummaryStat>{};

    for (final o in orderRows) {
      final id = asStr(o['id']);
      final rows = linesByOrder[id] ?? const [];
      final lines = <BillLine>[];
      double subtotal = 0;
      for (final r in rows) {
        final qty = asDouble(r['quantity'], 1);
        final price = asDouble(r['price']);
        if (qty <= 0) continue;
        final name = asStr(r['item_name']);
        lines.add(BillLine(name, qty, price, asInt(r['is_parcel']) == 1, asStr(r['note'])));
        subtotal += qty * price;

        final res = resolver.resolve(asStr(r['item_id']), name);
        final cat = cats.putIfAbsent(res.category, () => CategoryStat(res.category, res.sort));
        cat.qty += qty;
        cat.amount += qty * price;
        cat.bills.add(id);
        final item = cat.items.putIfAbsent(res.item.toLowerCase(), () => ItemStat(res.item, res.category));
        item.qty += qty;
        item.amount += qty * price;
        item.bills.add(id);
        final vName = res.variant.isEmpty ? 'Regular' : res.variant;
        final v = item.variants.putIfAbsent(vName.toLowerCase(), () => VariantStat(vName));
        v.qty += qty;
        v.amount += qty * price;
      }
      subtotal = money(subtotal);
      final storedTotal = asDouble(o['total']);
      var grand = asDouble(o['grand_total']);
      if (grand <= 0) grand = storedTotal > 0 ? storedTotal : subtotal;
      final created = DateTime.tryParse(asStr(o['created_at'])) ?? DateTime.now();
      final bill = BillRow(
        id: id,
        billNumber: asInt(o['bill_number']),
        createdAt: created,
        settledAt: DateTime.tryParse(asStr(o['settled_at'])),
        type: parseOrderType(o['order_type']),
        tableLabel: o['table_label'] as String?,
        payment: asStr(o['payment_method'], 'cash'),
        subtotal: subtotal > 0 ? subtotal : storedTotal,
        discount: asDouble(o['discount']),
        tax: asDouble(o['tax']),
        delivery: asDouble(o['delivery_charge']),
        grandTotal: money(grand),
        customerName: asStr(o['customer_name']),
        customerMobile: asStr(o['customer_mobile']),
        captainName: asStr(o['captain_name']),
        source: asStr(o['source'], 'pos'),
        printCount: asInt(o['print_count']),
        lines: lines,
        paidAmount: asDouble(o['paid_amount']),
      );
      bills.add(bill);

      final p = byPayment.putIfAbsent(bill.payment.toLowerCase(), () => SummaryStat());
      p.count++;
      p.amount += bill.grandTotal;
      final t = byType.putIfAbsent(bill.type, () => SummaryStat());
      t.count++;
      t.amount += bill.grandTotal;
      byHour[created.hour] += bill.grandTotal;
      final c = byTakenBy.putIfAbsent(bill.takenBy, () => SummaryStat());
      c.count++;
      c.amount += bill.grandTotal;
      final d = byDay.putIfAbsent(_d(created), () => SummaryStat());
      d.count++;
      d.amount += bill.grandTotal;
    }

    // Edits after the bill was printed (audit trail).
    int editedBills = 0;
    double removedAfterPrint = 0;
    try {
      final changes = await db.rawQuery('''
        SELECT c.order_id, c.qty_change, c.price FROM order_item_changes c
        JOIN orders o ON o.id = c.order_id
        WHERE c.after_print = 1 AND o.status = 'completed' AND o.created_at >= ? AND o.created_at < ?
      ''', [fromS, toS]);
      final edited = <String, int>{};
      for (final c in changes) {
        final oid = asStr(c['order_id']);
        edited[oid] = (edited[oid] ?? 0) + 1;
        final q = asDouble(c['qty_change']);
        if (q < 0) removedAfterPrint += -q * asDouble(c['price']);
      }
      editedBills = edited.length;
      for (final b in bills) {
        b.editsAfterPrint = edited[b.id] ?? 0;
      }
    } catch (_) {}

    final kot = await db.rawQuery(
      "SELECT COUNT(*) AS c FROM kots WHERE created_at >= ? AND created_at < ? AND (status IS NULL OR status != 'cancelled')",
      [fromS, toS],
    );
    final cancelled = await db.rawQuery(
      "SELECT COUNT(*) AS c FROM orders WHERE status = 'cancelled' AND created_at >= ? AND created_at < ?",
      [fromS, toS],
    );

    final catList = cats.values.toList()..sort((a, b) => b.amount.compareTo(a.amount));
    return ReportData(
      from: from,
      to: to,
      bills: bills,
      categories: catList,
      byPayment: byPayment,
      byType: byType,
      byHour: byHour,
      byTakenBy: byTakenBy,
      byDay: byDay,
      kotCount: asInt(kot.first['c']),
      cancelledOrders: asInt(cancelled.first['c']),
      billsEditedAfterPrint: editedBills,
      removedAfterPrintAmount: money(removedAfterPrint),
    );
  }

  /// Item add/remove history of one bill.
  static Future<List<ItemChange>> changesFor(String orderId) async {
    final db = await DatabaseHelper.database;
    try {
      final rows = await db.query('order_item_changes', where: 'order_id = ?', whereArgs: [orderId], orderBy: 'id');
      return rows
          .map((r) => ItemChange(
                asStr(r['item_name']),
                asDouble(r['qty_change']),
                asDouble(r['price']),
                asInt(r['after_print']) == 1,
                DateTime.tryParse(asStr(r['created_at'])) ?? DateTime.now(),
              ))
          .toList();
    } catch (_) {
      return const [];
    }
  }
}
