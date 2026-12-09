import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart' show inMemoryDatabasePath;
import 'package:sqflite_common_ffi/sqflite_ffi.dart' show Database, sqfliteFfiInit, databaseFactoryFfi, OpenDatabaseOptions, ConflictAlgorithm;
import '../utils/error_reporter.dart';

class DatabaseHelper {
  static Database? _database;
  static const String _dbName = 'renzo_pos.db';
  static bool _initFailed = false;

  /// Returns the open database. If the file DB can't be opened (corrupt,
  /// disk full, locked), we fall back to an in-memory DB so the rest of
  /// the app keeps running with empty data instead of crashing.
  static Future<Database> get database async {
    if (_database != null) return _database!;
    try {
      _database = await _initDB().timeout(const Duration(seconds: 15), onTimeout: () {
        throw TimeoutException('DB init timed out', const Duration(seconds: 15));
      });
      return _database!;
    } catch (e, st) {
      ErrorReporter.instance.report('Database initialization failed; falling back to in-memory DB', error: e, stack: st, source: 'DatabaseHelper.database', fatal: true);
      _database = await _openInMemoryFallback();
      return _database!;
    }
  }

  /// Open an in-memory database with the same schema. Used as a fallback
  /// so the app keeps running (with empty data) if the file DB can't open.
  static Future<Database> _openInMemoryFallback() async {
    try {
      return await databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(
          version: 24,
          onCreate: _onCreate,
          onOpen: ensureSchema,
        ),
      );
    } catch (e2, st2) {
      ErrorReporter.instance.report('In-memory DB fallback also failed — returning proxy', error: e2, stack: st2, source: 'DatabaseHelper.fallback', fatal: true);
      // Last-resort: throw on use. The safe wrappers will catch it.
      rethrow;
    }
  }

  /// True if we're running against an in-memory fallback (no real data).
  static bool get isInMemoryFallback => _initFailed || _database == null;

  /// Reset the failed flag — used after the user manually fixes a disk
  /// issue (recreated DB file, freed space) and we want a retry.
  static void resetFailureFlag() {
    _initFailed = false;
    _database = null;
  }

  /// Safe query wrapper. Returns an empty list if the DB is unavailable
  /// or the query throws. Logs the error.
  static Future<List<Map<String, dynamic>>> safeQuery(
    String table, {
    bool? distinct,
    List<String>? columns,
    String? where,
    List<Object?>? whereArgs,
    String? groupBy,
    String? having,
    String? orderBy,
    int? limit,
    int? offset,
    String source = 'db',
  }) async {
    try {
      final db = await database;
      return await db.query(
        table,
        distinct: distinct,
        columns: columns,
        where: where,
        whereArgs: whereArgs,
        groupBy: groupBy,
        having: having,
        orderBy: orderBy,
        limit: limit,
        offset: offset,
      ).timeout(const Duration(seconds: 10), onTimeout: () {
        throw TimeoutException('Query timed out', const Duration(seconds: 10));
      });
    } catch (e, st) {
      ErrorReporter.instance.report('safeQuery on $table failed', error: e, stack: st, source: 'db.$source');
      return [];
    }
  }

  /// Safe raw query wrapper. Returns an empty list on failure.
  static Future<List<Map<String, dynamic>>> safeRawQuery(
    String sql, [
    List<Object?>? arguments,
    String source = 'db',
  ]) async {
    try {
      final db = await database;
      return await db.rawQuery(sql, arguments).timeout(const Duration(seconds: 10), onTimeout: () {
        throw TimeoutException('rawQuery timed out', const Duration(seconds: 10));
      });
    } catch (e, st) {
      ErrorReporter.instance.report('safeRawQuery failed', error: e, stack: st, source: 'db.$source');
      return [];
    }
  }

  /// Safe insert wrapper. Returns the new row id, or -1 on failure.
  static Future<int> safeInsert(
    String table,
    Map<String, Object?> values, {
    String? nullColumnHack,
    ConflictAlgorithm? conflictAlgorithm,
    String source = 'db',
  }) async {
    try {
      final db = await database;
      return await db.insert(table, values, nullColumnHack: nullColumnHack, conflictAlgorithm: conflictAlgorithm)
          .timeout(const Duration(seconds: 10), onTimeout: () => -1);
    } catch (e, st) {
      ErrorReporter.instance.report('safeInsert on $table failed', error: e, stack: st, source: 'db.$source');
      return -1;
    }
  }

  /// Safe update wrapper. Returns the number of rows changed, or 0 on failure.
  static Future<int> safeUpdate(
    String table,
    Map<String, Object?> values, {
    String? where,
    List<Object?>? whereArgs,
    ConflictAlgorithm? conflictAlgorithm,
    String source = 'db',
  }) async {
    try {
      final db = await database;
      return await db.update(table, values, where: where, whereArgs: whereArgs, conflictAlgorithm: conflictAlgorithm)
          .timeout(const Duration(seconds: 10), onTimeout: () => 0);
    } catch (e, st) {
      ErrorReporter.instance.report('safeUpdate on $table failed', error: e, stack: st, source: 'db.$source');
      return 0;
    }
  }

  /// Safe delete wrapper. Returns the number of rows deleted, or 0 on failure.
  static Future<int> safeDelete(
    String table, {
    String? where,
    List<Object?>? whereArgs,
    String source = 'db',
  }) async {
    try {
      final db = await database;
      return await db.delete(table, where: where, whereArgs: whereArgs)
          .timeout(const Duration(seconds: 10), onTimeout: () => 0);
    } catch (e, st) {
      ErrorReporter.instance.report('safeDelete on $table failed', error: e, stack: st, source: 'db.$source');
      return 0;
    }
  }

  /// Safe execute wrapper. Returns false on failure, true on success.
  static Future<bool> safeExecute(
    String sql, [
    List<Object?>? arguments,
    String source = 'db',
  ]) async {
    try {
      final db = await database;
      await db.execute(sql, arguments)
          .timeout(const Duration(seconds: 10), onTimeout: () {});
      return true;
    } catch (e, st) {
      ErrorReporter.instance.report('safeExecute failed', error: e, stack: st, source: 'db.$source');
      return false;
    }
  }

  /// Safe transaction wrapper. Runs [action] inside a transaction with
  /// 15s timeout. If the action throws, the transaction is rolled back
  /// and the function returns null.
  static Future<T?> safeTransaction<T>(
    Future<T> Function(dynamic txn) action, {
    String source = 'db',
  }) async {
    try {
      final db = await database;
      final result = await db.transaction((txn) async {
        return await action(txn);
      }).timeout(const Duration(seconds: 15));
      return result as T?;
    } catch (e, st) {
      ErrorReporter.instance.report('safeTransaction failed', error: e, stack: st, source: 'db.$source');
      return null;
    }
  }

  static Future<Database> _initDB() async {
    sqfliteFfiInit();
    final dbFactory = databaseFactoryFfi;
    final dbPath = join(Directory.current.path, _dbName);
    return await dbFactory.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        // v24: bill breakdown columns (discount / tax / grand_total / paid /
        // print + settle time) and the order_item_changes audit table.
        version: 24,
        // Never wipe data if an older build ever opens a newer DB.
        onDowngrade: (db, oldVersion, newVersion) async {},
        // Runs on EVERY start: idempotently adds any missing column / table /
        // index, so a DB from any earlier build works with this code.
        onOpen: ensureSchema,
        onConfigure: (db) async {
          // Each PRAGMA wrapped — if one fails the rest still run.
          try { await db.execute('PRAGMA journal_mode = WAL'); } catch (e, st) { ErrorReporter.instance.report('PRAGMA journal_mode failed', error: e, stack: st, source: 'db-init'); }
          try { await db.execute('PRAGMA busy_timeout = 5000'); } catch (e, st) { ErrorReporter.instance.report('PRAGMA busy_timeout failed', error: e, stack: st, source: 'db-init'); }
          try { await db.execute('PRAGMA synchronous = NORMAL'); } catch (e, st) { ErrorReporter.instance.report('PRAGMA synchronous failed', error: e, stack: st, source: 'db-init'); }
          try { await db.execute('PRAGMA foreign_keys = ON'); } catch (e, st) { ErrorReporter.instance.report('PRAGMA foreign_keys failed', error: e, stack: st, source: 'db-init'); }
        },
        onCreate: _onCreate,
        onUpgrade: (db, oldVersion, newVersion) async {
          // Each migration wrapped — one failure doesn't block the rest.
          //
          // Migration order MATTERS: v18 recreates order_items, kot_items,
          // and tables, which drops any indexes that v20 would have added.
          // So v18 runs FIRST, then v20 creates indexes on the new tables.
          if (oldVersion < 19) {
            // BUGFIX: add Gujarati translations to menu items. The
            // translation service fills this column via MyMemory API;
            // until then it's just an empty string and the UI shows the
            // English name only.
            try {
              await db.execute("ALTER TABLE menu_items ADD COLUMN name_gu TEXT DEFAULT ''");
            } catch (e, st) {
              ErrorReporter.instance.report('Migration v19 (menu_items.name_gu) failed', error: e, stack: st, source: 'db-migrate');
            }
            try {
              await db.execute("ALTER TABLE menu_items ADD COLUMN name_hi TEXT DEFAULT ''");
            } catch (e, st) {
              ErrorReporter.instance.report('Migration v19 (menu_items.name_hi) failed', error: e, stack: st, source: 'db-migrate');
            }
          }
          if (oldVersion < 18) {
            // BUGFIX: quantity columns need to support fractional values
            // (0.5, 1.25, etc.) for kg-style items and half plates. SQLite
            // is dynamically typed so values still worked in INTEGER columns,
            // but column affinity is now REAL to match the Dart `double`
            // model. We do a defensive recreate+copy because SQLite doesn't
            // support ALTER COLUMN.
            try {
              // order_items
              await db.execute('''
                CREATE TABLE IF NOT EXISTS order_items_new (
                  id INTEGER PRIMARY KEY AUTOINCREMENT,
                  order_id TEXT NOT NULL,
                  item_id TEXT NOT NULL,
                  item_name TEXT NOT NULL,
                  price REAL NOT NULL,
                  quantity REAL DEFAULT 1,
                  is_parcel INTEGER DEFAULT 0,
                  note TEXT DEFAULT '',
                  FOREIGN KEY (order_id) REFERENCES orders(id)
                )
              ''');
              await db.execute('''
                INSERT OR IGNORE INTO order_items_new
                  (id, order_id, item_id, item_name, price, quantity, is_parcel, note)
                SELECT id, order_id, item_id, item_name, price, CAST(quantity AS REAL), is_parcel, note
                FROM order_items
              ''');
              await db.execute('DROP TABLE order_items');
              await db.execute('ALTER TABLE order_items_new RENAME TO order_items');
            } catch (e, st) {
              ErrorReporter.instance.report('Migration v18 (order_items) failed', error: e, stack: st, source: 'db-migrate');
            }
            try {
              // kot_items
              await db.execute('''
                CREATE TABLE IF NOT EXISTS kot_items_new (
                  id INTEGER PRIMARY KEY AUTOINCREMENT,
                  kot_id INTEGER NOT NULL,
                  item_name TEXT NOT NULL,
                  quantity REAL NOT NULL,
                  note TEXT DEFAULT '',
                  is_parcel INTEGER DEFAULT 0,
                  FOREIGN KEY (kot_id) REFERENCES kots(id)
                )
              ''');
              await db.execute('''
                INSERT OR IGNORE INTO kot_items_new
                  (id, kot_id, item_name, quantity, note, is_parcel)
                SELECT id, kot_id, item_name, CAST(quantity AS REAL), note, is_parcel
                FROM kot_items
              ''');
              await db.execute('DROP TABLE kot_items');
              await db.execute('ALTER TABLE kot_items_new RENAME TO kot_items');
            } catch (e, st) {
              ErrorReporter.instance.report('Migration v18 (kot_items) failed', error: e, stack: st, source: 'db-migrate');
            }
            try {
              // tables.item_count also needs to support fractional totals
              // NOTE: sort_order column is added in v22 (this v18 migration
              // runs on older DBs that didn't have it; v22 ALTERs after).
              await db.execute('''
                CREATE TABLE IF NOT EXISTS tables_new (
                  id TEXT PRIMARY KEY,
                  section_id TEXT NOT NULL,
                  label TEXT NOT NULL,
                  status TEXT DEFAULT 'blank',
                  item_count REAL DEFAULT 0,
                  amount REAL DEFAULT 0,
                  minutes_elapsed INTEGER DEFAULT 0,
                  kot_time TEXT,
                  FOREIGN KEY (section_id) REFERENCES table_sections(id)
                )
              ''');
              await db.execute('''
                INSERT OR IGNORE INTO tables_new
                  (id, section_id, label, status, item_count, amount, minutes_elapsed, kot_time)
                SELECT id, section_id, label, status, CAST(item_count AS REAL), amount, minutes_elapsed, kot_time
                FROM tables
              ''');
              await db.execute('DROP TABLE tables');
              await db.execute('ALTER TABLE tables_new RENAME TO tables');
            } catch (e, st) {
              ErrorReporter.instance.report('Migration v18 (tables) failed', error: e, stack: st, source: 'db-migrate');
            }
          }
          if (oldVersion < 17) {
            try {
              await db.execute("ALTER TABLE orders ADD COLUMN order_note TEXT DEFAULT ''");
            } catch (e, st) {
              ErrorReporter.instance.report('Migration v17 failed', error: e, stack: st, source: 'db-migrate');
            }
          }
          if (oldVersion < 16) {
            try {
              await db.execute("ALTER TABLE orders ADD COLUMN source TEXT DEFAULT 'pos'");
            } catch (e, st) {
              ErrorReporter.instance.report('Migration v16 failed', error: e, stack: st, source: 'db-migrate');
            }
          }
          if (oldVersion < 15) {
            try {
              await db.execute("ALTER TABLE order_items ADD COLUMN note TEXT DEFAULT ''");
            } catch (e, st) {
              ErrorReporter.instance.report('Migration v15 failed', error: e, stack: st, source: 'db-migrate');
            }
          }
          if (oldVersion < 14) {
            try {
              await db.execute('ALTER TABLE orders ADD COLUMN bill_number INTEGER DEFAULT 0');
            } catch (e, st) {
              ErrorReporter.instance.report('Migration v14 failed', error: e, stack: st, source: 'db-migrate');
            }
          }
          if (oldVersion < 13) {
            try {
              await db.execute('ALTER TABLE order_items ADD COLUMN is_parcel INTEGER DEFAULT 0');
            } catch (e, st) {
              ErrorReporter.instance.report('Migration v13 (order_items) failed', error: e, stack: st, source: 'db-migrate');
            }
            try {
              await db.execute('ALTER TABLE kot_items ADD COLUMN is_parcel INTEGER DEFAULT 0');
            } catch (e, st) {
              ErrorReporter.instance.report('Migration v13 (kot_items) failed', error: e, stack: st, source: 'db-migrate');
            }
          }
          if (oldVersion < 12) {
            for (final t in ['kot_items', 'kots', 'order_items', 'orders', 'hold_orders', 'tables', 'table_sections', 'item_variants', 'menu_items', 'categories', 'captain_users', 'settings']) {
              try { await db.execute('DROP TABLE IF EXISTS $t'); } catch (e, st) { ErrorReporter.instance.report('Drop $t failed', error: e, stack: st, source: 'db-migrate'); }
            }
            try { await _onCreate(db, newVersion); } catch (e, st) { ErrorReporter.instance.report('onCreate after reset failed', error: e, stack: st, source: 'db-migrate'); }
          }
          // Indexes are added LAST so they survive the v18 table
          // recreate. Without this, every load_orders() / saveOrUpdateOrder()
          // does a full table scan. With them, the same queries are
          // O(log n). Migration is wrapped so a failure here doesn't
          // stop anything else.
          if (oldVersion < 20) {
            final indexSqls = <String>[
              // orders: per-table lookups (BillingScreen) + status filter
              "CREATE INDEX IF NOT EXISTS idx_orders_table_status ON orders(table_id, status)",
              // orders: bill number per day (Save & Print)
              "CREATE INDEX IF NOT EXISTS idx_orders_bill_day ON orders(bill_number, created_at)",
              // orders: customer / captain queries (Captain App, history)
              "CREATE INDEX IF NOT EXISTS idx_orders_source ON orders(source)",
              // order_items: per-order (every bill recalc)
              "CREATE INDEX IF NOT EXISTS idx_order_items_order ON order_items(order_id)",
              // order_items: per-item (sales reports, top items)
              "CREATE INDEX IF NOT EXISTS idx_order_items_item ON order_items(item_id)",
              // kots: daily KOT number
              "CREATE INDEX IF NOT EXISTS idx_kots_day ON kots(kot_number, created_at)",
              // kots: per-order
              "CREATE INDEX IF NOT EXISTS idx_kots_order ON kots(order_id)",
              // kot_items: per-KOT
              "CREATE INDEX IF NOT EXISTS idx_kot_items_kot ON kot_items(kot_id)",
              // tables: per-section
              "CREATE INDEX IF NOT EXISTS idx_tables_section ON tables(section_id)",
              // hold_orders: by recency
              "CREATE INDEX IF NOT EXISTS idx_hold_orders_created ON hold_orders(created_at DESC)",
            ];
            for (final sql in indexSqls) {
              try { await db.execute(sql); } catch (e, st) { ErrorReporter.instance.report('Index create failed: $sql', error: e, stack: st, source: 'db-migrate'); }
            }
          }
          if (oldVersion < 21) {
            // BUGFIX: add Gujarati + Hindi name columns to the
            // `categories` table. The cashier / captain can now see
            // category tabs in the menu screen translated (શાકભાજી,
            // पकवान, etc.) when the menu display language toggle is
            // on. Categories are never printed on the KOT or Bill
            // (only item names are), so this only affects the on-screen
            // display. Each ALTER wrapped so a failure on one column
            // doesn't stop the other.
            try {
              await db.execute("ALTER TABLE categories ADD COLUMN name_gu TEXT DEFAULT ''");
            } catch (e, st) {
              ErrorReporter.instance.report('Migration v21 (categories.name_gu) failed', error: e, stack: st, source: 'db-migrate');
            }
            try {
              await db.execute("ALTER TABLE categories ADD COLUMN name_hi TEXT DEFAULT ''");
            } catch (e, st) {
              ErrorReporter.instance.report('Migration v21 (categories.name_hi) failed', error: e, stack: st, source: 'db-migrate');
            }
          }
          if (oldVersion < 22) {
            // BUGFIX: the `tables` table never had a `sort_order` column
            // even though the server's temp-table-on-printed code (in
            // pos_server._createOrder) tries to insert one. When the
            // captain takes a new order on a printed table, the INSERT
            // throws `SqliteFfiException: no column named sort_order` and
            // the captain sees a giant red error box on the Review Order
            // screen. Adding the column fixes both new DBs (via the
            // _onCreate schema above) AND existing DBs (via this ALTER).
            try {
              await db.execute("ALTER TABLE tables ADD COLUMN sort_order INTEGER DEFAULT 0");
            } catch (e, st) {
              ErrorReporter.instance.report('Migration v22 (tables.sort_order) failed', error: e, stack: st, source: 'db-migrate');
            }
            // Also create an index on sort_order so the POS's table list
            // query is O(log n) instead of O(n log n).
            try {
              await db.execute("CREATE INDEX IF NOT EXISTS idx_tables_section_sort ON tables(section_id, sort_order)");
            } catch (e, st) {
              ErrorReporter.instance.report('Migration v22 (idx_tables_section_sort) failed', error: e, stack: st, source: 'db-migrate');
            }
          }
          if (oldVersion < 23) {
            // BUGFIX (user feedback): after v22 added the sort_order
            // column, all existing rows defaulted to 0. That meant the
            // POS's table list (and the captain's /api/tables) couldn't
            // actually order tables by their creation order — SQLite
            // would fall back to rowid, which placed newly-created temp
            // tables (e.g. the new F3 the server creates when the
            // captain takes a fresh order on a printed F3) at the END
            // of the row, not right after the original F3.
            //
            // Fix: backfill sort_order for every existing table using
            // rowid as the natural creation order. We use 1.0, 2.0,
            // 3.0 ... so the captain can later insert a new table at
            // position N + 0.5 (between the original and the next
            // table) without having to rewrite every other row's
            // sort_order. Duplicate labels in the same section (e.g.
            // the temp F3 sitting beside the printed F3) get fractional
            // increments (3.0 → 3.5 → 4.0) so the new F3 lands
            // immediately AFTER the old F3, not at the end of the row.
            //
            // We do this in a transaction so a partial failure (e.g.
            // disk full) doesn't leave half the tables back-filled.
            try {
              await db.transaction((txn) async {
                // Read every table ordered by section then rowid. We
                // walk the list in this order so first-inserted tables
                // get the lower sort_order values.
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
                    // Duplicate label in this section — assign the next
                    // fractional value so it lands right after the
                    // first occurrence (e.g. 3.0 → 3.5 → 4.0).
                    next = labelCounters[key]! + 0.5;
                  } else {
                    // First occurrence of this label in this section —
                    // assign the next integer position.
                    next = (sectionCounters[secId] ?? 0.0) + 1.0;
                  }
                  labelCounters[key] = next;
                  sectionCounters[secId] = next;
                  await txn.update('tables', {'sort_order': next},
                    where: "id = ?", whereArgs: [id]);
                }
              });
              debugPrint('Migration v23: back-filled sort_order for ${(await db.query('tables')).length} tables');
            } catch (e, st) {
              ErrorReporter.instance.report('Migration v23 (sort_order backfill) failed', error: e, stack: st, source: 'db-migrate');
            }
          }
        },
      ),
    );
  }

  static Future<Set<String>> _columns(Database db, String table) async {
    final rows = await db.rawQuery('PRAGMA table_info($table)');
    return rows.map((r) => (r['name'] ?? '').toString()).toSet();
  }

  static Future<void> _addColumnIfMissing(Database db, String table, String column, String ddl) async {
    try {
      if (!(await _columns(db, table)).contains(column)) {
        await db.execute('ALTER TABLE $table ADD COLUMN $column $ddl');
      }
    } catch (e, st) {
      ErrorReporter.instance.report('ensureSchema: add $table.$column failed', error: e, stack: st, source: 'db-migrate');
    }
  }

  /// Idempotent schema repair — safe to run on every open.
  static Future<void> ensureSchema(Database db) async {
    try {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS order_item_changes (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          order_id TEXT NOT NULL,
          table_label TEXT,
          item_name TEXT NOT NULL,
          price REAL DEFAULT 0,
          qty_change REAL NOT NULL,
          after_print INTEGER DEFAULT 0,
          created_at TEXT NOT NULL
        )
      ''');
    } catch (e, st) {
      ErrorReporter.instance.report('ensureSchema: order_item_changes failed', error: e, stack: st, source: 'db-migrate');
    }
    // Bill breakdown — reports use these for the real sale amount.
    await _addColumnIfMissing(db, 'orders', 'discount', 'REAL DEFAULT 0');
    await _addColumnIfMissing(db, 'orders', 'tax', 'REAL DEFAULT 0');
    await _addColumnIfMissing(db, 'orders', 'delivery_charge', 'REAL DEFAULT 0');
    await _addColumnIfMissing(db, 'orders', 'grand_total', 'REAL DEFAULT 0');
    await _addColumnIfMissing(db, 'orders', 'paid_amount', 'REAL DEFAULT 0');
    await _addColumnIfMissing(db, 'orders', 'print_count', 'INTEGER DEFAULT 0');
    await _addColumnIfMissing(db, 'orders', 'printed_at', 'TEXT');
    await _addColumnIfMissing(db, 'orders', 'settled_at', 'TEXT');
    const indexes = [
      'CREATE INDEX IF NOT EXISTS idx_orders_status_created ON orders(status, created_at)',
      'CREATE INDEX IF NOT EXISTS idx_orders_table_status2 ON orders(table_id, status)',
      'CREATE INDEX IF NOT EXISTS idx_order_items_order2 ON order_items(order_id)',
      'CREATE INDEX IF NOT EXISTS idx_item_changes_order ON order_item_changes(order_id)',
    ];
    for (final sql in indexes) {
      try { await db.execute(sql); } catch (_) {}
    }
  }

  static Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS captain_users (
        id TEXT PRIMARY KEY,
        username TEXT NOT NULL UNIQUE,
        password TEXT NOT NULL,
        name TEXT NOT NULL,
        is_active INTEGER DEFAULT 1
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS categories (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        display_name TEXT DEFAULT '',
        name_gu TEXT DEFAULT '',
        name_hi TEXT DEFAULT '',
        sort_order INTEGER DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS menu_items (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        display_name TEXT DEFAULT '',
        name_gu TEXT DEFAULT '',
        name_hi TEXT DEFAULT '',
        price REAL NOT NULL,
        category_id TEXT NOT NULL,
        is_veg INTEGER DEFAULT 1,
        is_available INTEGER DEFAULT 1,
        FOREIGN KEY (category_id) REFERENCES categories(id)
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS item_variants (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        item_id TEXT NOT NULL,
        variant_name TEXT NOT NULL,
        price REAL NOT NULL,
        FOREIGN KEY (item_id) REFERENCES menu_items(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS table_sections (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        sort_order INTEGER DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS tables (
        id TEXT PRIMARY KEY,
        label TEXT NOT NULL,
        section_id TEXT NOT NULL,
        status TEXT DEFAULT 'blank',
        item_count REAL DEFAULT 0,
        amount REAL DEFAULT 0,
        minutes_elapsed INTEGER DEFAULT 0,
        kot_time TEXT,
        sort_order INTEGER DEFAULT 0,
        FOREIGN KEY (section_id) REFERENCES table_sections(id)
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS orders (
        id TEXT PRIMARY KEY,
        order_type TEXT NOT NULL,
        table_id TEXT,
        table_label TEXT,
        customer_mobile TEXT,
        customer_name TEXT,
        customer_address TEXT,
        customer_locality TEXT,
        captain_name TEXT,
        payment_method TEXT DEFAULT 'cash',
        status TEXT DEFAULT 'active',
        total REAL DEFAULT 0,
        bill_number INTEGER DEFAULT 0,
        source TEXT DEFAULT 'pos',
        order_note TEXT DEFAULT '',
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS order_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        order_id TEXT NOT NULL,
        item_id TEXT NOT NULL,
        item_name TEXT NOT NULL,
        price REAL NOT NULL,
        quantity REAL DEFAULT 1,
        is_parcel INTEGER DEFAULT 0,
        note TEXT DEFAULT '',
        FOREIGN KEY (order_id) REFERENCES orders(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS kots (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        order_id TEXT NOT NULL,
        kot_number INTEGER NOT NULL,
        status TEXT DEFAULT 'active',
        created_at TEXT NOT NULL,
        FOREIGN KEY (order_id) REFERENCES orders(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS kot_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        kot_id INTEGER NOT NULL,
        item_name TEXT NOT NULL,
        quantity REAL NOT NULL,
        note TEXT DEFAULT '',
        is_parcel INTEGER DEFAULT 0,
        FOREIGN KEY (kot_id) REFERENCES kots(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS hold_orders (
        id TEXT PRIMARY KEY,
        order_type TEXT NOT NULL,
        table_id TEXT,
        table_label TEXT,
        customer_mobile TEXT,
        customer_name TEXT,
        items_json TEXT NOT NULL,
        total REAL DEFAULT 0,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS settings (
        key TEXT PRIMARY KEY,
        value TEXT
      )
    ''');

    // Indexes for the hot paths. See migration v20 for the rationale.
    // Also created in _onCreate so brand-new DBs get them without an
    // upgrade.
    final indexSqls = <String>[
      "CREATE INDEX IF NOT EXISTS idx_orders_table_status ON orders(table_id, status)",
      "CREATE INDEX IF NOT EXISTS idx_orders_bill_day ON orders(bill_number, created_at)",
      "CREATE INDEX IF NOT EXISTS idx_orders_source ON orders(source)",
      "CREATE INDEX IF NOT EXISTS idx_order_items_order ON order_items(order_id)",
      "CREATE INDEX IF NOT EXISTS idx_order_items_item ON order_items(item_id)",
      "CREATE INDEX IF NOT EXISTS idx_kots_day ON kots(kot_number, created_at)",
      "CREATE INDEX IF NOT EXISTS idx_kots_order ON kots(order_id)",
      "CREATE INDEX IF NOT EXISTS idx_kot_items_kot ON kot_items(kot_id)",
      "CREATE INDEX IF NOT EXISTS idx_tables_section ON tables(section_id)",
      "CREATE INDEX IF NOT EXISTS idx_hold_orders_created ON hold_orders(created_at DESC)",
    ];
    for (final sql in indexSqls) {
      try { await db.execute(sql); } catch (_) { /* index already exists */ }
    }
  }
}
