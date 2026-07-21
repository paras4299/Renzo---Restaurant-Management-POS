import 'package:flutter/material.dart';
import '../data/database_helper.dart';
import '../models/table_model.dart';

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

    _sections = [];
    for (final sec in sectionRows) {
      final tableRows = await db.query('tables', where: "section_id = ?", whereArgs: [sec['id']]);
      _sections.add(TableSection(
        name: sec['name'] as String,
        tables: tableRows.map((t) => TableItem(
          id: t['id'] as String,
          label: t['label'] as String,
          section: sec['name'] as String,
          status: TableStatus.values.firstWhere((e) => e.name == (t['status'] ?? 'blank')),
          itemCount: (t['item_count'] as int?) ?? 0,
          amount: ((t['amount'] as num?) ?? 0).toDouble(),
          minutesElapsed: (t['minutes_elapsed'] as int?) ?? 0,
          kotTime: t['kot_time'] as String?,
        )).toList(),
      ));
    }
    notifyListeners();
  }

  Future<void> updateTableStatus(String tableId, TableStatus status, {int itemCount = 0, double amount = 0, int minutes = 0, String? kotTime}) async {
    final db = await DatabaseHelper.database;
    await db.update('tables', {
      'status': status.name,
      'item_count': itemCount,
      'amount': amount,
      'minutes_elapsed': minutes,
      'kot_time': kotTime,
    }, where: "id = ?", whereArgs: [tableId]);

    // Update in-memory
    for (final sec in _sections) {
      for (final table in sec.tables) {
        if (table.id == tableId) {
          table.status = status;
          table.itemCount = itemCount;
          table.amount = amount;
          table.minutesElapsed = minutes;
          table.kotTime = kotTime;
        }
      }
    }
    notifyListeners();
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
      final nextSort = ((maxSort.first['m'] as int?) ?? 0) + 1;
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
      final nextSort = ((maxSort.first['m'] as int?) ?? 0) + 1;
      await db.insert('table_sections', {'id': sectionId, 'name': sectionName, 'sort_order': nextSort});
    } else {
      sectionId = sectionRows.first['id'] as String;
    }

    final existing = (await db.query('tables', where: "section_id = ?", whereArgs: [sectionId]))
        .map((t) => (t['label'] as String).trim().toLowerCase())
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
    final sortOrder = (countResult.first['cnt'] as int?) ?? 0;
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
    final sectionId = secRows.first['id'] as String;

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
