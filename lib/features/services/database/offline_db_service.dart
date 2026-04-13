import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';

class DatabaseService {
  static Database? _db;

  static Future<Database> get database async {
    if (_db != null) return _db!;
    _db = await _initDB();
    return _db!;
  }

  static Future<Database> _initDB() async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, 'agap.db');

    return await openDatabase(
      path,
      version: 2,
      onCreate: _createDB,
      onUpgrade: _upgradeDB,
    );
  }

  // create tables for alerts, received alerts, and devices
  static Future<void> _createDB(Database db, int version) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS alerts (
        id TEXT PRIMARY KEY,
        type TEXT NOT NULL,
        timestamp INTEGER NOT NULL,
        senderId TEXT NOT NULL,
        ttl INTEGER DEFAULT 5,
        uploaded INTEGER DEFAULT 0
      )
    ''');
    
    await db.execute('''
      CREATE TABLE IF NOT EXISTS received_alerts (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        alertId TEXT NOT NULL,
        receivedAt INTEGER NOT NULL,
        fromDevice TEXT,
        ttl INTEGER NOT NULL,
        isForwarded INTEGER DEFAULT 0,
        uploaded INTEGER DEFAULT 0,
        type TEXT NOT NULL
      )
    ''');
  }

  static Future<void> _upgradeDB(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await _ensureColumn(
        db,
        table: 'alerts',
        column: 'uploaded',
        definition: 'INTEGER DEFAULT 0',
      );
      await _ensureColumn(
        db,
        table: 'received_alerts',
        column: 'uploaded',
        definition: 'INTEGER DEFAULT 0',
      );
    }
  }

  static Future<void> _ensureColumn(
    Database db, {
    required String table,
    required String column,
    required String definition,
  }) async {
    final columns = await db.rawQuery('PRAGMA table_info($table)');
    final exists = columns.any((row) => row['name'] == column);
    if (!exists) {
      await db.execute('ALTER TABLE $table ADD COLUMN $column $definition');
    }
  }
}
