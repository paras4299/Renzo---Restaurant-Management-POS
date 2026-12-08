import 'package:flutter/material.dart';
import '../data/database_helper.dart';
import '../models/table_model.dart';
import '../utils/db_num.dart';

class TableProvider extends ChangeNotifier {
  List<TableSection> _sections = [];

  List<TableSection> get sections => _sections;

  Future<void> loadTables() async {
    final db = await DatabaseHelper.database;
    final sectionRows = await db.query('table_sections', orderBy: 'sort_order');

    if (sectionRows.isEmpty) {
      // No tables yet - user adds via Settings or Add Table button
      notifyListeners();
      return;
    }

    final sections = <TableSection>[];
    for (final sec in sectionRows) {
      final tableRows = [...await db.query('tables', where: "section_id = ?", whereArgs: [sec['id']])];
      // Saved order first (sort_order, if a build set it), then natural label order: T2 before T10.
      tableRows.sort((a, b) {
        final c = asInt(a['sort_order']).compareTo(asInt(b['sort_order']));
        return c != 0 ? c : _naturalCompare(asStr(a['label']), asStr(b['label']));
      });
      final tables = <TableItem>[];
      for (final t in tableRows) {
        final statusName = asStr(t['status'], 'blank');
        tables.add(TableItem(
          id: asStr(t['id']),
          label: asStr(t['label']),
          section: asStr(sec['name']),
          status: TableStatus.values.firstWhere((e) => e.name == statusName, orElse: () => TableStatus.blank),
          itemCount: asInt(t['item_count']),
          amount: asDouble(t['amount']),
          minutesElapsed: asInt(t['minutes_elapsed']),
          kotTime: t['kot_time'] as String?,
        ));
      }
      sections.add(TableSection(name: asStr(sec['name']), tables: tables));
    }
    _sections = sections;
    notifyListeners();
  }

  static int _naturalCompare(String a, String b) {
    final re = RegExp(r'(\d+)|(\D+)');
    final pa = re.allMatches(a.toLowerCase()).map((m) => m.group(0)!).toList();
    final pb = re.allMatches(b.toLowerCase()).map((m) => m.group(0)!).toList();
    for (var i = 0; i < pa.length && i < pb.length; i++) {
      final na = int.tryParse(pa[i]);
      final nb = int.tryParse(pb[i]);
      final c = (na != null && nb != null) ? na.compareTo(nb) : pa[i].compareTo(pb[i]);
      if (c != 0) return c;
    }
    return pa.length.compareTo(pb.length);
  }

  /// Updates a table's status/amount.
  ///
  /// The running timer (kot_time) is the moment the table was FIRST occupied.
  /// It is kept as-is while the table stays occupied — adding items, KOTs,
  /// printing or editing the bill never restart it from 0. It is cleared only
  /// when the table becomes blank (settled / cleared).
  Future<void> updateTableStatus(String tableId, TableStatus status, {int itemCount = 0, double amount = 0, int minutes = 0, String? kotTime}) async {
    final db = await DatabaseHelper.database;
    String? effectiveKotTime;
    if (status != TableStatus.blank) {
      final cur = await db.query('tables', columns: ['status', 'kot_time'], where: "id = ?", whereArgs: [tableId]);
      final wasOccupied = cur.isNotEmpty && asStr(cur.first['status'], 'blank') != 'blank';
      final existing = cur.isNotEmpty ? cur.first['kot_time'] as String? : null;
      if (wasOccupied && existing != null && DateTime.tryParse(existing) != null) {
        effectiveKotTime = existing; // keep counting from first order
      } else {
        effectiveKotTime = kotTime ?? DateTime.now().toIso8601String();
      }
    }
    await db.update('tables', {
      'status': status.name,
      'item_count': itemCount,
      'amount': amount,
      'minutes_elapsed': minutes,
      'kot_time': effectiveKotTime,
    }, where: "id = ?", whereArgs: [tableId]);

    // Update in-memory
    for (final sec in _sections) {
      for (final table in sec.tables) {
        if (table.id == tableId) {
          table.status = status;
          table.itemCount = itemCount;
          table.amount = amount;
          table.minutesElapsed = minutes;
          table.kotTime = effectiveKotTime;
        }
      }
    }
    notifyListeners();
  }

  /// Recomputes a table's status, item count and amount from its open orders.
  /// Use this after any change to a table's order so the table card can never
  /// show stale totals. Pass [forceStatus] to override (e.g. printed).
  Future<void> refreshTableFromOrders(String tableId, {TableStatus? forceStatus, double? amountOverride}) async {
    final db = await DatabaseHelper.database;
    final open = await db.query('orders',
        columns: ['id', 'status'], where: "table_id = ? AND status IN ('active','printed')", whereArgs: [tableId]);
    if (open.isEmpty) {
      await updateTableStatus(tableId, TableStatus.blank);
      return;
    }
    double amount = 0;
    double count = 0;
    bool hasKot = false;
    for (final o in open) {
      final items = await db.query('order_items', columns: ['price', 'quantity'], where: 'order_id = ?', whereArgs: [o['id']]);
      for (final i in items) {
        amount += asDouble(i['price']) * asDouble(i['quantity']);
        count += asDouble(i['quantity']);
      }
      if (!hasKot) {
        final k = await db.query('kots', columns: ['id'], where: 'order_id = ?', whereArgs: [o['id']], limit: 1);
        hasKot = k.isNotEmpty;
      }
    }
    if (count <= 0) {
      await updateTableStatus(tableId, TableStatus.blank);
      return;
    }
    final allPrinted = open.every((o) => asStr(o['status']) == 'printed');
    final status = forceStatus ??
        (allPrinted ? TableStatus.printed : (hasKot ? TableStatus.runningKOT : TableStatus.running));
    await updateTableStatus(tableId, status, itemCount: count.round(), amount: money(amountOverride ?? amount));
  }

