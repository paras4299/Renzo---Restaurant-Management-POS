import 'dart:io';
import 'package:path/path.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class DatabaseHelper {
  static Database? _database;
  static const String _dbName = 'renzo_pos.db';

  static Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB();
    return _database!;
  }

  static Future<Database> _initDB() async {
    sqfliteFfiInit();
    final dbFactory = databaseFactoryFfi;
    final dbPath = join(Directory.current.path, _dbName);
    return await dbFactory.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        // v24: bill totals/print tracking columns + order_item_changes audit.
        // Kept above every previously shipped build (latest live DB was v23) so
        // an existing restaurant DB opens as an upgrade, never a downgrade.
        version: 24,
        onCreate: _onCreate,
        // Never wipe data if an older build ever opens a newer DB.
        onDowngrade: (db, oldVersion, newVersion) async {},
        // Runs on every start: idempotently adds any missing column/table/index
        // so a DB created by ANY earlier or later build works with this code.
        onOpen: ensureSchema,
        onUpgrade: (db, oldVersion, newVersion) async {
          // Migration to v17: add order_note column to orders
          if (oldVersion < 17) {
            try {
              await db.execute("ALTER TABLE orders ADD COLUMN order_note TEXT DEFAULT ''");
            } catch (_) {}
          }
          // Migration to v16: add source column to orders
          if (oldVersion < 16) {
            try {
              await db.execute("ALTER TABLE orders ADD COLUMN source TEXT DEFAULT 'pos'");
            } catch (_) {}
          }
          // Migration to v15: add per-item note to order_items
          if (oldVersion < 15) {
            try {
              await db.execute("ALTER TABLE order_items ADD COLUMN note TEXT DEFAULT ''");
            } catch (_) {}
          }
          // Migration from v13 to v14: add bill_number to orders
          if (oldVersion < 14) {
            try {
              await db.execute('ALTER TABLE orders ADD COLUMN bill_number INTEGER DEFAULT 0');
            } catch (_) {}
          }
          // Migration from v12 to v13: add is_parcel columns (preserve data)
          if (oldVersion < 13) {
            try {
              await db.execute('ALTER TABLE order_items ADD COLUMN is_parcel INTEGER DEFAULT 0');
            } catch (_) {}
            try {
              await db.execute('ALTER TABLE kot_items ADD COLUMN is_parcel INTEGER DEFAULT 0');
            } catch (_) {}
          }
          // For older versions (< 12), full reset
          if (oldVersion < 12) {
            await db.execute('DROP TABLE IF EXISTS kot_items');
            await db.execute('DROP TABLE IF EXISTS kots');
            await db.execute('DROP TABLE IF EXISTS order_items');
            await db.execute('DROP TABLE IF EXISTS orders');
            await db.execute('DROP TABLE IF EXISTS hold_orders');
            await db.execute('DROP TABLE IF EXISTS tables');
            await db.execute('DROP TABLE IF EXISTS table_sections');
            await db.execute('DROP TABLE IF EXISTS item_variants');
            await db.execute('DROP TABLE IF EXISTS menu_items');
            await db.execute('DROP TABLE IF EXISTS categories');
            await db.execute('DROP TABLE IF EXISTS captain_users');
            await db.execute('DROP TABLE IF EXISTS settings');
            await _onCreate(db, newVersion);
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
      final cols = await _columns(db, table);
      if (!cols.contains(column)) {
        await db.execute('ALTER TABLE $table ADD COLUMN $column $ddl');
      }
    } catch (e) {
      // Never block app start because of a migration detail.
      // ignore: avoid_print
      print('ensureSchema: could not add $table.$column: $e');
    }
  }

  /// Idempotent schema repair. Safe to run on every open.
  static Future<void> ensureSchema(Database db) async {
    // Make sure every base table exists (CREATE IF NOT EXISTS).
    await _onCreate(db, 24);

    // Columns that older or newer builds may or may not have.
    await _addColumnIfMissing(db, 'categories', 'display_name', "TEXT DEFAULT ''");
    await _addColumnIfMissing(db, 'categories', 'sort_order', 'INTEGER DEFAULT 0');
    await _addColumnIfMissing(db, 'menu_items', 'display_name', "TEXT DEFAULT ''");
    await _addColumnIfMissing(db, 'tables', 'kot_time', 'TEXT');
    await _addColumnIfMissing(db, 'tables', 'minutes_elapsed', 'INTEGER DEFAULT 0');
    await _addColumnIfMissing(db, 'tables', 'sort_order', 'INTEGER DEFAULT 0');
    await _addColumnIfMissing(db, 'orders', 'bill_number', 'INTEGER DEFAULT 0');
    await _addColumnIfMissing(db, 'orders', 'source', "TEXT DEFAULT 'pos'");
    await _addColumnIfMissing(db, 'orders', 'order_note', "TEXT DEFAULT ''");
    await _addColumnIfMissing(db, 'orders', 'captain_name', 'TEXT');
    await _addColumnIfMissing(db, 'orders', 'customer_address', 'TEXT');
    await _addColumnIfMissing(db, 'orders', 'customer_locality', 'TEXT');
    // v24 — billing breakdown + print tracking (used by reports)
    await _addColumnIfMissing(db, 'orders', 'discount', 'REAL DEFAULT 0');
    await _addColumnIfMissing(db, 'orders', 'tax', 'REAL DEFAULT 0');
    await _addColumnIfMissing(db, 'orders', 'delivery_charge', 'REAL DEFAULT 0');
    await _addColumnIfMissing(db, 'orders', 'grand_total', 'REAL DEFAULT 0');
    await _addColumnIfMissing(db, 'orders', 'paid_amount', 'REAL DEFAULT 0');
    await _addColumnIfMissing(db, 'orders', 'print_count', 'INTEGER DEFAULT 0');
    await _addColumnIfMissing(db, 'orders', 'printed_at', 'TEXT');
    await _addColumnIfMissing(db, 'orders', 'settled_at', 'TEXT');
    await _addColumnIfMissing(db, 'order_items', 'is_parcel', 'INTEGER DEFAULT 0');
    await _addColumnIfMissing(db, 'order_items', 'note', "TEXT DEFAULT ''");
    await _addColumnIfMissing(db, 'kot_items', 'is_parcel', 'INTEGER DEFAULT 0');
    await _addColumnIfMissing(db, 'kot_items', 'note', "TEXT DEFAULT ''");

    // Indexes (cheap, IF NOT EXISTS) — keep reports & 3s home refresh fast.
    const indexes = [
      'CREATE INDEX IF NOT EXISTS idx_orders_table_status ON orders(table_id, status)',
      'CREATE INDEX IF NOT EXISTS idx_orders_status_created ON orders(status, created_at)',
      'CREATE INDEX IF NOT EXISTS idx_order_items_order ON order_items(order_id)',
      'CREATE INDEX IF NOT EXISTS idx_order_items_item ON order_items(item_id)',
      'CREATE INDEX IF NOT EXISTS idx_kots_order ON kots(order_id)',
      'CREATE INDEX IF NOT EXISTS idx_kot_items_kot ON kot_items(kot_id)',
      'CREATE INDEX IF NOT EXISTS idx_item_changes_order ON order_item_changes(order_id)',
    ];
    for (final sql in indexes) {
      try { await db.execute(sql); } catch (_) {}
    }
  }

  static Future<void> _onCreate(Database db, int version) async {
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
        sort_order INTEGER DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS menu_items (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        display_name TEXT DEFAULT '',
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
        item_count INTEGER DEFAULT 0,
        amount REAL DEFAULT 0,
        minutes_elapsed INTEGER DEFAULT 0,
        kot_time TEXT,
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
        FOREIGN KEY (order_id) REFERENCES orders(id)
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS kots (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        order_id TEXT NOT NULL,
        kot_number INTEGER NOT NULL,
        status TEXT DEFAULT 'active',
        created_at TEXT NOT NULL,
        FOREIGN KEY (order_id) REFERENCES orders(id)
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
        FOREIGN KEY (kot_id) REFERENCES kots(id)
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
  }
}
