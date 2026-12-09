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
      // BUGFIX (user feedback): without an `orderBy`, SQLite returns
      // tables in arbitrary rowid order. The new F3 that the server
      // creates when a captain takes an order on a printed F3 has a
      // higher rowid than the original F3, so it would land at the
      // END of the section row instead of immediately AFTER the old
      // F3 (the v23 backfill assigns it sort_order = origSort + 0.5).
      // Sorting by (sort_order, rowid) makes the new F3 land at
      // position 3.5, between the old F3 (3.0) and F4 (4.0), which
      // is the layout the user wants.
      final tableRows = await db.query('tables',
        where: "section_id = ?",
        whereArgs: [sec['id']],
        orderBy: 'sort_order, rowid');
      _sections.add(TableSection(
        name: sec['name'] as String,
        tables: tableRows.map((t) => TableItem(
          id: t['id'] as String,
          label: t['label'] as String,
          section: sec['name'] as String,
          status: TableStatus.values.firstWhere((e) => e.name == (t['status'] ?? 'blank')),
          itemCount: ((t['item_count'] as num?) ?? 0).toDouble(),
          amount: ((t['amount'] as num?) ?? 0).toDouble(),
          minutesElapsed: (t['minutes_elapsed'] as int?) ?? 0,
          kotTime: t['kot_time'] as String?,
        )).toList(),
      ));
    }
    notifyListeners();
  }

  /// Update a table's status and running totals.
  ///
  /// NOTE: this method intentionally does NOT touch `kot_time` — that
  /// column tracks "how long the customer has been seated" and is
  /// managed separately by [setKotTime] / [clearKotTime]. The previous
  /// behaviour of resetting kot_time on every update was a bug: every
  /// add-items call restarted the timer to 0m, so a 30-minute order
  /// would show 0m the moment the captain added 2 more items.
  Future<void> updateTableStatus(String tableId, TableStatus status, {double itemCount = 0, double amount = 0, int minutes = 0}) async {
    final db = await DatabaseHelper.database;
    final updateData = <String, dynamic>{
      'status': status.name,
      'item_count': itemCount,
      'amount': amount,
      'minutes_elapsed': minutes,
    };
    if (status == TableStatus.blank) {
      updateData['kot_time'] = null;
    }
    await db.update('tables', updateData, where: "id = ?", whereArgs: [tableId]);

    // Update in-memory
    for (final sec in _sections) {
      for (final table in sec.tables) {
        if (table.id == tableId) {
          table.status = status;
          table.itemCount = itemCount;
          table.amount = amount;
          table.minutesElapsed = minutes;
          if (status == TableStatus.blank) {
            table.kotTime = null;
          }
          // kot_time is preserved for non-blank statuses (intentionally not touched here)
        }
      }
    }
    notifyListeners();
  }

  /// Set the table's kot_time to a specific ISO timestamp. Use this when
  /// starting a brand-new order (so the timer starts from "now") or when
  /// the bill is printed (so the timer counts from bill-print to settled).
  Future<void> setKotTime(String tableId, String isoTimestamp) async {
    final db = await DatabaseHelper.database;
    await db.update('tables', {'kot_time': isoTimestamp}, where: "id = ?", whereArgs: [tableId]);
    for (final sec in _sections) {
      for (final table in sec.tables) {
        if (table.id == tableId) {
          table.kotTime = isoTimestamp;
        }
      }
    }
    notifyListeners();
  }

  /// Clear the table's kot_time (set to NULL). Use this on settle/clear.
  Future<void> clearKotTime(String tableId) async {
    final db = await DatabaseHelper.database;
    await db.update('tables', {'kot_time': null}, where: "id = ?", whereArgs: [tableId]);
    for (final sec in _sections) {
      for (final table in sec.tables) {
        if (table.id == tableId) {
          table.kotTime = null;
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
    await db.transaction((txn) async {
      final sectionRows = await txn.query('table_sections', where: "name = ?", whereArgs: [sectionName]);
      String sectionId;
      if (sectionRows.isEmpty) {
        // Create new section
        sectionId = 'sec_${sectionName.toLowerCase().replaceAll(' ', '_')}_${DateTime.now().millisecondsSinceEpoch}';
        final maxSort = await txn.rawQuery('SELECT MAX(sort_order) as m FROM table_sections');
        final nextSort = ((maxSort.first['m'] as int?) ?? 0) + 1;
        await txn.insert('table_sections', {'id': sectionId, 'name': sectionName, 'sort_order': nextSort});
      } else {
        sectionId = sectionRows.first['id'] as String;
      }
      // BUGFIX: assign sort_order = (max in this section) + 1.0 so the
      // new table lands at the END of the section's Wrap row, not at
      // the start. Without this, all newly-added tables would default
      // to sort_order = 0 and the loadTables() ORDER BY sort_order
      // would put them at the top.
      final maxTableSort = await txn.rawQuery(
        'SELECT MAX(sort_order) as m FROM tables WHERE section_id = ?',
        [sectionId]);
      final nextTableSort = (((maxTableSort.first['m'] as num?)?.toDouble()) ?? 0.0) + 1.0;
      final id = '${sectionId}_${label.toLowerCase().replaceAll(' ', '_')}_${DateTime.now().millisecondsSinceEpoch}';
      await txn.insert('tables', {
        'id': id, 'label': label, 'section_id': sectionId,
        'status': 'blank', 'item_count': 0, 'amount': 0, 'minutes_elapsed': 0,
        'sort_order': nextTableSort,
      });
    });
    await loadTables();
  }

  /// Add a range of tables to a section. [prefix] may be empty (numbers only).
  /// Adds labels prefix+from .. prefix+to, skipping any that already exist.
  /// Returns the number of tables actually added.
  /// BUGFIX: original version did N section lookups + 2N inserts. Now wrapped
  /// in a transaction so all tables (and the section if it didn't exist)
  /// commit atomically — no orphan sections on partial failure.
  Future<int> addTableRange(String sectionName, String prefix, int from, int to) async {
    final db = await DatabaseHelper.database;
    final start = from <= to ? from : to;
    final end = from <= to ? to : from;

    int added = 0;
    await db.transaction((txn) async {
      final sectionRows = await txn.query('table_sections', where: "name = ?", whereArgs: [sectionName]);
      String sectionId;
      if (sectionRows.isEmpty) {
        sectionId = 'sec_${sectionName.toLowerCase().replaceAll(' ', '_')}_${DateTime.now().millisecondsSinceEpoch}';
        final maxSort = await txn.rawQuery('SELECT MAX(sort_order) as m FROM table_sections');
        final nextSort = ((maxSort.first['m'] as int?) ?? 0) + 1;
        await txn.insert('table_sections', {'id': sectionId, 'name': sectionName, 'sort_order': nextSort});
      } else {
        sectionId = sectionRows.first['id'] as String;
      }

      final existing = (await txn.query('tables', where: "section_id = ?", whereArgs: [sectionId]))
          .map((t) => (t['label'] as String).trim().toLowerCase())
          .toSet();

      // BUGFIX: assign each new table a sort_order of (current max + n + 1)
      // so the tables land at the END of the section's Wrap row, not at the
      // top. Without this, all newly-added tables would default to
      // sort_order = 0 and the loadTables() ORDER BY sort_order would
      // shuffle them to the front of the row.
      final maxTableSort = await txn.rawQuery(
        'SELECT MAX(sort_order) as m FROM tables WHERE section_id = ?',
        [sectionId]);
      double nextTableSort = (((maxTableSort.first['m'] as num?)?.toDouble()) ?? 0.0) + 1.0;

      final ts = DateTime.now().millisecondsSinceEpoch;
      for (int n = start; n <= end; n++) {
        final label = '$prefix$n'.trim();
        if (label.isEmpty || existing.contains(label.toLowerCase())) continue;
        final id = '${sectionId}_${label.toLowerCase().replaceAll(' ', '_')}_${ts}_$n';
        await txn.insert('tables', {
          'id': id, 'label': label, 'section_id': sectionId,
          'status': 'blank', 'item_count': 0, 'amount': 0, 'minutes_elapsed': 0,
          'sort_order': nextTableSort,
        });
        existing.add(label.toLowerCase());
        nextTableSort += 1.0;
        added++;
      }
    });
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
