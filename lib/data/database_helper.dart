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
        version: 17,
        onCreate: _onCreate,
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
        quantity INTEGER DEFAULT 1,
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
        quantity INTEGER NOT NULL,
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