  Future<void> clearTable(String tableId) async {
    await updateTableStatus(tableId, TableStatus.blank);
  }

  Future<void> addTable(String sectionName, String label) async {
    final db = await DatabaseHelper.database;
    var sectionRows = await db.query('table_sections', where: "name = ?", whereArgs: [sectionName]);
    String sectionId;
    if (sectionRows.isEmpty) {
      // Create new section
      sectionId = 'sec_${sectionName.toLowerCase().replaceAll(' ', '_')}';
      final maxSort = await db.rawQuery('SELECT MAX(sort_order) as m FROM table_sections');
      final nextSort = asInt(maxSort.first['m']) + 1;
      await db.insert('table_sections', {'id': sectionId, 'name': sectionName, 'sort_order': nextSort});
    } else {
      sectionId = sectionRows.first['id'] as String;
    }
    final id = '${sectionId}_${label.toLowerCase().replaceAll(' ', '_')}_${DateTime.now().millisecondsSinceEpoch}';
    await db.insert('tables', {'id': id, 'label': label, 'section_id': sectionId, 'status': 'blank', 'item_count': 0, 'amount': 0, 'minutes_elapsed': 0});
    await loadTables();
  }

  /// Add a range of tables to a section. [prefix] may be empty (numbers only).
  /// Adds labels prefix+from .. prefix+to, skipping any that already exist.
  /// Returns the number of tables actually added.
  Future<int> addTableRange(String sectionName, String prefix, int from, int to) async {
    final db = await DatabaseHelper.database;
    var sectionRows = await db.query('table_sections', where: "name = ?", whereArgs: [sectionName]);
    String sectionId;
    if (sectionRows.isEmpty) {
      sectionId = 'sec_${sectionName.toLowerCase().replaceAll(' ', '_')}';
      final maxSort = await db.rawQuery('SELECT MAX(sort_order) as m FROM table_sections');
      final nextSort = asInt(maxSort.first['m']) + 1;
      await db.insert('table_sections', {'id': sectionId, 'name': sectionName, 'sort_order': nextSort});
    } else {
      sectionId = sectionRows.first['id'] as String;
    }

    final existing = (await db.query('tables', where: "section_id = ?", whereArgs: [sectionId]))
        .map((t) => asStr(t['label']).trim().toLowerCase())
        .toSet();

    int added = 0;
    final start = from <= to ? from : to;
    final end = from <= to ? to : from;
    for (int n = start; n <= end; n++) {
      final label = '$prefix$n'.trim();
      if (label.isEmpty || existing.contains(label.toLowerCase())) continue;
      final id = '${sectionId}_${label.toLowerCase().replaceAll(' ', '_')}_${DateTime.now().millisecondsSinceEpoch}_$n';
      await db.insert('tables', {'id': id, 'label': label, 'section_id': sectionId, 'status': 'blank', 'item_count': 0, 'amount': 0, 'minutes_elapsed': 0});
      existing.add(label.toLowerCase());
      added++;
    }
    await loadTables();
    return added;
  }

  Future<void> addSection(String name) async {
    final db = await DatabaseHelper.database;
    final secId = 'sec_${name.toLowerCase().replaceAll(' ', '_')}_${DateTime.now().millisecondsSinceEpoch}';
    final countResult = await db.rawQuery('SELECT COUNT(*) as cnt FROM table_sections');
    final sortOrder = asInt(countResult.first['cnt']);
    await db.insert('table_sections', {'id': secId, 'name': name, 'sort_order': sortOrder});
    await loadTables();
  }

  /// Returns true if the table label already exists in the given section.
  bool labelExists(String sectionName, String label) {
    final target = label.trim().toLowerCase();
    for (final sec in _sections) {
      if (sec.name == sectionName) {
        return sec.tables.any((t) => t.label.trim().toLowerCase() == target);
      }
    }
    return false;
  }

  /// Delete a single table by id. Returns false if the table is currently
  /// running/occupied (has an active order) so the caller can warn the user.
  Future<bool> deleteTable(String tableId) async {
    TableItem? target;
    for (final sec in _sections) {
      for (final t in sec.tables) {
        if (t.id == tableId) target = t;
      }
    }
    if (target != null && target.status != TableStatus.blank) {
      return false; // occupied, don't delete
    }
    final db = await DatabaseHelper.database;
    await db.delete('tables', where: "id = ?", whereArgs: [tableId]);
    await loadTables();
    return true;
  }

  /// Delete an entire section and all of its tables. Returns false if any
  /// table in the section is currently running/occupied.
  Future<bool> deleteSection(String sectionName) async {
    final db = await DatabaseHelper.database;
    final secRows = await db.query('table_sections', where: "name = ?", whereArgs: [sectionName]);
    if (secRows.isEmpty) return true;
    final sectionId = asStr(secRows.first['id']);

    // Block deletion if any table is occupied.
    for (final sec in _sections) {
      if (sec.name == sectionName) {
        if (sec.tables.any((t) => t.status != TableStatus.blank)) {
          return false;
        }
      }
    }

    await db.delete('tables', where: "section_id = ?", whereArgs: [sectionId]);
    await db.delete('table_sections', where: "id = ?", whereArgs: [sectionId]);
    await loadTables();
    return true;
  }

}
