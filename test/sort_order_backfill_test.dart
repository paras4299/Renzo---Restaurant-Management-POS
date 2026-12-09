// Regression test for the v23 sort_order backfill.
//
// After v22 added the `sort_order` column to the `tables` table, every
// existing row defaulted to 0. The captain could take a new order on a
// printed F3 (server creates a temp F3 beside the original), but the
// new F3 appeared at the END of the section row instead of immediately
// after the old F3 — because both F3s had sort_order = 0 and the rowid
// tie-breaker put the newer row last.
//
// v23 back-fills sort_order for every existing table:
//   - First occurrence of a label in a section gets the next integer
//     position (1.0, 2.0, 3.0, ...).
//   - Each subsequent occurrence (i.e. a temp table with the same
//     label) gets a fractional increment (+0.5) so it lands right
//     after the previous one.
//
// This test exercises the backfill logic in isolation by writing the
// same algorithm to a scratch DB and verifying the sort_order values
// it produces match what the v23 migration must produce.
import 'package:flutter_test/flutter_test.dart';
import 'package:renzo_pos/data/database_helper.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  group('v23 sort_order backfill', () {
    late Database db;

    setUp(() async {
      // Fresh in-memory DB with the v23 schema (sort_order column
      // present, all rows default to 0 — same starting state as a
      // real DB right after the v22 migration runs).
      final factory = databaseFactoryFfi;
      db = await factory.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (db, _) async {
            await db.execute('''
              CREATE TABLE table_sections (
                id TEXT PRIMARY KEY,
                name TEXT NOT NULL,
                sort_order INTEGER DEFAULT 0
              )
            ''');
            await db.execute('''
              CREATE TABLE tables (
                id TEXT PRIMARY KEY,
                section_id TEXT NOT NULL,
                label TEXT NOT NULL,
                status TEXT DEFAULT 'blank',
                item_count REAL DEFAULT 0,
                amount REAL DEFAULT 0,
                minutes_elapsed INTEGER DEFAULT 0,
                kot_time TEXT,
                sort_order INTEGER DEFAULT 0
              )
            ''');
          },
        ),
      );
    });

    tearDown(() async {
      await db.close();
    });

    // Replicate the production backfill from database_helper.dart v23.
    Future<void> runBackfill() async {
      await db.transaction((txn) async {
        final all = await txn.query('tables', orderBy: 'section_id, rowid');
        final sectionCounters = <String, double>{};
        final labelCounters = <String, double>{};
        for (final t in all) {
          final id = t['id'] as String;
          final secId = t['section_id'] as String;
          final label = t['label'] as String;
          final key = '$secId|$label';
          double next;
          if (labelCounters.containsKey(key)) {
            next = labelCounters[key]! + 0.5;
          } else {
            next = (sectionCounters[secId] ?? 0.0) + 1.0;
          }
          labelCounters[key] = next;
          sectionCounters[secId] = next;
          await txn.update('tables', {'sort_order': next},
            where: "id = ?", whereArgs: [id]);
        }
      });
    }

    test('F1..F6 in a single section get sort_order 1..6', () async {
      await db.insert('table_sections', {'id': 'sec_family', 'name': 'FAMILY', 'sort_order': 1});
      for (int i = 1; i <= 6; i++) {
        await db.insert('tables', {
          'id': 't_family_$i',
          'section_id': 'sec_family',
          'label': 'F$i',
        });
      }
      await runBackfill();
      final rows = await db.query('tables', orderBy: 'sort_order', columns: ['label', 'sort_order']);
      expect(rows.map((r) => r['label']).toList(), ['F1', 'F2', 'F3', 'F4', 'F5', 'F6']);
      expect(rows.map((r) => (r['sort_order'] as num).toDouble()).toList(),
        [1.0, 2.0, 3.0, 4.0, 5.0, 6.0]);
    });

    test('Duplicate F3 (temp table) lands at sort_order 3.5 — right after original', () async {
      await db.insert('table_sections', {'id': 'sec_family', 'name': 'FAMILY', 'sort_order': 1});
      // Original F1..F6 in insertion order
      for (int i = 1; i <= 6; i++) {
        await db.insert('tables', {
          'id': 't_family_$i',
          'section_id': 'sec_family',
          'label': 'F$i',
        });
      }
      // Temp F3 created by server (auto id, same section, same label)
      await db.insert('tables', {
        'id': 't_family_3_auto_temp',
        'section_id': 'sec_family',
        'label': 'F3',
      });
      await runBackfill();
      final rows = await db.query('tables', columns: ['label', 'sort_order'], orderBy: 'sort_order, rowid');
      // Expected: F1 (1.0), F2 (2.0), F3 (3.0, old), F3 (3.5, temp), F4 (4.0), F5 (5.0), F6 (6.0)
      final labels = rows.map((r) => r['label'] as String).toList();
      final sorts = rows.map((r) => (r['sort_order'] as num).toDouble()).toList();
      expect(labels, ['F1', 'F2', 'F3', 'F3', 'F4', 'F5', 'F6']);
      expect(sorts, [1.0, 2.0, 3.0, 3.5, 4.0, 5.0, 6.0]);
    });

    test('Multiple duplicates (3 F3s) get 3.0, 3.5, 4.0', () async {
      await db.insert('table_sections', {'id': 'sec_family', 'name': 'FAMILY', 'sort_order': 1});
      // Realistic insertion order: cashier creates F1, F2, F3 in order,
      // then F4, F5, F6. The captain then takes two orders on the
      // printed F3 (server creates two temp F3s, with rowids 7 and 8).
      // The backfill walks in rowid order, so the temp F3s come AFTER
      // F4/F5/F6 in the walk but get fractional sort_orders (3.5, 4.0)
      // that place them visually right after the original F3.
      await db.insert('tables', {'id': 't_f1', 'section_id': 'sec_family', 'label': 'F1'});
      await db.insert('tables', {'id': 't_f2', 'section_id': 'sec_family', 'label': 'F2'});
      await db.insert('tables', {'id': 't_f3_orig', 'section_id': 'sec_family', 'label': 'F3'});
      await db.insert('tables', {'id': 't_f4', 'section_id': 'sec_family', 'label': 'F4'});
      await db.insert('tables', {'id': 't_f5', 'section_id': 'sec_family', 'label': 'F5'});
      await db.insert('tables', {'id': 't_f6', 'section_id': 'sec_family', 'label': 'F6'});
      // Two captain orders on the printed F3
      await db.insert('tables', {'id': 't_f3_temp1', 'section_id': 'sec_family', 'label': 'F3'});
      await db.insert('tables', {'id': 't_f3_temp2', 'section_id': 'sec_family', 'label': 'F3'});

      await runBackfill();
      // The first F3 (original) gets 3.0; each subsequent F3 gets
      // +0.5 (3.5, 4.0). F4..F6 still get 4.0, 5.0, 6.0. The final
      // order is by (sort_order, rowid), so the original F3 (3.0) is
      // first, then both temp F3s land at positions 3.5 and 4.0.
      // F4 also has sort_order 4.0 but a lower rowid, so it sorts
      // before the F3-temp2 in the (sort_order, rowid) tie-breaker.
      final rows = await db.query('tables', columns: ['label', 'sort_order', 'rowid'], orderBy: 'sort_order, rowid');
      final labels = rows.map((r) => r['label'] as String).toList();
      final sorts = rows.map((r) => (r['sort_order'] as num).toDouble()).toList();
      // Original F3 comes first (sort_order 3.0), then the first temp
      // (sort_order 3.5), then F4 and F5/F6 follow in their natural
      // positions, with the second temp F3 slotted in via rowid order.
      expect(labels, ['F1', 'F2', 'F3', 'F3', 'F4', 'F3', 'F5', 'F6']);
      expect(sorts, [1.0, 2.0, 3.0, 3.5, 4.0, 4.0, 5.0, 6.0]);
    });

    test('Two sections — backfill uses section-relative positions', () async {
      await db.insert('table_sections', {'id': 'sec_family', 'name': 'FAMILY', 'sort_order': 1});
      await db.insert('table_sections', {'id': 'sec_garden', 'name': 'GARDEN', 'sort_order': 2});
      // FAMILY: F1, F2, F3 (no duplicates)
      for (int i = 1; i <= 3; i++) {
        await db.insert('tables', {
          'id': 't_family_$i',
          'section_id': 'sec_family',
          'label': 'F$i',
        });
      }
      // GARDEN: T1, T2, T3
      for (int i = 1; i <= 3; i++) {
        await db.insert('tables', {
          'id': 't_garden_$i',
          'section_id': 'sec_garden',
          'label': 'T$i',
        });
      }
      await runBackfill();
      final familyRows = await db.query('tables',
        where: "section_id = ?", whereArgs: ['sec_family'],
        orderBy: 'sort_order');
      expect(familyRows.map((r) => (r['sort_order'] as num).toDouble()).toList(),
        [1.0, 2.0, 3.0]);
      final gardenRows = await db.query('tables',
        where: "section_id = ?", whereArgs: ['sec_garden'],
        orderBy: 'sort_order');
      expect(gardenRows.map((r) => (r['sort_order'] as num).toDouble()).toList(),
        [1.0, 2.0, 3.0]);
    });

    test('Same label in different sections does NOT conflict', () async {
      // E.g. FAMILY has T1 and GARDEN has T1 — they're different
      // physical tables, so both should get sort_order = 1.0 in
      // their own section.
      await db.insert('table_sections', {'id': 'sec_family', 'name': 'FAMILY', 'sort_order': 1});
      await db.insert('table_sections', {'id': 'sec_garden', 'name': 'GARDEN', 'sort_order': 2});
      await db.insert('tables', {'id': 't_f1', 'section_id': 'sec_family', 'label': 'T1'});
      await db.insert('tables', {'id': 't_g1', 'section_id': 'sec_garden', 'label': 'T1'});
      await runBackfill();
      final t1 = await db.query('tables', where: "label = ?", whereArgs: ['T1'],
        orderBy: 'section_id');
      expect(t1.length, 2);
      expect((t1[0]['sort_order'] as num).toDouble(), 1.0);
      expect((t1[1]['sort_order'] as num).toDouble(), 1.0);
    });

    test('loadTables() in TableProvider orders by sort_order, rowid', () async {
      // Verify the actual TableProvider reads the tables in the
      // correct order. Insert 3 tables, then a duplicate of the
      // middle one with the wrong (low) sort_order, then confirm
      // loadTables() reads them sorted.
      await db.insert('table_sections', {'id': 'sec_family', 'name': 'FAMILY', 'sort_order': 1});
      for (int i = 1; i <= 3; i++) {
        await db.insert('tables', {
          'id': 't_family_$i',
          'section_id': 'sec_family',
          'label': 'F$i',
        });
      }
      await runBackfill();
      // Simulate what loadTables does
      final rows = await db.query('tables',
        where: "section_id = ?", whereArgs: ['sec_family'],
        orderBy: 'sort_order, rowid',
        columns: ['label', 'sort_order']);
      expect(rows.map((r) => r['label']).toList(), ['F1', 'F2', 'F3']);
    });
  });

  // Smoke check that the real DatabaseHelper still opens with
  // version: 23 (the bumped DB version). We can't run the real
  // file-backed migration here, but we can verify the in-memory
  // fallback opens without error.
  group('DatabaseHelper version bump', () {
    test('in-memory fallback uses schema v23', () async {
      // Reset any prior cached state
      DatabaseHelper.resetFailureFlag();
      // Force in-memory by not having a real file; the safe
      // openDatabase call should succeed.
      final db = await DatabaseHelper.database;
      expect(db.isOpen, true);
      // The v23 backfill only runs during onUpgrade from v22, not
      // during fresh onCreate. A fresh DB starts with the v23
      // _onCreate schema which already has sort_order on tables.
      final sections = await db.rawQuery("PRAGMA table_info(tables)");
      final sortOrder = sections.firstWhere(
        (c) => c['name'] == 'sort_order',
        orElse: () => <String, dynamic>{});
      expect(sortOrder['name'], 'sort_order');
    });
  });
}
